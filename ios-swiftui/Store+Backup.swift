import Foundation

// MARK: - 备份导出 / 导入 / 合并 / 重置

extension ShopStore {

    func exportJSONString(includePrinterSecret: Bool = false, includeCustomBg: Bool = true) -> String? {
        let bgData = (includeCustomBg && state.settings.customBg == Self.bgFileSentinel)
            ? Self.readBgData(storeId: activeStoreId)
            : nil
        return BackupCodec.encode(
            state: state,
            includePrinterSecret: includePrinterSecret,
            includeCustomBg: includeCustomBg,
            bgFileSentinel: Self.bgFileSentinel,
            bgData: bgData
        )
    }

    func importJSON(_ data: Data, merge: Bool) -> Bool {
        let parsed: BackupCodec.ParsedPayload
        switch BackupCodec.parse(data) {
        case .failure(.tooLarge):
            showToast("备份文件过大（超过 15MB），请检查后重试", isError: true)
            return false
        case .failure(.invalidFormat):
            showToast("备份文件格式无效", isError: true)
            return false
        case .success(let payload):
            parsed = payload
        }

        let decoder = JSONDecoder()
        func decodeValue<T: Decodable>(_ obj: Any?, as type: T.Type) -> T? {
            BackupCodec.decodeValue(obj, as: type, decoder: decoder)
        }

        // 分模块备份（兼容 iOS 全键与 Web 省略未选键两种格式）
        if case let .partial(partialSet, rootDict, inSettings) = parsed {
            var restoredLabels: [String] = []
            var addedRecipes = 0
            var updatedRecipes = 0
            var skippedRecipes = 0
            var olderRecipes = 0
            var addedInventory = 0
            var addedBatches = 0
            var addedSops = 0
            var updatedSops = 0
            var skippedSops = 0
            var olderSops = 0

            if partialSet.contains("recipes") {
                if let inRecipes = decodeValue(rootDict["recipes"], as: [Recipe].self) {
                    if merge {
                        let res = mergeIncomingRecipes(inRecipes)
                        addedRecipes = res.added
                        updatedRecipes = res.updated
                        skippedRecipes = res.skipped
                        olderRecipes = res.olderCount
                    } else {
                        state.recipes = inRecipes
                    }
                }
                if let inCats = inSettings["recipeCategories"] as? [String] {
                    if merge {
                        for cat in inCats where !state.settings.recipeCategories.contains(cat) {
                            state.settings.recipeCategories.append(cat)
                        }
                    } else {
                        state.settings.recipeCategories = inCats
                    }
                }
                let inIngSnips = (inSettings["ingredientSnippets"] as? [String]) ?? (inSettings["recipeSnippets"] as? [String])
                if let inIngSnips {
                    if merge {
                        for tag in inIngSnips where !state.settings.ingredientSnippets.contains(tag) {
                            state.settings.ingredientSnippets.append(tag)
                        }
                    } else {
                        state.settings.ingredientSnippets = inIngSnips
                    }
                }
                let inStepSnips = (inSettings["stepSnippets"] as? [String]) ?? (inSettings["recipeStepSnippets"] as? [String])
                if let inStepSnips {
                    if merge {
                        for tag in inStepSnips where !state.settings.stepSnippets.contains(tag) {
                            state.settings.stepSnippets.append(tag)
                        }
                    } else {
                        state.settings.stepSnippets = inStepSnips
                    }
                }
                restoredLabels.append("配方")
            }

            if partialSet.contains("inventory") {
                if let inInv = decodeValue(rootDict["inventory"], as: [InventoryItem].self) {
                    if merge {
                        addedInventory = mergeIncomingInventory(inInv)
                    } else {
                        state.inventory = inInv
                    }
                }
                if let inCats = inSettings["inventoryCategories"] as? [String] {
                    if merge {
                        for cat in inCats where !state.settings.inventoryCategories.contains(cat) {
                            state.settings.inventoryCategories.append(cat)
                        }
                    } else {
                        state.settings.inventoryCategories = inCats
                    }
                }
                if let inLogs = decodeValue(rootDict["stocktakeLogs"], as: [StocktakeRecord].self) {
                    if merge {
                        let existingLogIds = Set((state.stocktakeLogs ?? []).map(\.id))
                        var merged = state.stocktakeLogs ?? []
                        merged.append(contentsOf: inLogs.filter { !existingLogIds.contains($0.id) })
                        state.stocktakeLogs = Array(merged.prefix(Self.maxStocktakeLogs))
                    } else {
                        state.stocktakeLogs = Array(inLogs.prefix(Self.maxStocktakeLogs))
                    }
                }
                restoredLabels.append("仓库")
            }

            if partialSet.contains("batches") {
                if let inBatches = decodeValue(rootDict["batches"], as: [ExpiryBatch].self) {
                    if merge {
                        addedBatches = mergeIncomingBatches(inBatches)
                    } else {
                        state.batches = inBatches
                    }
                }
                restoredLabels.append("效期")
            }

            if partialSet.contains("sopDocs") {
                if let inSops = decodeValue(rootDict["sopDocs"], as: [SopDoc].self) {
                    if merge {
                        let res = mergeIncomingSops(inSops)
                        addedSops = res.added
                        updatedSops = res.updated
                        skippedSops = res.skipped
                        olderSops = res.olderCount
                    } else {
                        state.sopDocs = inSops
                    }
                }
                if let inCats = inSettings["prepCategories"] as? [String] {
                    if merge {
                        for cat in inCats where !state.settings.prepCategories.contains(cat) {
                            state.settings.prepCategories.append(cat)
                        }
                    } else {
                        state.settings.prepCategories = inCats
                    }
                }
                restoredLabels.append("备料")
            }

            if partialSet.contains("account"), let inAccount = decodeValue(rootDict["account"], as: AccountInfo.self) {
                state.account = inAccount
                restoredLabels.append("账号")
            }

            if partialSet.contains("customBg") {
                switch BackupCodec.customBgRestoreAction(in: inSettings) {
                case .setImage(let rawBg):
                    if let img = Base64ImageHelper.decode(rawBg),
                       let jpg = img.jpegData(compressionQuality: 0.80) {
                        Self.writeBgData(jpg, storeId: activeStoreId)
                        state.settings.customBg = Self.bgFileSentinel
                        refreshCustomBgImage(from: Self.bgFileSentinel)
                        if isCloudSignedIn {
                            markUserSyncPending("customBg")
                            let uploadUrl = "data:image/jpeg;base64,\(jpg.base64EncodedString())"
                            Task { [weak self] in
                                _ = await self?.cloudUploadUserBg(dataUrl: uploadUrl, clear: false)
                            }
                        }
                    }
                case .clear:
                    Self.writeBgData(nil, storeId: activeStoreId)
                    state.settings.customBg = ""
                    refreshCustomBgImage(from: "")
                    if isCloudSignedIn {
                        markUserSyncPending("customBg")
                        Task { [weak self] in
                            _ = await self?.cloudUploadUserBg(dataUrl: "", clear: true)
                        }
                    }
                case .keep:
                    break
                }
                restoredLabels.append("背景图")
            }

            if partialSet.contains("aiConfig"), var inAI = decodeValue(inSettings["ai"], as: AISettings.self) {
                if inAI.apiKey.isEmpty {
                    inAI.apiKey = state.settings.ai.apiKey
                }
                state.settings.ai = inAI
                restoredLabels.append("AI 模型账号")
            }

            if partialSet.contains("printerConfig"), var inPrinter = decodeValue(inSettings["printer"], as: PrinterSettings.self) {
                inPrinter.apiUrl = BackupCodec.sanitizePrinterApiUrl(inPrinter.apiUrl)
                if inPrinter.ukey.isEmpty {
                    inPrinter.ukey = state.settings.printer.ukey
                }
                state.settings.printer = inPrinter
                restoredLabels.append("打印机账号")
            }

            if partialSet.contains("webdavConfig"), let wdDict = rootDict["webdavAccount"] as? [String: Any] {
                let current = loadWebDAVConfig()
                var nextWd = current.config
                if let s = wdDict["serverUrl"] as? String { nextWd.serverUrl = s }
                if let d = wdDict["remoteDir"] as? String { nextWd.remoteDir = d }
                if let u = wdDict["username"] as? String { nextWd.username = u }
                let nextPwd = (wdDict["password"] as? String) ?? current.password
                saveWebDAVConfig(nextWd, password: nextPwd)
                restoredLabels.append("WebDAV 账号")
            }

            saveNow()
            let suffix = restoredLabels.isEmpty ? "" : "：\(restoredLabels.joined(separator: "、"))"
            if merge {
                var detail: [String] = []
                let addedTotal = addedRecipes + addedInventory + addedBatches + addedSops
                let updatedTotal = updatedRecipes + updatedSops
                let skippedTotal = skippedRecipes + skippedSops
                let olderTotal = olderRecipes + olderSops
                if addedTotal > 0 { detail.append("新增 \(addedTotal) 项") }
                if updatedTotal > 0 { detail.append("更新版本 \(updatedTotal) 项（旧版入历史）") }
                if skippedTotal > 0 { detail.append("跳过相同 \(skippedTotal) 项") }
                if olderTotal > 0 { detail.append("疑似旧版本 \(olderTotal) 项") }
                let detailText = detail.isEmpty ? "" : "（\(detail.joined(separator: "，"))）"
                showToast("已按模块合并恢复\(suffix)\(detailText)")
            } else {
                showToast("已按模块覆盖恢复\(suffix)")
            }
            return true
        }

        // 旧版全量备份（无 _backupModules）保持原有逻辑不变
        guard case .full(var incoming) = parsed else {
            showToast("备份文件格式无效", isError: true)
            return false
        }

        // 安全清洗：仅允许 HTTPS 打印机接口与合法 data:image 背景图
        incoming.settings.printer.apiUrl = BackupCodec.sanitizePrinterApiUrl(incoming.settings.printer.apiUrl)
        let trimmedBg = BackupCodec.sanitizeCustomBg(incoming.settings.customBg)
        incoming.settings.customBg = trimmedBg
        if incoming.settings.printer.ukey.isEmpty {
            incoming.settings.printer.ukey = state.settings.printer.ukey
        }
        if incoming.settings.ai.apiKey.isEmpty {
            incoming.settings.ai.apiKey = state.settings.ai.apiKey
        }

        if !merge {
            let bgAction = BackupCodec.customBgRestoreAction(inFullBackup: data)
            let bgToApply: String
            var uploadedBgDataUrl: String? = nil
            var shouldClearCloudBg = false
            switch bgAction {
            case .setImage(let validBg):
                if let img = Base64ImageHelper.decode(validBg),
                   let jpg = img.jpegData(compressionQuality: 0.80) {
                    Self.writeBgData(jpg, storeId: activeStoreId)
                    bgToApply = Self.bgFileSentinel
                    uploadedBgDataUrl = "data:image/jpeg;base64,\(jpg.base64EncodedString())"
                } else {
                    bgToApply = state.settings.customBg
                }
            case .clear:
                Self.writeBgData(nil, storeId: activeStoreId)
                bgToApply = ""
                shouldClearCloudBg = true
            case .keep:
                bgToApply = state.settings.customBg
            }
            incoming.settings.customBg = bgToApply
            state = incoming
            refreshCustomBgImage(from: bgToApply)
            saveNow()
            if isCloudSignedIn {
                if let uploadUrl = uploadedBgDataUrl {
                    markUserSyncPending("customBg")
                    Task { [weak self] in
                        _ = await self?.cloudUploadUserBg(dataUrl: uploadUrl, clear: false)
                    }
                } else if shouldClearCloudBg {
                    markUserSyncPending("customBg")
                    Task { [weak self] in
                        _ = await self?.cloudUploadUserBg(dataUrl: "", clear: true)
                    }
                }
            }
            showToast("已覆盖恢复备份数据")
            return true
        }

        let recipeRes = mergeIncomingRecipes(incoming.recipes)
        for cat in incoming.settings.recipeCategories where !state.settings.recipeCategories.contains(cat) {
            state.settings.recipeCategories.append(cat)
        }
        for tag in incoming.settings.ingredientSnippets where !state.settings.ingredientSnippets.contains(tag) {
            state.settings.ingredientSnippets.append(tag)
        }
        for tag in incoming.settings.stepSnippets where !state.settings.stepSnippets.contains(tag) {
            state.settings.stepSnippets.append(tag)
        }

        let addedInv = mergeIncomingInventory(incoming.inventory)
        for cat in incoming.settings.inventoryCategories where !state.settings.inventoryCategories.contains(cat) {
            state.settings.inventoryCategories.append(cat)
        }
        if let incLogs = incoming.stocktakeLogs, !incLogs.isEmpty {
            let existingLogIds = Set((state.stocktakeLogs ?? []).map(\.id))
            var merged = state.stocktakeLogs ?? []
            merged.append(contentsOf: incLogs.filter { !existingLogIds.contains($0.id) })
            state.stocktakeLogs = Array(merged.prefix(Self.maxStocktakeLogs))
        }

        _ = mergeIncomingBatches(incoming.batches)

        let sopRes = mergeIncomingSops(incoming.sopDocs)
        for cat in incoming.settings.prepCategories where !state.settings.prepCategories.contains(cat) {
            state.settings.prepCategories.append(cat)
        }

        saveNow()
        let updatedTotal = recipeRes.updated + sopRes.updated
        let skippedTotal = recipeRes.skipped + sopRes.skipped
        let olderTotal = recipeRes.olderCount + sopRes.olderCount
        var parts: [String] = ["新增 \(recipeRes.added) 配方 / \(addedInv) 原料"]
        if updatedTotal > 0 { parts.append("更新版本 \(updatedTotal) 项（旧版入历史）") }
        if skippedTotal > 0 { parts.append("跳过相同 \(skippedTotal) 项") }
        if olderTotal > 0 { parts.append("疑似旧版本 \(olderTotal) 项") }
        showToast("已合并导入：\(parts.joined(separator: "，"))")
        return true
    }

    func clearAllData() {
        Self.writeBgData(nil, storeId: activeStoreId)
        Self.clearLegacyBgKeys(defaults: defaults)
        var next = ShopState.defaultState
        next.settings.printer = state.settings.printer
        state = next
        refreshCustomBgImage(from: next.settings.customBg)
        saveNow()
        if isCloudSignedIn {
            markUserSyncPending("customBg")
            Task { [weak self] in
                _ = await self?.cloudUploadUserBg(dataUrl: "", clear: true)
            }
        }
        showToast("已清空所有数据（保留打印机配置）")
    }
}

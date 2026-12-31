import Foundation
import CryptoKit


extension ShopStore {
    // MARK: - 字段白名单与 B1 作用域工具（保持独立辅助函数避免 Swift 类型检查超时）

    private static let syncPullBatchSize = 100
    private static let syncPushBatchSize = 25

    func intValue(_ value: Any?, default defaultValue: Int) -> Int {
        if let i = value as? Int { return i }
        if let d = value as? Double { return Int(d) }
        return defaultValue
    }

    private func sanitizeSyncedPrinter(_ rawPrinter: [String: Any]) -> [String: Any] {
        let enabled: Bool = (rawPrinter["enabled"] as? Bool) ?? false
        let regionRaw: String = (rawPrinter["region"] as? String) ?? "cn"
        let region: String = (regionRaw == "intl") ? "intl" : "cn"
        let snRaw: String = (rawPrinter["sn"] as? String) ?? ""
        let sn: String = snRaw.trimmingCharacters(in: .whitespacesAndNewlines)
        let paperWidth: Int = intValue(rawPrinter["paperWidth"], default: 40)
        let paperHeight: Int = intValue(rawPrinter["paperHeight"], default: 30)
        let direction: Int = (intValue(rawPrinter["direction"], default: 1) == 0) ? 0 : 1
        let copies: Int = intValue(rawPrinter["copies"], default: 1)
        return [
            "enabled": enabled,
            "region": region,
            "sn": sn,
            "paperWidth": paperWidth,
            "paperHeight": paperHeight,
            "direction": direction,
            "copies": copies
        ]
    }

    private func sanitizeScopedSettings(_ raw: [String: Any], scope: String) -> [String: Any] {
        let allowed = (scope == "brand") ? Self.brandSettingKeys : Self.storeSettingKeys
        var clean: [String: Any] = [:]
        for (k, v) in raw where allowed.contains(k) {
            if k == "printer", let rawPrinter = v as? [String: Any] {
                clean["printer"] = sanitizeSyncedPrinter(rawPrinter)
            } else {
                clean[k] = v
            }
        }
        return clean
    }

    private func sanitizeSyncedSettings(_ raw: [String: Any]) -> [String: Any] {
        var clean: [String: Any] = [:]
        for (k, v) in raw where Self.syncedSettingKeys.contains(k) {
            if k == "printer", let rawPrinter = v as? [String: Any] {
                clean["printer"] = sanitizeSyncedPrinter(rawPrinter)
            } else {
                clean[k] = v
            }
        }
        return clean
    }

    private func buildCloudPayload() -> [String: Any]? {
        guard let data = try? JSONEncoder().encode(state),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        let rawSettings = (obj["settings"] as? [String: Any]) ?? [:]
        let syncedSettings = sanitizeSyncedSettings(rawSettings)
        // origin 统一盖章：模型 origin 为 nil 时编码省略该键，基线却带章，
        // 表示不对称会恒判 dirty。payload 阶段统一补齐（store 保留，其余 brand）。
        let stampOrigin: ([[String: Any]]) -> [[String: Any]] = { arr in
            arr.map { item in
                var copy = item
                copy["origin"] = ((item["origin"] as? String) == "store") ? "store" : "brand"
                return copy
            }
        }
        return [
            "recipes": stampOrigin((obj["recipes"] as? [[String: Any]]) ?? []),
            "inventory": (obj["inventory"] as? [[String: Any]]) ?? [],
            "batches": (obj["batches"] as? [[String: Any]]) ?? [],
            "sopDocs": stampOrigin((obj["sopDocs"] as? [[String: Any]]) ?? []),
            "materialCatalog": (obj["materialCatalog"] as? [[String: Any]]) ?? [],
            "stocktakeLogs": (obj["stocktakeLogs"] as? [[String: Any]]) ?? [],
            "settings": syncedSettings
        ]
    }

    @discardableResult
    private func applyCloudPayload(_ payload: [String: Any], storeName: String?, version: Int) -> Bool {
        guard let decoded = Self.mergeAndDecodeState(baseState: state, payload: payload, storeName: storeName) else {
            return false
        }
        commitDecodedCloudState(decoded, version: version)
        return true
    }

    private func commitDecodedCloudState(_ decoded: ShopState, version: Int, baselinePendingKey: String? = nil) {
        var finalState = decoded
        // 保留本机私有敏感凭证与账号级个人偏好
        finalState.settings.printer.ukey = state.settings.printer.ukey
        finalState.settings.printer.user = state.settings.printer.user
        finalState.settings.printer.apiUrl = state.settings.printer.apiUrl
        finalState.settings.ai = state.settings.ai
        finalState.settings.themeMode = state.settings.themeMode
        finalState.settings.accentColor = state.settings.accentColor
        finalState.settings.customBg = state.settings.customBg
        finalState.settings.ambientAnim = state.settings.ambientAnim
        // 必须在保存 state 之前写入基线待提交标记；待基线和游标都落盘后再清除
        if let baselinePendingKey {
            setCloudBaselineCommitPending(true, key: baselinePendingKey)
        }
        isApplyingCloudPull = true
        defer { isApplyingCloudPull = false }
        state = finalState
        saveNow(triggerCloudPush: false)
        var cfg = cloudConfig
        cfg.dataVersion = version
        cfg.lastSyncAt = DateHelper.formatDateTime(Date())
        saveCloudConfig(cfg)
    }

    nonisolated private static func mergeAndDecodeState(baseState: ShopState, payload: [String: Any], storeName: String?) -> ShopState? {
        guard JSONSerialization.isValidJSONObject(payload),
              let localData = try? JSONEncoder().encode(baseState),
              var mergedObj = try? JSONSerialization.jsonObject(with: localData) as? [String: Any] else {
            return nil
        }
        for key in ["recipes", "inventory", "batches", "sopDocs", "materialCatalog", "stocktakeLogs"] {
            if let arr = payload[key] {
                mergedObj[key] = arr
            }
        }
        if let remoteSettings = payload["settings"] as? [String: Any] {
            var mergedSettings = (mergedObj["settings"] as? [String: Any]) ?? [:]
            for (k, v) in remoteSettings where syncedSettingKeys.contains(k) && k != "printer" {
                mergedSettings[k] = v
            }
            if let remotePrinter = remoteSettings["printer"] as? [String: Any] {
                var mergedPrinter = (mergedSettings["printer"] as? [String: Any]) ?? [:]
                for pk in ["enabled", "region", "sn", "paperWidth", "paperHeight", "direction", "copies"] {
                    if let pv = remotePrinter[pk] {
                        mergedPrinter[pk] = pv
                    }
                }
                mergedSettings["printer"] = mergedPrinter
            }
            mergedObj["settings"] = mergedSettings
        }
        guard JSONSerialization.isValidJSONObject(mergedObj),
              let data = try? JSONSerialization.data(withJSONObject: mergedObj),
              var decoded = try? JSONDecoder().decode(ShopState.self, from: data) else {
            return nil
        }
        if let storeName, !storeName.isEmpty {
            decoded.account.storeName = storeName
        }
        return decoded
    }

    @discardableResult
    func cloudPullData(silent: Bool = false) async -> (ok: Bool, message: String) {
        let res = await cloudIncrementalPull(silent: silent)
        return (res.ok, res.message)
    }

    @discardableResult
    func cloudPushData(force: Bool = false) async -> (ok: Bool, conflict: Bool, currentVersion: Int?, message: String) {
        let res = await cloudIncrementalPush(silent: false, force: force)
        let ver = max(cloudConfig.brandRev ?? 0, cloudConfig.storeRev ?? 0)
        return (res.ok, res.conflictCount > 0, ver, res.message)
    }

    // MARK: - B1 双游标增量同步

    private func getCloudClientId() -> String {
        if let existing = cloudConfig.clientId, !existing.isEmpty {
            return existing
        }
        let generated = "ios_\(UUID().uuidString.prefix(12).lowercased())"
        var cfg = cloudConfig
        cfg.clientId = generated
        saveCloudConfig(cfg)
        return generated
    }


    // MARK: - 同步串行门与冲突明细

    /// push/pull 共用串行门：同一时刻只允许一个增量同步在跑，
    /// 后到触发排队等待（自动推送防抖只保留最新一次，天然合并）。
    /// ShopStore 为 @MainActor，轮询等待不会真正并发改状态。
    private func acquireCloudSyncGate() async {
        while cloudSyncGateBusy {
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        cloudSyncGateBusy = true
        setCloudSyncBusyIfChanged(true)
    }

    private func releaseCloudSyncGate() {
        cloudSyncGateBusy = false
        setCloudSyncBusyIfChanged(false)
    }

    private func cloudConflictKey() -> String {
        "teaspace_store_\(Self.sanitizeStoreId(activeStoreId))_cloud_conflicts_v1"
    }

    func loadCloudConflictDetails() -> [[String: Any]] {
        guard let data = defaults.data(forKey: cloudConflictKey()),
              let arr = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] else {
            return []
        }
        return arr
    }

    private func persistCloudConflictDetails(_ details: [[String: Any]]) {
        if details.isEmpty {
            defaults.removeObject(forKey: cloudConflictKey())
        } else if JSONSerialization.isValidJSONObject(details),
                  let data = try? JSONSerialization.data(withJSONObject: details) {
            defaults.set(data, forKey: cloudConflictKey())
        }
        cloudConflictSummary = Self.cloudConflictSummaryText(details)
    }

    /// 合并保存冲突明细（按 entityType:itemId 去重，新明细覆盖旧明细）
    func saveCloudConflictDetails(_ incoming: [[String: Any]]) {
        guard !incoming.isEmpty else { return }
        var byKey: [String: [String: Any]] = [:]
        for d in loadCloudConflictDetails() {
            if let et = d["entityType"] as? String, let id = d["itemId"] as? String {
                byKey["\(et):\(id)"] = d
            }
        }
        for d in incoming {
            if let et = d["entityType"] as? String, let id = d["itemId"] as? String {
                byKey["\(et):\(id)"] = d
            }
        }
        persistCloudConflictDetails(Array(byKey.values))
    }

    func clearCloudConflictDetails(keys: Set<String>? = nil) {
        guard let keys else {
            persistCloudConflictDetails([])
            return
        }
        guard !keys.isEmpty else { return }
        let kept = loadCloudConflictDetails().filter { d in
            guard let et = d["entityType"] as? String, let id = d["itemId"] as? String else { return false }
            return !keys.contains("\(et):\(id)")
        }
        persistCloudConflictDetails(kept)
    }

    func refreshCloudConflictSummary() {
        cloudConflictSummary = Self.cloudConflictSummaryText(loadCloudConflictDetails())
    }

    private static func cloudEntityLabel(_ entityType: String) -> String {
        switch entityType {
        case "recipe": return "品牌配方"
        case "storeRecipe": return "门店配方"
        case "sopDoc": return "品牌SOP"
        case "storeSopDoc": return "门店SOP"
        case "materialCatalog": return "物料目录"
        case "inventory": return "原料"
        case "batch": return "效期批次"
        case "stocktakeLog": return "盘点记录"
        case "brand_settings": return "品牌设置"
        case "store_settings": return "门店设置"
        default: return entityType
        }
    }

    private static func cloudConflictSummaryText(_ details: [[String: Any]]) -> String {
        guard !details.isEmpty else { return "" }
        let lines = details.prefix(12).map { d -> String in
            let entityType = (d["entityType"] as? String) ?? ""
            let itemId = (d["itemId"] as? String) ?? ""
            let serverItem = d["serverItem"] as? [String: Any]
            let serverData = serverItem?["data"] as? [String: Any]
            let localData = d["localData"] as? [String: Any]
            let name = ((localData?["name"] as? String) ?? (serverData?["name"] as? String)
                ?? (localData?["title"] as? String) ?? (serverData?["title"] as? String) ?? itemId)
            let baseRevText = (d["baseRev"] as? NSNumber).map { "本地基于 r\($0.intValue)" } ?? "本地无基线记录"
            let serverRev = (serverItem?["rev"] as? NSNumber)?.intValue ?? 0
            let deletedNote = ((serverItem?["deleted"] as? Bool) ?? false) ? "，云端已删除" : ""
            var diffNote = ""
            if let localData, let serverData, !((serverItem?["deleted"] as? Bool) ?? false) {
                diffNote = "\n  " + cloudConflictFieldDiffText(localData: localData, serverData: serverData)
            }
            return "· \(cloudEntityLabel(entityType))「\(name)」\(baseRevText)，云端 r\(serverRev)\(deletedNote)\(diffNote)"
        }
        var text = "共 \(details.count) 条：\n" + lines.joined(separator: "\n")
        if details.count > 12 {
            text += "\n· 其余 \(details.count - 12) 条略"
        }
        return text
    }

    private func loadCloudBaseline() -> (payload: [String: Any]?, itemRevs: [String: Int]) {
        guard let data = defaults.data(forKey: cloudBaselineKey()),
              let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return (nil, [:])
        }
        let payload = obj["payload"] as? [String: Any]
        let revs = (obj["itemRevs"] as? [String: Int]) ?? [:]
        return (payload, revs)
    }

    /// 基线写回只增不减：与磁盘现有基线合并，itemRevs 逐键取 max，
    /// payload 中 rev 更高一侧的数据优先，防止旧快照覆盖新基线导致 baseRev 回退。
    /// preferRemote 全量重建时传 mergeWithDisk: false。
    private func saveCloudBaseline(payload: [String: Any], itemRevs: [String: Int], mergeWithDisk: Bool = true) {
        var finalPayload = payload
        var finalRevs = itemRevs
        if mergeWithDisk {
            let disk = loadCloudBaseline()
            for (key, rev) in disk.itemRevs {
                finalRevs[key] = max(finalRevs[key] ?? 0, rev)
            }
            if let diskPayload = disk.payload {
                finalPayload = mergedBaselinePayload(
                    disk: diskPayload,
                    incoming: payload,
                    diskRevs: disk.itemRevs,
                    incomingRevs: itemRevs
                )
            }
        }
        let wrapped: [String: Any] = ["payload": finalPayload, "itemRevs": finalRevs]
        guard JSONSerialization.isValidJSONObject(wrapped),
              let data = try? JSONSerialization.data(withJSONObject: wrapped) else { return }
        defaults.set(data, forKey: cloudBaselineKey())
    }

    private func mergedBaselinePayload(
        disk: [String: Any],
        incoming: [String: Any],
        diskRevs: [String: Int],
        incomingRevs: [String: Int]
    ) -> [String: Any] {
        var merged = incoming
        for map in Self.cloudEntityMap {
            var arr = (merged[map.key] as? [[String: Any]]) ?? []
            let diskArr = filterItemsByOrigin((disk[map.key] as? [[String: Any]]) ?? [], originFilter: map.originFilter)
            for item in diskArr {
                guard let itemId = item["id"] as? String, !itemId.isEmpty else { continue }
                let revKey = "\(map.entityType):\(itemId)"
                // 磁盘 rev 更高才用磁盘数据；incoming rev 更高（含已删除）保持 incoming
                guard (diskRevs[revKey] ?? 0) > (incomingRevs[revKey] ?? 0) else { continue }
                let idx = arr.firstIndex { existing in
                    guard (existing["id"] as? String) == itemId else { return false }
                    if let originFilter = map.originFilter {
                        let itemOrigin = ((existing["origin"] as? String) == "store") ? "store" : "brand"
                        return itemOrigin == originFilter
                    }
                    return true
                }
                if let idx { arr[idx] = item } else { arr.append(item) }
            }
            merged[map.key] = arr
        }
        // settings：brand/store 两作用域分别按 rev 取高侧
        let diskSettings = (disk["settings"] as? [String: Any]) ?? [:]
        var mergedSettings = (merged["settings"] as? [String: Any]) ?? [:]
        for (entityType, scope) in [("brand_settings", "brand"), ("store_settings", "store")] {
            let revKey = "\(entityType):\(entityType)"
            if (diskRevs[revKey] ?? 0) > (incomingRevs[revKey] ?? 0) {
                for (k, v) in sanitizeScopedSettings(diskSettings, scope: scope) {
                    mergedSettings[k] = v
                }
            }
        }
        merged["settings"] = mergedSettings
        return merged
    }

    /// 跨端语义归一（与 Web normalizeForCloudCompare 同规则）：origin/updatedAt
    /// 不参与比对；缺失/null/空字符串/空数组/空对象等价；字符串 trim；
    /// favorite/isNew 的 false 与缺失等价；variants 仅一条且与顶层等价时
    /// 视为无 variants。返回 nil 表示该值归一后为空（应省略）。
    nonisolated private static func normalizeForCloudCompare(_ value: Any?, key: String? = nil) -> Any? {
        if key == "origin" || key == "updatedAt" { return nil }
        guard let value, !(value is NSNull) else { return nil }
        if let s = value as? String {
            let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
            return t.isEmpty ? nil : t
        }
        if let num = value as? NSNumber {
            // JSONSerialization 中 Bool 与数字同为 NSNumber，靠 objCType 区分
            if String(cString: num.objCType) == "c" {
                if (key == "favorite" || key == "isNew") && !num.boolValue { return nil }
                return num.boolValue
            }
            return num
        }
        if let arr = value as? [Any] {
            let mapped = arr.compactMap { normalizeForCloudCompare($0) }
            return mapped.isEmpty ? nil : mapped
        }
        if let dict = value as? [String: Any] {
            var out: [String: Any] = [:]
            for (k, v) in dict {
                if let nv = normalizeForCloudCompare(v, key: k) {
                    out[k] = nv
                }
            }
            if let variants = out["variants"] as? [[String: Any]], variants.count == 1,
               let v = variants.first,
               (v["size"] as? String) == (out["size"] as? String),
               (v["ingredients"] as? String) == (out["ingredients"] as? String),
               (v["steps"] as? String) == (out["steps"] as? String) {
                out.removeValue(forKey: "variants")
            }
            return out.isEmpty ? nil : out
        }
        return value
    }

    private func canonicalJSON(_ obj: Any?) -> String {
        let normalized = Self.normalizeForCloudCompare(obj) ?? NSNull()
        guard JSONSerialization.isValidJSONObject(normalized),
              let data = try? JSONSerialization.data(withJSONObject: normalized, options: [.sortedKeys]),
              let str = String(data: data, encoding: .utf8) else {
            return ""
        }
        return str
    }

    /// 冲突字段级 diff（最多 3 个字段），帮用户区分假差异与真编辑。
    private static func cloudConflictFieldDiffText(localData: [String: Any], serverData: [String: Any]) -> String {
        let local = (normalizeForCloudCompare(localData) as? [String: Any]) ?? [:]
        let server = (normalizeForCloudCompare(serverData) as? [String: Any]) ?? [:]
        let keys = Set(local.keys).union(server.keys).sorted()
        func fmt(_ v: Any?) -> String {
            guard let v else { return "（空）" }
            let s: String
            if let str = v as? String {
                s = str
            } else if JSONSerialization.isValidJSONObject(v),
                      let data = try? JSONSerialization.data(withJSONObject: v, options: [.sortedKeys]),
                      let str = String(data: data, encoding: .utf8) {
                s = str
            } else {
                s = "\(v)"
            }
            return s.count > 24 ? String(s.prefix(24)) + "…" : s
        }
        func encode(_ v: Any?) -> String {
            guard let v else { return "null" }
            if let s = v as? String { return "\"" + s + "\"" }
            if JSONSerialization.isValidJSONObject(v),
               let data = try? JSONSerialization.data(withJSONObject: v, options: [.sortedKeys]),
               let str = String(data: data, encoding: .utf8) {
                return str
            }
            return "\(v)"
        }
        var diffs: [String] = []
        for k in keys where encode(local[k]) != encode(server[k]) {
            diffs.append("\(k)：本地「\(fmt(local[k]))」/ 云端「\(fmt(server[k]))」")
        }
        if diffs.isEmpty { return "差异字段：无（语义等价，疑似表示差异）" }
        var text = "差异字段：" + diffs.prefix(3).joined(separator: "；")
        if diffs.count > 3 { text += " 等 \(diffs.count) 个" }
        return text
    }

    private func filterItemsByOrigin(_ arr: [[String: Any]], originFilter: String?) -> [[String: Any]] {
        guard let originFilter else { return arr }
        return arr.filter { item in
            let itemOrigin = ((item["origin"] as? String) == "store") ? "store" : "brand"
            return itemOrigin == originFilter
        }
    }

    private func computeIncrementalChanges(
        baseline: [String: Any]?,
        current: [String: Any],
        itemRevs: [String: Int],
        onlyPermitted: Bool = true
    ) -> [[String: Any]] {
        var changes: [[String: Any]] = []
        let base = baseline ?? [:]

        for map in Self.cloudEntityMap {
            if onlyPermitted, let perm = Self.cloudEntityPermMap[map.entityType], !hasCloudPermission(perm) {
                continue
            }
            let prevArr = filterItemsByOrigin((base[map.key] as? [[String: Any]]) ?? [], originFilter: map.originFilter)
            let curArr = filterItemsByOrigin((current[map.key] as? [[String: Any]]) ?? [], originFilter: map.originFilter)
            var prevById: [String: [String: Any]] = [:]
            var curById: [String: [String: Any]] = [:]
            for item in prevArr {
                if let id = item["id"] as? String, !id.isEmpty { prevById[id] = item }
            }
            for item in curArr {
                if let id = item["id"] as? String, !id.isEmpty { curById[id] = item }
            }

            for (itemId, item) in curById {
                let prevItem = prevById[itemId]
                if prevItem == nil || canonicalJSON(prevItem) != canonicalJSON(item) {
                    var ch: [String: Any] = [
                        "entityType": map.entityType,
                        "itemId": itemId,
                        "data": stampedOriginData(item, originFilter: map.originFilter),
                        "deleted": false
                    ]
                    if let baseRev = itemRevs["\(map.entityType):\(itemId)"] {
                        ch["baseRev"] = baseRev
                    }
                    changes.append(ch)
                }
            }

            for itemId in prevById.keys where curById[itemId] == nil {
                var ch: [String: Any] = [
                    "entityType": map.entityType,
                    "itemId": itemId,
                    "deleted": true
                ]
                if let baseRev = itemRevs["\(map.entityType):\(itemId)"] {
                    ch["baseRev"] = baseRev
                }
                changes.append(ch)
            }
        }

        if let curSettings = current["settings"] as? [String: Any] {
            let prevSettings = (base["settings"] as? [String: Any]) ?? [:]
            let curBrandSettings = sanitizeScopedSettings(curSettings, scope: "brand")
            let prevBrandSettings = sanitizeScopedSettings(prevSettings, scope: "brand")
            if (!onlyPermitted || hasCloudPermission("brandSettingsWrite")) &&
                canonicalJSON(prevBrandSettings) != canonicalJSON(curBrandSettings) {
                var ch: [String: Any] = [
                    "entityType": "brand_settings",
                    "itemId": "brand_settings",
                    "data": curBrandSettings,
                    "deleted": false
                ]
                if let baseRev = itemRevs["brand_settings:brand_settings"] {
                    ch["baseRev"] = baseRev
                }
                changes.append(ch)
            }

            let curStoreSettings = sanitizeScopedSettings(curSettings, scope: "store")
            let prevStoreSettings = sanitizeScopedSettings(prevSettings, scope: "store")
            if (!onlyPermitted || hasCloudPermission("storeSettingsManage")) &&
                canonicalJSON(prevStoreSettings) != canonicalJSON(curStoreSettings) {
                var ch: [String: Any] = [
                    "entityType": "store_settings",
                    "itemId": "store_settings",
                    "data": curStoreSettings,
                    "deleted": false
                ]
                if let baseRev = itemRevs["store_settings:store_settings"] {
                    ch["baseRev"] = baseRev
                }
                changes.append(ch)
            }
        }
        return changes
    }

    private func stampedOriginData(_ data: [String: Any], originFilter: String?) -> [String: Any] {
        guard let originFilter else { return data }
        var copy = data
        copy["origin"] = originFilter
        return copy
    }

    private func applyItemToBaselinePayload(
        _ baselinePayload: inout [String: Any],
        entityType: String,
        itemId: String,
        deleted: Bool,
        data: [String: Any]?
    ) {
        if entityType == "brand_settings" || entityType == "store_settings" || entityType == "settings" {
            if !deleted, let data {
                var mergedSettings = (baselinePayload["settings"] as? [String: Any]) ?? [:]
                let clean: [String: Any]
                if entityType == "brand_settings" {
                    clean = sanitizeScopedSettings(data, scope: "brand")
                } else if entityType == "store_settings" {
                    clean = sanitizeScopedSettings(data, scope: "store")
                } else {
                    clean = sanitizeSyncedSettings(data)
                }
                for (k, v) in clean {
                    mergedSettings[k] = v
                }
                baselinePayload["settings"] = mergedSettings
            }
            return
        }
        guard let map = Self.cloudEntityMap.first(where: { $0.entityType == entityType }) else { return }
        var arr = (baselinePayload[map.key] as? [[String: Any]]) ?? []
        let idx = arr.firstIndex { item in
            guard (item["id"] as? String) == itemId else { return false }
            if let originFilter = map.originFilter {
                let itemOrigin = ((item["origin"] as? String) == "store") ? "store" : "brand"
                return itemOrigin == originFilter
            }
            return true
        }
        if deleted {
            if let idx { arr.remove(at: idx) }
        } else if let data {
            let stamped = stampedOriginData(data, originFilter: map.originFilter)
            if let idx { arr[idx] = stamped } else { arr.insert(stamped, at: 0) }
        }
        baselinePayload[map.key] = arr
    }

    private func emptyBaselinePayload() -> [String: Any] {
        var empty: [String: Any] = [:]
        for key in ["recipes", "inventory", "batches", "sopDocs", "materialCatalog", "stocktakeLogs"] {
            empty[key] = [[String: Any]]()
        }
        empty["settings"] = [String: Any]()
        return empty
    }

    /// settings 基线自愈：brand/store_settings 是整包覆盖实体。若基线 itemRevs 缺键
    /// （存量数据：基线 payload 有 settings 但从未记录 rev），推送必因 baseRev 缺失冲突，
    /// 拉取又因 dirty 跳过永远补不上 rev、游标越过后死循环。此时用服务端 serverItem
    /// 补记 rev 并把基线 settings 对齐为服务端版本，本地当前设置保留，下一次推送
    /// 带着正确 baseRev 正常应用（settings 按 last-write-wins）。仅限缺键场景：
    /// baseRev 已存在但落后于服务端的是真并发，仍走冲突弹窗，不自动覆盖。
    @discardableResult
    private func healSettingsBaseline(
        entityType: String,
        serverItem: [String: Any]?,
        baselinePayload: inout [String: Any],
        itemRevs: inout [String: Int]
    ) -> Bool {
        guard entityType == "brand_settings" || entityType == "store_settings",
              let serverItem,
              !((serverItem["deleted"] as? Bool) ?? false),
              let data = serverItem["data"] as? [String: Any] else { return false }
        let serverRev = intValue(serverItem["rev"], default: 0)
        guard serverRev > 0 else { return false }
        let scope = (entityType == "brand_settings") ? "brand" : "store"
        let keys = (entityType == "brand_settings") ? Self.brandSettingKeys : Self.storeSettingKeys
        var mergedSettings = (baselinePayload["settings"] as? [String: Any]) ?? [:]
        // 基线该作用域键先清后填，与服务端版本严格一致，避免残留旧键造成假差异
        for k in keys { mergedSettings.removeValue(forKey: k) }
        for (k, v) in sanitizeScopedSettings(data, scope: scope) {
            mergedSettings[k] = v
        }
        baselinePayload["settings"] = mergedSettings
        let revKey = "\(entityType):\(entityType)"
        itemRevs[revKey] = max(itemRevs[revKey] ?? 0, serverRev)
        return true
    }


    /// 存量冲突明细自愈：上一版已记录的 settings 缺基线冲突（明细 baseRev 缺失/0、
    /// serverItem 带服务端 rev），游标已越过该条、拉取补不到，推送自愈也可能因
    /// 重试失败没清掉。手动同步（pull/push）开始时先用明细里的 serverItem 补记
    /// 基线并清除明细，随后推送带正确 baseRev 应用，不再弹窗。
    /// 明细 baseRev > 0 的是真并发，不动，仍走冲突弹窗。
    @discardableResult
    private func healStoredSettingsConflicts() -> Int {
        let details = loadCloudConflictDetails()
        guard !details.isEmpty else { return 0 }
        let baseline = loadCloudBaseline()
        var nextBaseline = baseline.payload ?? emptyBaselinePayload()
        var nextRevs = baseline.itemRevs
        var healedKeys = Set<String>()
        for d in details {
            guard let et = d["entityType"] as? String,
                  et == "brand_settings" || et == "store_settings",
                  let id = d["itemId"] as? String else { continue }
            let storedBaseRev = (d["baseRev"] as? NSNumber)?.intValue ?? 0
            guard storedBaseRev == 0 else { continue }
            if healSettingsBaseline(entityType: et, serverItem: d["serverItem"] as? [String: Any], baselinePayload: &nextBaseline, itemRevs: &nextRevs) {
                healedKeys.insert("\(et):\(id)")
            }
        }
        guard !healedKeys.isEmpty else { return 0 }
        saveCloudBaseline(payload: nextBaseline, itemRevs: nextRevs)
        clearCloudConflictDetails(keys: healedKeys)
        if loadCloudConflictDetails().isEmpty && (cloudConfig.conflictVersion ?? 0) > 0 {
            var cfg = cloudConfig
            cfg.conflictVersion = 0
            cfg.lastPushError = ""
            saveCloudConfig(cfg)
        }
        return healedKeys.count
    }

    /// 手动同步：先拉后推。存量 settings 缺基线冲突在 pull/push 开始时自愈清除，
    /// 返回剩余冲突条数（>0 时 UI 才弹冲突窗）。
    @discardableResult
    func cloudManualSync() async -> Int {
        let pullRes = await cloudIncrementalPull()
        guard pullRes.ok, !isCloudReadOnly, !isCloudBaselineCommitPending else {
            return (cloudConfig.conflictVersion ?? 0) > 0 ? 1 : 0
        }
        let pushRes = await cloudIncrementalPush()
        return pushRes.conflictCount
    }

    nonisolated private static func buildCloudPayload(from stateSnapshot: ShopState) -> [String: Any]? {
        guard let data = try? JSONEncoder().encode(stateSnapshot),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        let rawSettings = (obj["settings"] as? [String: Any]) ?? [:]
        let syncedSettings = sanitizeSyncedSettingsOffMain(rawSettings)
        let stampOrigin: ([[String: Any]]) -> [[String: Any]] = { arr in
            arr.map { item in
                var copy = item
                copy["origin"] = ((item["origin"] as? String) == "store") ? "store" : "brand"
                return copy
            }
        }
        return [
            "recipes": stampOrigin((obj["recipes"] as? [[String: Any]]) ?? []),
            "inventory": (obj["inventory"] as? [[String: Any]]) ?? [],
            "batches": (obj["batches"] as? [[String: Any]]) ?? [],
            "sopDocs": stampOrigin((obj["sopDocs"] as? [[String: Any]]) ?? []),
            "materialCatalog": (obj["materialCatalog"] as? [[String: Any]]) ?? [],
            "stocktakeLogs": (obj["stocktakeLogs"] as? [[String: Any]]) ?? [],
            "settings": syncedSettings
        ]
    }

    nonisolated private static func intValueOffMain(_ value: Any?, default defaultValue: Int) -> Int {
        if let i = value as? Int { return i }
        if let d = value as? Double { return Int(d) }
        return defaultValue
    }

    nonisolated private static func sanitizeSyncedPrinterOffMain(_ rawPrinter: [String: Any]) -> [String: Any] {
        let enabled: Bool = (rawPrinter["enabled"] as? Bool) ?? false
        let regionRaw: String = (rawPrinter["region"] as? String) ?? "cn"
        let region: String = (regionRaw == "intl") ? "intl" : "cn"
        let snRaw: String = (rawPrinter["sn"] as? String) ?? ""
        let sn: String = snRaw.trimmingCharacters(in: .whitespacesAndNewlines)
        let paperWidth: Int = intValueOffMain(rawPrinter["paperWidth"], default: 40)
        let paperHeight: Int = intValueOffMain(rawPrinter["paperHeight"], default: 30)
        let direction: Int = (intValueOffMain(rawPrinter["direction"], default: 1) == 0) ? 0 : 1
        let copies: Int = intValueOffMain(rawPrinter["copies"], default: 1)
        return [
            "enabled": enabled,
            "region": region,
            "sn": sn,
            "paperWidth": paperWidth,
            "paperHeight": paperHeight,
            "direction": direction,
            "copies": copies
        ]
    }

    nonisolated private static func sanitizeScopedSettingsOffMain(_ raw: [String: Any], scope: String) -> [String: Any] {
        let allowed = (scope == "brand") ? brandSettingKeys : storeSettingKeys
        var clean: [String: Any] = [:]
        for (k, v) in raw where allowed.contains(k) {
            if k == "printer", let rawPrinter = v as? [String: Any] {
                clean["printer"] = sanitizeSyncedPrinterOffMain(rawPrinter)
            } else {
                clean[k] = v
            }
        }
        return clean
    }

    nonisolated private static func sanitizeSyncedSettingsOffMain(_ raw: [String: Any]) -> [String: Any] {
        var clean: [String: Any] = [:]
        for (k, v) in raw where syncedSettingKeys.contains(k) {
            if k == "printer", let rawPrinter = v as? [String: Any] {
                clean["printer"] = sanitizeSyncedPrinterOffMain(rawPrinter)
            } else {
                clean[k] = v
            }
        }
        return clean
    }

    nonisolated private static func filterItemsByOriginOffMain(_ arr: [[String: Any]], originFilter: String?) -> [[String: Any]] {
        guard let originFilter else { return arr }
        return arr.filter { item in
            let itemOrigin = ((item["origin"] as? String) == "store") ? "store" : "brand"
            return itemOrigin == originFilter
        }
    }

    nonisolated private static func stampedOriginDataOffMain(_ data: [String: Any], originFilter: String?) -> [String: Any] {
        guard let originFilter else { return data }
        var copy = data
        copy["origin"] = originFilter
        return copy
    }

    nonisolated private static func emptyBaselinePayloadOffMain() -> [String: Any] {
        var empty: [String: Any] = [:]
        for key in ["recipes", "inventory", "batches", "sopDocs", "materialCatalog", "stocktakeLogs"] {
            empty[key] = [[String: Any]]()
        }
        empty["settings"] = [String: Any]()
        return empty
    }

    nonisolated private static func loadCloudBaselineOffMain(key: String) -> (payload: [String: Any]?, itemRevs: [String: Int]) {
        guard let data = UserDefaults.standard.data(forKey: key),
              let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return (nil, [:])
        }
        let payload = obj["payload"] as? [String: Any]
        let revs = (obj["itemRevs"] as? [String: Int]) ?? [:]
        return (payload, revs)
    }

    nonisolated private static func saveCloudBaselineOffMain(
        key: String,
        payload: [String: Any],
        itemRevs: [String: Int],
        mergeWithDisk: Bool
    ) {
        var finalPayload = payload
        var finalRevs = itemRevs
        if mergeWithDisk {
            let disk = loadCloudBaselineOffMain(key: key)
            for (revKey, rev) in disk.itemRevs {
                finalRevs[revKey] = max(finalRevs[revKey] ?? 0, rev)
            }
            if let diskPayload = disk.payload {
                var merged = finalPayload
                for map in cloudEntityMap {
                    var arr = (merged[map.key] as? [[String: Any]]) ?? []
                    let diskArr = filterItemsByOriginOffMain((diskPayload[map.key] as? [[String: Any]]) ?? [], originFilter: map.originFilter)
                    for item in diskArr {
                        guard let itemId = item["id"] as? String, !itemId.isEmpty else { continue }
                        let revKey = "\(map.entityType):\(itemId)"
                        guard (disk.itemRevs[revKey] ?? 0) > (itemRevs[revKey] ?? 0) else { continue }
                        let idx = arr.firstIndex { existing in
                            guard (existing["id"] as? String) == itemId else { return false }
                            if let originFilter = map.originFilter {
                                let itemOrigin = ((existing["origin"] as? String) == "store") ? "store" : "brand"
                                return itemOrigin == originFilter
                            }
                            return true
                        }
                        if let idx { arr[idx] = item } else { arr.append(item) }
                    }
                    merged[map.key] = arr
                }
                let diskSettings = (diskPayload["settings"] as? [String: Any]) ?? [:]
                var mergedSettings = (merged["settings"] as? [String: Any]) ?? [:]
                for (entityType, scope) in [("brand_settings", "brand"), ("store_settings", "store")] {
                    let revKey = "\(entityType):\(entityType)"
                    if (disk.itemRevs[revKey] ?? 0) > (itemRevs[revKey] ?? 0) {
                        for (k, v) in sanitizeScopedSettingsOffMain(diskSettings, scope: scope) {
                            mergedSettings[k] = v
                        }
                    }
                }
                merged["settings"] = mergedSettings
                finalPayload = merged
            }
        }
        let wrapped: [String: Any] = ["payload": finalPayload, "itemRevs": finalRevs]
        guard JSONSerialization.isValidJSONObject(wrapped),
              let data = try? JSONSerialization.data(withJSONObject: wrapped) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }

    nonisolated private static func applyItemToBaselinePayloadOffMain(
        _ baselinePayload: inout [String: Any],
        entityType: String,
        itemId: String,
        deleted: Bool,
        data: [String: Any]?
    ) {
        if entityType == "brand_settings" || entityType == "store_settings" || entityType == "settings" {
            if !deleted, let data {
                var mergedSettings = (baselinePayload["settings"] as? [String: Any]) ?? [:]
                let clean: [String: Any]
                if entityType == "brand_settings" {
                    clean = sanitizeScopedSettingsOffMain(data, scope: "brand")
                } else if entityType == "store_settings" {
                    clean = sanitizeScopedSettingsOffMain(data, scope: "store")
                } else {
                    clean = sanitizeSyncedSettingsOffMain(data)
                }
                for (k, v) in clean {
                    mergedSettings[k] = v
                }
                baselinePayload["settings"] = mergedSettings
            }
            return
        }
        guard let map = cloudEntityMap.first(where: { $0.entityType == entityType }) else { return }
        var arr = (baselinePayload[map.key] as? [[String: Any]]) ?? []
        let idx = arr.firstIndex { item in
            guard (item["id"] as? String) == itemId else { return false }
            if let originFilter = map.originFilter {
                let itemOrigin = ((item["origin"] as? String) == "store") ? "store" : "brand"
                return itemOrigin == originFilter
            }
            return true
        }
        if deleted {
            if let idx { arr.remove(at: idx) }
        } else if let data {
            let stamped = stampedOriginDataOffMain(data, originFilter: map.originFilter)
            if let idx { arr[idx] = stamped } else { arr.insert(stamped, at: 0) }
        }
        baselinePayload[map.key] = arr
    }

    @discardableResult
    nonisolated private static func healSettingsBaselineOffMain(
        entityType: String,
        serverItem: [String: Any]?,
        baselinePayload: inout [String: Any],
        itemRevs: inout [String: Int]
    ) -> Bool {
        guard entityType == "brand_settings" || entityType == "store_settings",
              let serverItem,
              !((serverItem["deleted"] as? Bool) ?? false),
              let data = serverItem["data"] as? [String: Any] else { return false }
        let serverRev = intValueOffMain(serverItem["rev"], default: 0)
        guard serverRev > 0 else { return false }
        let scope = (entityType == "brand_settings") ? "brand" : "store"
        let keys = (entityType == "brand_settings") ? brandSettingKeys : storeSettingKeys
        var mergedSettings = (baselinePayload["settings"] as? [String: Any]) ?? [:]
        for k in keys { mergedSettings.removeValue(forKey: k) }
        for (k, v) in sanitizeScopedSettingsOffMain(data, scope: scope) {
            mergedSettings[k] = v
        }
        baselinePayload["settings"] = mergedSettings
        let revKey = "\(entityType):\(entityType)"
        itemRevs[revKey] = max(itemRevs[revKey] ?? 0, serverRev)
        return true
    }

    private final class UncheckedBox<T>: @unchecked Sendable {
        let value: T
        init(_ value: T) { self.value = value }
    }

    @discardableResult
    func cloudIncrementalPull(silent: Bool = false, preferRemote: Bool = false, isStoreMismatchRetry: Bool = false) async -> (ok: Bool, mode: String, message: String) {
        guard isCloudSignedIn else { return (false, "incremental", "请先登录门店云账号") }
        await acquireCloudSyncGate()
        var gateReleased = false
        defer { if !gateReleased { releaseCloudSyncGate() } }
        let pullGeneration = cloudSessionGeneration
        let pullStoreId = activeStoreId
        let pullPendingKey = cloudBaselinePendingKey()
        let syncStoreId = currentCloudStoreId
        if !preferRemote { healStoredSettingsConflicts() }

        var brandSinceRev = preferRemote ? 0 : (cloudConfig.brandRev ?? 0)
        var brandSinceEntityType = ""
        var brandSinceItemId = ""
        var storeSinceRev = preferRemote ? 0 : (cloudConfig.storeRev ?? 0)
        var storeSinceEntityType = ""
        var storeSinceItemId = ""
        var brandRev = brandSinceRev
        var storeRev = storeSinceRev
        var hasMoreBrand = true
        var hasMoreStore = true
        var guardPages = 0

        let baselineKey = cloudBaselineKey()
        let permittedPerms: Set<String> = Set(Self.cloudEntityPermMap.values.filter { hasCloudPermission($0) })
        let brandSettingsPermitted = hasCloudPermission("brandSettingsWrite")
        let storeSettingsPermitted = hasCloudPermission("storeSettingsManage")

        // 分页仅在内存累积，拉完后统一在后台基于最新 state 和基线计算 dirtyKeys、合并、解码，提交成功后再写基线和游标
        var allPulledItems: [[String: Any]] = []
        var latestRole: String? = nil
        var latestPerms: [String]? = nil
        var latestBrandId: String? = nil
        var latestBrandName: String? = nil

        while (hasMoreBrand || hasMoreStore) && guardPages < 50 {
            guardPages += 1
            var body: [String: Any] = [
                "storeId": syncStoreId,
                "brandSinceRev": brandSinceRev,
                "storeSinceRev": storeSinceRev,
                "limit": Self.syncPullBatchSize
            ]
            if !brandSinceItemId.isEmpty {
                body["brandSinceEntityType"] = brandSinceEntityType
                body["brandSinceItemId"] = brandSinceItemId
            }
            if !storeSinceItemId.isEmpty {
                body["storeSinceEntityType"] = storeSinceEntityType
                body["storeSinceItemId"] = storeSinceItemId
            }

            let res = await cloudPost(action: "syncPull", body: body)
            guard isCloudSignedIn, cloudSessionGeneration == pullGeneration, activeStoreId == pullStoreId else {
                return (false, "incremental", "会话或门店已切换，已丢弃旧同步结果")
            }
            guard res.ok else {
                // STORE_MISMATCH：自动 switchStore 对齐服务端当前店后重试一次
                if !isStoreMismatchRetry, let serverId = storeMismatchServerId(res), serverId != activeStoreId {
                    gateReleased = true
                    releaseCloudSyncGate()
                    let switched = await cloudSwitchStore(storeId: serverId, skipPendingPush: true)
                    if switched.ok {
                        return await cloudIncrementalPull(silent: silent, preferRemote: preferRemote, isStoreMismatchRetry: true)
                    }
                    return (false, "incremental", switched.message)
                }
                if !silent { showToast("增量拉取失败：\(res.error)", isError: true) }
                return (false, "incremental", res.error)
            }
            // 拉取响应 storeId 与本地沙盒不一致：拒绝合并，禁止串店
            if let respStoreId = res.json["storeId"] as? String, !respStoreId.isEmpty, respStoreId != activeStoreId {
                if !isStoreMismatchRetry {
                    gateReleased = true
                    releaseCloudSyncGate()
                    let switched = await cloudSwitchStore(storeId: respStoreId, skipPendingPush: true)
                    if switched.ok {
                        return await cloudIncrementalPull(silent: silent, preferRemote: preferRemote, isStoreMismatchRetry: true)
                    }
                    return (false, "incremental", switched.message)
                }
                return (false, "incremental", "拉取门店与本地不一致，已拒绝合并")
            }

            if let role = res.json["role"] as? String, !role.isEmpty {
                latestRole = role
                if let perms = res.json["permissions"] as? [String] { latestPerms = perms }
                if let bId = res.json["brandId"] as? String { latestBrandId = bId }
                if let bName = res.json["brandName"] as? String { latestBrandName = bName }
            }

            let brandItems = (res.json["brandItems"] as? [[String: Any]]) ?? []
            let storeItems = (res.json["storeItems"] as? [[String: Any]]) ?? []
            if !brandItems.isEmpty { allPulledItems.append(contentsOf: brandItems) }
            if !storeItems.isEmpty { allPulledItems.append(contentsOf: storeItems) }

            brandRev = max(brandRev, intValue(res.json["brandRev"], default: brandRev))
            storeRev = max(storeRev, intValue(res.json["storeRev"], default: storeRev))

            let nextBrandCursor = (res.json["nextBrandCursor"] as? [String: Any]) ?? [:]
            let nextBRev = intValue(nextBrandCursor["sinceRev"], default: brandSinceRev)
            let nextBET = (nextBrandCursor["sinceEntityType"] as? String) ?? brandSinceEntityType
            let nextBID = (nextBrandCursor["sinceItemId"] as? String) ?? brandSinceItemId
            let brandAdvanced = nextBRev > brandSinceRev || (nextBRev == brandSinceRev && !nextBID.isEmpty && (nextBID != brandSinceItemId || nextBET != brandSinceEntityType))
            hasMoreBrand = ((res.json["hasMoreBrand"] as? Bool) ?? false) && brandAdvanced
            brandSinceRev = nextBRev
            brandSinceEntityType = nextBET
            brandSinceItemId = nextBID

            let nextStoreCursor = (res.json["nextStoreCursor"] as? [String: Any]) ?? [:]
            let nextSRev = intValue(nextStoreCursor["sinceRev"], default: storeSinceRev)
            let nextSET = (nextStoreCursor["sinceEntityType"] as? String) ?? storeSinceEntityType
            let nextSID = (nextStoreCursor["sinceItemId"] as? String) ?? storeSinceItemId
            let storeAdvanced = nextSRev > storeSinceRev || (nextSRev == storeSinceRev && !nextSID.isEmpty && (nextSID != storeSinceItemId || nextSET != storeSinceEntityType))
            hasMoreStore = ((res.json["hasMoreStore"] as? Bool) ?? false) && storeAdvanced
            storeSinceRev = nextSRev
            storeSinceEntityType = nextSET
            storeSinceItemId = nextSID
        }

        guard isCloudSignedIn, cloudSessionGeneration == pullGeneration, activeStoreId == pullStoreId else {
            return (false, "incremental", "会话或门店已切换，已丢弃旧同步结果")
        }

        if hasMoreBrand || hasMoreStore {
            if !silent {
                showToast("云端数据量较大，本次拉取未完成（品牌 v\(brandRev) / 门店 v\(storeRev)），请再次拉取", isError: true)
            }
            return (false, "incremental", "拉取未完成，请重试")
        }

        let totalItems = allPulledItems.count
        let storeNameSnapshot = cloudStore?.name
        let pulledItemsBox = UncheckedBox(allPulledItems)

        // 后台合并（不写基线）；每次合并与重试都基于最新 state 和最新磁盘基线重算 dirtyKeys（最多 3 次）
        var committedMerge: (
            abortEmptyRemote: Bool,
            decodedState: ShopState?,
            nextBaseline: UncheckedBox<[String: Any]>,
            nextRevs: [String: Int],
            totalSkippedDirty: Int,
            skippedDirtyDetails: UncheckedBox<[[String: Any]]>,
            appliedKeys: Set<String>,
            dirtyKeys: Set<String>
        )? = nil

        for _ in 0..<3 {
            let mergeStartRev = localStateRevision
            let latestStateSnapshot = state
            let needsDirtyCheck = !preferRemote && !isCloudReadOnly && cloudConfig.hasPendingPush
            let outcome = await Task.detached(priority: .utility) { () -> (
                abortEmptyRemote: Bool,
                decodedState: ShopState?,
                nextBaseline: UncheckedBox<[String: Any]>,
                nextRevs: [String: Int],
                totalSkippedDirty: Int,
                skippedDirtyDetails: UncheckedBox<[[String: Any]]>,
                appliedKeys: Set<String>,
                dirtyKeys: Set<String>
            ) in
                let latestBaseline = ShopStore.loadCloudBaselineOffMain(key: baselineKey)
                let currentPayload = ShopStore.buildCloudPayload(from: latestStateSnapshot)
                var dirtyKeys = Set<String>()
                if needsDirtyCheck, let currentPayload {
                    let base = latestBaseline.payload ?? [:]
                    let normJSON: (Any?) -> String = { obj in
                        let normalized = ShopStore.normalizeForCloudCompare(obj) ?? NSNull()
                        guard JSONSerialization.isValidJSONObject(normalized),
                              let data = try? JSONSerialization.data(withJSONObject: normalized, options: [.sortedKeys]),
                              let str = String(data: data, encoding: .utf8) else { return "" }
                        return str
                    }
                    for map in ShopStore.cloudEntityMap {
                        if let perm = ShopStore.cloudEntityPermMap[map.entityType], !permittedPerms.contains(perm) {
                            continue
                        }
                        let prevArr = ShopStore.filterItemsByOriginOffMain((base[map.key] as? [[String: Any]]) ?? [], originFilter: map.originFilter)
                        let curArr = ShopStore.filterItemsByOriginOffMain((currentPayload[map.key] as? [[String: Any]]) ?? [], originFilter: map.originFilter)
                        var prevById: [String: [String: Any]] = [:]
                        var curById: [String: [String: Any]] = [:]
                        for item in prevArr { if let id = item["id"] as? String, !id.isEmpty { prevById[id] = item } }
                        for item in curArr { if let id = item["id"] as? String, !id.isEmpty { curById[id] = item } }
                        for (itemId, item) in curById {
                            let prevItem = prevById[itemId]
                            if prevItem == nil || normJSON(prevItem) != normJSON(item) {
                                dirtyKeys.insert("\(map.entityType):\(itemId)")
                            }
                        }
                        for itemId in prevById.keys where curById[itemId] == nil {
                            dirtyKeys.insert("\(map.entityType):\(itemId)")
                        }
                    }
                    if let curSettings = currentPayload["settings"] as? [String: Any] {
                        let prevSettings = (base["settings"] as? [String: Any]) ?? [:]
                        if brandSettingsPermitted &&
                            normJSON(ShopStore.sanitizeScopedSettingsOffMain(prevSettings, scope: "brand")) !=
                            normJSON(ShopStore.sanitizeScopedSettingsOffMain(curSettings, scope: "brand")) {
                            dirtyKeys.insert("brand_settings:brand_settings")
                        }
                        if storeSettingsPermitted &&
                            normJSON(ShopStore.sanitizeScopedSettingsOffMain(prevSettings, scope: "store")) !=
                            normJSON(ShopStore.sanitizeScopedSettingsOffMain(curSettings, scope: "store")) {
                            dirtyKeys.insert("store_settings:store_settings")
                        }
                    }
                }

                let initialRevs = preferRemote ? [:] : latestBaseline.itemRevs
                let initialBaseline = preferRemote ? ShopStore.emptyBaselinePayloadOffMain() : (latestBaseline.payload ?? ShopStore.emptyBaselinePayloadOffMain())

                if preferRemote && totalItems == 0 {
                    let localPayload = currentPayload ?? [:]
                    let localCount = ["recipes", "inventory", "batches", "sopDocs", "materialCatalog", "stocktakeLogs"]
                        .reduce(0) { $0 + ((localPayload[$1] as? [[String: Any]])?.count ?? 0) }
                    if localCount > 0 {
                        return (true, nil, UncheckedBox(initialBaseline), initialRevs, 0, UncheckedBox([]), [], dirtyKeys)
                    }
                }

                var nextRevs = initialRevs
                var nextBaseline = initialBaseline
                var changed = false
                var skippedDirtyCount = 0
                var skippedDirtyDetails: [[String: Any]] = []
                var appliedKeys = Set<String>()
                let items = pulledItemsBox.value

                if !items.isEmpty, var draft = currentPayload {
                    for row in items {
                        guard let entityType = row["entityType"] as? String,
                              let itemId = row["itemId"] as? String,
                              !entityType.isEmpty, !itemId.isEmpty else { continue }
                        let revKey = "\(entityType):\(itemId)"
                        if dirtyKeys.contains(revKey) {
                            let deleted = (row["deleted"] as? Bool) ?? false
                            let rev = ShopStore.intValueOffMain(row["rev"], default: 0)
                            let remoteData = row["data"] as? [String: Any]
                            let normEqJSON: (Any?) -> String = { obj in
                                let normalized = ShopStore.normalizeForCloudCompare(obj) ?? NSNull()
                                guard JSONSerialization.isValidJSONObject(normalized),
                                      let data = try? JSONSerialization.data(withJSONObject: normalized, options: [.sortedKeys]),
                                      let str = String(data: data, encoding: .utf8) else { return "" }
                                return str
                            }
                            var matchesRemote = false
                            if entityType == "brand_settings" || entityType == "store_settings" {
                                let scope = (entityType == "brand_settings") ? "brand" : "store"
                                let localScoped = ShopStore.sanitizeScopedSettingsOffMain((draft["settings"] as? [String: Any]) ?? [:], scope: scope)
                                if !deleted, let remoteData {
                                    let remoteScoped = ShopStore.sanitizeScopedSettingsOffMain(remoteData, scope: scope)
                                    matchesRemote = (normEqJSON(localScoped) == normEqJSON(remoteScoped))
                                }
                            } else if let map = ShopStore.cloudEntityMap.first(where: { $0.entityType == entityType }),
                                      let arr = draft[map.key] as? [[String: Any]] {
                                let localItem = arr.first(where: { item in
                                    guard (item["id"] as? String) == itemId else { return false }
                                    if let originFilter = map.originFilter {
                                        return (((item["origin"] as? String) == "store") ? "store" : "brand") == originFilter
                                    }
                                    return true
                                })
                                if deleted {
                                    matchesRemote = (localItem == nil)
                                } else if let remoteData, let localItem {
                                    matchesRemote = (normEqJSON(localItem) == normEqJSON(remoteData))
                                }
                            }
                            if matchesRemote {
                                // 恢复场景（旧基线）：本地值与云端值语义相同，视为已同步，不报冲突也不保留待推送
                                appliedKeys.insert(revKey)
                                dirtyKeys.remove(revKey)
                                if rev > 0 { nextRevs[revKey] = rev }
                                ShopStore.applyItemToBaselinePayloadOffMain(&nextBaseline, entityType: entityType, itemId: itemId, deleted: deleted, data: remoteData)
                                continue
                            }
                            if nextRevs[revKey] == nil,
                               ShopStore.healSettingsBaselineOffMain(entityType: entityType, serverItem: row, baselinePayload: &nextBaseline, itemRevs: &nextRevs) {
                                appliedKeys.insert(revKey)
                                continue
                            }
                            skippedDirtyCount += 1
                            var detail: [String: Any] = [
                                "entityType": entityType,
                                "itemId": itemId,
                                "baseRev": nextRevs[revKey] ?? 0,
                                "serverItem": row
                            ]
                            if entityType == "brand_settings" || entityType == "store_settings" {
                                let scope = (entityType == "brand_settings") ? "brand" : "store"
                                detail["localData"] = ShopStore.sanitizeScopedSettingsOffMain((draft["settings"] as? [String: Any]) ?? [:], scope: scope)
                            } else if let map = ShopStore.cloudEntityMap.first(where: { $0.entityType == entityType }),
                                      let arr = draft[map.key] as? [[String: Any]],
                                      let localItem = arr.first(where: { item in
                                          guard (item["id"] as? String) == itemId else { return false }
                                          if let originFilter = map.originFilter {
                                              return (((item["origin"] as? String) == "store") ? "store" : "brand") == originFilter
                                          }
                                          return true
                                      }) {
                                detail["localData"] = localItem
                            }
                            skippedDirtyDetails.append(detail)
                            continue
                        }
                        appliedKeys.insert(revKey)
                        let deleted = (row["deleted"] as? Bool) ?? false
                        let rev = ShopStore.intValueOffMain(row["rev"], default: 0)
                        nextRevs[revKey] = rev
                        let data = row["data"] as? [String: Any]
                        ShopStore.applyItemToBaselinePayloadOffMain(&nextBaseline, entityType: entityType, itemId: itemId, deleted: deleted, data: data)

                        if entityType == "brand_settings" || entityType == "store_settings" || entityType == "settings" {
                            if !deleted, let data {
                                var mergedSettings = (draft["settings"] as? [String: Any]) ?? [:]
                                let clean: [String: Any]
                                if entityType == "brand_settings" {
                                    clean = ShopStore.sanitizeScopedSettingsOffMain(data, scope: "brand")
                                } else if entityType == "store_settings" {
                                    clean = ShopStore.sanitizeScopedSettingsOffMain(data, scope: "store")
                                } else {
                                    clean = ShopStore.sanitizeSyncedSettingsOffMain(data)
                                }
                                for (k, v) in clean {
                                    mergedSettings[k] = v
                                }
                                draft["settings"] = mergedSettings
                                changed = true
                            }
                            continue
                        }
                        guard let map = ShopStore.cloudEntityMap.first(where: { $0.entityType == entityType }) else { continue }
                        var arr = (draft[map.key] as? [[String: Any]]) ?? []
                        let idx = arr.firstIndex { item in
                            guard (item["id"] as? String) == itemId else { return false }
                            if let originFilter = map.originFilter {
                                let itemOrigin = ((item["origin"] as? String) == "store") ? "store" : "brand"
                                return itemOrigin == originFilter
                            }
                            return true
                        }
                        if deleted {
                            if let idx { arr.remove(at: idx); changed = true }
                        } else if let data {
                            let stamped = ShopStore.stampedOriginDataOffMain(data, originFilter: map.originFilter)
                            if let idx { arr[idx] = stamped } else { arr.insert(stamped, at: 0) }
                            changed = true
                        }
                        draft[map.key] = arr
                    }

                    let decoded: ShopState?
                    if preferRemote {
                        decoded = ShopStore.mergeAndDecodeState(baseState: latestStateSnapshot, payload: nextBaseline, storeName: storeNameSnapshot)
                    } else if changed {
                        decoded = ShopStore.mergeAndDecodeState(baseState: latestStateSnapshot, payload: draft, storeName: storeNameSnapshot)
                    } else {
                        decoded = nil
                    }
                    return (false, decoded, UncheckedBox(nextBaseline), nextRevs, skippedDirtyCount, UncheckedBox(skippedDirtyDetails), appliedKeys, dirtyKeys)
                }

                let decoded = preferRemote
                    ? ShopStore.mergeAndDecodeState(baseState: latestStateSnapshot, payload: nextBaseline, storeName: storeNameSnapshot)
                    : nil
                return (false, decoded, UncheckedBox(nextBaseline), nextRevs, 0, UncheckedBox([]), [], dirtyKeys)
            }.value

            guard isCloudSignedIn, cloudSessionGeneration == pullGeneration, activeStoreId == pullStoreId else {
                return (false, "incremental", "会话或门店已切换，已丢弃旧同步结果")
            }
            if localStateRevision == mergeStartRev {
                committedMerge = outcome
                break
            }
        }

        guard let mergeOutcome = committedMerge else {
            if !silent { showToast("同步期间本地数据持续变更，已取消本次提交并稍后自动重试", isError: true) }
            // 放弃提交后延迟 2 秒自动重新拉取一次（仅当会话与门店未切换且当前无其他同步）
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                guard let self,
                      self.isCloudSignedIn,
                      self.cloudSessionGeneration == pullGeneration,
                      self.activeStoreId == pullStoreId,
                      !self.cloudSyncGateBusy else { return }
                _ = await self.cloudIncrementalPull(silent: true)
            }
            return (false, "incremental", "本地数据持续变更，已取消覆盖")
        }

        if mergeOutcome.abortEmptyRemote {
            if !silent {
                showToast("云端暂无数据，已保留本地数据，未执行「采用云端数据」", isError: true)
            }
            return (false, "incremental", "云端暂无数据，已保留本地数据")
        }

        // 第 1 步：先提交并保存 state（isApplyingCloudPull 仅包住 state 赋值与保存）
        if let decoded = mergeOutcome.decodedState {
            commitDecodedCloudState(decoded, version: max(brandRev, storeRev), baselinePendingKey: pullPendingKey)
        }
        // 第 2 步：state 提交完成后再写冲突明细
        let totalSkippedDirty = mergeOutcome.totalSkippedDirty
        if preferRemote {
            clearCloudConflictDetails()
        } else {
            if !mergeOutcome.skippedDirtyDetails.value.isEmpty {
                saveCloudConflictDetails(mergeOutcome.skippedDirtyDetails.value)
            }
            clearCloudConflictDetails(keys: mergeOutcome.appliedKeys)
        }
        // 第 3 步：确认会话和门店未切换后，在后台写回基线（等落盘完成后再推进游标）
        guard isCloudSignedIn, cloudSessionGeneration == pullGeneration, activeStoreId == pullStoreId else {
            return (false, "incremental", "会话或门店已切换，已丢弃旧同步结果")
        }
        let baselineToSave = mergeOutcome.nextBaseline
        let revsToSave = mergeOutcome.nextRevs
        await Task.detached(priority: .utility) {
            ShopStore.saveCloudBaselineOffMain(key: baselineKey, payload: baselineToSave.value, itemRevs: revsToSave, mergeWithDisk: !preferRemote)
        }.value
        guard isCloudSignedIn, cloudSessionGeneration == pullGeneration, activeStoreId == pullStoreId else {
            return (false, "incremental", "会话或门店已切换，已丢弃旧同步结果")
        }
        // 第 4 步：最后推进游标
        let keepPending = !mergeOutcome.dirtyKeys.isEmpty
        var cfg = cloudConfig
        if let latestRole { cfg.role = latestRole }
        if let latestPerms {
            cfg.permissions = latestPerms
            setCloudPermissionsIfChanged(latestPerms)
        }
        if let latestBrandId { cfg.brandId = latestBrandId }
        if let latestBrandName { cfg.brandName = latestBrandName }
        cfg.syncMode = "incremental"
        cfg.brandRev = brandRev
        cfg.storeRev = storeRev
        cfg.syncRev = storeRev
        cfg.dataVersion = max(brandRev, storeRev)
        cfg.lastSyncAt = DateHelper.formatDateTime(Date())
        cfg.pendingPush = keepPending
        if totalSkippedDirty > 0 {
            cfg.conflictVersion = max(brandRev, storeRev)
            cfg.lastPushError = "\(totalSkippedDirty) 条记录存在并发冲突"
        } else if !keepPending {
            cfg.pendingAt = ""
            cfg.lastPushError = ""
            cfg.conflictVersion = 0
            clearCloudConflictDetails()
        }
        saveCloudConfig(cfg)
        // 基线与游标均已落盘后才清除待提交标记
        setCloudBaselineCommitPending(false, key: pullPendingKey)
        setCloudOfflineBannerIfChanged(nil)
        if !silent {
            if preferRemote {
                showToast("已采用云端数据（品牌 v\(brandRev) / 门店 v\(storeRev)）")
            } else if totalSkippedDirty > 0 {
                showToast("已拉取云端更新，保留 \(totalSkippedDirty) 条本地待推送修改")
            } else {
                showToast(totalItems > 0 ? "已增量同步 \(totalItems) 条数据（品牌 v\(brandRev) / 门店 v\(storeRev)）" : "已是最新状态（品牌 v\(brandRev) / 门店 v\(storeRev)）")
            }
        }
        return (true, "incremental", "已增量同步（品牌 v\(brandRev) / 门店 v\(storeRev)）")
    }

    @discardableResult
    func cloudIncrementalPush(silent: Bool = false, force: Bool = false, isStoreMismatchRetry: Bool = false) async -> (ok: Bool, mode: String, appliedCount: Int, conflictCount: Int, message: String) {
        guard isCloudSignedIn else { return (false, "incremental", 0, 0, "请先登录门店云账号") }
        guard !isCloudReadOnly else { return (false, "incremental", 0, 0, "当前为只读账号，无法推送数据") }
        guard !isCloudBaselineCommitPending else {
            return (false, "incremental", 0, 0, "正在恢复云端基线，已暂停推送")
        }
        await acquireCloudSyncGate()
        var gateReleased = false
        defer { if !gateReleased { releaseCloudSyncGate() } }
        let syncStoreId = currentCloudStoreId
        if !force { healStoredSettingsConflicts() }
        guard let currentPayload = buildCloudPayload() else {
            return (false, "incremental", 0, 0, "序列化门店数据失败")
        }

        let baseline = loadCloudBaseline()
        var changes = computeIncrementalChanges(
            baseline: baseline.payload,
            current: currentPayload,
            itemRevs: baseline.itemRevs,
            onlyPermitted: true
        )
        if force {
            changes = changes.map { ch in
                var copy = ch
                copy.removeValue(forKey: "baseRev")
                copy["force"] = true
                return copy
            }
        }
        if changes.isEmpty {
            var cfg = cloudConfig
            cfg.pendingPush = false
            cfg.pendingAt = ""
            cfg.lastPushError = ""
            cfg.conflictVersion = 0
            saveCloudConfig(cfg)
            clearCloudConflictDetails()
            setCloudOfflineBannerIfChanged(nil)
            return (true, "incremental", 0, 0, "无本地变更")
        }

        var nextRevs = baseline.itemRevs
        var nextBaseline = baseline.payload ?? emptyBaselinePayload()
        var brandRev = cloudConfig.brandRev ?? 0
        var storeRev = cloudConfig.storeRev ?? 0
        var totalApplied = 0
        var totalConflicts = 0
        var totalRejected = 0
        var allConflictDetails: [[String: Any]] = []
        var allAppliedKeys = Set<String>()
        let clientId = getCloudClientId()

        var offset = 0
        while offset < changes.count {
            let end = min(offset + Self.syncPushBatchSize, changes.count)
            let batch = Array(changes[offset..<end])
            var batchByKey: [String: [String: Any]] = [:]
            for ch in batch {
                if let et = ch["entityType"] as? String, let id = ch["itemId"] as? String {
                    batchByKey["\(et):\(id)"] = ch
                }
            }

            var res = await cloudPost(action: "syncPush", body: [
                "storeId": syncStoreId,
                "clientId": clientId,
                "changes": batch
            ])
            // SYNC_BUSY 退避重试：0.7 / 1.5 / 3 秒（silent 失败不弹红条，见下方 toast 条件）
            for delayMs in [700, 1500, 3000] {
                guard !res.ok && (res.json["code"] as? String) == "SYNC_BUSY" else { break }
                try? await Task.sleep(nanoseconds: UInt64(delayMs) * 1_000_000)
                res = await cloudPost(action: "syncPush", body: [
                    "storeId": syncStoreId,
                    "clientId": clientId,
                    "changes": batch
                ])
            }
            guard res.ok else {
                // STORE_MISMATCH 且尚未应用任何批次：对齐服务端当前店后整批重试一次
                // （已应用过批次时不自动切店，避免本地沙盒与已推送数据错位）
                if !isStoreMismatchRetry, totalApplied == 0,
                   let serverId = storeMismatchServerId(res), serverId != activeStoreId {
                    gateReleased = true
                    releaseCloudSyncGate()
                    let switched = await cloudSwitchStore(storeId: serverId, skipPendingPush: true)
                    if switched.ok {
                        return await cloudIncrementalPush(silent: silent, force: force, isStoreMismatchRetry: true)
                    }
                    return (false, "incremental", 0, 0, switched.message)
                }
                if totalApplied > 0 {
                    saveCloudBaseline(payload: nextBaseline, itemRevs: nextRevs)
                }
                if res.statusCode != 401 && res.statusCode != 403 {
                    var cfg = cloudConfig
                    cfg.syncMode = "incremental"
                    cfg.brandRev = brandRev
                    cfg.storeRev = storeRev
                    cfg.syncRev = storeRev
                    cfg.dataVersion = max(brandRev, storeRev)
                    cfg.pendingPush = true
                    cfg.pendingAt = cfg.pendingAt?.isEmpty == false ? cfg.pendingAt : DateHelper.formatDateTime(Date())
                    cfg.lastPushError = res.error
                    saveCloudConfig(cfg)
                    setCloudOfflineBannerIfChanged("云端暂不可用，本地改动已暂存待同步")
                }
                if !silent { showToast("增量推送失败：\(res.error)", isError: true) }
                return (false, "incremental", totalApplied, totalConflicts, res.error)
            }

            // 推送响应 storeId 与本地沙盒不一致：不更新基线，保留待推送并报错（防串店基线污染）
            if let respStoreId = res.json["storeId"] as? String, !respStoreId.isEmpty, respStoreId != activeStoreId {
                var cfg = cloudConfig
                cfg.pendingPush = true
                cfg.lastPushError = "推送门店与本地不一致，已保留待推送"
                saveCloudConfig(cfg)
                if !silent { showToast("推送门店与本地不一致，已保留待推送，请切换门店后重试", isError: true) }
                return (false, "incremental", totalApplied, totalConflicts, "推送门店与本地不一致")
            }
            let appliedList = (res.json["applied"] as? [[String: Any]]) ?? []
            for a in appliedList {
                guard let et = a["entityType"] as? String,
                      let id = a["itemId"] as? String else { continue }
                let revKey = "\(et):\(id)"
                let rev = intValue(a["rev"], default: 0)
                if rev > 0 {
                    nextRevs[revKey] = rev
                }
                let deleted = (a["deleted"] as? Bool) ?? false
                let sentData = batchByKey[revKey]?["data"] as? [String: Any]
                applyItemToBaselinePayload(&nextBaseline, entityType: et, itemId: id, deleted: deleted, data: sentData)
            }
            var conflicts = (res.json["conflicts"] as? [[String: Any]]) ?? []
            let rejected = (res.json["rejected"] as? [[String: Any]]) ?? []
            for a in appliedList {
                if let et = a["entityType"] as? String, let id = a["itemId"] as? String {
                    allAppliedKeys.insert("\(et):\(id)")
                }
            }
            // settings 缺基线 rev 的冲突自愈：补记服务端 rev/基线后带正确 baseRev 重试一次，
            // 避免存量用户必须手动强制覆盖。游标已越过该条时拉取补不到，只能在推送侧补。
            if !force && !conflicts.isEmpty {
                var healable: [[String: Any]] = []
                var remaining: [[String: Any]] = []
                for c in conflicts {
                    let key = "\((c["entityType"] as? String) ?? ""):\((c["itemId"] as? String) ?? "")"
                    if let et = c["entityType"] as? String,
                       let sent = batchByKey[key], sent["baseRev"] == nil,
                       healSettingsBaseline(entityType: et, serverItem: c["serverItem"] as? [String: Any], baselinePayload: &nextBaseline, itemRevs: &nextRevs) {
                        var retry = sent
                        retry["baseRev"] = intValue((c["serverItem"] as? [String: Any])?["rev"], default: 0)
                        healable.append(retry)
                    } else {
                        remaining.append(c)
                    }
                }
                if !healable.isEmpty {
                    var retryRes = await cloudPost(action: "syncPush", body: [
                        "storeId": syncStoreId,
                        "clientId": clientId,
                        "changes": healable
                    ])
                    // 自愈重试同样走 SYNC_BUSY 退避，避免繁忙一次就把冲突留给弹窗
                    for delayMs in [700, 1500, 3000] {
                        guard !retryRes.ok && (retryRes.json["code"] as? String) == "SYNC_BUSY" else { break }
                        try? await Task.sleep(nanoseconds: UInt64(delayMs) * 1_000_000)
                        retryRes = await cloudPost(action: "syncPush", body: [
                            "storeId": syncStoreId,
                            "clientId": clientId,
                            "changes": healable
                        ])
                    }
                    if retryRes.ok {
                        let retryApplied = (retryRes.json["applied"] as? [[String: Any]]) ?? []
                        for a in retryApplied {
                            guard let et = a["entityType"] as? String,
                                  let id = a["itemId"] as? String else { continue }
                            let revKey = "\(et):\(id)"
                            let rev = intValue(a["rev"], default: 0)
                            if rev > 0 { nextRevs[revKey] = rev }
                            allAppliedKeys.insert(revKey)
                            let deleted = (a["deleted"] as? Bool) ?? false
                            let sentData = batchByKey[revKey]?["data"] as? [String: Any]
                            applyItemToBaselinePayload(&nextBaseline, entityType: et, itemId: id, deleted: deleted, data: sentData)
                        }
                        totalApplied += retryApplied.count
                        brandRev = max(brandRev, intValue(retryRes.json["brandRev"], default: brandRev))
                        storeRev = max(storeRev, intValue(retryRes.json["storeRev"], default: storeRev))
                        conflicts = remaining + ((retryRes.json["conflicts"] as? [[String: Any]]) ?? [])
                    }
                    // 重试失败（网络等）：基线已补记，下次推送自然带正确 baseRev；
                    // 本次保留原冲突明细与待推送状态（conflicts 不变）
                }
            }
            for c in conflicts {
                var detail = c
                if let et = c["entityType"] as? String, let id = c["itemId"] as? String,
                   let localData = batchByKey["\(et):\(id)"]?["data"] as? [String: Any] {
                    detail["localData"] = localData
                }
                allConflictDetails.append(detail)
            }
            totalApplied += appliedList.count
            totalConflicts += conflicts.count
            totalRejected += rejected.count
            brandRev = max(brandRev, intValue(res.json["brandRev"], default: brandRev))
            storeRev = max(storeRev, intValue(res.json["storeRev"], default: storeRev))
            saveCloudBaseline(payload: nextBaseline, itemRevs: nextRevs)
            offset = end
        }

        var cfg = cloudConfig
        cfg.syncMode = "incremental"
        cfg.brandRev = brandRev
        cfg.storeRev = storeRev
        cfg.syncRev = storeRev
        cfg.dataVersion = max(brandRev, storeRev)
        cfg.lastSyncAt = DateHelper.formatDateTime(Date())
        cfg.pendingPush = totalConflicts > 0 || totalRejected > 0 // 与 Web 对齐：被拒绝的变更也保留待推送
        cfg.pendingAt = (totalConflicts == 0 && totalRejected == 0) ? "" : (cfg.pendingAt ?? DateHelper.formatDateTime(Date()))
        if totalConflicts > 0 {
            cfg.lastPushError = "\(totalConflicts) 条记录存在并发冲突"
        } else if totalRejected > 0 {
            cfg.lastPushError = "\(totalRejected) 条记录因权限不足未同步"
        } else {
            cfg.lastPushError = ""
        }
        cfg.conflictVersion = totalConflicts == 0 ? 0 : max(brandRev, storeRev)
        saveCloudConfig(cfg)
        if totalConflicts > 0 {
            saveCloudConflictDetails(allConflictDetails)
            clearCloudConflictDetails(keys: allAppliedKeys)
        } else {
            clearCloudConflictDetails()
        }
        if totalConflicts == 0 { setCloudOfflineBannerIfChanged(nil)}
        if !silent {
            if totalConflicts > 0 {
                showToast("已推送 \(totalApplied) 条，\(totalConflicts) 条存在并发冲突", isError: true)
            } else if totalRejected > 0 {
                showToast("已推送 \(totalApplied) 条，\(totalRejected) 条因权限不足跳过", isError: true)
            } else {
                showToast("已增量推送 \(totalApplied) 条变更（品牌 v\(brandRev) / 门店 v\(storeRev)）")
            }
        }
        return (true, "incremental", totalApplied, totalConflicts, "已增量推送（品牌 v\(brandRev) / 门店 v\(storeRev)）")
    }

    func scheduleCloudAutoPush() {
        guard !isBootstrapping, !isApplyingCloudPull, !suppressCloudAutoPush, isCloudSignedIn, !isCloudReadOnly else {
            return
        }
        var cfg = cloudConfig
        cfg.pendingPush = true
        cfg.pendingAt = DateHelper.formatDateTime(Date())
        saveCloudConfig(cfg)
        // 基线恢复完成前禁止自动推送，仅保留 pendingPush 标记待恢复后同步
        guard !isCloudBaselineCommitPending else { return }
        guard cloudConfig.autoSync else { return }
        // 已有冲突未处理时不盲推同一批条目（只标 pendingPush，等用户在冲突弹窗处理；
        // 手动同步/强制覆盖不受此限）
        guard (cloudConfig.conflictVersion ?? 0) == 0 else { return }
        cloudAutoPushTask?.cancel()
        cloudAutoPushTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard let self, !Task.isCancelled else { return }
            _ = await self.cloudIncrementalPush(silent: true)
        }
    }

}

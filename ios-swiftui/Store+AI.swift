import Foundation
import UIKit

extension ShopStore {
    // MARK: - 智能 AI 助手（本地结构化卡片 + 自然语言录入 + 可选云端 LLM）

    func loadAIMessages() -> [ChatMessage] {
        let key = aiChatStorageKey()
        if let data = defaults.data(forKey: key),
           let decoded = try? JSONDecoder().decode([ChatMessage].self, from: data) {
            return Array(decoded.suffix(100))
        }
        if activeStoreId == "guest",
           let data = defaults.data(forKey: legacyAIChatStorageKey),
           let decoded = try? JSONDecoder().decode([ChatMessage].self, from: data) {
            return Array(decoded.suffix(100))
        }
        return []
    }

    func saveAIMessages() {
        let payload = Array(messages.suffix(100))
        if let data = try? JSONEncoder().encode(payload) {
            defaults.set(data, forKey: aiChatStorageKey())
        }
        if !skipAiMessagesCloudPush {
            scheduleUserAiMessagesPush()
        }
    }

    func clearAIChat() {
        // 取消进行中的 LLM 请求，防止清空后旧响应回写已清空的消息数组
        llmRequestTask?.cancel()
        llmRequestTask = nil
        messages = []
        aiLastRecipeId = nil
        defaults.removeObject(forKey: aiChatStorageKey())
        if activeStoreId == "guest" {
            defaults.removeObject(forKey: legacyAIChatStorageKey)
        }
        if isCloudSignedIn {
            markUserSyncPending("aiMessages")
            userAiPushTask?.cancel()
            userAiPushTask = nil
            Task { [weak self] in
                _ = await self?.cloudPushUserAiMessages(silent: true)
            }
        }
        showToast("已清空对话记录")
    }

    /// 点击候选配方按钮时直接按配方 ID 展示详情卡片，避免再次走模糊搜索陷入循环
    func showRecipeInAI(_ recipe: Recipe) {
        let current = state.recipes.first(where: { $0.id == recipe.id }) ?? recipe
        let chosen = activeVariant(for: current).size
        aiLastRecipeId = current.id
        messages.append(ChatMessage(isUser: true, text: "\(current.name)怎么做？"))
        messages.append(ChatMessage(
            isUser: false,
            text: "找到配方【\(current.name)】· \(current.category)（可继续问“大杯呢？”切换规格）：",
            cards: [AIChatCard(type: "recipe", recipeId: current.id, size: chosen)],
            source: "local"
        ))
        saveAIMessages()
    }

    func sendAIMessage(_ query: String, attachment: AIAttachment? = nil) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty || attachment != nil else { return }

        let userText: String
        if let att = attachment {
            userText = trimmed.isEmpty ? "已上传附件：\(att.name)\n请帮我提取里面的饮品配方" : "[\(att.name)] \(trimmed)"
        } else {
            userText = trimmed
        }
        messages.append(ChatMessage(isUser: true, text: userText))
        // 立即保存用户消息，防止请求期间退出 App 丢失用户输入
        saveAIMessages()

        let aiCfg = state.settings.ai

        let replyMode = (aiCfg.replyMode == "local" || aiCfg.replyMode == "cloud") ? aiCfg.replyMode : "auto"
        let allowCloud = aiCfg.isConfigured && replyMode != "local"

        // 带附件场景：优先走云端多模态提取；离线时仅支持纯文本文档规则解析
        if let att = attachment {
            if allowCloud {
                let pendingId = UUID()
                messages.append(ChatMessage(id: pendingId, isUser: false, text: "正在识别附件「\(att.name)」中的配方信息…", source: "cloud", pending: true))
                llmRequestTask?.cancel()
                llmRequestTask = Task { [weak self] in
                    guard let self else { return }
                    let result = await self.extractRecipesWithCloudLLM(prompt: trimmed, attachment: att, config: aiCfg)
                    if Task.isCancelled { return }
                    if let idx = self.messages.firstIndex(where: { $0.id == pendingId }) {
                        if result.ok && !result.cards.isEmpty {
                            let reply = result.text.isEmpty ? "已识别到 \(result.cards.count) 款配方，确认无误后点击「确认添加配方」入库：" : result.text
                            self.messages[idx] = ChatMessage(id: pendingId, isUser: false, text: reply, cards: result.cards, source: "cloud")
                        } else if result.ok {
                            self.messages[idx] = ChatMessage(id: pendingId, isUser: false, text: result.text.isEmpty ? "暂未在附件中识别到完整的饮品配方。" : result.text, source: "cloud")
                        } else {
                            if let textDoc = att.textContent, let localDraft = parseNaturalRecipeDraft(textDoc) {
                                self.messages[idx] = ChatMessage(
                                    id: pendingId,
                                    isUser: false,
                                    text: "云端识别失败（\(result.text)），已改用本地规则为你提取：",
                                    cards: [localDraft],
                                    source: "local"
                                )
                            } else {
                                self.messages[idx] = ChatMessage(
                                    id: pendingId,
                                    isUser: false,
                                    text: "识别失败：\(result.text)\n\n请检查左上角「AI 设置」中的 API Key、模型名称与网络。",
                                    source: "local"
                                )
                            }
                        }
                        self.saveAIMessages()
                    }
                }
                return
            }

            if let textDoc = att.textContent {
                if let localDraft = parseNaturalRecipeDraft(textDoc) {
                    messages.append(ChatMessage(
                        isUser: false,
                        text: "已从文档「\(att.name)」离线解析出配方草稿，确认后点击按钮入库（如需识别更复杂排版，可在左上角 AI 设置中启用云端模型）：",
                        cards: [localDraft],
                        source: "local"
                    ))
                } else {
                    messages.append(ChatMessage(
                        isUser: false,
                        text: "离线模式暂未在「\(att.name)」里识别到标准配方格式（建议包含“原料 / 步骤”或带单位配比）。你也可以在左上角「AI 设置」中配置 Gemini / OpenAI 模型以自动提取。",
                        source: "local"
                    ))
                }
                saveAIMessages()
                return
            }

            messages.append(ChatMessage(
                isUser: false,
                text: replyMode == "local" && aiCfg.isConfigured
                    ? "当前为「本地离线」模式，图片/PDF 识别需切换为「自动」或「云端」模式后再试。"
                    : "图片和 PDF 需要云端多模态模型才能识别。\n\n请点击左上角设置按钮启用「云端大模型」（推荐 Google Gemini 或支持视觉的 OpenAI 兼容接口）后重新发送。",
                source: "local"
            ))
            saveAIMessages()
            return
        }

        let localRes = buildLocalAIResult(for: trimmed)
        let wantsDeep = matches(trimmed, anyOf: ["建议", "总结", "分析", "采购单", "话术", "怎么卖", "如何", "推荐", "规划", "培训"])
        let shouldTryCloud = replyMode == "cloud"
            ? aiCfg.isConfigured
            : (replyMode == "auto" && aiCfg.isConfigured && (!localRes.matched || wantsDeep))

        if !shouldTryCloud {
            let missingCloudNote = replyMode == "cloud" && !aiCfg.isConfigured
                ? "\n\n（未开启云端模型或未填写 API Key，已改用本地离线回复）"
                : ""
            messages.append(ChatMessage(isUser: false, text: localRes.text + missingCloudNote, cards: localRes.cards, source: "local"))
            saveAIMessages()
            return
        }

        let pendingId = UUID()
        messages.append(ChatMessage(id: pendingId, isUser: false, text: "正在结合门店数据思考中…", source: "cloud", pending: true))

        llmRequestTask?.cancel()
        llmRequestTask = Task { [weak self] in
            guard let self else { return }
            let result = await self.askCloudLLM(question: trimmed, config: aiCfg)
            if Task.isCancelled { return }
            if let idx = self.messages.firstIndex(where: { $0.id == pendingId }) {
                if result.ok {
                    self.messages[idx] = ChatMessage(id: pendingId, isUser: false, text: result.text, source: "cloud")
                } else {
                    self.messages[idx] = ChatMessage(
                        id: pendingId,
                        isUser: false,
                        text: "\(localRes.text)\n\n（云端模型暂不可用：\(result.text)）",
                        cards: localRes.cards,
                        source: "local"
                    )
                }
                self.saveAIMessages()
            }
        }
    }

    func switchAICardRecipeSize(messageId: UUID, cardId: UUID, recipeId: String, size: String) {
        selectedSizes[recipeId] = size
        if let mIdx = messages.firstIndex(where: { $0.id == messageId }),
           let cIdx = messages[mIdx].cards.firstIndex(where: { $0.id == cardId }) {
            messages[mIdx].cards[cIdx].size = size
            saveAIMessages()
        }
    }

    func confirmExpiryDraft(messageId: UUID, cardId: UUID) {
        guard let mIdx = messages.firstIndex(where: { $0.id == messageId }),
              let cIdx = messages[mIdx].cards.firstIndex(where: { $0.id == cardId }) else { return }
        let card = messages[mIdx].cards[cIdx]
        guard !card.done, let name = card.name, let expiryDate = card.expiryDate else { return }
        let batch = ExpiryBatch(
            name: name,
            storage: card.storage ?? "冷藏",
            expiryDate: expiryDate,
            expiryMode: card.expiryMode,
            shelfLifeValue: card.shelfLifeValue,
            shelfLifeUnit: card.shelfLifeUnit,
            note: "AI 快捷录入"
        )
        upsertBatch(batch)
        messages[mIdx].cards[cIdx].done = true
        saveAIMessages()
    }

    func confirmStockDraft(messageId: UUID, cardId: UUID) {
        guard let mIdx = messages.firstIndex(where: { $0.id == messageId }),
              let cIdx = messages[mIdx].cards.firstIndex(where: { $0.id == cardId }) else { return }
        let card = messages[mIdx].cards[cIdx]
        guard !card.done, let itemId = card.itemId, let nextQty = card.nextQty else { return }
        setStock(id: itemId, qty: nextQty)
        messages[mIdx].cards[cIdx].done = true
        saveAIMessages()
    }

    func dismissAICard(messageId: UUID, cardId: UUID) {
        guard let mIdx = messages.firstIndex(where: { $0.id == messageId }) else { return }
        messages[mIdx].cards.removeAll { $0.id == cardId }
        saveAIMessages()
    }

    func switchAIDraftRecipeSize(messageId: UUID, cardId: UUID, size: String) {
        guard let mIdx = messages.firstIndex(where: { $0.id == messageId }),
              let cIdx = messages[mIdx].cards.firstIndex(where: { $0.id == cardId }) else { return }
        messages[mIdx].cards[cIdx].size = size
        saveAIMessages()
    }

    func confirmRecipeDraft(messageId: UUID, cardId: UUID, categoryOverride: String? = nil, replaceExistingId: String? = nil) {
        guard let mIdx = messages.firstIndex(where: { $0.id == messageId }),
              let cIdx = messages[mIdx].cards.firstIndex(where: { $0.id == cardId }) else { return }
        let card = messages[mIdx].cards[cIdx]
        guard !card.done else { return }
        let name = (card.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let variants = (card.variants ?? []).filter { !$0.size.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard !name.isEmpty, !variants.isEmpty else {
            showToast("配方草稿缺少名称或杯型规格", isError: true)
            return
        }
        let chosen = (categoryOverride ?? card.category ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !chosen.isEmpty else {
            showToast("请选择配方分类", isError: true)
            return
        }
        let category = chosen
        if !state.settings.recipeCategories.contains(category) {
            state.settings.recipeCategories.append(category)
        }
        let primary = variants[0]

        if let targetId = replaceExistingId,
           let existing = state.recipes.first(where: { $0.id == targetId }) {
            let updated = Recipe(
                id: existing.id,
                name: existing.name,
                category: category,
                size: primary.size,
                favorite: existing.favorite,
                ingredients: primary.ingredients,
                steps: primary.steps,
                variants: variants,
                version: existing.version,
                revisions: existing.revisions
            )
            saveRecipeNewVersion(updated, note: "AI 录入同名更新前自动备份", source: "ai")
            selectedSizes[existing.id] = primary.size
            messages[mIdx].cards[cIdx].done = true
            messages[mIdx].cards[cIdx].category = category
            messages[mIdx].cards[cIdx].categoryNeedsPick = false
            messages[mIdx].cards[cIdx].recipeId = existing.id
            saveAIMessages()
            return
        }

        let recipe = Recipe(
            id: "r_\(Int(Date().timeIntervalSince1970 * 1000))_\(Int.random(in: 100...999))",
            name: name,
            category: category,
            size: primary.size,
            favorite: false,
            isNew: true,
            newUntil: DateHelper.offsetDate(30),
            ingredients: primary.ingredients,
            steps: primary.steps,
            variants: variants
        )
        upsertRecipe(recipe)
        messages[mIdx].cards[cIdx].done = true
        messages[mIdx].cards[cIdx].category = category
        messages[mIdx].cards[cIdx].categoryNeedsPick = false
        messages[mIdx].cards[cIdx].recipeId = recipe.id
        saveAIMessages()
    }

    private func buildLocalAIResult(for query: String) -> (text: String, cards: [AIChatCard], matched: Bool) {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let low = q.lowercased()
        var cards: [AIChatCard] = []
        var textParts: [String] = []

        // A. 自然语言录入（支持一次粘贴多条文本配方）
        let recipeDrafts = parseNaturalRecipeDrafts(q)
        if !recipeDrafts.isEmpty {
            var outCards: [AIChatCard] = []
            var newNames: [String] = []
            var existingNames: [String] = []
            for draft in recipeDrafts {
                if let existing = findRecipeByName(draft.name ?? "") {
                    existingNames.append(existing.name)
                    outCards.append(draft)
                } else {
                    newNames.append(draft.name ?? "新配方")
                    outCards.append(draft)
                }
            }
            if recipeDrafts.count == 1 {
                if let existingName = existingNames.first {
                    return ("配方库中已存在【\(existingName)】，点击下方「确认添加配方」可将其更新为新版本（旧版自动入历史）：", outCards, true)
                }
                return ("配方库暂未收录【\(newNames.first ?? "新配方")】，已解析草稿，确认无误后点击「确认添加配方」入库：", outCards, true)
            }
            var summaryParts: [String] = ["已识别 \(recipeDrafts.count) 款配方"]
            if !newNames.isEmpty { summaryParts.append("可新增 \(newNames.count) 款") }
            if !existingNames.isEmpty { summaryParts.append("同名可更新 \(existingNames.count) 款（\(existingNames.joined(separator: "、"))）") }
            return (summaryParts.joined(separator: "，") + "：", outCards, true)
        }
        if let expDraft = parseNaturalExpiryDraft(q) {
            return ("已为你解析效期记录，确认无误后点击下方按钮写入：", [expDraft], true)
        }
        if let stockDraft = parseNaturalStockDraft(q) {
            return ("已识别库存调整，确认后立即更新仓库：", [stockDraft], true)
        }

        // B. 追问上一款配方的杯型
        if let prevId = aiLastRecipeId,
           let prevRecipe = state.recipes.first(where: { $0.id == prevId }) {
            let variants = resolvedVariants(for: prevRecipe)
            if let hitVar = variants.first(where: {
                q == $0.size || q.contains("\($0.size)呢") || q.contains("换成\($0.size)") || q.contains("看\($0.size)")
            }) {
                selectedSizes[prevRecipe.id] = hitVar.size
                return (
                    "已切换到【\(prevRecipe.name)】\(hitVar.size)：",
                    [AIChatCard(type: "recipe", recipeId: prevRecipe.id, size: hitVar.size)],
                    true
                )
            }
        }

        // C. 多意图组合查询
        if matches(low, anyOf: ["效期", "过期", "临期", "到期", "保质", "快坏"]) {
            let warnMins = warnMinutes
            let warnLabel = DateHelper.formatWarnThreshold(warnMins)
            var expiredIds: [String] = []
            var soonIds: [String] = []
            for b in state.batches {
                let info = DateHelper.expiryInfo(for: b, warnMinutes: warnMins)
                if info.status == .expired { expiredIds.append(b.id) }
                else if info.status == .soon { soonIds.append(b.id) }
            }
            if expiredIds.isEmpty && soonIds.isEmpty {
                textParts.append("效期状态良好：共 \(state.batches.count) 条记录，暂无已过期或临期（≤\(warnLabel)）原料。")
            } else {
                var sum: [String] = []
                if !expiredIds.isEmpty { sum.append("已过期 \(expiredIds.count) 项") }
                if !soonIds.isEmpty { sum.append("临期 \(soonIds.count) 项") }
                textParts.append("效期预警：\(sum.joined(separator: "，"))（阈值 ≤\(warnLabel)）。")
                cards.append(AIChatCard(type: "expiry", expiredIds: expiredIds, soonIds: soonIds))
            }
        }

        if matches(low, anyOf: ["缺货", "补货", "库存", "仓库", "进货", "不够", "买什么", "采购"]) {
            let lowItems = state.inventory.filter(\.isLowStock)
            if lowItems.isEmpty {
                textParts.append("仓库状态充足：共 \(state.inventory.count) 种原料均高于警戒值，暂时无需补货。")
            } else {
                textParts.append("共有 \(lowItems.count) 项原料偏低，建议及时补货：")
                cards.append(AIChatCard(type: "stock", itemIds: lowItems.map(\.id)))
            }
        }

        if matches(low, anyOf: ["收藏", "喜欢", "常用", "星标", "红心"]) {
            let favs = state.recipes.filter(\.favorite)
            if favs.isEmpty {
                textParts.append("你还没有收藏任何配方。在「配方」页点击爱心图标即可收藏。")
            } else {
                textParts.append("你已收藏 \(favs.count) 款配方：")
                cards.append(AIChatCard(type: "recipeList", title: "已收藏配方", recipeIds: favs.map(\.id)))
            }
        }

        if matches(low, anyOf: ["打印", "飞鹅", "贴纸", "标签", "小票"]) {
            let cfg = state.settings.printer
            textParts.append(cfg.isConfigured
                ? "飞鹅标签打印机已配置（SN：\(cfg.sn)，\(cfg.paperWidth)×\(cfg.paperHeight)mm，默认 \(cfg.copies) 份）。"
                : "飞鹅标签打印机尚未配置，请到「我的 → 打印与 AI → 飞鹅云标签打印」填写 USER / UKEY / SN。")
        }

        if matches(low, anyOf: ["统计", "概况", "汇总", "总览", "多少"]) {
            let favCount = state.recipes.filter(\.favorite).count
            let lowCount = state.inventory.filter(\.isLowStock).count
            let alertCount = expiryAlertCount
            textParts.append("当前门店数据总览：\n• 配方：\(state.recipes.count) 款（收藏 \(favCount) 款）\n• 仓库原料：\(state.inventory.count) 种（需补货 \(lowCount) 项）\n• 效期批次：\(state.batches.count) 条（临期/过期 \(alertCount) 项）\n• 备料：\(state.sopDocs.count) 项")
        }

        if !textParts.isEmpty || !cards.isEmpty {
            return (textParts.joined(separator: "\n\n"), cards, true)
        }

        // D. 加权搜索配方（名称包含关键词时返回全部匹配项）
        let cleanedQuery = q.replacingOccurrences(
            of: #"(怎么做|怎么|配方|配比|制作|步骤|做法|有哪些|有没有|帮我|请问|搜索|查一下|看看|一下|查|找|的|了|吗|呢|[?？!！。，,、；;]+|\s+)"#,
            with: "",
            options: .regularExpression
        )
        let nameKey = (cleanedQuery.isEmpty ? q : cleanedQuery).lowercased()

        let exactMatch = state.recipes.first {
            $0.name.lowercased().trimmingCharacters(in: .whitespaces) == low
            || (!nameKey.isEmpty && $0.name.lowercased().trimmingCharacters(in: .whitespaces) == nameKey)
        }
        if let exact = exactMatch {
            let variants = resolvedVariants(for: exact)
            let chosen = variants.first { q.contains($0.size) }?.size ?? activeVariant(for: exact).size
            aiLastRecipeId = exact.id
            return (
                "找到配方【\(exact.name)】· \(exact.category)（可继续问“大杯呢？”切换规格）：",
                [AIChatCard(type: "recipe", recipeId: exact.id, size: chosen)],
                true
            )
        }

        let nameMatches = state.recipes.filter {
            !nameKey.isEmpty && $0.name.lowercased().contains(nameKey)
        }
        if nameMatches.count == 1, let single = nameMatches.first {
            let variants = resolvedVariants(for: single)
            let chosen = variants.first { q.contains($0.size) }?.size ?? activeVariant(for: single).size
            aiLastRecipeId = single.id
            return (
                "找到配方【\(single.name)】· \(single.category)（可继续问“大杯呢？”切换规格）：",
                [AIChatCard(type: "recipe", recipeId: single.id, size: chosen)],
                true
            )
        } else if nameMatches.count > 1 {
            return (
                "找到 \(nameMatches.count) 款名称包含「\(cleanedQuery.isEmpty ? q : cleanedQuery)」的配方：",
                [AIChatCard(type: "recipeList", title: "匹配配方（\(nameMatches.count)）", recipeIds: nameMatches.map(\.id))],
                true
            )
        }

        let scoredRecipes: [(recipe: Recipe, score: Double)] = state.recipes.compactMap { r in
            let vs = resolvedVariants(for: r)
            let best = max(
                scoreMatch(q, target: r.name),
                scoreMatch(q, target: r.category) * 0.6,
                vs.map { scoreMatch(q, target: $0.ingredients) * 0.5 }.max() ?? 0,
                vs.map { scoreMatch(q, target: $0.steps) * 0.4 }.max() ?? 0
            )
            return best >= 24 ? (r, best) : nil
        }.sorted { $0.score > $1.score }

        if let top = scoredRecipes.first, top.score >= 55, scoredRecipes.count == 1 {
            let variants = resolvedVariants(for: top.recipe)
            let chosen = variants.first { q.contains($0.size) }?.size ?? activeVariant(for: top.recipe).size
            aiLastRecipeId = top.recipe.id
            return (
                "找到配方【\(top.recipe.name)】· \(top.recipe.category)（可继续问“大杯呢？”切换规格）：",
                [AIChatCard(type: "recipe", recipeId: top.recipe.id, size: chosen)],
                true
            )
        }

        // E. 加权搜索备料
        let scoredDocs: [(doc: SopDoc, score: Double)] = state.sopDocs.compactMap { doc in
            let vText = doc.variants.map { "\($0.size) \($0.ingredients) \($0.yieldInfo)" }.joined(separator: " ")
            let best = max(
                scoreMatch(q, target: doc.title),
                scoreMatch(q, target: doc.category) * 0.7,
                scoreMatch(q, target: "\(doc.summary) \(doc.content) \(doc.tips) \(vText)") * 0.45
            )
            return best >= 30 ? (doc, best) : nil
        }.sorted { $0.score > $1.score }

        if let hitDoc = scoredDocs.first?.doc, scoredRecipes.isEmpty {
            var parts: [String] = ["【备料 · \(hitDoc.category)】\(hitDoc.title)"]
            let meta = [hitDoc.storage, hitDoc.shelfLife.isEmpty ? "" : "保质期：\(hitDoc.shelfLife)"].filter { !$0.isEmpty }.joined(separator: " · ")
            if !meta.isEmpty { parts.append(meta) }
            if !hitDoc.variants.isEmpty {
                let av = hitDoc.variants.first { $0.size == selectedPortions[hitDoc.id] } ?? hitDoc.variants[0]
                parts.append("\n原料配比（\(av.size)）：\n\(av.ingredients)")
                if !av.yieldInfo.isEmpty { parts.append("\n参考杯量：\n\(av.yieldInfo)") }
            }
            if !hitDoc.content.isEmpty { parts.append("\n\(hitDoc.content)") }
            if !hitDoc.tips.isEmpty { parts.append("\n注意事项：\n\(hitDoc.tips)") }
            return (parts.joined(separator: "\n"), [], true)
        }

        if !scoredRecipes.isEmpty {
            return (
                "找到 \(scoredRecipes.count) 款相关配方：",
                [AIChatCard(type: "recipeList", title: "相关配方（\(scoredRecipes.count)）", recipeIds: scoredRecipes.map(\.recipe.id))],
                true
            )
        }

        return (
            "离线助手暂未找到与「\(q)」直接匹配的数据。\n\n你可以试试：\n• 今天哪些快过期？\n• 哪些原料需要补货？\n• 开封一盒鲜牛奶，明天过期\n• 黑糖珍珠少了 2 袋",
            [],
            false
        )
    }

    private func splitGluedTitleLine(_ line: String) -> (String, String)? {
        let s = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty, s.contains("：") || s.contains(":") else { return nil }
        let patterns = [
            #"^(.+[：:].*?)\s+([^\s：:→。；;（(]{2,24}[（(][^）)]+[）)])\s*$"#,
            #"^(.+[：:].*?)\s+([^\s：:→。；;｜|]{2,20}\s*[｜|]\s*[^\s：:→。；;]{1,10})\s*$"#,
            #"^(.+[：:].*?)\s+([^\s：:→。；;]{2,20})\s*$"#
        ]
        for pat in patterns {
            if let rx = try? NSRegularExpression(pattern: pat),
               let m = rx.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)),
               let r1 = Range(m.range(at: 1), in: s),
               let r2 = Range(m.range(at: 2), in: s) {
                let left = String(s[r1]).trimmingCharacters(in: .whitespacesAndNewlines)
                let right = String(s[r2]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !left.isEmpty && !right.isEmpty {
                    return (left, right)
                }
            }
        }
        return nil
    }

    private func normalizeSingleLineRecipeText(_ raw: String) -> String {
        var text = raw.replacingOccurrences(of: "\r\n", with: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        let existingLines = text
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        if existingLines.count >= 3 { return text }
        let hasCue = matches(text, anyOf: ["原料配比", "原料", "配料", "配比", "用料", "食材", "制作步骤", "步骤", "做法"])
        let hasColon = text.contains("：") || text.contains(":")
        guard hasCue && hasColon else { return text }
        if let rx1 = try? NSRegularExpression(pattern: #"\s+(原料配比|制作步骤|原料|配料|配比|用料|食材|步骤|做法)([：:]?)\s+"#) {
            text = rx1.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "\n$1$2\n")
        }
        if let rx2 = try? NSRegularExpression(pattern: #"\s+([^\s：:]{1,12}[：:])"#) {
            text = rx2.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "\n$1")
        }
        return text
    }

    private func parseNaturalRecipeDrafts(_ raw: String) -> [AIChatCard] {
        let normalized = normalizeSingleLineRecipeText(raw)
        let rawLines = normalized
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard rawLines.count >= 2 else { return [] }

        let headerPattern = #"^(原料|配料|配比|原料配比|用料|食材)[：:]?$"#
        var lines: [String] = []
        for i in 0..<rawLines.count {
            let cur = rawLines[i]
            let next = (i + 1 < rawLines.count) ? rawLines[i + 1] : ""
            if !next.isEmpty,
               next.range(of: headerPattern, options: .regularExpression) != nil,
               cur.contains("：") || cur.contains(":"),
               let split = splitGluedTitleLine(cur) {
                lines.append(split.0)
                lines.append(split.1)
                continue
            }
            lines.append(cur)
        }

        let headerIndices = lines.indices.filter {
            lines[$0].range(of: headerPattern, options: .regularExpression) != nil
        }
        var starts: [Int] = []
        for idx in headerIndices where idx > 0 {
            let prev = lines[idx - 1]
            let looksLikeStep = prev.range(of: #"^\d+[\.、\)）]"#, options: .regularExpression) != nil
            if !looksLikeStep && prev.count <= 36 && !prev.contains("：") && !prev.contains(":") {
                starts.append(idx - 1)
            }
        }
        if starts.count >= 2 {
            var cards: [AIChatCard] = []
            for i in 0..<starts.count {
                let s = starts[i]
                let e = (i + 1 < starts.count) ? starts[i + 1] : lines.count
                let chunk = lines[s..<e].joined(separator: "\n")
                if let draft = parseNaturalRecipeDraft(chunk) {
                    cards.append(draft)
                }
            }
            if !cards.isEmpty { return cards }
        }
        return parseNaturalRecipeDraft(lines.joined(separator: "\n")).map { [$0] } ?? []
    }

    private func parseNaturalRecipeDraft(_ raw: String) -> AIChatCard? {
        let normalized = normalizeSingleLineRecipeText(raw)
        let lines = normalized
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard lines.count >= 2 else { return nil }

        let full = lines.joined(separator: "\n")
        let hasRecipeCue = matches(full, anyOf: ["原料", "配料", "配方", "配比", "步骤", "做法", "制作"])
        let unitRegex = try? NSRegularExpression(pattern: #"\d+(?:\.\d+)?\s*(ml|ML|mL|g|G|克|毫升|泵|勺|片|颗|粒|份|oz|OZ|cc)"#)
        let unitMatches = unitRegex?.numberOfMatches(in: full, range: NSRange(full.startIndex..., in: full)) ?? 0
        guard hasRecipeCue || unitMatches >= 2 else { return nil }

        var name = ""
        var category = ""
        var categoryMatched = false
        if let hitCat = state.settings.recipeCategories.first(where: { full.contains($0) }) {
            category = hitCat
            categoryMatched = true
        }
        var size = "中杯"
        var ingredients: [String] = []
        var steps: [String] = []
        var mode = "ing"

        let sizeHintRegex = try? NSRegularExpression(pattern: #"(中杯|大杯|超大杯|霸王杯|标准杯|常规杯|热饮|冰饮)"#)
        let stripHeaderRegex = try? NSRegularExpression(pattern: #"^(配方名称|饮品名称|配方|名称|品名)\s*[:：]\s*"#)
        let stripCatRegex = try? NSRegularExpression(pattern: #"^(分类|系列|类别)\s*[:：]\s*"#)
        let stripSizeRegex = try? NSRegularExpression(pattern: #"^(杯型|规格)\s*[:：]\s*"#)

        func stripRegex(_ rx: NSRegularExpression?, _ text: String) -> String {
            guard let rx else { return text }
            return rx.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "")
        }

        for (idx, line) in lines.enumerated() {
            if line.range(of: #"^(分类|系列|类别)\s*[:：]"#, options: .regularExpression) != nil {
                let c = stripRegex(stripCatRegex, line).trimmingCharacters(in: .whitespacesAndNewlines)
                if !c.isEmpty {
                    category = c
                    categoryMatched = true
                }
                continue
            }
            if line.range(of: #"^(杯型|规格)\s*[:：]"#, options: .regularExpression) != nil {
                let sz = stripRegex(stripSizeRegex, line).trimmingCharacters(in: .whitespacesAndNewlines)
                if !sz.isEmpty { size = sz }
                continue
            }
            if line.range(of: #"^(原料|配料|配比|原料配比|用料|食材)[：:]?$"#, options: .regularExpression) != nil {
                mode = "ing"
                continue
            }
            if line.range(of: #"^(步骤|制作步骤|做法|制作|操作)[：:]?$"#, options: .regularExpression) != nil {
                mode = "step"
                continue
            }
            if idx == 0 && name.isEmpty {
                var candidate = stripRegex(stripHeaderRegex, line)
                    .replacingOccurrences(of: "【", with: "")
                    .replacingOccurrences(of: "】", with: "")
                    .replacingOccurrences(of: "《", with: "")
                    .replacingOccurrences(of: "》", with: "")
                    .replacingOccurrences(of: "「", with: "")
                    .replacingOccurrences(of: "」", with: "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if let m = sizeHintRegex?.firstMatch(in: candidate, range: NSRange(candidate.startIndex..., in: candidate)),
                   let r = Range(m.range(at: 1), in: candidate) {
                    size = String(candidate[r])
                    candidate = candidate.replacingOccurrences(of: String(candidate[r]), with: "")
                }
                candidate = candidate.trimmingCharacters(in: CharacterSet(charactersIn: " ·-—｜|/:："))
                if candidate.hasPrefix("(") && candidate.hasSuffix(")") {
                    candidate = String(candidate.dropFirst().dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
                } else if candidate.hasPrefix("（") && candidate.hasSuffix("）") {
                    candidate = String(candidate.dropFirst().dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
                }
                let looksLikeIng = (unitRegex?.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) != nil) && line.count < 24
                if !candidate.isEmpty && candidate.count <= 32 && !looksLikeIng {
                    name = candidate
                    continue
                }
            }
            let stepPrefix = line.range(of: #"^\d+[\.、\)）]\s*"#, options: .regularExpression) != nil
            if mode == "step" || stepPrefix {
                mode = "step"
                steps.append(line)
            } else {
                ingredients.append(line)
            }
        }

        if name.isEmpty {
            name = "未命名配方"
        }
        guard !ingredients.isEmpty || !steps.isEmpty else { return nil }

        let variant = CupVariant(
            size: size,
            ingredients: ingredients.joined(separator: "\n"),
            steps: steps.joined(separator: "\n")
        )
        return AIChatCard(
            type: "recipeDraft",
            size: variant.size,
            name: name,
            category: categoryMatched ? category : "",
            categoryNeedsPick: !categoryMatched,
            variants: [variant],
            done: false
        )
    }

    private func extractRecipesFromJsonText(_ rawText: String) -> [AIChatCard] {
        var cleaned = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        if let start = cleaned.range(of: "```json") {
            cleaned = String(cleaned[start.upperBound...])
            if let end = cleaned.range(of: "```") { cleaned = String(cleaned[..<end.lowerBound]) }
        } else if let start = cleaned.range(of: "```") {
            cleaned = String(cleaned[start.upperBound...])
            if let end = cleaned.range(of: "```") { cleaned = String(cleaned[..<end.lowerBound]) }
        }
        cleaned = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)

        func parseJSON(_ s: String) -> Any? {
            guard let d = s.data(using: .utf8) else { return nil }
            return try? JSONSerialization.jsonObject(with: d)
        }

        var obj = parseJSON(cleaned)
        if obj == nil, let l = cleaned.firstIndex(of: "{"), let r = cleaned.lastIndex(of: "}"), l < r {
            obj = parseJSON(String(cleaned[l...r]))
        }
        if obj == nil, let l = cleaned.firstIndex(of: "["), let r = cleaned.lastIndex(of: "]"), l < r {
            obj = parseJSON(String(cleaned[l...r]))
        }
        guard let root = obj else { return [] }

        let arr: [[String: Any]]
        if let dict = root as? [String: Any], let recipes = dict["recipes"] as? [[String: Any]] {
            arr = recipes
        } else if let dict = root as? [String: Any], dict["name"] != nil {
            arr = [dict]
        } else if let list = root as? [[String: Any]] {
            arr = list
        } else {
            return []
        }

        let knownCategories = state.settings.recipeCategories
        var cards: [AIChatCard] = []
        for item in arr {
            let name = ((item["name"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }
            let rawCat = ((item["category"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let categoryMatched = !rawCat.isEmpty && knownCategories.contains(rawCat)
            var variants: [CupVariant] = []
            if let vArr = item["variants"] as? [[String: Any]] {
                for v in vArr {
                    let sz = ((v["size"] as? String) ?? "大杯").trimmingCharacters(in: .whitespacesAndNewlines)
                    let ing = ((v["ingredients"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    let st = ((v["steps"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    if !ing.isEmpty || !st.isEmpty {
                        variants.append(CupVariant(size: sz.isEmpty ? "大杯" : sz, ingredients: ing, steps: st))
                    }
                }
            }
            if variants.isEmpty {
                let sz = ((item["size"] as? String) ?? "大杯").trimmingCharacters(in: .whitespacesAndNewlines)
                let ing = ((item["ingredients"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let st = ((item["steps"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                if !ing.isEmpty || !st.isEmpty {
                    variants.append(CupVariant(size: sz.isEmpty ? "大杯" : sz, ingredients: ing, steps: st))
                }
            }
            guard !variants.isEmpty else { continue }
            cards.append(AIChatCard(
                type: "recipeDraft",
                size: variants[0].size,
                name: name,
                category: categoryMatched ? rawCat : "",
                categoryNeedsPick: !categoryMatched,
                variants: variants,
                done: false
            ))
        }
        return cards
    }

    private func extractRecipesWithCloudLLM(prompt: String, attachment: AIAttachment, config: AISettings) async -> (ok: Bool, text: String, cards: [AIChatCard]) {
        let cats = state.settings.recipeCategories.joined(separator: "、")
        let instruction = """
        你是奶茶店配方录入助手。请从用户提供的图片、PDF 或文本中提取所有饮品配方，并严格只返回如下 JSON（不要附加 Markdown 解释）：
        {"recipes":[{"name":"饮品名","category":"仅在能明确匹配[\(cats)]中的分类时填写该分类名，无法分辨或不确定时留空字符串\\"\\"","variants":[{"size":"中杯/大杯/霸王杯等","ingredients":"每行一项原料及用量，用\\n分隔","steps":"每行一步制作步骤，用\\n分隔"}]}]}
        要求：保留准确数字与单位（ml/g/泵/勺等）；若只有一种杯型则 variants 仅含 1 项；未提及步骤时 steps 留空字符串。若附件中完全没有饮品配方，返回 {"recipes":[]}。
        \(prompt.isEmpty ? "" : "\n用户补充说明：\(prompt)")
        """

        let key = config.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let model = config.model.trimmingCharacters(in: .whitespacesAndNewlines)
        let baseUrl = config.apiUrl.trimmingCharacters(in: .whitespacesAndNewlines)

        if config.provider != "gemini" && attachment.isPdf {
            return (false, "当前 OpenAI 兼容接口不支持直接解析 PDF，请切换为 Google Gemini 或上传图片/文本文件", [])
        }

        guard let url: URL = {
            if config.provider == "gemini" {
                let trimmed = baseUrl.hasSuffix("/") ? String(baseUrl.dropLast()) : baseUrl
                var comps = URLComponents(string: "\(trimmed)/\(model):generateContent")
                comps?.queryItems = [URLQueryItem(name: "key", value: key)]
                return comps?.url
            }
            return URL(string: baseUrl)
        }(), url.scheme?.lowercased() == "https" else {
            return (false, "API 地址无效（需要 HTTPS）", [])
        }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 35
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let bodyObj: [String: Any]
        if config.provider == "gemini" {
            var parts: [[String: Any]] = [["text": instruction]]
            if let b64 = attachment.base64, (attachment.isImage || attachment.isPdf) {
                parts.append(["inlineData": ["mimeType": attachment.mimeType, "data": b64]])
            } else if let text = attachment.textContent {
                parts.append(["text": "文档内容（\(attachment.name)）：\n\(String(text.prefix(12000)))"])
            }
            bodyObj = [
                "contents": [["role": "user", "parts": parts]],
                "generationConfig": ["temperature": 0.1, "responseMimeType": "application/json"]
            ]
        } else {
            req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            var contentArr: [[String: Any]] = [["type": "text", "text": instruction]]
            if let b64 = attachment.base64, attachment.isImage {
                contentArr.append(["type": "image_url", "image_url": ["url": "data:\(attachment.mimeType);base64,\(b64)"]])
            } else if let text = attachment.textContent {
                contentArr.append(["type": "text", "text": "文档内容（\(attachment.name)）：\n\(String(text.prefix(12000)))"])
            }
            bodyObj = [
                "model": model,
                "messages": [["role": "user", "content": contentArr]],
                "temperature": 0.1
            ]
        }
        req.httpBody = try? JSONSerialization.data(withJSONObject: bodyObj)

        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                var rawText = ""
                if config.provider == "gemini",
                   let cands = json["candidates"] as? [[String: Any]],
                   let content = cands.first?["content"] as? [String: Any],
                   let parts = content["parts"] as? [[String: Any]] {
                    rawText = parts.compactMap { $0["text"] as? String }.joined()
                } else if config.provider != "gemini",
                          let choices = json["choices"] as? [[String: Any]],
                          let msg = choices.first?["message"] as? [String: Any],
                          let text = msg["content"] as? String {
                    rawText = text
                }
                if !rawText.isEmpty && (200...299).contains(code) {
                    let cards = extractRecipesFromJsonText(rawText)
                    if cards.isEmpty {
                        return (true, "未在附件中识别到完整配方，请确认内容清晰或补充说明。", [])
                    }
                    return (true, "已识别出 \(cards.count) 款配方，确认无误后点击「确认添加配方」入库：", cards)
                }
                if let err = json["error"] as? [String: Any], let msg = err["message"] as? String {
                    return (false, msg, [])
                }
            }
            return (false, "HTTP \(code)", [])
        } catch {
            return (false, error.localizedDescription, [])
        }
    }

    private func parseNaturalExpiryDraft(_ q: String) -> AIChatCard? {
        guard matches(q, anyOf: ["开封", "新增效期", "记录效期", "贴标", "到期", "过期", "打烊", "保质"]),
              !matches(q, anyOf: ["哪些", "什么", "查", "看看", "有没有", "多少", "怎么", "?", "？"]) else {
            return nil
        }
        var mode: ExpiryMode = .duration
        var value = 24
        var unit: ShelfLifeUnit = .hour
        if matches(q, anyOf: ["当天打烊", "今晚打烊", "打烊"]) {
            mode = .closing
        } else if q.contains("后天") {
            value = 2; unit = .day
        } else if q.contains("明天") {
            value = 1; unit = .day
        } else if let regex = try? NSRegularExpression(pattern: #"(\d+)\s*(分钟|分|小时|天)"#),
                  let m = regex.firstMatch(in: q, range: NSRange(q.startIndex..., in: q)),
                  let r1 = Range(m.range(at: 1), in: q),
                  let r2 = Range(m.range(at: 2), in: q) {
            value = max(1, Int(q[r1]) ?? 1)
            let u = String(q[r2])
            unit = u.hasPrefix("分") ? .minute : (u == "小时" ? .hour : .day)
        } else if !q.contains("开封") {
            return nil
        }

        var storage = "冷藏"
        if q.contains("冷冻") { storage = "冷冻" }
        else if q.contains("保温") { storage = "常温保温" }
        else if q.contains("常温") { storage = "常温" }
        else if q.contains("阴凉") || q.contains("干燥") { storage = "阴凉干燥" }

        var cleaned = q
        let stripPatterns = [
            #"^(帮我|请)?\s*(记录|新增|添加|记一下)?\s*(效期|开封了?|开了一?[盒瓶袋桶罐包个份]?|贴标)?\s*"#,
            #"\d+\s*(分钟|分|小时|天)(后|内)?(过期|到期)?"#,
            #"(当天打烊|今晚打烊|打烊|后天|明天)(过期|到期)?"#,
            #"(冷冻|常温保温|保温|常温|阴凉干燥|冷藏)"#,
            #"[，,。；;：:]+"#
        ]
        for pat in stripPatterns {
            if let rx = try? NSRegularExpression(pattern: pat) {
                cleaned = rx.stringByReplacingMatches(in: cleaned, range: NSRange(cleaned.startIndex..., in: cleaned), withTemplate: " ")
            }
        }
        cleaned = cleaned.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        guard cleaned.count >= 2 else { return nil }

        let computed = DateHelper.computeExpiry(mode: mode, value: value, unit: unit)
        return AIChatCard(
            type: "expiryDraft",
            name: cleaned,
            storage: storage,
            expiryMode: computed.mode,
            shelfLifeValue: computed.value,
            shelfLifeUnit: computed.unit,
            expiryDate: computed.expiryDate,
            displayExpiry: computed.display
        )
    }

    private func parseNaturalStockDraft(_ q: String) -> AIChatCard? {
        guard !matches(q, anyOf: ["哪些", "什么", "查", "看看", "有没有", "多少", "需要补", "?", "？"]),
              let item = state.inventory.first(where: { q.lowercased().contains($0.name.lowercased()) }) else {
            return nil
        }
        func firstNum(_ pattern: String) -> Double? {
            guard let rx = try? NSRegularExpression(pattern: pattern),
                  let m = rx.firstMatch(in: q, range: NSRange(q.startIndex..., in: q)),
                  let r = Range(m.range(at: 1), in: q) else { return nil }
            return Double(q[r])
        }
        if let v = firstNum(#"(?:少了?|用了?|消耗了?|减了?|减少|-)\s*([0-9]+(?:\.[0-9]+)?)"#) {
            let next = max(0, ((item.qty - v) * 100).rounded() / 100)
            return AIChatCard(type: "stockDraft", name: item.name, itemId: item.id, unit: item.unit, prevQty: item.qty, nextQty: next, opLabel: "减少 \(InventoryItem.formatNumber(v))\(item.unit)")
        }
        if let v = firstNum(#"(?:加了?|多了?|补了?|进了?|进货|入库|增加|\+)\s*([0-9]+(?:\.[0-9]+)?)"#) {
            let next = max(0, ((item.qty + v) * 100).rounded() / 100)
            return AIChatCard(type: "stockDraft", name: item.name, itemId: item.id, unit: item.unit, prevQty: item.qty, nextQty: next, opLabel: "入库 +\(InventoryItem.formatNumber(v))\(item.unit)")
        }
        if let v = firstNum(#"(?:剩|还有|改成|设为|盘点为?|更新为?)\s*([0-9]+(?:\.[0-9]+)?)"#) {
            let next = max(0, (v * 100).rounded() / 100)
            return AIChatCard(type: "stockDraft", name: item.name, itemId: item.id, unit: item.unit, prevQty: item.qty, nextQty: next, opLabel: "设为 \(InventoryItem.formatNumber(v))\(item.unit)")
        }
        return nil
    }

    private func scoreMatch(_ q: String, target: String) -> Double {
        let lowQ = q.lowercased().trimmingCharacters(in: .whitespaces)
        let lowT = target.lowercased().trimmingCharacters(in: .whitespaces)
        guard !lowQ.isEmpty, !lowT.isEmpty else { return 0 }
        if lowT == lowQ { return 100 }
        if lowT.contains(lowQ) { return 75 }
        if lowQ.contains(lowT) && lowT.count >= 2 { return 65 }
        var score: Double = 0
        let chars = Array(lowQ)
        if chars.count >= 2 {
            for i in 0..<(chars.count - 1) {
                let bg = String(chars[i...i+1])
                if lowT.contains(bg) { score += 12 }
            }
        }
        return score
    }

    private func buildStoreContextText() -> String {
        let rText = state.recipes.prefix(30).map { r -> String in
            let v = activeVariant(for: r)
            return "- \(r.name)(\(r.category)\(r.favorite ? ",收藏" : ""),\(v.size)): \(v.ingredients.replacingOccurrences(of: "\n", with: " / "))"
        }.joined(separator: "\n")
        let iText = state.inventory.map {
            "- \($0.name): \($0.formattedQty)\($0.unit)（警戒\($0.formattedMinQty)\($0.unit)\($0.isLowStock ? ",缺货" : "")）"
        }.joined(separator: "\n")
        let bText = state.batches.map { b -> String in
            let info = DateHelper.expiryInfo(for: b, warnMinutes: warnMinutes)
            return "- \(b.name)(\(b.storage)): \(info.displayExpiry) [\(info.badgeText)]"
        }.joined(separator: "\n")
        return "你是「Tea Space」奶茶门店助手，请用简洁中文回答。\n\n【配方】\n\(rText)\n\n【仓库库存】\n\(iText)\n\n【效期批次】\n\(bText)"
    }

    private func askCloudLLM(question: String, config: AISettings) async -> (ok: Bool, text: String) {
        let sysPrompt = buildStoreContextText()
        let key = config.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let model = config.model.trimmingCharacters(in: .whitespacesAndNewlines)
        let baseUrl = config.apiUrl.trimmingCharacters(in: .whitespacesAndNewlines)

        guard let url: URL = {
            if config.provider == "gemini" {
                let trimmed = baseUrl.hasSuffix("/") ? String(baseUrl.dropLast()) : baseUrl
                var comps = URLComponents(string: "\(trimmed)/\(model):generateContent")
                comps?.queryItems = [URLQueryItem(name: "key", value: key)]
                return comps?.url
            }
            return URL(string: baseUrl)
        }(), url.scheme?.lowercased() == "https" else {
            return (false, "API 地址无效（需要 HTTPS）")
        }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 20
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let bodyObj: [String: Any]
        if config.provider == "gemini" {
            bodyObj = [
                "systemInstruction": ["parts": [["text": sysPrompt]]],
                "contents": [["role": "user", "parts": [["text": question]]]]
            ]
        } else {
            req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            bodyObj = [
                "model": model,
                "messages": [
                    ["role": "system", "content": sysPrompt],
                    ["role": "user", "content": question]
                ],
                "temperature": 0.4
            ]
        }
        req.httpBody = try? JSONSerialization.data(withJSONObject: bodyObj)

        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                if config.provider == "gemini",
                   let cands = json["candidates"] as? [[String: Any]],
                   let content = cands.first?["content"] as? [String: Any],
                   let parts = content["parts"] as? [[String: Any]] {
                    let text = parts.compactMap { $0["text"] as? String }.joined()
                    if !text.isEmpty && (200...299).contains(code) { return (true, text.trimmingCharacters(in: .whitespacesAndNewlines)) }
                } else if config.provider != "gemini",
                          let choices = json["choices"] as? [[String: Any]],
                          let msg = choices.first?["message"] as? [String: Any],
                          let text = msg["content"] as? String,
                          (200...299).contains(code) {
                    return (true, text.trimmingCharacters(in: .whitespacesAndNewlines))
                }
                if let err = json["error"] as? [String: Any], let msg = err["message"] as? String {
                    return (false, msg)
                }
            }
            return (false, "HTTP \(code)")
        } catch {
            return (false, error.localizedDescription)
        }
    }

    var warnMinutes: Int {
        let m = state.settings.expiryWarningMinutes
        return m >= 1 ? m : 60
    }

    private func matches(_ text: String, anyOf keywords: [String]) -> Bool {
        keywords.contains { text.contains($0) }
    }

    private func resolvedVariants(for recipe: Recipe) -> [CupVariant] {
        if !recipe.variants.isEmpty { return recipe.variants }
        let size = recipe.size.isEmpty ? "中杯" : recipe.size
        return [CupVariant(size: size, ingredients: recipe.ingredients, steps: recipe.steps)]
    }

    private func activeVariant(for recipe: Recipe) -> CupVariant {
        let variants = resolvedVariants(for: recipe)
        if let chosen = selectedSizes[recipe.id],
           let hit = variants.first(where: { $0.size == chosen }) {
            return hit
        }
        return variants.first { $0.size == recipe.size } ?? variants[0]
    }
}



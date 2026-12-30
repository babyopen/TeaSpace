import Foundation

/// 全局去重、内容比对与增量合并纯函数服务（不依赖 ObservableObject / UI 状态，便于单元测试）
enum DataMergeService {

    struct MergeResult<T> {
        var items: [T]
        var added: Int
        var updated: Int
        var skipped: Int
        var olderCount: Int
    }

    struct AppendResult<T> {
        var items: [T]
        var added: Int
    }

    static func normalizeEntityName(_ raw: String) -> String {
        let nfkc = raw.precomposedStringWithCompatibilityMapping
        let stripped = nfkc.replacingOccurrences(
            of: "[\u{200B}-\u{200D}\u{FEFF}]",
            with: "",
            options: .regularExpression
        )
        let collapsed = stripped.replacingOccurrences(
            of: "\\s+",
            with: " ",
            options: .regularExpression
        )
        return collapsed.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    static func normalizeMultiline(_ raw: String) -> String {
        raw.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func isIncomingLikelyOlder(
        existingVersion: Int,
        incomingVersion: Int,
        existingUpdatedAt: String? = nil,
        incomingUpdatedAt: String? = nil
    ) -> Bool {
        if incomingVersion < existingVersion { return true }
        if let eDate = existingUpdatedAt?.trimmingCharacters(in: .whitespacesAndNewlines),
           let iDate = incomingUpdatedAt?.trimmingCharacters(in: .whitespacesAndNewlines),
           !eDate.isEmpty, !iDate.isEmpty, iDate < eDate {
            return true
        }
        return false
    }

    static func findRecipeByName(_ rawName: String, in recipes: [Recipe], excludingId: String? = nil) -> Recipe? {
        let key = normalizeEntityName(rawName)
        guard !key.isEmpty else { return nil }
        return recipes.first { r in
            if let excludingId, r.id == excludingId { return false }
            return normalizeEntityName(r.name) == key
        }
    }

    static func findSopByTitle(_ rawTitle: String, in sops: [SopDoc], excludingId: String? = nil) -> SopDoc? {
        let key = normalizeEntityName(rawTitle)
        guard !key.isEmpty else { return nil }
        return sops.first { d in
            if let excludingId, d.id == excludingId { return false }
            return normalizeEntityName(d.title) == key
        }
    }

    static func isSameRecipeContent(_ a: Recipe, _ b: Recipe) -> Bool {
        if a.category.trimmingCharacters(in: .whitespacesAndNewlines) != b.category.trimmingCharacters(in: .whitespacesAndNewlines) {
            return false
        }
        func normVars(_ r: Recipe) -> [(String, String, String)] {
            let list = r.variants.isEmpty
                ? [CupVariant(size: r.size, ingredients: r.ingredients, steps: r.steps)]
                : r.variants
            return list.map {
                (
                    normalizeEntityName($0.size),
                    normalizeMultiline($0.ingredients),
                    normalizeMultiline($0.steps)
                )
            }
            .sorted {
                if $0.0 != $1.0 { return $0.0 < $1.0 }
                if $0.1 != $1.1 { return $0.1 < $1.1 }
                return $0.2 < $1.2
            }
        }
        let va = normVars(a)
        let vb = normVars(b)
        guard va.count == vb.count else { return false }
        return zip(va, vb).allSatisfy { $0.0 == $1.0 && $0.1 == $1.1 && $0.2 == $1.2 }
    }

    static func isSameSopContent(_ a: SopDoc, _ b: SopDoc) -> Bool {
        func t(_ s: String) -> String { normalizeMultiline(s) }
        guard t(a.category) == t(b.category),
              t(a.storage) == t(b.storage),
              t(a.shelfLife) == t(b.shelfLife),
              t(a.vessel) == t(b.vessel),
              t(a.utensils) == t(b.utensils),
              t(a.summary) == t(b.summary),
              t(a.content) == t(b.content),
              t(a.tips) == t(b.tips),
              t(a.yieldInfo) == t(b.yieldInfo),
              a.variants.count == b.variants.count else {
            return false
        }
        func normSopVars(_ d: SopDoc) -> [(String, String, String)] {
            d.variants.map { (normalizeEntityName($0.size), t($0.ingredients), t($0.yieldInfo)) }
                .sorted {
                    if $0.0 != $1.0 { return $0.0 < $1.0 }
                    if $0.1 != $1.1 { return $0.1 < $1.1 }
                    return $0.2 < $1.2
                }
        }
        return zip(normSopVars(a), normSopVars(b)).allSatisfy {
            $0.0 == $1.0 && $0.1 == $1.1 && $0.2 == $1.2
        }
    }

    static func mergeRecipes(
        existing: [Recipe],
        incoming: [Recipe],
        nowStr: String,
        maxRevisions: Int
    ) -> MergeResult<Recipe> {
        var recipesCopy = existing
        var indexByKey: [String: Int] = [:]
        for (idx, r) in recipesCopy.enumerated() {
            let key = normalizeEntityName(r.name)
            if !key.isEmpty && indexByKey[key] == nil {
                indexByKey[key] = idx
            }
        }
        var added = 0
        var updated = 0
        var skipped = 0
        var olderCount = 0

        for item in incoming {
            let key = normalizeEntityName(item.name)
            guard !key.isEmpty else { continue }
            if let existingIdx = indexByKey[key] {
                let current = recipesCopy[existingIdx]
                if isSameRecipeContent(current, item) {
                    skipped += 1
                    continue
                }
                if isIncomingLikelyOlder(existingVersion: current.currentVersion, incomingVersion: item.currentVersion) {
                    olderCount += 1
                }
                let curVer = current.currentVersion
                let snap = RecipeRevision(
                    version: curVer,
                    savedAt: nowStr,
                    note: "增量导入同名更新前自动备份",
                    source: "import",
                    name: current.name,
                    category: current.category,
                    size: current.size,
                    ingredients: current.ingredients,
                    steps: current.steps,
                    variants: current.variants
                )
                var history = current.revisions ?? []
                history.insert(snap, at: 0)
                if history.count > maxRevisions {
                    history = Array(history.prefix(maxRevisions))
                }
                var next = item
                next.id = current.id
                next.name = current.name
                next.favorite = current.favorite || item.favorite
                next.version = curVer + 1
                next.revisions = history
                recipesCopy[existingIdx] = next
                updated += 1
            } else {
                indexByKey[key] = recipesCopy.count
                recipesCopy.append(item)
                added += 1
            }
        }
        return MergeResult(items: recipesCopy, added: added, updated: updated, skipped: skipped, olderCount: olderCount)
    }

    static func mergeSops(
        existing: [SopDoc],
        incoming: [SopDoc],
        nowStr: String,
        todayStr: String,
        maxRevisions: Int
    ) -> MergeResult<SopDoc> {
        var sopsCopy = existing
        var indexByKey: [String: Int] = [:]
        for (idx, d) in sopsCopy.enumerated() {
            let key = normalizeEntityName(d.title)
            if !key.isEmpty && indexByKey[key] == nil {
                indexByKey[key] = idx
            }
        }
        var added = 0
        var updated = 0
        var skipped = 0
        var olderCount = 0

        for item in incoming {
            let key = normalizeEntityName(item.title)
            guard !key.isEmpty else { continue }
            if let existingIdx = indexByKey[key] {
                let current = sopsCopy[existingIdx]
                if isSameSopContent(current, item) {
                    skipped += 1
                    continue
                }
                if isIncomingLikelyOlder(
                    existingVersion: current.currentVersion,
                    incomingVersion: item.currentVersion,
                    existingUpdatedAt: current.updatedAt,
                    incomingUpdatedAt: item.updatedAt
                ) {
                    olderCount += 1
                }
                let curVer = current.currentVersion
                let snap = SopRevision(
                    version: curVer,
                    savedAt: nowStr,
                    note: "增量导入同名更新前自动备份",
                    source: "import",
                    title: current.title,
                    category: current.category,
                    storage: current.storage,
                    shelfLife: current.shelfLife,
                    vessel: current.vessel,
                    utensils: current.utensils,
                    summary: current.summary,
                    content: current.content,
                    tips: current.tips,
                    yieldInfo: current.yieldInfo,
                    variants: current.variants
                )
                var history = current.revisions ?? []
                history.insert(snap, at: 0)
                if history.count > maxRevisions {
                    history = Array(history.prefix(maxRevisions))
                }
                var next = item
                next.id = current.id
                next.title = current.title
                next.updatedAt = todayStr
                next.version = curVer + 1
                next.revisions = history
                sopsCopy[existingIdx] = next
                updated += 1
            } else {
                indexByKey[key] = sopsCopy.count
                sopsCopy.append(item)
                added += 1
            }
        }
        return MergeResult(items: sopsCopy, added: added, updated: updated, skipped: skipped, olderCount: olderCount)
    }

    static func mergeInventory(existing: [InventoryItem], incoming: [InventoryItem]) -> AppendResult<InventoryItem> {
        var result = existing
        var existingIds = Set(existing.map(\.id))
        var existingNames = Set(existing.map { normalizeEntityName($0.name) }.filter { !$0.isEmpty })
        var added = 0
        for item in incoming {
            let key = normalizeEntityName(item.name)
            if existingIds.contains(item.id) || (!key.isEmpty && existingNames.contains(key)) { continue }
            result.append(item)
            existingIds.insert(item.id)
            if !key.isEmpty { existingNames.insert(key) }
            added += 1
        }
        return AppendResult(items: result, added: added)
    }

    static func mergeBatches(existing: [ExpiryBatch], incoming: [ExpiryBatch]) -> AppendResult<ExpiryBatch> {
        var result = existing
        var existingIds = Set(existing.map(\.id))
        var existingKeys = Set(existing.map { "\(normalizeEntityName($0.name))|\($0.expiryDate)" })
        var added = 0
        for batch in incoming {
            let key = "\(normalizeEntityName(batch.name))|\(batch.expiryDate)"
            if existingIds.contains(batch.id) || existingKeys.contains(key) { continue }
            result.append(batch)
            existingIds.insert(batch.id)
            existingKeys.insert(key)
            added += 1
        }
        return AppendResult(items: result, added: added)
    }
}

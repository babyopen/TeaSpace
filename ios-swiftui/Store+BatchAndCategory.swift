import Foundation

// MARK: - 批量操作（单次写入，触发一次防抖保存与云同步）

extension ShopStore {

    func batchMoveRecipes(ids: Set<String>, to rawCategory: String) {
        let cat = rawCategory.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !ids.isEmpty, !cat.isEmpty else { return }
        if !state.settings.recipeCategories.contains(cat) {
            state.settings.recipeCategories.append(cat)
        }
        var copy = state.recipes
        var moved = 0
        for i in copy.indices where ids.contains(copy[i].id) {
            if copy[i].category != cat {
                copy[i].category = cat
                moved += 1
            }
        }
        if moved > 0 { state.recipes = copy }
        showToast(moved > 0 ? "已将 \(moved) 个配方移至「\(cat)」" : "所选项已在「\(cat)」中")
    }

    func batchDeleteRecipes(ids: Set<String>) {
        guard !ids.isEmpty else { return }
        let before = state.recipes.count
        var copy = state.recipes
        copy.removeAll { ids.contains($0.id) }
        let removed = before - copy.count
        if removed > 0 { state.recipes = copy }
        showToast("已删除 \(removed) 个配方")
    }

    func batchSetRecipesNew(ids: Set<String>, isNew: Bool) {
        guard !ids.isEmpty else { return }
        let until = isNew ? DateHelper.offsetDate(30) : nil
        var copy = state.recipes
        var changed = 0
        for i in copy.indices where ids.contains(copy[i].id) {
            copy[i].isNew = isNew
            copy[i].newUntil = until
            changed += 1
        }
        if changed > 0 { state.recipes = copy }
        showToast(isNew ? "已将 \(changed) 个配方标为上新（30天）" : "已取消 \(changed) 个配方的上新标记")
    }

    func batchSetRecipesFavorite(ids: Set<String>, favorite: Bool) {
        guard !ids.isEmpty else { return }
        var copy = state.recipes
        var changed = 0
        for i in copy.indices where ids.contains(copy[i].id) {
            copy[i].favorite = favorite
            changed += 1
        }
        if changed > 0 { state.recipes = copy }
        showToast(favorite ? "已收藏 \(changed) 个配方" : "已取消收藏 \(changed) 个配方")
    }

    func batchSetRecipesHidden(ids: Set<String>, hidden: Bool) {
        guard !ids.isEmpty else { return }
        guard canWriteStoreSettings else {
            showToast("权限不足，无法调整本店隐藏设置", isError: true)
            return
        }
        let targetIds = state.recipes.filter { ids.contains($0.id) && !$0.isStoreOrigin }.map(\.id)
        guard !targetIds.isEmpty else {
            showToast("仅总部配方支持本店隐藏", isError: true)
            return
        }
        var hiddenIds = Set(state.settings.hiddenBrandRecipeIds ?? [])
        var changed = 0
        for id in targetIds {
            if hidden {
                if hiddenIds.insert(id).inserted { changed += 1 }
            } else {
                if hiddenIds.remove(id) != nil { changed += 1 }
            }
        }
        if changed > 0 {
            state.settings.hiddenBrandRecipeIds = Array(hiddenIds)
        }
        showToast(hidden ? "已在本店隐藏 \(changed) 个总部配方" : "已恢复显示 \(changed) 个总部配方")
    }

    func batchSetSopHidden(ids: Set<String>, hidden: Bool) {
        guard !ids.isEmpty else { return }
        guard canWriteStoreSettings else {
            showToast("权限不足，无法调整本店隐藏设置", isError: true)
            return
        }
        let targetIds = state.sopDocs.filter { ids.contains($0.id) && !$0.isStoreOrigin }.map(\.id)
        guard !targetIds.isEmpty else {
            showToast("仅总部备料支持本店隐藏", isError: true)
            return
        }
        var hiddenIds = Set(state.settings.hiddenBrandSopIds ?? [])
        var changed = 0
        for id in targetIds {
            if hidden {
                if hiddenIds.insert(id).inserted { changed += 1 }
            } else {
                if hiddenIds.remove(id) != nil { changed += 1 }
            }
        }
        if changed > 0 {
            state.settings.hiddenBrandSopIds = Array(hiddenIds)
        }
        showToast(hidden ? "已在本店隐藏 \(changed) 项总部备料" : "已恢复显示 \(changed) 项总部备料")
    }

    func batchSetInventoryHidden(ids: Set<String>, hidden: Bool) {
        guard !ids.isEmpty else { return }
        guard canWriteStoreSettings else {
            showToast("权限不足，无法调整本店隐藏设置", isError: true)
            return
        }
        let targetIds = state.inventory.filter { ids.contains($0.id) }.map(\.id)
        guard !targetIds.isEmpty else { return }
        var hiddenIds = Set(state.settings.hiddenInventoryIds ?? [])
        var changed = 0
        for id in targetIds {
            if hidden {
                if hiddenIds.insert(id).inserted { changed += 1 }
            } else {
                if hiddenIds.remove(id) != nil { changed += 1 }
            }
        }
        if changed > 0 {
            state.settings.hiddenInventoryIds = Array(hiddenIds)
        }
        showToast(hidden ? "已在本店隐藏 \(changed) 项原料" : "已恢复显示 \(changed) 项原料")
    }

    func batchMoveInventory(ids: Set<String>, to rawCategory: String) {
        let cat = rawCategory.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !ids.isEmpty, !cat.isEmpty else { return }
        if !state.settings.inventoryCategories.contains(cat) {
            state.settings.inventoryCategories.append(cat)
        }
        var copy = state.inventory
        var moved = 0
        for i in copy.indices where ids.contains(copy[i].id) {
            if copy[i].category != cat {
                copy[i].category = cat
                moved += 1
            }
        }
        if moved > 0 { state.inventory = copy }
        showToast(moved > 0 ? "已将 \(moved) 项原料移至「\(cat)」" : "所选项已在「\(cat)」中")
    }

    func batchDeleteInventory(ids: Set<String>) {
        guard !ids.isEmpty else { return }
        let before = state.inventory.count
        var copy = state.inventory
        copy.removeAll { ids.contains($0.id) }
        let removed = before - copy.count
        if removed > 0 { state.inventory = copy }
        showToast("已删除 \(removed) 项原料")
    }

    func batchMoveSop(ids: Set<String>, to rawCategory: String) {
        let cat = rawCategory.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !ids.isEmpty, !cat.isEmpty else { return }
        if !state.settings.prepCategories.contains(cat) {
            state.settings.prepCategories.append(cat)
        }
        var copy = state.sopDocs
        var moved = 0
        let today = DateHelper.offsetDate(0)
        for i in copy.indices where ids.contains(copy[i].id) {
            if copy[i].category != cat {
                copy[i].category = cat
                copy[i].updatedAt = today
                moved += 1
            }
        }
        if moved > 0 { state.sopDocs = copy }
        showToast(moved > 0 ? "已将 \(moved) 项备料移至「\(cat)」" : "所选项已在「\(cat)」中")
    }

    func batchDeleteSop(ids: Set<String>) {
        guard !ids.isEmpty else { return }
        let before = state.sopDocs.count
        var copy = state.sopDocs
        copy.removeAll { ids.contains($0.id) }
        let removed = before - copy.count
        if removed > 0 { state.sopDocs = copy }
        showToast("已删除 \(removed) 项备料")
    }

    func batchDeleteBatches(ids: Set<String>) {
        guard !ids.isEmpty else { return }
        let before = state.batches.count
        var copy = state.batches
        copy.removeAll { ids.contains($0.id) }
        let removed = before - copy.count
        if removed > 0 { state.batches = copy }
        showToast("已核销/移除 \(removed) 个批次")
    }

    // MARK: - 分类管理（增删改、重排、同步引用项）

    enum CategoryDomain {
        case recipe, inventory, prep
    }

    func categories(for domain: CategoryDomain) -> [String] {
        let configured: [String]
        let used: [String]
        switch domain {
        case .recipe:
            configured = state.settings.recipeCategories
            used = state.recipes.map(\.category)
        case .inventory:
            configured = state.settings.inventoryCategories
            used = state.inventory.map(\.category)
        case .prep:
            configured = state.settings.prepCategories
            used = state.sopDocs.map(\.category)
        }
        return CategoryService.mergeCategories(configured: configured, used: used)
    }

    func addCategory(_ name: String, domain: CategoryDomain) {
        switch CategoryService.add(name, to: categories(for: domain)) {
        case .empty:
            return
        case .duplicate(let dup):
            showToast("分类「\(dup)」已存在", isError: true)
        case .added(let updated, let addedName):
            setCategories(updated, domain: domain)
            showToast("已新增分类「\(addedName)」")
        }
    }

    func renameCategory(from oldName: String, to newName: String, domain: CategoryDomain) {
        switch CategoryService.rename(from: oldName, to: newName, in: categories(for: domain)) {
        case .unchanged, .notFound:
            return
        case .duplicate(let dup):
            showToast("分类「\(dup)」已存在", isError: true)
        case .renamed(let updated, let oldTrimmed, let trimmed):
            setCategories(updated, domain: domain)
            switch domain {
            case .recipe:
                for i in state.recipes.indices where state.recipes[i].category.trimmingCharacters(in: .whitespacesAndNewlines) == oldTrimmed {
                    state.recipes[i].category = trimmed
                }
            case .inventory:
                for i in state.inventory.indices where state.inventory[i].category.trimmingCharacters(in: .whitespacesAndNewlines) == oldTrimmed {
                    state.inventory[i].category = trimmed
                }
            case .prep:
                for i in state.sopDocs.indices where state.sopDocs[i].category.trimmingCharacters(in: .whitespacesAndNewlines) == oldTrimmed {
                    state.sopDocs[i].category = trimmed
                }
            }
            showToast("已重命名为「\(trimmed)」")
        }
    }

    func deleteCategory(_ name: String, domain: CategoryDomain) {
        switch CategoryService.delete(name, from: categories(for: domain)) {
        case .lastCategory:
            showToast("至少保留一个分类", isError: true)
        case .deleted(let updated, let target, let fallback):
            setCategories(updated, domain: domain)
            switch domain {
            case .recipe:
                for i in state.recipes.indices where state.recipes[i].category.trimmingCharacters(in: .whitespacesAndNewlines) == target {
                    state.recipes[i].category = fallback
                }
            case .inventory:
                for i in state.inventory.indices where state.inventory[i].category.trimmingCharacters(in: .whitespacesAndNewlines) == target {
                    state.inventory[i].category = fallback
                }
            case .prep:
                for i in state.sopDocs.indices where state.sopDocs[i].category.trimmingCharacters(in: .whitespacesAndNewlines) == target {
                    state.sopDocs[i].category = fallback
                }
            }
            showToast("已删除分类，原数据已迁至「\(fallback)」")
        }
    }

    func moveCategories(from source: IndexSet, to destination: Int, domain: CategoryDomain) {
        let updated = CategoryService.move(from: source, to: destination, in: categories(for: domain))
        setCategories(updated, domain: domain)
    }

    private func setCategories(_ list: [String], domain: CategoryDomain) {
        switch domain {
        case .recipe: state.settings.recipeCategories = list
        case .inventory: state.settings.inventoryCategories = list
        case .prep: state.settings.prepCategories = list
        }
    }
}

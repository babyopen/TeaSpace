import SwiftUI

enum FormulaCreateKind: String, CaseIterable, Identifiable {
    case recipe = "饮品配方"
    case prep = "备料配方"
    var id: String { rawValue }
}

private enum RecipeEditorTarget: Identifiable {
    case create
    case edit(Recipe)

    var id: String {
        switch self {
        case .create: return "create"
        case .edit(let r): return "edit-\(r.id)"
        }
    }

    var existing: Recipe? {
        switch self {
        case .create: return nil
        case .edit(let r): return r
        }
    }
}

/// 分类自动分色徽标（按关键词语义 + 确定性哈希，保证同一分类颜色稳定）
struct CategoryBadge: View {
    @Environment(\.colorScheme) private var scheme
    let text: String

    private static let palette: [Color] = [
        .teal, .blue, .indigo, .purple, .pink, .orange, .brown, .mint
    ]

    static func color(for category: String) -> Color {
        let t = category.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.contains("咖啡") || t.contains("美式") || t.contains("拿铁") || t.contains("浓缩") || t.contains("摩卡") {
            return .brown
        }
        if t.contains("炸鸡") || t.contains("小食") || t.contains("小吃") || t.contains("蛋糕") || t.contains("甜品") || t.contains("烘焙") || t.contains("面包") {
            return .orange
        }
        if t.contains("果") || t.contains("莓") || t.contains("桑葚") || t.contains("桃") || t.contains("柠") || t.contains("橙") || t.contains("柚") || t.contains("芒") || t.contains("杨枝") {
            return .pink
        }
        if t.contains("芝士") || t.contains("奶盖") || t.contains("黑芝麻") || t.contains("芋") || t.contains("可可") || t.contains("巧克力") || t.contains("奥利奥") {
            return .indigo
        }
        if t.contains("茶") || t.contains("乌龙") || t.contains("茉莉") || t.contains("观音") || t.contains("红韵") || t.contains("轻乳") {
            return .teal
        }
        var hash: UInt64 = 5381
        for scalar in t.unicodeScalars {
            hash = ((hash &<< 5) &+ hash) &+ UInt64(scalar.value)
        }
        return palette[Int(hash % UInt64(palette.count))]
    }

    var body: some View {
        let tint = Self.color(for: text)
        Text(text)
            .font(.caption2.weight(.semibold))
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .foregroundStyle(tint)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(tint.opacity(scheme == .dark ? 0.22 : 0.14), in: Capsule())
    }
}

/// 门店自建来源徽标（仅云端登录且为门店自建时展示“自建”，总部条目不展示）
struct OriginBadge: View {
    @Environment(\.colorScheme) private var scheme
    let isStoreOrigin: Bool
    var body: some View {
        if isStoreOrigin {
            let tint: Color = .green
            Text("自建")
                .font(.caption2.weight(.semibold))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .foregroundStyle(tint)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(tint.opacity(scheme == .dark ? 0.22 : 0.14), in: Capsule())
        }
    }
}

/// 已隐藏徽标（搜索找回时展示，与 Web 一致）
struct HiddenBrandBadge: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        Text("已隐藏")
            .font(.caption2.weight(.semibold))
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .foregroundStyle(Color.red)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Color.red.opacity(scheme == .dark ? 0.22 : 0.14), in: Capsule())
    }
}

/// 已隐藏管理弹窗：配方+备料分区、逐条恢复、全部恢复（与 Web 新版形态一致）
struct HiddenBrandItemsSheet: View {
    @EnvironmentObject private var store: ShopStore
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        InsetSheetContainer(title: "已隐藏的总部条目") {
            if store.hiddenBrandRecipes.isEmpty && store.hiddenBrandSopDocs.isEmpty && store.hiddenInventoryItems.isEmpty {
                Section {
                    ContentUnavailableView(
                        "没有已隐藏的条目",
                        systemImage: "eye",
                        description: Text("在本店隐藏的配方、备料与仓库原料会出现在这里，可随时恢复显示")
                    )
                    .listRowBackground(Color.clear)
                }
            }
            if !store.hiddenBrandRecipes.isEmpty {
                Section("总部配方（\(store.hiddenBrandRecipes.count)）") {
                    ForEach(store.hiddenBrandRecipes) { recipe in
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(recipe.name).font(.body.weight(.medium))
                                Text(recipe.category).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("恢复显示") {
                                store.setBrandRecipeHidden(recipe.id, hidden: false)
                            }
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(AppTheme.brand(for: scheme))
                            .disabled(!store.canHideBrandRecipes)
                        }
                    }
                }
                .insetGroupedRow()
            }
            if !store.hiddenBrandSopDocs.isEmpty {
                Section("总部备料（\(store.hiddenBrandSopDocs.count)）") {
                    ForEach(store.hiddenBrandSopDocs) { doc in
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(doc.title).font(.body.weight(.medium))
                                Text(doc.category).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("恢复显示") {
                                store.setBrandSopHidden(doc.id, hidden: false)
                            }
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(AppTheme.brand(for: scheme))
                            .disabled(!store.canHideBrandSop)
                        }
                    }
                }
                .insetGroupedRow()
            }
            if !store.hiddenInventoryItems.isEmpty {
                Section("仓库原料（\(store.hiddenInventoryItems.count)）") {
                    ForEach(store.hiddenInventoryItems) { item in
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.name).font(.body.weight(.medium))
                                Text(item.category).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("恢复显示") {
                                store.setInventoryHidden(item.id, hidden: false)
                            }
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(AppTheme.brand(for: scheme))
                            .disabled(!store.canHideInventory)
                        }
                    }
                }
                .insetGroupedRow()
            }
            if !store.hiddenBrandRecipes.isEmpty || !store.hiddenBrandSopDocs.isEmpty || !store.hiddenInventoryItems.isEmpty {
                Section {
                    Button("全部恢复显示") {
                        store.restoreAllHiddenBrandItems()
                    }
                    .font(.body.weight(.semibold))
                    .foregroundStyle(AppTheme.brand(for: scheme))
                    .frame(maxWidth: .infinity)
                    .disabled(!store.canHideBrandRecipes && !store.canHideBrandSop && !store.canHideInventory)
                }
                .insetGroupedRow()
            }
        }
    }
}

struct RecipesView: View {
    @EnvironmentObject private var store: ShopStore
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding var showPrep: Bool
    @Binding var searchText: String
    @Binding var selectedFilter: String

    @State private var expandedId: String?
    @State private var editorTarget: RecipeEditorTarget?
    @State private var createKind: FormulaCreateKind = .recipe
    @State private var sharedCreateTitle = ""
    @State private var pendingDeleteRecipe: Recipe?
    @State private var historyRecipeId: String?
    @State private var isBatchMode = false
    @State private var selectedIds: Set<String> = []
    @State private var showBatchMoveSheet = false
    @State private var showBatchDeleteConfirm = false
    @State private var batchHapticTick = 0
    @State private var showHiddenBrandItems = false

    private var hiddenSelectedCount: Int {
        let currentFilters = filters
        let visibleIds = computeFilteredRecipes(using: currentFilters).map(\.id)
        return selectedIds.subtracting(visibleIds).count
    }

    private var selectedRecipes: [Recipe] {
        store.state.recipes.filter { selectedIds.contains($0.id) }
    }

    private var batchAllNew: Bool {
        !selectedRecipes.isEmpty && selectedRecipes.allSatisfy(\.isCurrentlyNew)
    }

    private var batchAllFavorite: Bool {
        !selectedRecipes.isEmpty && selectedRecipes.allSatisfy(\.favorite)
    }

    private func exitBatchMode() {
        isBatchMode = false
        selectedIds.removeAll()
        showBatchMoveSheet = false
        showBatchDeleteConfirm = false
    }

    private func toggleSelection(_ id: String) {
        selectedIds.toggleMembership(id)
    }

    private var filters: [String] {
        let hidden: Set<String> = ["全部", "收藏", "仅看收藏", "上新", "饮品上新"]
        let usedCategories = Set(
            store.state.recipes
                .map { $0.category.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
        )
        var list = ["全部"]
        if store.state.recipes.contains(where: \.favorite) { list.append("收藏") }
        if store.state.recipes.contains(where: \.isCurrentlyNew) { list.append("上新") }
        var seen = Set(list)
        for raw in store.state.settings.recipeCategories {
            let cat = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cat.isEmpty, !hidden.contains(cat), usedCategories.contains(cat), !seen.contains(cat) else { continue }
            list.append(cat)
            seen.insert(cat)
        }
        // 兜底：若配方实际带有未登记在 recipeCategories 中的分类，也显示在分类栏避免被隐藏
        for r in store.state.recipes {
            let cat = r.category.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cat.isEmpty, !hidden.contains(cat), !seen.contains(cat) else { continue }
            list.append(cat)
            seen.insert(cat)
        }
        return list
    }

    /// 无搜索词时被本店隐藏过滤掉的总部配方数（底部提示行计数，与 Web 一致）
    private var hiddenBrandRecipeCount: Int {
        guard searchText.trimmingCharacters(in: .whitespaces).isEmpty else { return 0 }
        var count = 0
        for r in store.state.recipes where !r.isStoreOrigin && store.isBrandRecipeHidden(r.id) {
            count += 1
        }
        return count
    }

    private func computeFilteredRecipes(using activeFilters: [String]) -> [Recipe] {
        let q = searchText.trimmingCharacters(in: .whitespaces).lowercased()
        let isSearching = !q.isEmpty
        let effectiveFilter = activeFilters.contains(selectedFilter) ? selectedFilter : "全部"
        return store.state.recipes.filter { r in
            if !isSearching {
                if !r.isStoreOrigin && store.isBrandRecipeHidden(r.id) { return false }
                if effectiveFilter == "收藏" { return r.favorite }
                if effectiveFilter == "上新" { return r.isCurrentlyNew }
                if effectiveFilter != "全部" && r.category.trimmingCharacters(in: .whitespacesAndNewlines) != effectiveFilter { return false }
                return true
            }
            return r.name.lowercased().contains(q)
                || r.category.lowercased().contains(q)
                || r.size.lowercased().contains(q)
                || r.ingredients.lowercased().contains(q)
                || r.steps.lowercased().contains(q)
                || r.variants.contains {
                    $0.size.lowercased().contains(q)
                        || $0.ingredients.lowercased().contains(q)
                        || $0.steps.lowercased().contains(q)
                }
        }
    }

    private func reconcileRecipeSelection() {
        let idSet = Set(store.state.recipes.map(\.id))
        if let exp = expandedId, !idSet.contains(exp) {
            expandedId = nil
        }
        guard isBatchMode else { return }
        if idSet.isEmpty {
            exitBatchMode()
        } else {
            selectedIds.formIntersection(idSet)
        }
    }

    var body: some View {
        let currentFilters = filters
        let currentFiltered = computeFilteredRecipes(using: currentFilters)
        let visibleIds = currentFiltered.map(\.id)
        let hiddenSelCount = selectedIds.subtracting(visibleIds).count
        let allSelected = !visibleIds.isEmpty && visibleIds.allSatisfy { selectedIds.contains($0) }

        return NavigationStack {
            ScrollViewReader { scrollProxy in
            List {
                // 顶部分类胶囊栏（在顶部时展开显示，上滑后收起为导航栏左侧 [ = ] 按钮）
                if searchText.trimmingCharacters(in: .whitespaces).isEmpty && !currentFilters.isEmpty {
                    Section {
                        FilterBarView(options: currentFilters, selection: $selectedFilter)
                            .listRowBackground(Color.clear)
                            .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                    }
                    .id("recipe-top-filter")
                }

                // 配方列表
                if currentFiltered.isEmpty {
                    Section {
                        ContentUnavailableView(
                            store.state.recipes.isEmpty ? "还没有配方" : "没有匹配的配方",
                            systemImage: "cup.and.saucer",
                            description: Text(store.state.recipes.isEmpty ? "点击右上角「+」开始添加第一杯配方" : "换个关键词或分类试试")
                        )
                        .listRowBackground(Color.clear)
                    }
                } else {
                    ForEach(currentFiltered) { recipe in
                        Section {
                            recipeHeaderRow(recipe)
                                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                    if !isBatchMode && (recipe.isStoreOrigin ? store.canWriteStoreRecipes : store.canWriteBrandRecipes) {
                                        Button(role: .destructive) {
                                            pendingDeleteRecipe = recipe
                                        } label: {
                                            Label("删除", systemImage: "trash")
                                        }
                                        Button {
                                            editorTarget = .edit(recipe)
                                        } label: {
                                            Label("编辑", systemImage: "pencil")
                                        }
                                        .tint(AppTheme.brand(for: scheme))
                                    }
                                }
                                .swipeActions(edge: .leading, allowsFullSwipe: true) {
                                    if !store.isCloudReadOnly && !isBatchMode {
                                        Button {
                                            store.toggleFavorite(recipe.id)
                                        } label: {
                                            Label(
                                                recipe.favorite ? "取消收藏" : "收藏",
                                                systemImage: recipe.favorite ? "heart.slash" : "heart"
                                            )
                                        }
                                        .tint(.pink)
                                    }
                                }
                                .contextMenu {
                                    if !store.isCloudReadOnly && !isBatchMode {
                                        Button {
                                            withAnimation(AppMotion.spring(response: 0.28, dampingFraction: 0.85, reduceMotion: reduceMotion)) {
                                                expandedId = nil
                                                isBatchMode = true
                                                selectedIds.insert(recipe.id)
                                            }
                                            batchHapticTick += 1
                                        } label: {
                                            Label("选择", systemImage: "checkmark.circle")
                                        }

                                        if recipe.isStoreOrigin ? store.canWriteStoreRecipes : store.canWriteBrandRecipes {
                                            Divider()

                                            Button {
                                                editorTarget = .edit(recipe)
                                            } label: {
                                                Label("编辑配方", systemImage: "pencil")
                                            }
                                        }

                                        if store.canHideBrandRecipes && !recipe.isStoreOrigin {
                                            let isHidden = store.isBrandRecipeHidden(recipe.id)
                                            Button {
                                                store.setBrandRecipeHidden(recipe.id, hidden: !isHidden)
                                                if !isHidden && expandedId == recipe.id { expandedId = nil }
                                            } label: {
                                                Label(isHidden ? "恢复显示" : "本店隐藏", systemImage: isHidden ? "eye" : "eye.slash")
                                            }
                                        }

                                        Button {
                                            store.toggleFavorite(recipe.id)
                                        } label: {
                                            Label(
                                                recipe.favorite ? "取消收藏" : "收藏",
                                                systemImage: recipe.favorite ? "heart.slash" : "heart"
                                            )
                                        }

                                        Button {
                                            store.batchSetRecipesNew(ids: [recipe.id], isNew: !recipe.isCurrentlyNew)
                                        } label: {
                                            Label(
                                                recipe.isCurrentlyNew ? "取消上新" : "标为上新",
                                                systemImage: recipe.isCurrentlyNew ? "sparkles.slash" : "sparkles"
                                            )
                                        }

                                        if recipe.isStoreOrigin ? store.canWriteStoreRecipes : store.canWriteBrandRecipes {
                                            Divider()

                                            Button(role: .destructive) {
                                                pendingDeleteRecipe = recipe
                                            } label: {
                                                Label("删除", systemImage: "trash")
                                            }
                                        }
                                    }
                                }
                                .adaptiveRowBackground(!store.state.settings.customBg.isEmpty)

                            if !isBatchMode && expandedId == recipe.id {
                                recipeDetailRow(recipe)
                                    .adaptiveRowBackground(!store.state.settings.customBg.isEmpty)
                            }
                        }
                    }
                }
                if hiddenBrandRecipeCount > 0 {
                    Section {
                        Button {
                            showHiddenBrandItems = true
                        } label: {
                            Text("已隐藏 \(hiddenBrandRecipeCount) 款总部配方，点击查看并恢复显示")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity)
                                .multilineTextAlignment(.center)
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(Color.clear)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .listSectionSpacing(10)
            .contentMargins(.top, 4, for: .scrollContent)
            .customBackgroundIfNeeded(!store.state.settings.customBg.isEmpty)
            .sheet(isPresented: $showHiddenBrandItems) {
                HiddenBrandItemsSheet()
                    .glassSheetStyle()
                    .tint(AppTheme.brand(for: scheme))
            }
            .searchableBatchToolbar(
                isBatchMode: isBatchMode,
                selectedCount: selectedIds.count,
                hiddenSelectedCount: hiddenSelCount,
                allVisibleSelected: allSelected,
                hasVisibleItems: !visibleIds.isEmpty,
                searchPrompt: "搜索饮品、原料...",
                searchText: $searchText,
                onToggleSelectAll: {
                    if allSelected {
                        for id in visibleIds { selectedIds.remove(id) }
                    } else {
                        selectedIds.formUnion(visibleIds)
                    }
                },
                onCancelBatch: { exitBatchMode() },
                leading: {
                    let activeFilter = currentFilters.contains(selectedFilter) ? selectedFilter : "全部"
                    ToolbarItem(placement: .topBarLeading) {
                        Menu {
                            ForEach(currentFilters, id: \.self) { option in
                                Button {
                                    selectedFilter = option
                                    withAnimation(AppMotion.spring(response: 0.28, dampingFraction: 0.88, reduceMotion: reduceMotion)) {
                                        scrollProxy.scrollTo("recipe-top-filter", anchor: .top)
                                    }
                                } label: {
                                    if activeFilter == option {
                                        Label(option, systemImage: "checkmark")
                                    } else {
                                        Text(option)
                                    }
                                }
                            }
                        } label: {
                            Image(systemName: activeFilter == "全部" ? "equal" : "equal.circle.fill")
                                .foregroundStyle(activeFilter == "全部" ? Color.primary : AppTheme.brand(for: scheme))
                        }
                        .accessibilityLabel("筛选分类，当前\(activeFilter)")
                    }
                }
            ) {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        showPrep = true
                    } label: {
                        Text("备料")
                            .font(.subheadline.weight(.semibold))
                    }
                    .accessibilityLabel("备料")

                    if !store.isCloudReadOnly {
                        Button {
                            createKind = .recipe
                            sharedCreateTitle = ""
                            editorTarget = .create
                        } label: {
                            Label("新增配方", systemImage: "plus")
                        }
                        .accessibilityLabel("新增配方")
                    }
                }
            }
            .batchBottomToolbar(
                isActive: isBatchMode,
                hideTabBar: isBatchMode,
                items: {
                    let selectedBrandRecipes = selectedRecipes.filter { !$0.isStoreOrigin }
                    let allSelectedBrandHidden = !selectedBrandRecipes.isEmpty && selectedBrandRecipes.allSatisfy { store.isBrandRecipeHidden($0.id) }
                    var items: [BatchActionItem] = [
                        BatchActionItem(
                            id: "move",
                            title: "移动",
                            isDisabled: selectedIds.isEmpty
                        ) {
                            showBatchMoveSheet = true
                        },
                        BatchActionItem(
                            id: "new",
                            title: batchAllNew ? "取消上新" : "上新",
                            isDisabled: selectedIds.isEmpty
                        ) {
                            store.batchSetRecipesNew(ids: selectedIds, isNew: !batchAllNew)
                            exitBatchMode()
                        },
                        BatchActionItem(
                            id: "fav",
                            title: batchAllFavorite ? "取消收藏" : "收藏",
                            isDisabled: selectedIds.isEmpty
                        ) {
                            store.batchSetRecipesFavorite(ids: selectedIds, favorite: !batchAllFavorite)
                            exitBatchMode()
                        }
                    ]
                    if store.canHideBrandRecipes {
                        items.append(
                            BatchActionItem(
                                id: "hide",
                                title: allSelectedBrandHidden ? "恢复" : "隐藏",
                                isDisabled: selectedBrandRecipes.isEmpty
                            ) {
                                store.batchSetRecipesHidden(ids: selectedIds, hidden: !allSelectedBrandHidden)
                                exitBatchMode()
                            }
                        )
                    }
                    items.append(
                        BatchActionItem(
                            id: "delete",
                            title: "删除",
                            isDestructive: true,
                            isDisabled: selectedIds.isEmpty
                        ) {
                            showBatchDeleteConfirm = true
                        }
                    )
                    return items
                }()
            )
            .sheet(isPresented: $showPrep) {
                PrepSheetWrapper()
                    .environmentObject(store)
                    .tint(AppTheme.brand(for: scheme))
            }
            }
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: batchHapticTick)
        .sheet(item: $editorTarget) { target in
            Group {
                if target.existing == nil && createKind == .prep {
                    PrepEditorSheet(
                        existing: nil,
                        categories: store.state.settings.prepCategories,
                        createKind: $createKind,
                        sharedTitle: $sharedCreateTitle
                    ) { saved in
                        store.upsertSop(saved)
                    } onDelete: { id in
                        store.deleteSop(id)
                    }
                } else {
                    RecipeEditorSheet(
                        existing: target.existing,
                        categories: store.state.settings.recipeCategories,
                        createKind: target.existing == nil ? $createKind : nil,
                        sharedTitle: target.existing == nil ? $sharedCreateTitle : nil
                    ) { saved in
                        store.upsertRecipe(saved)
                    } onDelete: { id in
                        store.deleteRecipe(id)
                    }
                }
            }
            .glassSheetStyle()
            .tint(AppTheme.brand(for: scheme))
        }
        .sheet(isPresented: Binding(
            get: { historyRecipeId != nil },
            set: { if !$0 { historyRecipeId = nil } }
        )) {
            if let rid = historyRecipeId,
               let liveRecipe = store.state.recipes.first(where: { $0.id == rid }) {
                RecipeHistorySheet(recipe: liveRecipe) { revId in
                    store.restoreRecipeRevision(recipeId: liveRecipe.id, revisionId: revId)
                }
                .glassSheetStyle()
                .tint(AppTheme.brand(for: scheme))
            }
        }
        .alert(
            "删除配方",
            isPresented: Binding(
                get: { pendingDeleteRecipe != nil },
                set: { if !$0 { pendingDeleteRecipe = nil } }
            ),
            presenting: pendingDeleteRecipe
        ) { recipe in
            Button("取消", role: .cancel) {
                pendingDeleteRecipe = nil
            }
            Button("删除", role: .destructive) {
                store.deleteRecipe(recipe.id)
                if expandedId == recipe.id { expandedId = nil }
                pendingDeleteRecipe = nil
            }
        } message: { recipe in
            Text("确定删除「\(recipe.name)」吗？删除后将无法恢复。")
        }
        .sheet(isPresented: $showBatchMoveSheet) {
            BatchMoveCategorySheet(
                title: "移动配方分类",
                selectedCount: selectedIds.count,
                categories: store.state.settings.recipeCategories
            ) { targetCat in
                store.batchMoveRecipes(ids: selectedIds, to: targetCat)
                exitBatchMode()
            }
            .presentationDetents([.medium, .large])
            .glassSheetStyle()
            .tint(AppTheme.brand(for: scheme))
        }
        .alert("批量删除配方", isPresented: $showBatchDeleteConfirm) {
            Button("取消", role: .cancel) {}
            Button("删除(\(selectedIds.count))", role: .destructive) {
                store.batchDeleteRecipes(ids: selectedIds)
                exitBatchMode()
            }
        } message: {
            Text(hiddenSelectedCount > 0
                 ? "确定删除选中的 \(selectedIds.count) 个配方吗？（其中 \(hiddenSelectedCount) 项不在当前筛选结果中）删除后将无法恢复。"
                 : "确定删除选中的 \(selectedIds.count) 个配方吗？删除后将无法恢复。")
        }
        .onDisappear {
            if isBatchMode { exitBatchMode() }
        }
        .onChange(of: store.isCloudReadOnly) { _, ro in
            if ro && isBatchMode { exitBatchMode() }
        }
        .onChange(of: store.state.recipes.count) { _, _ in
            reconcileRecipeSelection()
        }
    }

    private func toggleExpand(_ id: String) {
        withAnimation(AppMotion.spring(response: 0.30, dampingFraction: 0.88, reduceMotion: reduceMotion)) {
            expandedId = (expandedId == id) ? nil : id
        }
    }

    private func recipeHeaderBadges(_ recipe: Recipe, showFavorite: Bool = false) -> some View {
        HStack(spacing: 6) {
            CategoryBadge(text: recipe.category)
            if store.isCloudSignedIn && recipe.isStoreOrigin {
                OriginBadge(isStoreOrigin: true)
            }
            if store.isCloudSignedIn && !recipe.isStoreOrigin && store.isBrandRecipeHidden(recipe.id) {
                HiddenBrandBadge()
            }
            if recipe.isCurrentlyNew {
                Text("上新")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(AppTheme.brand(for: scheme))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(AppTheme.brand(for: scheme).opacity(scheme == .dark ? 0.22 : 0.14), in: Capsule())
            }
            if showFavorite && recipe.favorite {
                Image(systemName: "heart.fill")
                    .font(.caption2)
                    .foregroundStyle(.pink)
            }
        }
    }

    private func recipeTitleAndBadges(_ recipe: Recipe, showFavorite: Bool = false) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 6) {
                Text(recipe.name)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                recipeHeaderBadges(recipe, showFavorite: showFavorite)
                Spacer(minLength: 0)
            }
            VStack(alignment: .leading, spacing: 5) {
                Text(recipe.name)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 6) {
                    recipeHeaderBadges(recipe, showFavorite: showFavorite)
                    Spacer(minLength: 0)
                }
            }
        }
    }

    private func recipeHeaderRow(_ recipe: Recipe) -> some View {
        let isExpanded = !isBatchMode && expandedId == recipe.id
        let isSelected = selectedIds.contains(recipe.id)
        let activeSize = store.selectedSizes[recipe.id] ?? recipe.variants.first?.size ?? recipe.size

        return Group {
            if isBatchMode {
                Button {
                    toggleSelection(recipe.id)
                } label: {
                    HStack(alignment: .center, spacing: 8) {
                        BatchCheckCircle(isSelected: isSelected)
                            .padding(.trailing, 2)

                        VStack(alignment: .leading, spacing: 6) {
                            recipeTitleAndBadges(recipe, showFavorite: true)

                            if !recipe.variants.isEmpty {
                                Text(recipe.variants.map(\.size).joined(separator: " · "))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .center, spacing: 2) {
                        Button {
                            toggleExpand(recipe.id)
                        } label: {
                            recipeTitleAndBadges(recipe)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        Button {
                            guard store.guardCloudWritable("修改收藏") else { return }
                            store.toggleFavorite(recipe.id)
                        } label: {
                            Image(systemName: recipe.favorite ? "heart.fill" : "heart")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(recipe.favorite ? .pink : .secondary)
                                .frame(minWidth: 34, minHeight: 34)
                                .contentShape(Rectangle().inset(by: -6))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(recipe.favorite ? "取消收藏\(recipe.name)" : "收藏\(recipe.name)")

                        Button {
                            toggleExpand(recipe.id)
                        } label: {
                            Image(systemName: "chevron.down")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                                .rotationEffect(.degrees(isExpanded ? 180 : 0))
                                .frame(minWidth: 30, minHeight: 34)
                                .contentShape(Rectangle().inset(by: -7))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(isExpanded ? "收起详情" : "展开详情")
                    }

                    if !recipe.variants.isEmpty {
                        PillSelectorView(
                            label: "规格",
                            options: recipe.variants.map(\.size),
                            selection: Binding(
                                get: { activeSize },
                                set: { newSize in
                                    store.selectedSizes[recipe.id] = newSize
                                    if expandedId != recipe.id {
                                        toggleExpand(recipe.id)
                                    }
                                }
                            )
                        )
                    }
                }
            }
        }
        .accessibilityAction(named: "多选") {
            guard !store.isCloudReadOnly && !isBatchMode else { return }
            withAnimation(AppMotion.spring(response: 0.28, dampingFraction: 0.85, reduceMotion: reduceMotion)) {
                expandedId = nil
                isBatchMode = true
                selectedIds.insert(recipe.id)
            }
        }
        .padding(.vertical, 4)
    }

    private func recipeDetailRow(_ recipe: Recipe) -> some View {
        let activeSize = store.selectedSizes[recipe.id] ?? recipe.variants.first?.size ?? recipe.size
        let activeVariant = recipe.variants.first(where: { $0.size == activeSize }) ?? recipe.variants.first
        let ingredients = activeVariant?.ingredients ?? recipe.ingredients
        let steps = activeVariant?.steps ?? recipe.steps

        return VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 10) {
                    Label("原料配比（\(activeSize)）", systemImage: "leaf.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                    if ingredients.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text("暂未填写")
                            .font(.body)
                            .foregroundStyle(.tertiary)
                    } else {
                        StructuredRecipeIngredientsView(rawText: ingredients)
                    }
                }

                VStack(alignment: .leading, spacing: 10) {
                    Label("制作步骤", systemImage: "list.number")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                    if steps.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text("暂未填写")
                            .font(.body)
                            .foregroundStyle(.tertiary)
                    } else {
                        StructuredRecipeStepsView(rawText: steps, customTags: store.state.settings.stepSnippets)
                    }
                }
                .padding(.top, 4)

                HStack(spacing: 8) {
                    let revCount = recipe.revisions?.count ?? 0
                    Button {
                        historyRecipeId = recipe.id
                    } label: {
                        Label(
                            revCount > 0 ? "v\(recipe.currentVersion) · 历史 (\(revCount))" : "v\(recipe.currentVersion) · 历史",
                            systemImage: "clock.arrow.circlepath"
                        )
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .softActionPill()
                    }
                    .buttonStyle(.plain)
                    Spacer()
                }
                .padding(.top, 4)
        }
        .padding(.vertical, 4)
    }
}


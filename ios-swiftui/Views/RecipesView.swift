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

/// 总部/本店来源徽标（与 Web originBadge 对齐，仅云端登录时展示）
struct OriginBadge: View {
    @Environment(\.colorScheme) private var scheme
    let isStoreOrigin: Bool
    var body: some View {
        let tint: Color = isStoreOrigin ? .green : .blue
        Text(isStoreOrigin ? "本店自建" : "总部")
            .font(.caption2.weight(.semibold))
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .foregroundStyle(tint)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(tint.opacity(scheme == .dark ? 0.22 : 0.14), in: Capsule())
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
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        NavigationStack {
            List {
                if store.hiddenBrandRecipes.isEmpty && store.hiddenBrandSopDocs.isEmpty {
                    Section {
                        ContentUnavailableView(
                            "没有已隐藏的总部条目",
                            systemImage: "eye",
                            description: Text("在本店隐藏的总部配方与备料会出现在这里，可随时恢复显示")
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
                }
                if !store.hiddenBrandRecipes.isEmpty || !store.hiddenBrandSopDocs.isEmpty {
                    Section {
                        Button("全部恢复显示") {
                            store.restoreAllHiddenBrandItems()
                        }
                        .font(.body.weight(.semibold))
                        .foregroundStyle(AppTheme.brand(for: scheme))
                        .frame(maxWidth: .infinity)
                        .disabled(!store.canHideBrandRecipes && !store.canHideBrandSop)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("已隐藏的总部条目")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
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
    @State private var isPrepBatchMode = false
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
        if selectedIds.contains(id) {
            selectedIds.remove(id)
        } else {
            selectedIds.insert(id)
        }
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
        guard searchText.trimmingCharacters(in: .whitespaces).isEmpty,
              store.isCloudSignedIn, !store.canWriteBrandRecipes else { return 0 }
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
                if store.isCloudSignedIn && !store.canWriteBrandRecipes
                    && !r.isStoreOrigin && store.isBrandRecipeHidden(r.id) { return false }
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
            List {
                // 分类筛选栏
                Section {
                    FilterBarView(options: currentFilters, selection: $selectedFilter)
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                    .listRowBackground(Color.clear)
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
                searchPrompt: "搜索饮品、原料或步骤...",
                searchText: $searchText,
                onToggleSelectAll: {
                    if allSelected {
                        for id in visibleIds { selectedIds.remove(id) }
                    } else {
                        selectedIds.formUnion(visibleIds)
                    }
                },
                onCancelBatch: { exitBatchMode() }
            ) {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("备料") {
                        showPrep = true
                    }
                }
                if !store.isCloudReadOnly {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            createKind = .recipe
                            sharedCreateTitle = ""
                            editorTarget = .create
                        } label: {
                            Label("新增配方", systemImage: "plus")
                        }
                    }
                }
            }
            .batchBottomToolbar(
                isActive: isBatchMode,
                hideTabBar: isBatchMode || (showPrep && isPrepBatchMode),
                items: [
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
                    },
                    BatchActionItem(
                        id: "delete",
                        title: "删除",
                        isDestructive: true,
                        isDisabled: selectedIds.isEmpty
                    ) {
                        showBatchDeleteConfirm = true
                    }
                ]
            )
            .navigationDestination(isPresented: $showPrep) {
                PrepView { active in
                    isPrepBatchMode = active
                }
                .hideTabBarWhenPushed()
            }
            .onChange(of: showPrep) { _, visible in
                if !visible {
                    isPrepBatchMode = false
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
            if store.isCloudSignedIn {
                OriginBadge(isStoreOrigin: recipe.isStoreOrigin)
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
                    if store.canHideBrandRecipes && !recipe.isStoreOrigin {
                        let isHidden = store.isBrandRecipeHidden(recipe.id)
                        Button {
                            store.setBrandRecipeHidden(recipe.id, hidden: !isHidden)
                            if !isHidden && expandedId == recipe.id { expandedId = nil }
                        } label: {
                            Label(isHidden ? "恢复显示" : "本店隐藏", systemImage: isHidden ? "eye" : "eye.slash")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .softActionPill()
                        }
                        .buttonStyle(.plain)
                    }
                    if recipe.isStoreOrigin ? store.canWriteStoreRecipes : store.canWriteBrandRecipes {
                        Button {
                            editorTarget = .edit(recipe)
                        } label: {
                            Label("编辑配方", systemImage: "pencil")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(AppTheme.brand(for: scheme))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .softActionPill()
                        }
                        .buttonStyle(.plain)
                        Button {
                            pendingDeleteRecipe = recipe
                        } label: {
                            Label("删除配方", systemImage: "trash")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Color.red)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .softActionPill()
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.top, 4)
        }
        .padding(.vertical, 4)
    }
}

struct RecipeEditorSheet: View {
    @EnvironmentObject private var store: ShopStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    let existing: Recipe?
    let categories: [String]
    var createKind: Binding<FormulaCreateKind>? = nil
    var sharedTitle: Binding<String>? = nil
    let onSave: (Recipe) -> Void
    let onDelete: (String) -> Void

    private let presetSizes = ["中杯", "大杯", "霸王杯"]

    @State private var name: String
    @State private var category: String
    @State private var favorite: Bool
    @State private var isNew: Bool
    @State private var newUntil: String
    @State private var variants: [CupVariant]
    @State private var activeVariantIndex = 0
    @State private var customSizeName = ""
    @State private var showAddCustomSize = false
    @State private var newSnippetName = ""
    @State private var snippetAlertTarget: SnippetTarget?
    @State private var editingSnippet: SnippetEditTarget?
    @State private var editingSnippetText = ""
    @State private var pendingDeleteSnippet: SnippetEditTarget?
    @State private var showSaveVersionAlert = false
    @State private var newVersionNote = ""
    @State private var duplicateRecipeAlert: Recipe?
    @State private var pendingRemoveVariantIndex: Int?
    @FocusState private var focusedField: EditorFocus?

    private enum EditorFocus: Hashable {
        case name, variantName, ingredients, steps
    }

    private enum SnippetTarget {
        case ingredient, step
    }

    private struct SnippetEditTarget {
        let tag: String
        let isIngredient: Bool
    }

    private var isDirty: Bool {
        if let existing {
            let origVariants = existing.variants.isEmpty
                ? [CupVariant(size: existing.size, ingredients: existing.ingredients, steps: existing.steps)]
                : existing.variants
            let origIsNew = existing.isNew == true && ((existing.newUntil ?? "").isEmpty || String((existing.newUntil ?? "").prefix(10)) >= DateHelper.offsetDate(0))
            return name != existing.name
                || category != existing.category
                || favorite != existing.favorite
                || isNew != origIsNew
                || variants != origVariants
        }
        return !name.trimmingCharacters(in: .whitespaces).isEmpty
            || variants.contains { !$0.ingredients.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !$0.steps.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    // 与 Web 必填对齐：名称、各杯型名与配比必填，首杯型步骤必填（其余杯型留空沿用首杯型）
    private var isFormValid: Bool {
        guard !name.trimmingCharacters(in: .whitespaces).isEmpty else { return false }
        guard !variants.isEmpty else { return false }
        guard variants.allSatisfy({
            !$0.size.trimmingCharacters(in: .whitespaces).isEmpty
                && !$0.ingredients.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }) else { return false }
        return !variants[0].steps.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var displayCategories: [String] {
        if let existing, !existing.category.isEmpty, !categories.contains(existing.category) {
            return [existing.category] + categories
        }
        return categories.isEmpty ? ["奶茶系列"] : categories
    }

    init(
        existing: Recipe?,
        categories: [String],
        createKind: Binding<FormulaCreateKind>? = nil,
        sharedTitle: Binding<String>? = nil,
        onSave: @escaping (Recipe) -> Void,
        onDelete: @escaping (String) -> Void
    ) {
        self.existing = existing
        self.categories = categories
        self.createKind = createKind
        self.sharedTitle = sharedTitle
        self.onSave = onSave
        self.onDelete = onDelete

        if let r = existing {
            let initialCats = categories.isEmpty ? [r.category] : categories
            let today = DateHelper.offsetDate(0)
            let storedUntil = (r.newUntil ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let activeNew = r.isNew == true && (storedUntil.isEmpty || String(storedUntil.prefix(10)) >= today)
            _name = State(initialValue: r.name)
            _category = State(initialValue: initialCats.contains(r.category) ? r.category : r.category)
            _favorite = State(initialValue: r.favorite)
            _isNew = State(initialValue: activeNew)
            _newUntil = State(initialValue: activeNew ? (storedUntil.isEmpty ? DateHelper.offsetDate(30) : String(storedUntil.prefix(10))) : "")
            _variants = State(
                initialValue: r.variants.isEmpty
                    ? [CupVariant(size: r.size, ingredients: r.ingredients, steps: r.steps)]
                    : r.variants
            )
        } else {
            _name = State(initialValue: sharedTitle?.wrappedValue ?? "")
            _category = State(initialValue: categories.first ?? "奶茶系列")
            _favorite = State(initialValue: false)
            _isNew = State(initialValue: true)
            _newUntil = State(initialValue: DateHelper.offsetDate(30))
            _variants = State(initialValue: [CupVariant(size: "中杯", ingredients: "", steps: "")])
        }
    }

    var body: some View {
        GlassEditorSheet(
            title: existing == nil ? "新增配方" : "编辑配方",
            saveLabel: existing == nil ? "保存" : "保存修改",
            saveDisabled: !isFormValid,
            isDirty: isDirty,
            deleteTitle: existing != nil ? "删除配方" : nil,
            deleteConfirmTitle: "确认删除配方？",
            deleteMessage: "删除后将无法撤销，建议先备份数据。",
            onSave: save,
            onDelete: existing.map { r in { onDelete(r.id) } },
            dismissKeyboardAction: { focusedField = nil }
        ) {
            if existing == nil, let kindBinding = createKind {
                Section {
                    Picker("新增类型", selection: kindBinding) {
                        ForEach(FormulaCreateKind.allCases) { kind in
                            Text(kind.rawValue).tag(kind)
                        }
                    }
                    .pickerStyle(.segmented)
                }
                .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                .listRowBackground(Color.clear)
            }
            basicInfoSection
            variantSection
                .glassSheetRowBackground()
            if variants.indices.contains(activeVariantIndex) {
                ingredientsSection(at: activeVariantIndex)
                stepsSection(at: activeVariantIndex)
            }
            if existing != nil {
                versionSection
            }
        }
        .alert(
            "移除杯型",
            isPresented: Binding(
                get: { pendingRemoveVariantIndex != nil },
                set: { if !$0 { pendingRemoveVariantIndex = nil } }
            )
        ) {
            Button("取消", role: .cancel) {
                pendingRemoveVariantIndex = nil
            }
            Button("移除", role: .destructive) {
                if let idx = pendingRemoveVariantIndex {
                    removeVariant(at: idx)
                }
                pendingRemoveVariantIndex = nil
            }
        } message: {
            let size = pendingRemoveVariantIndex.flatMap { variants.indices.contains($0) ? variants[$0].size : nil } ?? ""
            Text("确定移除杯型「\(size)」吗？该杯型的配比与步骤将一并删除。")
        }
        .alert("保存为新版本", isPresented: $showSaveVersionAlert) {
            TextField("修改备注（选填，如：冰糖减 5ml）", text: $newVersionNote)
            Button("保存新版本") {
                let recipe = buildRecipe()
                if let dup = store.findRecipeByName(recipe.name, excludingId: existing?.id) {
                    store.showToast("已存在同名配方「\(dup.name)」，请换个名称", isError: true)
                    return
                }
                store.saveRecipeNewVersion(recipe, note: newVersionNote)
                newVersionNote = ""
                dismiss()
            }
            Button("取消", role: .cancel) {
                newVersionNote = ""
            }
        } message: {
            Text("将先把当前已保存的 v\(existing?.currentVersion ?? 1) 存入历史，再写入新内容为 v\((existing?.currentVersion ?? 1) + 1)。")
        }
        .alert(
            "已存在同名配方",
            isPresented: Binding(
                get: { duplicateRecipeAlert != nil },
                set: { if !$0 { duplicateRecipeAlert = nil } }
            ),
            presenting: duplicateRecipeAlert
        ) { dup in
            Button("更新为新版本") {
                var next = buildRecipe()
                next.id = dup.id
                next.name = dup.name
                next.favorite = dup.favorite || next.favorite
                next.version = dup.version
                next.revisions = dup.revisions
                store.saveRecipeNewVersion(next, note: "同名新增覆盖前自动备份")
                duplicateRecipeAlert = nil
                dismiss()
            }
            Button("取消", role: .cancel) {
                duplicateRecipeAlert = nil
            }
        } message: { dup in
            Text("配方库中已有「\(dup.name)」（当前 v\(dup.currentVersion)），是否更新为新版本 v\(dup.currentVersion + 1)？旧版本将自动存入历史配方。")
        }
        .alert("新增自定义杯型", isPresented: $showAddCustomSize) {
            TextField("如：分享桶 1.5L", text: $customSizeName)
            Button("添加") {
                addVariant(customSizeName)
                customSizeName = ""
            }
            Button("取消", role: .cancel) {
                customSizeName = ""
            }
        } message: {
            Text("输入杯型名称后点击添加，将自动复制当前配比。")
        }
        .alert(
            snippetAlertTarget == .ingredient ? "新增原料配比标签" : "新增制作步骤标签",
            isPresented: Binding(
                get: { snippetAlertTarget != nil },
                set: { if !$0 { snippetAlertTarget = nil } }
            )
        ) {
            TextField("如：少冰版", text: $newSnippetName)
            Button("添加") {
                if let target = snippetAlertTarget {
                    store.addSnippet(newSnippetName, isIngredient: target == .ingredient)
                }
                newSnippetName = ""
                snippetAlertTarget = nil
            }
            Button("取消", role: .cancel) {
                newSnippetName = ""
                snippetAlertTarget = nil
            }
        } message: {
            Text("自动在末尾补全冒号，长按任意标签可修改或删除。")
        }
        .alert(
            "修改标签「\(editingSnippet?.tag ?? "")」",
            isPresented: Binding(
                get: { editingSnippet != nil },
                set: { if !$0 { editingSnippet = nil } }
            )
        ) {
            TextField("输入新标签名称", text: $editingSnippetText)
            Button("保存") {
                if let target = editingSnippet {
                    store.renameSnippet(from: target.tag, to: editingSnippetText, isIngredient: target.isIngredient)
                }
                editingSnippetText = ""
                editingSnippet = nil
            }
            Button("取消", role: .cancel) {
                editingSnippetText = ""
                editingSnippet = nil
            }
        } message: {
            Text("保存后将自动在末尾补全冒号。")
        }
        .alert(
            "删除标签",
            isPresented: Binding(
                get: { pendingDeleteSnippet != nil },
                set: { if !$0 { pendingDeleteSnippet = nil } }
            ),
            presenting: pendingDeleteSnippet
        ) { target in
            Button("取消", role: .cancel) {
                pendingDeleteSnippet = nil
            }
            Button("删除", role: .destructive) {
                store.removeSnippet(target.tag, isIngredient: target.isIngredient)
                pendingDeleteSnippet = nil
            }
        } message: { target in
            Text("确定删除标签「\(target.tag)」吗？删除后仅移除快捷标签，不影响已保存配方中的内容。")
        }
    }

    private var currentVersionNumber: Int {
        existing?.currentVersion ?? 1
    }

    private var saveNewVersionLabel: String {
        "保存为新版本（当前 v\(currentVersionNumber) → v\(currentVersionNumber + 1)）"
    }

    private var basicInfoSection: some View {
        Section("基本信息") {
            TextField("饮品名称 *", text: $name)
                .focused($focusedField, equals: .name)
                .onChange(of: name) { _, newValue in
                    if existing == nil {
                        sharedTitle?.wrappedValue = newValue
                    }
                }
            Picker("分类", selection: $category) {
                ForEach(displayCategories, id: \.self) { cat in
                    Text(cat).tag(cat)
                }
            }
            Toggle("标为收藏", isOn: $favorite)
            Toggle(isOn: Binding(
                get: { isNew },
                set: { next in
                    isNew = next
                    newUntil = next ? DateHelper.offsetDate(30) : ""
                }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("标为上新")
                    Text(isNew && !newUntil.isEmpty ? "展示至 \(newUntil)" : "默认展示 30 天")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .glassSheetRowBackground()
    }

    private func snippetChip(tag: String, isIngredient: Bool) -> some View {
        Button {
            appendSnippet(tag, toIngredients: isIngredient)
        } label: {
            Text("+ \(tag)")
                .font(.caption.weight(.semibold))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .foregroundStyle(AppTheme.brand(for: scheme))
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .softActionPill(tint: AppTheme.brand(for: scheme))
        }
        .buttonStyle(.plain)
        .contextMenu {
            Section("标签「\(tag)」") {
                Button {
                    editingSnippetText = tag.trimmingCharacters(in: CharacterSet(charactersIn: "：:"))
                    editingSnippet = SnippetEditTarget(tag: tag, isIngredient: isIngredient)
                } label: {
                    Label("修改「\(tag)」", systemImage: "pencil")
                }
                Button(role: .destructive) {
                    pendingDeleteSnippet = SnippetEditTarget(tag: tag, isIngredient: isIngredient)
                } label: {
                    Label("删除「\(tag)」", systemImage: "trash")
                }
            }
        }
    }

    private func addSnippetButton(target: SnippetTarget, label: String) -> some View {
        Button {
            newSnippetName = ""
            snippetAlertTarget = target
        } label: {
            Image(systemName: "plus")
                .font(.caption.weight(.bold))
                .foregroundStyle(AppTheme.brand(for: scheme))
                .frame(width: 28, height: 28)
                .softActionPill(tint: AppTheme.brand(for: scheme), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func ingredientsSection(at index: Int) -> some View {
        let sizeTitle = variants[index].size
        let tags = store.state.settings.ingredientSnippets
        return Section("【\(sizeTitle)】原料配比") {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(tags, id: \.self) { tag in
                        snippetChip(tag: tag, isIngredient: true)
                    }
                    addSnippetButton(target: .ingredient, label: "添加原料配比标签")
                }
                .padding(.vertical, 2)
            }

            ZStack(alignment: .topLeading) {
                if variants[index].ingredients.isEmpty {
                    Text("例如：\n冰沙版：\n冰糖：45ml\n茉莉：100ml\n加料：桑甚原浆 60ml")
                        .font(.body)
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 12)
                        .allowsHitTesting(false)
                }
                TextEditor(text: $variants[index].ingredients)
                    .font(.body)
                    .focused($focusedField, equals: .ingredients)
                    .scrollContentBackground(.hidden)
                    .padding(6)
                    .frame(minHeight: 132)
            }
            .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .glassSheetRowBackground()
    }

    private func stepsSection(at index: Int) -> some View {
        let sizeTitle = variants[index].size
        let tags = store.state.settings.stepSnippets
        return Section("【\(sizeTitle)】制作步骤（留空沿用首杯型）") {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(tags, id: \.self) { tag in
                        snippetChip(tag: tag, isIngredient: false)
                    }
                    addSnippetButton(target: .step, label: "添加制作步骤标签")
                }
                .padding(.vertical, 2)
            }

            ZStack(alignment: .topLeading) {
                if variants[index].steps.isEmpty {
                    Text("例如：\n冰饮：纸杯中加料→摇杯加冰糖、茶汤→加冰块摇匀\n去冰：…\n注：可提前备料冷藏")
                        .font(.body)
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 12)
                        .allowsHitTesting(false)
                }
                TextEditor(text: $variants[index].steps)
                    .font(.body)
                    .focused($focusedField, equals: .steps)
                    .scrollContentBackground(.hidden)
                    .padding(6)
                    .frame(minHeight: 132)
            }
            .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .glassSheetRowBackground()
    }

    @ViewBuilder
    private var versionSection: some View {
        Section("版本管理") {
            Button {
                newVersionNote = ""
                showSaveVersionAlert = true
            } label: {
                Label(saveNewVersionLabel, systemImage: "clock.badge.plus")
            }
            .disabled(!isFormValid)
        }
        .glassSheetRowBackground()
    }

    private func hasVariantSize(_ size: String) -> Bool {
        variants.contains { $0.size == size }
    }

    @ViewBuilder
    private var variantSection: some View {
        Section("杯型规格") {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(variants.indices, id: \.self) { idx in
                        variantTabButton(at: idx)
                    }
                }
                .padding(.vertical, 2)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(presetSizes, id: \.self) { preset in
                        presetSizeButton(preset)
                    }

                    Button {
                        customSizeName = ""
                        showAddCustomSize = true
                    } label: {
                        Image(systemName: "plus")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(AppTheme.brand(for: scheme))
                            .frame(width: 28, height: 28)
                            .softActionPill(tint: AppTheme.brand(for: scheme), in: Circle())
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("添加自定义杯型")
                }
                .padding(.vertical, 2)
            }

            if variants.indices.contains(activeVariantIndex) {
                HStack {
                    Text("当前规格名")
                        .foregroundStyle(.secondary)
                    TextField("杯型名称（如 中杯）", text: $variants[activeVariantIndex].size)
                        .multilineTextAlignment(.trailing)
                        .focused($focusedField, equals: .variantName)
                    if variants.count > 1 {
                        Button(role: .destructive) {
                            requestRemoveVariant(at: activeVariantIndex)
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.plain)
                        .padding(.leading, 6)
                    }
                }
            }
        }
    }

    private func requestRemoveVariant(at idx: Int) {
        guard variants.indices.contains(idx) else { return }
        let v = variants[idx]
        let hasContent = !v.ingredients.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !v.steps.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if hasContent {
            pendingRemoveVariantIndex = idx
        } else {
            removeVariant(at: idx)
        }
    }

    private func removeVariant(at idx: Int) {
        guard variants.indices.contains(idx), variants.count > 1 else { return }
        variants.remove(at: idx)
        activeVariantIndex = min(activeVariantIndex, variants.count - 1)
    }

    private func variantTabButton(at idx: Int) -> some View {
        let isActive = activeVariantIndex == idx
        let title = variants[idx].size.isEmpty ? "未命名" : variants[idx].size
        return Button {
            activeVariantIndex = idx
        } label: {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .foregroundStyle(isActive ? AppTheme.onBrand(for: scheme) : .primary)
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background {
                    if isActive {
                        Capsule().fill(AppTheme.brand(for: scheme))
                    }
                }
                .modifier(ConditionalGlassPill(enabled: !isActive))
        }
        .buttonStyle(.plain)
    }

    private func presetSizeButton(_ preset: String) -> some View {
        let exists = hasVariantSize(preset)
        let fgColor: Color = exists ? Color.secondary : AppTheme.brand(for: scheme)
        return Button {
            addVariant(preset)
        } label: {
            Text("+ \(preset)")
                .font(.caption.weight(.semibold))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .foregroundStyle(fgColor)
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .softActionPill(tint: exists ? nil : AppTheme.brand(for: scheme))
                .opacity(exists ? 0.55 : 1)
        }
        .buttonStyle(.plain)
        .disabled(exists)
    }

    private func appendSnippet(_ tag: String, toIngredients: Bool) {
        guard variants.indices.contains(activeVariantIndex) else { return }
        if toIngredients {
            let current = variants[activeVariantIndex].ingredients
            variants[activeVariantIndex].ingredients = current.isEmpty ? "\(tag)\n" : (current.hasSuffix("\n") ? "\(current)\n\(tag)\n" : "\(current)\n\n\(tag)\n")
            focusedField = .ingredients
        } else {
            let current = variants[activeVariantIndex].steps
            variants[activeVariantIndex].steps = current.isEmpty ? "\(tag)" : (current.hasSuffix("\n") ? "\(current)\(tag)" : "\(current)\n\(tag)")
            focusedField = .steps
        }
    }

    private func addVariant(_ rawName: String) {
        let s = rawName.trimmingCharacters(in: .whitespaces)
        guard !s.isEmpty, !variants.contains(where: { $0.size == s }) else { return }
        let ref = variants.last ?? CupVariant(size: "中杯", ingredients: "", steps: "")
        variants.append(CupVariant(size: s, ingredients: ref.ingredients, steps: ref.steps))
        activeVariantIndex = variants.count - 1
    }

    private func buildRecipe() -> Recipe {
        let baseSteps = (variants.first?.steps ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanedVariants = variants
            .map { v in
                let trimmedSteps = v.steps.trimmingCharacters(in: .whitespacesAndNewlines)
                return CupVariant(
                    size: v.size.trimmingCharacters(in: .whitespaces),
                    ingredients: v.ingredients.trimmingCharacters(in: .whitespacesAndNewlines),
                    steps: trimmedSteps.isEmpty ? baseSteps : trimmedSteps
                )
            }
            .filter { !$0.size.isEmpty }
        let finalVariants = cleanedVariants.isEmpty
            ? [CupVariant(size: "中杯", ingredients: "", steps: "")]
            : cleanedVariants
        let primary = finalVariants[0]
        let resolvedNewUntil: String?
        if isNew {
            let today = DateHelper.offsetDate(0)
            let trimmed = newUntil.trimmingCharacters(in: .whitespacesAndNewlines)
            resolvedNewUntil = (!trimmed.isEmpty && String(trimmed.prefix(10)) >= today)
                ? String(trimmed.prefix(10))
                : DateHelper.offsetDate(30)
        } else {
            resolvedNewUntil = nil
        }
        return Recipe(
            id: existing?.id ?? "r_\(UUID().uuidString.prefix(8))",
            name: name.trimmingCharacters(in: .whitespaces),
            category: category,
            size: primary.size,
            favorite: favorite,
            isNew: isNew,
            newUntil: resolvedNewUntil,
            ingredients: primary.ingredients,
            steps: primary.steps,
            variants: finalVariants,
            version: existing?.version,
            revisions: existing?.revisions
        )
    }

    private func save() {
        let draft = buildRecipe()
        if let existing {
            if let dup = store.findRecipeByName(draft.name, excludingId: existing.id) {
                store.showToast("已存在同名配方「\(dup.name)」，请换个名称", isError: true)
                return
            }
            onSave(draft)
            dismiss()
            return
        }
        if let dup = store.findRecipeByName(draft.name) {
            if store.isSameRecipeContent(dup, draft) {
                store.showToast("配方库中已存在完全相同的「\(dup.name)」，无需重复添加")
                return
            }
            duplicateRecipeAlert = dup
            return
        }
        onSave(draft)
        dismiss()
    }
}

private struct RecipeHistorySheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    let recipe: Recipe
    let onRestore: (String) -> Void

    @State private var pendingRestore: RecipeRevision?

    private var revisions: [RecipeRevision] {
        recipe.revisions ?? []
    }

    var body: some View {
        HistoryRecordSheet(
            title: "版本历史",
            sectionTitle: "历史快照（共 \(revisions.count) 条）",
            items: revisions,
            emptyTitle: "暂无历史版本",
            emptySystemImage: "clock",
            emptyDescription: "在「编辑配方」底部点击「保存为新版本」即可留档。",
            header: {
                Section("当前版本") {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                Text("v\(recipe.currentVersion)")
                                    .font(.headline.weight(.bold))
                                Text("使用中")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(AppTheme.brand(for: scheme))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 2)
                                    .background(AppTheme.brand(for: scheme).opacity(0.14), in: Capsule())
                            }
                            Text("\(recipe.name) · \(recipe.category)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text("\(recipe.variants.count) 种杯型")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 2)
                }
                .glassSheetRowBackground()
            },
            rowSummary: { rev in
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text("v\(rev.version)")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.primary)
                        Text(rev.source == "restore" ? "回滚备份" : (rev.source == "import" ? "导入更新" : (rev.source == "ai" ? "AI 录入" : "手动保存")))
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color(.tertiarySystemFill), in: Capsule())
                    }
                    if !rev.note.isEmpty {
                        Text(rev.note)
                            .font(.callout)
                            .foregroundStyle(.primary)
                    }
                    Text(rev.savedAt)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            },
            detail: { rev in
                let previewVars = rev.variants.isEmpty
                    ? [CupVariant(size: rev.size, ingredients: rev.ingredients, steps: rev.steps)]
                    : rev.variants
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(previewVars) { v in
                        VStack(alignment: .leading, spacing: 4) {
                            Text("【\(v.size)】原料配比")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Text(v.ingredients.isEmpty ? "暂未填写" : v.ingredients)
                                .font(.callout)
                                .foregroundStyle(.primary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(8)
                                .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            if !v.steps.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                Text("【\(v.size)】制作步骤")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .padding(.top, 2)
                                Text(v.steps)
                                    .font(.callout)
                                    .foregroundStyle(.primary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(8)
                                    .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                        }
                    }

                    HStack {
                        Spacer()
                        Button {
                            pendingRestore = rev
                        } label: {
                            Label("恢复此版本", systemImage: "arrow.uturn.backward")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(AppTheme.brand(for: scheme))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .softActionPill(tint: AppTheme.brand(for: scheme))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.top, 4)
                }
            }
        )
        .confirmationDialog(
            "确认恢复到 v\(pendingRestore?.version ?? 1)？",
            isPresented: Binding(
                get: { pendingRestore != nil },
                set: { if !$0 { pendingRestore = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("恢复此版本") {
                if let rev = pendingRestore {
                    onRestore(rev.id)
                }
                pendingRestore = nil
                dismiss()
            }
            Button("取消", role: .cancel) {
                pendingRestore = nil
            }
        } message: {
            Text("当前版本会先自动备份到历史记录，不会丢失。")
        }
    }
}


// MARK: - 配方内容智能分组与可读排版（零数据结构改动，直接解析多版本与步骤）

private enum RecipeBlockStyle {
    case slush    // 冰沙 / 冰饮 / 冷饮
    case noIce    // 去冰 / 常温
    case hot      // 热饮 / 温热
    case note     // 备注 / 提示
    case neutral

    var tint: Color {
        switch self {
        case .slush: return .cyan
        case .noIce: return .blue
        case .hot: return .orange
        case .note: return .yellow
        case .neutral: return .secondary
        }
    }

    var icon: String {
        switch self {
        case .slush: return "snowflake"
        case .noIce: return "drop.fill"
        case .hot: return "flame.fill"
        case .note: return "info.circle.fill"
        case .neutral: return "tag.fill"
        }
    }

    static func classify(_ title: String) -> RecipeBlockStyle {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.hasPrefix("注") || t.hasPrefix("备注") || t.hasPrefix("提示") || t.hasPrefix("小贴士") {
            return .note
        }
        if t.contains("去冰") || t.contains("少冰") || t.contains("常温") {
            return .noIce
        }
        if t.contains("冰沙") || t.contains("冰饮") || t.contains("冷") || t.contains("正常冰") {
            return .slush
        }
        if t.contains("热") || t.contains("温") {
            return .hot
        }
        return .neutral
    }
}

private struct ParsedBlock {
    let title: String?
    let style: RecipeBlockStyle
    let lines: [String]
}

private func parseRecipeBlocks(_ raw: String) -> [ParsedBlock] {
    let normalized = raw
        .replacingOccurrences(of: "\r\n", with: "\n")
        .replacingOccurrences(of: "\r", with: "\n")
    let rawGroups = normalized
        .components(separatedBy: "\n\n")
        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        .filter { !$0.isEmpty }

    return rawGroups.map { group in
        let lines = group
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard let first = lines.first else {
            return ParsedBlock(title: nil, style: .neutral, lines: [])
        }
        if (first.hasSuffix("：") || first.hasSuffix(":")) && lines.count > 1 {
            let cleanTitle = String(first.dropLast()).trimmingCharacters(in: .whitespaces)
            return ParsedBlock(
                title: cleanTitle,
                style: RecipeBlockStyle.classify(cleanTitle),
                lines: Array(lines.dropFirst())
            )
        }
        if let split = splitKeyValue(first) {
            let style = RecipeBlockStyle.classify(split.key)
            if style != .neutral && lines.count == 1 {
                return ParsedBlock(title: split.key, style: style, lines: [split.value])
            }
        }
        return ParsedBlock(title: nil, style: .neutral, lines: lines)
    }
}

private func splitKeyValue(_ line: String) -> (key: String, value: String)? {
    if let range = line.range(of: "：") {
        let k = String(line[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
        let v = String(line[range.upperBound...]).trimmingCharacters(in: .whitespaces)
        if !k.isEmpty && !v.isEmpty && k.count <= 8 {
            return (k, v)
        }
    }
    if let range = line.range(of: ":") {
        let k = String(line[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
        let v = String(line[range.upperBound...]).trimmingCharacters(in: .whitespaces)
        if !k.isEmpty && !v.isEmpty && k.count <= 8 {
            return (k, v)
        }
    }
    return nil
}

private struct StructuredRecipeIngredientsView: View {
    @Environment(\.colorScheme) private var scheme
    let rawText: String

    private func sectionHeaderInfo(for line: String) -> (title: String, style: RecipeBlockStyle)? {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasSuffix("：") || trimmed.hasSuffix(":") else { return nil }
        let title = String(trimmed.dropLast()).trimmingCharacters(in: .whitespaces)
        guard !title.isEmpty, title.count <= 8 else { return nil }
        let style = RecipeBlockStyle.classify(title)
        guard style != .neutral else { return nil }
        return (title, style)
    }

    var body: some View {
        let blocks = parseRecipeBlocks(rawText)
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                VStack(alignment: .leading, spacing: 8) {
                    if let title = block.title {
                        HStack(spacing: 5) {
                            Image(systemName: block.style.icon)
                                .font(.caption.weight(.semibold))
                            Text(title)
                                .font(.subheadline.weight(.bold))
                        }
                        .foregroundStyle(block.style == .neutral ? AppTheme.brand(for: scheme) : block.style.tint)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(
                            (block.style == .neutral ? AppTheme.brand(for: scheme) : block.style.tint).opacity(scheme == .dark ? 0.22 : 0.14),
                            in: Capsule()
                        )
                    }

                    VStack(alignment: .leading, spacing: 7) {
                        ForEach(Array(block.lines.enumerated()), id: \.offset) { idx, line in
                            if let header = sectionHeaderInfo(for: line) {
                                HStack(spacing: 5) {
                                    Image(systemName: header.style.icon)
                                        .font(.caption.weight(.semibold))
                                    Text(header.title)
                                        .font(.subheadline.weight(.bold))
                                }
                                .foregroundStyle(header.style.tint)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(
                                    header.style.tint.opacity(scheme == .dark ? 0.22 : 0.14),
                                    in: Capsule()
                                )
                                .padding(.top, idx > 0 ? 6 : 0)
                            } else if line.hasPrefix("（") || line.hasPrefix("(") {
                                HStack(alignment: .top, spacing: 6) {
                                    Image(systemName: "lightbulb.fill")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .padding(.top, 3)
                                    Text(line)
                                        .font(.callout)
                                        .foregroundStyle(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                .padding(.top, 2)
                            } else if let kv = splitKeyValue(line) {
                                HStack(alignment: .firstTextBaseline, spacing: 10) {
                                    Text(kv.key)
                                        .font(.callout.weight(.medium))
                                        .foregroundStyle(.secondary)
                                        .frame(minWidth: 52, alignment: .leading)
                                    Text(kv.value)
                                        .font(.body.weight(.medium))
                                        .foregroundStyle(.primary)
                                        .fixedSize(horizontal: false, vertical: true)
                                    Spacer(minLength: 0)
                                }
                            } else {
                                Text(line)
                                    .font(.body)
                                    .foregroundStyle(.primary)
                                    .lineSpacing(4)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    (block.style == .neutral ? Color(.tertiarySystemFill) : block.style.tint.opacity(scheme == .dark ? 0.12 : 0.08)),
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                )
            }
        }
    }
}

private struct StructuredRecipeStepsView: View {
    @Environment(\.colorScheme) private var scheme
    let rawText: String
    var customTags: [String] = []

    private let keywordRules: [(String, Color)] = [
        ("冷饮版", .cyan),
        ("冷饮", .cyan),
        ("冰沙版", .cyan),
        ("冰沙", .cyan),
        ("冰心", .cyan),
        ("冰饮版", .cyan),
        ("冰饮", .cyan),
        ("去冰版", .blue),
        ("去冰", .blue),
        ("少冰版", .teal),
        ("少冰", .teal),
        ("常温版", .teal),
        ("常温", .teal),
        ("热饮版", .orange),
        ("热饮", .orange),
        ("温热", .orange),
        ("冰糖", .pink),
        ("糖度", .pink),
        ("甜度", .pink),
        ("茶汤", .teal),
        ("茶底", .teal),
        ("奶底", .teal),
        ("基底", .teal),
        ("加料", .purple),
        ("配料", .purple),
        ("餐具", .green),
        ("冰", .cyan),
        ("热", .orange),
        ("小贴士", .yellow),
        ("注意", .yellow),
        ("备注", .yellow),
        ("提示", .yellow),
        ("注：", .yellow),
        ("注:", .yellow)
    ]

    var body: some View {
        let blocks = parseRecipeBlocks(rawText)
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                let isNote = block.style == .note
                let accentColor = block.style == .neutral ? AppTheme.brand(for: scheme) : (isNote ? .orange : block.style.tint)

                VStack(alignment: .leading, spacing: 8) {
                    if let title = block.title {
                        HStack(spacing: 5) {
                            Image(systemName: block.style.icon)
                                .font(.caption.weight(.semibold))
                            Text(title)
                                .font(.subheadline.weight(.bold))
                        }
                        .foregroundStyle(accentColor)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(
                            accentColor.opacity(scheme == .dark ? 0.22 : 0.14),
                            in: Capsule()
                        )
                    }

                    ForEach(Array(block.lines.enumerated()), id: \.offset) { idx, line in
                        if idx > 0 && isVariantLineStart(line) {
                            Divider()
                                .opacity(0.45)
                                .padding(.vertical, 2)
                        }
                        Text(highlightedLine(line))
                            .font(.body)
                            .lineSpacing(5)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    (isNote ? Color.orange.opacity(scheme == .dark ? 0.16 : 0.10) : (block.style == .neutral ? Color(.tertiarySystemFill) : block.style.tint.opacity(scheme == .dark ? 0.12 : 0.08))),
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                )
            }
        }
    }

    private var effectiveRules: [(String, Color)] {
        let builtInSet = Set(keywordRules.map { $0.0.trimmingCharacters(in: CharacterSet(charactersIn: "：:")) })
        var extra: [(String, Color)] = []
        var seen = builtInSet
        let accent = AppTheme.brand(for: scheme)
        for raw in customTags {
            let kw = raw.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "：:"))
            guard !kw.isEmpty, !seen.contains(kw) else { continue }
            seen.insert(kw)
            extra.append((kw, accent))
        }
        extra.sort { $0.0.count > $1.0.count }
        return keywordRules + extra
    }

    private func isVariantLineStart(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        return effectiveRules.contains { rule in
            let kw = rule.0
            if kw.hasSuffix("：") || kw.hasSuffix(":") {
                return trimmed.hasPrefix(kw)
            }
            return trimmed.hasPrefix("\(kw)：") || trimmed.hasPrefix("\(kw):")
        }
    }

    private func highlightedLine(_ line: String) -> AttributedString {
        var attributed = AttributedString(line)
        attributed.foregroundColor = .primary

        let trimmed = line.trimmingCharacters(in: .whitespaces)
        for (keyword, color) in effectiveRules {
            let cleanKeyword = keyword.trimmingCharacters(in: CharacterSet(charactersIn: "：:"))
            let matchedPrefix: String?
            if trimmed.hasPrefix("\(cleanKeyword)：") || trimmed.hasPrefix("\(cleanKeyword):") {
                matchedPrefix = cleanKeyword
            } else {
                matchedPrefix = nil
            }
            if let prefix = matchedPrefix,
               let range = attributed.range(of: prefix) {
                attributed[range].foregroundColor = color
                attributed[range].font = .body.weight(.bold)
                break
            }
        }
        return attributed
    }
}

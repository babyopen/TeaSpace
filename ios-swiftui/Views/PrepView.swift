import SwiftUI

private enum PrepEditorTarget: Identifiable {
    case create
    case edit(SopDoc)

    var id: String {
        switch self {
        case .create: return "create"
        case .edit(let d): return "edit-\(d.id)"
        }
    }

    var existing: SopDoc? {
        switch self {
        case .create: return nil
        case .edit(let d): return d
        }
    }
}

struct PrepView: View {
    @EnvironmentObject private var store: ShopStore
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var onBatchModeChange: ((Bool) -> Void)? = nil

    @State private var searchText = ""
    @State private var selectedFilter = "全部"
    @State private var expandedId: String?
    @State private var editorTarget: PrepEditorTarget?
    @State private var createKind: FormulaCreateKind = .prep
    @State private var sharedCreateTitle = ""
    @State private var pendingDeleteDoc: SopDoc?
    @State private var historyDocId: String?
    @State private var isBatchMode = false
    @State private var selectedIds: Set<String> = []
    @State private var showBatchMoveSheet = false
    @State private var showBatchDeleteConfirm = false
    @State private var batchHapticTick = 0
    @State private var showHiddenBrandItems = false
    @State private var hasLoadedCache = false
    @State private var cachedFilters: [String] = ["全部"]
    @State private var cachedFilteredDocs: [SopDoc] = []
    @State private var cachedVisibleIds: [String] = []
    @State private var cachedHiddenBrandSopCount = 0

    private var hiddenSelectedCount: Int {
        selectedIds.subtracting(cachedVisibleIds).count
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

    private func computeFilters() -> [String] {
        let usedCategories = Set(
            store.state.sopDocs
                .map { $0.category.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
        )
        var list = ["全部"]
        var seen = Set(list)
        for raw in store.state.settings.prepCategories {
            let cat = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cat.isEmpty, usedCategories.contains(cat), !seen.contains(cat) else { continue }
            list.append(cat)
            seen.insert(cat)
        }
        // 兜底：若备料实际带有未登记在 prepCategories 中的分类，也显示在分类栏避免被隐藏
        for doc in store.state.sopDocs {
            let cat = doc.category.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cat.isEmpty, !seen.contains(cat) else { continue }
            list.append(cat)
            seen.insert(cat)
        }
        return list
    }

    /// 无搜索词时被本店隐藏过滤掉的总部备料数（底部提示行计数，与 Web 一致）
    private func computeHiddenBrandSopCount() -> Int {
        guard searchText.trimmingCharacters(in: .whitespaces).isEmpty,
              store.isCloudSignedIn, !store.canWriteBrandSop else { return 0 }
        var count = 0
        for d in store.state.sopDocs where !d.isStoreOrigin && store.isBrandSopHidden(d.id) {
            count += 1
        }
        return count
    }

    private func computeFilteredDocs(using activeFilters: [String]) -> [SopDoc] {
        let q = searchText.trimmingCharacters(in: .whitespaces).lowercased()
        let isSearching = !q.isEmpty
        let effectiveFilter = activeFilters.contains(selectedFilter) ? selectedFilter : "全部"
        return store.state.sopDocs.filter { doc in
            if !isSearching {
                if store.isCloudSignedIn && !store.canWriteBrandSop
                    && !doc.isStoreOrigin && store.isBrandSopHidden(doc.id) { return false }
                if effectiveFilter != "全部" && doc.category.trimmingCharacters(in: .whitespacesAndNewlines) != effectiveFilter { return false }
                return true
            }
            return doc.title.lowercased().contains(q)
                || doc.category.lowercased().contains(q)
                || doc.summary.lowercased().contains(q)
                || doc.content.lowercased().contains(q)
                || doc.storage.lowercased().contains(q)
                || doc.shelfLife.lowercased().contains(q)
                || doc.vessel.lowercased().contains(q)
                || doc.utensils.lowercased().contains(q)
                || doc.yieldInfo.lowercased().contains(q)
                || doc.tips.lowercased().contains(q)
                || doc.variants.contains {
                    $0.size.lowercased().contains(q)
                        || $0.ingredients.lowercased().contains(q)
                        || $0.yieldInfo.lowercased().contains(q)
                }
        }
    }

    private func recomputeCache() {
        let nextFilters = computeFilters()
        let nextFiltered = computeFilteredDocs(using: nextFilters)
        cachedFilters = nextFilters
        cachedFilteredDocs = nextFiltered
        cachedVisibleIds = nextFiltered.map(\.id)
        cachedHiddenBrandSopCount = computeHiddenBrandSopCount()
        hasLoadedCache = true
    }

    var body: some View {
        let currentFilters = hasLoadedCache ? cachedFilters : computeFilters()
        let currentFiltered = hasLoadedCache ? cachedFilteredDocs : computeFilteredDocs(using: currentFilters)
        let visibleIds = hasLoadedCache ? cachedVisibleIds : currentFiltered.map(\.id)
        let hiddenSelCount = selectedIds.subtracting(visibleIds).count
        let allSelected = !visibleIds.isEmpty && visibleIds.allSatisfy { selectedIds.contains($0) }
        let hiddenBrandSopCount = hasLoadedCache ? cachedHiddenBrandSopCount : computeHiddenBrandSopCount()

        return List {
            Section {
                FilterBarView(options: currentFilters, selection: $selectedFilter)
                .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                .listRowBackground(Color.clear)
            }

            if currentFiltered.isEmpty {
                Section {
                    ContentUnavailableView(
                        "暂无匹配的备料标准",
                        systemImage: "list.clipboard",
                        description: Text("点击右上角「+」添加新的备料标准")
                    )
                    .listRowBackground(Color.clear)
                }
            } else {
                ForEach(currentFiltered) { doc in
                    Section {
                        prepHeaderRow(doc)
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                if !isBatchMode && (doc.isStoreOrigin ? store.canWriteStoreSop : store.canWriteBrandSop) {
                                    Button(role: .destructive) {
                                        pendingDeleteDoc = doc
                                    } label: {
                                        Label("删除", systemImage: "trash")
                                    }
                                    Button {
                                        editorTarget = .edit(doc)
                                    } label: {
                                        Label("编辑", systemImage: "pencil")
                                    }
                                    .tint(AppTheme.brand(for: scheme))
                                }
                            }
                            .contextMenu {
                                if !store.isCloudReadOnly && !isBatchMode {
                                    Button {
                                        withAnimation(AppMotion.spring(response: 0.28, dampingFraction: 0.85, reduceMotion: reduceMotion)) {
                                            expandedId = nil
                                            isBatchMode = true
                                            selectedIds.insert(doc.id)
                                        }
                                        batchHapticTick += 1
                                    } label: {
                                        Label("选择", systemImage: "checkmark.circle")
                                    }

                                    if doc.isStoreOrigin ? store.canWriteStoreSop : store.canWriteBrandSop {
                                        Divider()

                                        Button {
                                            editorTarget = .edit(doc)
                                        } label: {
                                            Label("编辑备料", systemImage: "pencil")
                                        }

                                        Divider()

                                        Button(role: .destructive) {
                                            pendingDeleteDoc = doc
                                        } label: {
                                            Label("删除", systemImage: "trash")
                                        }
                                    }
                                }
                            }
                            .insetGroupedRow()

                        if !isBatchMode && expandedId == doc.id {
                            prepDetailRow(doc)
                                .insetGroupedRow()
                        }
                    }
                }
            }
            if hiddenBrandSopCount > 0 {
                Section {
                    Button {
                        showHiddenBrandItems = true
                    } label: {
                        Text("已隐藏 \(hiddenBrandSopCount) 条总部备料，点击查看并恢复显示")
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
        .insetGroupedSheetList()
        .contentMargins(.top, 4, for: .scrollContent)
        .background(InsetSheetLayout.sheetBackground.ignoresSafeArea())
        .sheet(isPresented: $showHiddenBrandItems) {
            HiddenBrandItemsSheet()
                .glassSheetStyle()
                .tint(AppTheme.brand(for: scheme))
        }
        .navigationBarBackButtonHidden(isBatchMode)
        .searchableBatchToolbar(
            isBatchMode: isBatchMode,
            selectedCount: selectedIds.count,
            hiddenSelectedCount: hiddenSelCount,
            allVisibleSelected: allSelected,
            hasVisibleItems: !visibleIds.isEmpty,
            searchPrompt: "搜索备料名称或步骤...",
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
            if !store.isCloudReadOnly {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        createKind = .prep
                        sharedCreateTitle = ""
                        editorTarget = .create
                    } label: {
                        Label("新增备料", systemImage: "plus")
                    }
                }
            }
        }
        .batchBottomToolbar(isActive: isBatchMode, items: [
            BatchActionItem(
                id: "move",
                title: "移动",
                isDisabled: selectedIds.isEmpty
            ) {
                showBatchMoveSheet = true
            },
            BatchActionItem(
                id: "delete",
                title: "删除",
                isDestructive: true,
                isDisabled: selectedIds.isEmpty
            ) {
                showBatchDeleteConfirm = true
            }
        ])
        .sensoryFeedback(.impact(weight: .medium), trigger: batchHapticTick)
        .sheet(item: $editorTarget) { target in
            Group {
                if target.existing == nil && createKind == .recipe {
                    RecipeEditorSheet(
                        existing: nil,
                        categories: store.state.settings.recipeCategories,
                        createKind: $createKind,
                        sharedTitle: $sharedCreateTitle
                    ) { saved in
                        store.upsertRecipe(saved)
                    } onDelete: { id in
                        store.deleteRecipe(id)
                    }
                } else {
                    PrepEditorSheet(
                        existing: target.existing,
                        categories: store.state.settings.prepCategories,
                        createKind: target.existing == nil ? $createKind : nil,
                        sharedTitle: target.existing == nil ? $sharedCreateTitle : nil
                    ) { saved in
                        store.upsertSop(saved)
                    } onDelete: { id in
                        store.deleteSop(id)
                    }
                }
            }
            .glassSheetStyle()
            .tint(AppTheme.brand(for: scheme))
        }
        .sheet(isPresented: Binding(
            get: { historyDocId != nil },
            set: { if !$0 { historyDocId = nil } }
        )) {
            if let did = historyDocId,
               let liveDoc = store.state.sopDocs.first(where: { $0.id == did }) {
                PrepHistorySheet(doc: liveDoc) { revId in
                    store.restoreSopRevision(docId: liveDoc.id, revisionId: revId)
                }
                .glassSheetStyle()
                .tint(AppTheme.brand(for: scheme))
            }
        }
        .alert(
            "删除备料",
            isPresented: Binding(
                get: { pendingDeleteDoc != nil },
                set: { if !$0 { pendingDeleteDoc = nil } }
            ),
            presenting: pendingDeleteDoc
        ) { doc in
            Button("取消", role: .cancel) {
                pendingDeleteDoc = nil
            }
            Button("删除", role: .destructive) {
                store.deleteSop(doc.id)
                if expandedId == doc.id { expandedId = nil }
                pendingDeleteDoc = nil
            }
        } message: { doc in
            Text("确定删除「\(doc.title)」吗？删除后将无法恢复。")
        }
        .sheet(isPresented: $showBatchMoveSheet) {
            BatchMoveCategorySheet(
                title: "移动备料分类",
                selectedCount: selectedIds.count,
                categories: store.state.settings.prepCategories
            ) { targetCat in
                store.batchMoveSop(ids: selectedIds, to: targetCat)
                exitBatchMode()
            }
            .presentationDetents([.medium, .large])
            .glassSheetStyle()
            .tint(AppTheme.brand(for: scheme))
        }
        .alert("批量删除备料", isPresented: $showBatchDeleteConfirm) {
            Button("取消", role: .cancel) {}
            Button("删除(\(selectedIds.count))", role: .destructive) {
                store.batchDeleteSop(ids: selectedIds)
                exitBatchMode()
            }
        } message: {
            Text(hiddenSelectedCount > 0
                 ? "确定删除选中的 \(selectedIds.count) 项备料吗？（其中 \(hiddenSelectedCount) 项不在当前筛选结果中）删除后将无法恢复。"
                 : "确定删除选中的 \(selectedIds.count) 项备料吗？删除后将无法恢复。")
        }
        .onDisappear {
            if isBatchMode { exitBatchMode() }
            onBatchModeChange?(false)
        }
        .onChange(of: isBatchMode) { _, active in
            onBatchModeChange?(active)
        }
        .onChange(of: store.isCloudReadOnly) { _, ro in
            if ro && isBatchMode { exitBatchMode() }
        }
        .onAppear {
            recomputeCache()
        }
        .onChange(of: searchText) { _, _ in
            recomputeCache()
        }
        .onChange(of: selectedFilter) { _, _ in
            recomputeCache()
        }
        .onChange(of: store.state.sopDocs) { _, _ in
            recomputeCache()
            let idSet = Set(store.state.sopDocs.map(\.id))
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
        .onChange(of: store.state.settings.prepCategories) { _, _ in
            recomputeCache()
        }
        .onChange(of: store.state.settings.hiddenBrandSopIds) { _, _ in
            recomputeCache()
        }
        .onChange(of: store.isCloudSignedIn) { _, _ in
            recomputeCache()
        }
    }

    private func prepHeaderBadges(_ doc: SopDoc) -> some View {
        HStack(spacing: 6) {
            CategoryBadge(text: doc.category)
            if store.isCloudSignedIn {
                OriginBadge(isStoreOrigin: doc.isStoreOrigin)
            }
            if store.isCloudSignedIn && !doc.isStoreOrigin && store.isBrandSopHidden(doc.id) {
                HiddenBrandBadge()
            }
        }
    }

    private func prepTitleAndBadges(_ doc: SopDoc) -> some View {
        HStack(alignment: .center, spacing: 6) {
            Text(doc.title)
                .font(.title3.weight(.bold))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.86)
            prepHeaderBadges(doc)
                .layoutPriority(1)
            Spacer(minLength: 0)
        }
    }

    private func prepHeaderRow(_ doc: SopDoc) -> some View {
        let isExpanded = !isBatchMode && expandedId == doc.id
        let isSelected = selectedIds.contains(doc.id)
        let activePortion = store.selectedPortions[doc.id] ?? doc.variants.first?.size ?? ""

        return Group {
            if isBatchMode {
                Button {
                    toggleSelection(doc.id)
                } label: {
                    HStack(alignment: .center, spacing: 8) {
                        BatchCheckCircle(isSelected: isSelected)
                            .padding(.trailing, 2)

                        VStack(alignment: .leading, spacing: 6) {
                            prepTitleAndBadges(doc)

                            if !doc.storage.isEmpty || !doc.shelfLife.isEmpty {
                                HStack(spacing: 6) {
                                    if !doc.storage.isEmpty {
                                        metaChip(doc.storage, icon: "snowflake")
                                    }
                                    if !doc.shelfLife.isEmpty {
                                        metaChip(doc.shelfLife, icon: "clock")
                                    }
                                }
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
                            toggleExpand(doc.id)
                        } label: {
                            prepTitleAndBadges(doc)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        Button {
                            toggleExpand(doc.id)
                        } label: {
                            Image(systemName: "chevron.down")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                                .rotationEffect(.degrees(isExpanded ? 180 : 0))
                                .frame(minWidth: 34, minHeight: 34)
                                .contentShape(Rectangle().inset(by: -6))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(isExpanded ? "收起详情" : "展开详情")
                    }

                    if !doc.storage.isEmpty || !doc.shelfLife.isEmpty {
                        Button {
                            toggleExpand(doc.id)
                        } label: {
                            HStack(spacing: 6) {
                                if !doc.storage.isEmpty {
                                    metaChip(doc.storage, icon: "snowflake")
                                }
                                if !doc.shelfLife.isEmpty {
                                    metaChip(doc.shelfLife, icon: "clock")
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }

                    if doc.variants.isEmpty && !doc.summary.trimmingCharacters(in: .whitespaces).isEmpty {
                        Button {
                            toggleExpand(doc.id)
                        } label: {
                            Text(doc.summary)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }

                    if !doc.variants.isEmpty {
                        PillSelectorView(
                            label: "份量",
                            options: doc.variants.map(\.size),
                            selection: Binding(
                                get: { activePortion },
                                set: { newSize in
                                    store.selectedPortions[doc.id] = newSize
                                    if expandedId != doc.id {
                                        toggleExpand(doc.id)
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
                selectedIds.insert(doc.id)
            }
        }
        .padding(.vertical, 4)
    }

    private func prepDetailRow(_ doc: SopDoc) -> some View {
        let activePortion = store.selectedPortions[doc.id] ?? doc.variants.first?.size ?? ""
        let activeVariant = doc.variants.first(where: { $0.size == activePortion }) ?? doc.variants.first

        return VStack(alignment: .leading, spacing: 10) {

                if let v = activeVariant {
                    if !v.ingredients.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        prepSection("配比（\(v.size)）", icon: "leaf.fill") {
                            prepKeyValueBox(v.ingredients)
                        }
                    }
                    if !v.yieldInfo.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        prepSection("参考出杯", icon: "cup.and.saucer.fill") {
                            prepKeyValueBox(v.yieldInfo)
                        }
                    }
                } else {
                    if !doc.summary.trimmingCharacters(in: .whitespaces).isEmpty {
                        prepSection("摘要", icon: "text.alignleft") {
                            prepTextBox(doc.summary)
                        }
                    }
                    if !doc.yieldInfo.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        prepSection("参考出杯", icon: "cup.and.saucer.fill") {
                            prepKeyValueBox(doc.yieldInfo)
                        }
                    }
                }

                if !doc.vessel.isEmpty || !doc.utensils.isEmpty {
                    prepSection("器皿与器具", icon: "wrench.and.screwdriver.fill") {
                        prepTextBox([doc.vessel, doc.utensils].filter { !$0.isEmpty }.joined(separator: " · "))
                    }
                }

                if !doc.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    prepSection("操作步骤", icon: "list.number") {
                        prepTextBox(doc.content, lineSpacing: 5)
                    }
                }

                if !doc.tips.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    prepSection("注意事项", icon: "info.circle.fill", accent: .orange) {
                        prepTextBox(doc.tips, lineSpacing: 4, isNote: true)
                    }
                }

                HStack(spacing: 8) {
                    let revCount = doc.revisions?.count ?? 0
                    Button {
                        historyDocId = doc.id
                    } label: {
                        Label(
                            revCount > 0 ? "v\(doc.currentVersion) · 历史 (\(revCount))" : "v\(doc.currentVersion) · 历史",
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
                    if store.canHideBrandSop && !doc.isStoreOrigin {
                        let isHidden = store.isBrandSopHidden(doc.id)
                        Button {
                            store.setBrandSopHidden(doc.id, hidden: !isHidden)
                            if !isHidden && expandedId == doc.id { expandedId = nil }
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
                    if doc.isStoreOrigin ? store.canWriteStoreSop : store.canWriteBrandSop {
                        Button {
                            editorTarget = .edit(doc)
                        } label: {
                            Label("编辑", systemImage: "pencil")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(AppTheme.brand(for: scheme))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .softActionPill()
                        }
                        .buttonStyle(.plain)
                        Button {
                            pendingDeleteDoc = doc
                        } label: {
                            Label("删除", systemImage: "trash")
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

    private func toggleExpand(_ id: String) {
        withAnimation(AppMotion.spring(response: 0.30, dampingFraction: 0.88, reduceMotion: reduceMotion)) {
            expandedId = (expandedId == id) ? nil : id
        }
    }

    private func metaChip(_ text: String, icon: String) -> some View {
        HStack(spacing: 3) {
            Image(systemName: icon)
            Text(text)
                .lineLimit(1)
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(Color(.tertiarySystemFill), in: Capsule())
    }

    private func prepSection<Content: View>(
        _ title: String,
        icon: String,
        accent: Color = .secondary,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: icon)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(accent)
            content()
        }
        .padding(.top, 2)
    }

    private func prepKeyValueBox(_ rawText: String) -> some View {
        let lines = rawText
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        return VStack(alignment: .leading, spacing: 7) {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                if let kv = splitPrepKeyValue(line) {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(kv.key)
                            .font(.callout.weight(.medium))
                            .foregroundStyle(.secondary)
                            .frame(minWidth: 64, alignment: .leading)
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
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func prepTextBox(_ text: String, lineSpacing: CGFloat = 4, isNote: Bool = false) -> some View {
        Text(text.trimmingCharacters(in: .whitespacesAndNewlines))
            .font(.body)
            .foregroundStyle(.primary)
            .lineSpacing(lineSpacing)
            .fixedSize(horizontal: false, vertical: true)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                isNote
                    ? Color.orange.opacity(scheme == .dark ? 0.16 : 0.10)
                    : Color(.tertiarySystemFill),
                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
            )
    }

    private func splitPrepKeyValue(_ line: String) -> (key: String, value: String)? {
        for sep in ["：", ":"] {
            if let range = line.range(of: sep) {
                let k = String(line[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
                let v = String(line[range.upperBound...]).trimmingCharacters(in: .whitespaces)
                if !k.isEmpty && !v.isEmpty && k.count <= 14 {
                    return (k, v)
                }
            }
        }
        return nil
    }
}


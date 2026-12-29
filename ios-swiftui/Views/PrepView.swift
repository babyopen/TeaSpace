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

    private var visibleDocIds: [String] {
        filteredDocs.map(\.id)
    }

    private var hiddenSelectedCount: Int {
        selectedIds.subtracting(visibleDocIds).count
    }

    private var allVisibleSelected: Bool {
        !visibleDocIds.isEmpty && visibleDocIds.allSatisfy { selectedIds.contains($0) }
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

    private var filteredDocs: [SopDoc] {
        let q = searchText.trimmingCharacters(in: .whitespaces).lowercased()
        let isSearching = !q.isEmpty
        let effectiveFilter = filters.contains(selectedFilter) ? selectedFilter : "全部"
        return store.state.sopDocs.filter { doc in
            if !isSearching {
                if effectiveFilter != "全部" && doc.category.trimmingCharacters(in: .whitespacesAndNewlines) != effectiveFilter { return false }
                return true
            }
            return doc.title.lowercased().contains(q)
                || doc.category.lowercased().contains(q)
                || doc.content.lowercased().contains(q)
                || doc.tips.lowercased().contains(q)
                || doc.variants.contains { $0.ingredients.lowercased().contains(q) }
        }
    }

    var body: some View {
        List {
            Section {
                FilterBarView(options: filters, selection: $selectedFilter)
                .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                .listRowBackground(Color.clear)
            }

            if filteredDocs.isEmpty {
                Section {
                    ContentUnavailableView(
                        "暂无匹配的备料标准",
                        systemImage: "list.clipboard",
                        description: Text("点击右上角「+」添加新的备料标准")
                    )
                    .listRowBackground(Color.clear)
                }
            } else {
                ForEach(filteredDocs) { doc in
                    Section {
                        prepHeaderRow(doc)
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                if !store.isCloudReadOnly && !isBatchMode {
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
                                        withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                                            expandedId = nil
                                            isBatchMode = true
                                            selectedIds.insert(doc.id)
                                        }
                                        batchHapticTick += 1
                                    } label: {
                                        Label("选择", systemImage: "checkmark.circle")
                                    }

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
                            .adaptiveRowBackground(!store.state.settings.customBg.isEmpty)

                        if !isBatchMode && expandedId == doc.id {
                            prepDetailRow(doc)
                                .adaptiveRowBackground(!store.state.settings.customBg.isEmpty)
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(10)
        .contentMargins(.top, 4, for: .scrollContent)
        .customBackgroundIfNeeded(!store.state.settings.customBg.isEmpty)
        .navigationBarBackButtonHidden(isBatchMode)
        .searchableBatchToolbar(
            isBatchMode: isBatchMode,
            selectedCount: selectedIds.count,
            hiddenSelectedCount: hiddenSelectedCount,
            allVisibleSelected: allVisibleSelected,
            hasVisibleItems: !visibleDocIds.isEmpty,
            searchPrompt: "搜索备料名称或步骤...",
            searchText: $searchText,
            onToggleSelectAll: {
                if allVisibleSelected {
                    for id in visibleDocIds { selectedIds.remove(id) }
                } else {
                    selectedIds.formUnion(visibleDocIds)
                }
            },
            onCancelBatch: { exitBatchMode() }
        ) {
            if !store.isCloudReadOnly {
                ToolbarItem(placement: .topBarTrailing) {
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
        .onChange(of: store.state.sopDocs.map(\.id)) { _, ids in
            if let exp = expandedId, !ids.contains(exp) {
                expandedId = nil
            }
            guard isBatchMode else { return }
            if ids.isEmpty {
                exitBatchMode()
            } else {
                selectedIds.formIntersection(ids)
            }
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
                            HStack(spacing: 8) {
                                Text(doc.title)
                                    .font(.title3.weight(.bold))
                                    .foregroundStyle(.primary)
                                Text(doc.category)
                                    .font(.caption2.weight(.semibold))
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Color(.tertiarySystemFill), in: Capsule())
                                Spacer(minLength: 0)
                            }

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
                HStack(alignment: .center, spacing: 8) {
                    VStack(alignment: .leading, spacing: 6) {
                        Button {
                            toggleExpand(doc.id)
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(spacing: 8) {
                                    Text(doc.title)
                                        .font(.title3.weight(.bold))
                                        .foregroundStyle(.primary)
                                    Text(doc.category)
                                        .font(.caption2.weight(.semibold))
                                        .lineLimit(1)
                                        .fixedSize(horizontal: true, vertical: false)
                                        .foregroundStyle(.secondary)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(Color(.tertiarySystemFill), in: Capsule())
                                    Spacer(minLength: 0)
                                }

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
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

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

                    Button {
                        toggleExpand(doc.id)
                    } label: {
                        Image(systemName: "chevron.down")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tertiary)
                            .rotationEffect(.degrees(isExpanded ? 180 : 0))
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(isExpanded ? "收起详情" : "展开详情")
                }
            }
        }
        .accessibilityAction(named: "多选") {
            guard !store.isCloudReadOnly && !isBatchMode else { return }
            withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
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
                } else if !doc.yieldInfo.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    prepSection("参考出杯", icon: "cup.and.saucer.fill") {
                        prepKeyValueBox(doc.yieldInfo)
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
                    Spacer()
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
                }
                .padding(.top, 4)
        }
        .padding(.vertical, 4)
    }

    private func toggleExpand(_ id: String) {
        withAnimation(.spring(response: 0.30, dampingFraction: 0.88)) {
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

struct PrepEditorSheet: View {
    @EnvironmentObject private var store: ShopStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    let existing: SopDoc?
    let categories: [String]
    var createKind: Binding<FormulaCreateKind>? = nil
    var sharedTitle: Binding<String>? = nil
    let onSave: (SopDoc) -> Void
    let onDelete: (String) -> Void

    @State private var title: String
    @State private var category: String
    @State private var storage: String
    @State private var shelfLife: String
    @State private var vessel: String
    @State private var utensils: String
    @State private var yieldInfo: String
    @State private var content: String
    @State private var tips: String
    @State private var variants: [PrepVariant]
    @State private var activeVariantIndex = 0
    @State private var newPortionName = ""
    @State private var showAddPortion = false
    @State private var editingPortionIndex: Int?
    @State private var editingPortionName = ""
    @State private var showRenamePortion = false
    @State private var showSaveVersionAlert = false
    @State private var newVersionNote = ""
    @State private var duplicateSopAlert: SopDoc?

    private var isDirty: Bool {
        if let existing {
            return title != existing.title
                || category != existing.category
                || storage != existing.storage
                || shelfLife != existing.shelfLife
                || yieldInfo != existing.yieldInfo
                || content != existing.content
                || tips != existing.tips
                || vessel != existing.vessel
                || utensils != existing.utensils
                || variants != existing.variants
        }
        return !title.trimmingCharacters(in: .whitespaces).isEmpty
            || !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !variants.isEmpty
            || !storage.trimmingCharacters(in: .whitespaces).isEmpty
            || !shelfLife.trimmingCharacters(in: .whitespaces).isEmpty
            || !yieldInfo.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !tips.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var displayCategories: [String] {
        if let existing, !existing.category.isEmpty, !categories.contains(existing.category) {
            return [existing.category] + categories
        }
        return categories.isEmpty ? ShopState.defaultPrepCategories : categories
    }

    init(
        existing: SopDoc?,
        categories: [String],
        createKind: Binding<FormulaCreateKind>? = nil,
        sharedTitle: Binding<String>? = nil,
        onSave: @escaping (SopDoc) -> Void,
        onDelete: @escaping (String) -> Void
    ) {
        self.existing = existing
        self.categories = categories
        self.createKind = createKind
        self.sharedTitle = sharedTitle
        self.onSave = onSave
        self.onDelete = onDelete

        if let d = existing {
            _title = State(initialValue: d.title)
            _category = State(initialValue: categories.contains(d.category) ? d.category : d.category)
            _storage = State(initialValue: d.storage)
            _shelfLife = State(initialValue: d.shelfLife)
            _vessel = State(initialValue: d.vessel)
            _utensils = State(initialValue: d.utensils)
            _yieldInfo = State(initialValue: d.yieldInfo)
            _content = State(initialValue: d.content)
            _tips = State(initialValue: d.tips)
            _variants = State(initialValue: d.variants)
        } else {
            _title = State(initialValue: sharedTitle?.wrappedValue ?? "")
            _category = State(initialValue: categories.first ?? ShopState.defaultPrepCategories[0])
            _storage = State(initialValue: "")
            _shelfLife = State(initialValue: "")
            _vessel = State(initialValue: "")
            _utensils = State(initialValue: "")
            _yieldInfo = State(initialValue: "")
            _content = State(initialValue: "")
            _tips = State(initialValue: "")
            _variants = State(initialValue: [])
        }
    }

    var body: some View {
        GlassEditorSheet(
            title: existing == nil ? "新增备料" : "编辑备料",
            saveLabel: existing == nil ? "保存" : "保存修改",
            saveDisabled: title.trimmingCharacters(in: .whitespaces).isEmpty,
            isDirty: isDirty,
            deleteTitle: existing != nil ? "删除备料" : nil,
            deleteConfirmTitle: "确认删除该备料？",
            onSave: {
                let draft = buildDoc()
                if let existing {
                    if let dup = store.findSopByTitle(draft.title, excludingId: existing.id) {
                        store.showToast("已存在同名备料「\(dup.title)」，请换个名称", isError: true)
                        return
                    }
                    onSave(draft)
                    dismiss()
                    return
                }
                if let dup = store.findSopByTitle(draft.title) {
                    if store.isSameSopContent(dup, draft) {
                        store.showToast("备料库中已存在完全相同的「\(dup.title)」，无需重复添加")
                        return
                    }
                    duplicateSopAlert = dup
                    return
                }
                onSave(draft)
                dismiss()
            },
            onDelete: existing.map { d in { onDelete(d.id) } }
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
            Section("基本信息") {
                TextField("备料标题 *", text: $title)
                    .onChange(of: title) { _, newValue in
                        if existing == nil {
                            sharedTitle?.wrappedValue = newValue
                        }
                    }
                Picker("分类", selection: $category) {
                    ForEach(displayCategories, id: \.self) { cat in
                        Text(cat).tag(cat)
                    }
                }
                TextField("保存方式（如：冷藏保存）", text: $storage)
                TextField("保质期（如：4小时）", text: $shelfLife)
            }
            .glassSheetRowBackground()

            Section {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(variants.indices, id: \.self) { idx in
                            let isActive = activeVariantIndex == idx
                            Menu {
                                Button {
                                    editingPortionIndex = idx
                                    editingPortionName = variants[idx].size
                                    showRenamePortion = true
                                } label: {
                                    Label("修改", systemImage: "pencil")
                                }

                                Divider()

                                Button(role: .destructive) {
                                    removePortion(at: idx)
                                } label: {
                                    Label("移除", systemImage: "trash")
                                }
                                .tint(Color(.systemRed))
                            } label: {
                                Text(variants[idx].size)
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
                                    .conditionalGlassPill(!isActive)
                                    .contentShape(Capsule())
                            } primaryAction: {
                                activeVariantIndex = idx
                            }
                            .buttonStyle(.borderless)
                            .accessibilityAction(named: "修改") {
                                editingPortionIndex = idx
                                editingPortionName = variants[idx].size
                                showRenamePortion = true
                            }
                            .accessibilityAction(named: "移除") {
                                removePortion(at: idx)
                            }
                        }

                        Button {
                            newPortionName = ""
                            showAddPortion = true
                        } label: {
                            Label("添加份量", systemImage: "plus")
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .foregroundStyle(AppTheme.brand(for: scheme))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .softActionPill(tint: AppTheme.brand(for: scheme))
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.borderless)
                    }
                    .padding(.vertical, 2)
                }

                if variants.indices.contains(activeVariantIndex) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("【\(variants[activeVariantIndex].size)】配比明细")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                        TextEditor(text: $variants[activeVariantIndex].ingredients)
                            .font(.body)
                            .scrollContentBackground(.hidden)
                            .padding(6)
                            .frame(minHeight: 88)
                            .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("【\(variants[activeVariantIndex].size)】参考出杯")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                        TextEditor(text: $variants[activeVariantIndex].yieldInfo)
                            .font(.body)
                            .scrollContentBackground(.hidden)
                            .padding(6)
                            .frame(minHeight: 68)
                            .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
            } header: {
                Text("多份量配比（可选）")
            } footer: {
                if !variants.isEmpty {
                    Text("长按份量按钮可修改名称或移除。")
                }
            }
            .glassSheetRowBackground()

            Section("器皿与通用出杯") {
                TextField("器皿（如：保温桶）", text: $vessel)
                TextField("器具（如：电子秤、滤网）", text: $utensils)
                TextField("通用参考出杯", text: $yieldInfo)
            }
            .glassSheetRowBackground()

            Section("制作步骤") {
                TextEditor(text: $content)
                    .frame(minHeight: 100)
            }
            .glassSheetRowBackground()

            Section("注意事项") {
                TextEditor(text: $tips)
                    .frame(minHeight: 68)
            }
            .glassSheetRowBackground()

            if existing != nil {
                Section("版本管理") {
                    Button {
                        newVersionNote = ""
                        showSaveVersionAlert = true
                    } label: {
                        Label("保存为新版本（当前 v\(existing?.currentVersion ?? 1) → v\((existing?.currentVersion ?? 1) + 1)）", systemImage: "clock.badge.plus")
                    }
                    .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                .glassSheetRowBackground()
            }
        }
        .alert("保存为新版本", isPresented: $showSaveVersionAlert) {
            TextField("修改备注（选填，如：浸泡时间调整）", text: $newVersionNote)
            Button("保存新版本") {
                let doc = buildDoc()
                if let dup = store.findSopByTitle(doc.title, excludingId: existing?.id) {
                    store.showToast("已存在同名备料「\(dup.title)」，请换个名称", isError: true)
                    return
                }
                store.saveSopNewVersion(doc, note: newVersionNote)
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
            "已存在同名备料",
            isPresented: Binding(
                get: { duplicateSopAlert != nil },
                set: { if !$0 { duplicateSopAlert = nil } }
            ),
            presenting: duplicateSopAlert
        ) { dup in
            Button("更新为新版本") {
                var next = buildDoc()
                next.id = dup.id
                next.title = dup.title
                next.version = dup.version
                next.revisions = dup.revisions
                store.saveSopNewVersion(next, note: "同名新增覆盖前自动备份")
                duplicateSopAlert = nil
                dismiss()
            }
            Button("取消", role: .cancel) {
                duplicateSopAlert = nil
            }
        } message: { dup in
            Text("备料库中已有「\(dup.title)」（当前 v\(dup.currentVersion)），是否更新为新版本 v\(dup.currentVersion + 1)？旧版本将自动存入历史记录。")
        }
        .alert("新增份量", isPresented: $showAddPortion) {
            TextField("如：1份 / 2份", text: $newPortionName)
            Button("添加") {
                let s = newPortionName.trimmingCharacters(in: .whitespaces)
                if !s.isEmpty && !variants.contains(where: { $0.size == s }) {
                    let baseIngredients = variants.first?.ingredients ?? ""
                    let baseYield = variants.first?.yieldInfo ?? ""
                    variants.append(PrepVariant(size: s, ingredients: baseIngredients, yieldInfo: baseYield))
                    activeVariantIndex = variants.count - 1
                }
                newPortionName = ""
            }
            Button("取消", role: .cancel) {
                newPortionName = ""
            }
        } message: {
            Text(variants.isEmpty ? "输入份量名称后点击添加。" : "输入份量名称后点击添加，将自动沿用首份的配比明细与参考出杯。")
        }
        .alert("修改份量", isPresented: $showRenamePortion) {
            TextField("份量名称（如：1份 / 2份）", text: $editingPortionName)
            Button("保存") {
                if let idx = editingPortionIndex, variants.indices.contains(idx) {
                    let next = editingPortionName.trimmingCharacters(in: .whitespaces)
                    if next.isEmpty {
                        store.showToast("份量名称不能为空", isError: true)
                    } else if variants.enumerated().contains(where: { $0.offset != idx && $0.element.size == next }) {
                        store.showToast("已存在同名份量「\(next)」", isError: true)
                    } else {
                        variants[idx].size = next
                        activeVariantIndex = idx
                    }
                }
                editingPortionIndex = nil
                editingPortionName = ""
            }
            Button("取消", role: .cancel) {
                editingPortionIndex = nil
                editingPortionName = ""
            }
        } message: {
            Text("修改后将保留该份量下的配比明细与参考出杯。")
        }
    }

    private func removePortion(at idx: Int) {
        guard variants.indices.contains(idx) else { return }
        withAnimation(.snappy(duration: 0.22)) {
            variants.remove(at: idx)
            if variants.isEmpty {
                activeVariantIndex = 0
            } else if activeVariantIndex == idx {
                activeVariantIndex = max(0, idx - 1)
            } else if activeVariantIndex > idx {
                activeVariantIndex -= 1
            }
        }
    }

    private func buildDoc() -> SopDoc {
        SopDoc(
            id: existing?.id ?? "bl_\(UUID().uuidString.prefix(8))",
            title: title.trimmingCharacters(in: .whitespaces),
            category: category,
            storage: storage,
            shelfLife: shelfLife,
            vessel: vessel,
            utensils: utensils,
            summary: existing?.summary ?? "",
            content: content,
            tips: tips,
            yieldInfo: yieldInfo,
            variants: variants,
            version: existing?.version,
            revisions: existing?.revisions
        )
    }
}

private struct PrepHistorySheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    let doc: SopDoc
    let onRestore: (String) -> Void

    @State private var pendingRestore: SopRevision?

    private var revisions: [SopRevision] {
        doc.revisions ?? []
    }

    var body: some View {
        HistoryRecordSheet(
            title: "备料版本历史",
            sectionTitle: "历史快照（共 \(revisions.count) 条）",
            items: revisions,
            emptyTitle: "暂无历史版本",
            emptySystemImage: "clock",
            emptyDescription: "在「编辑备料」底部点击「保存为新版本」即可留档。",
            header: {
                Section("当前版本") {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                Text("v\(doc.currentVersion)")
                                    .font(.headline.weight(.bold))
                                Text("使用中")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(AppTheme.brand(for: scheme))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 2)
                                    .background(AppTheme.brand(for: scheme).opacity(0.14), in: Capsule())
                            }
                            Text("\(doc.title) · \(doc.category)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(doc.updatedAt)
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
                VStack(alignment: .leading, spacing: 8) {
                    if !rev.variants.isEmpty {
                        ForEach(rev.variants) { v in
                            VStack(alignment: .leading, spacing: 4) {
                                Text("【\(v.size)】配比明细")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                Text(v.ingredients.isEmpty ? "暂未填写" : v.ingredients)
                                    .font(.callout)
                                    .foregroundStyle(.primary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(8)
                                    .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                        }
                    }
                    if !rev.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text("操作步骤")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Text(rev.content)
                            .font(.callout)
                            .foregroundStyle(.primary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(8)
                            .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    if !rev.tips.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text("注意事项")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.orange)
                        Text(rev.tips)
                            .font(.callout)
                            .foregroundStyle(.primary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(8)
                            .background(Color.orange.opacity(scheme == .dark ? 0.16 : 0.10), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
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

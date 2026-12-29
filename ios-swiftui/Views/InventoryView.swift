import SwiftUI

private enum InventoryEditorTarget: Identifiable {
    case create
    case edit(InventoryItem)

    var id: String {
        switch self {
        case .create: return "create"
        case .edit(let item): return "edit-\(item.id)"
        }
    }

    var existing: InventoryItem? {
        switch self {
        case .create: return nil
        case .edit(let item): return item
        }
    }
}

struct InventoryView: View {
    @EnvironmentObject private var store: ShopStore
    @Environment(\.colorScheme) private var scheme
    @Binding var searchText: String
    @Binding var selectedFilter: String

    @State private var editorTarget: InventoryEditorTarget?
    @State private var showStocktake = false
    @State private var showStocktakeHistory = false
    @State private var savedStocktakeDraft: StocktakeDraft? = StocktakeDraft.load()
    @State private var activeResumeDraft: StocktakeDraft? = nil
    @State private var showDiscardDraftConfirm = false
    @State private var pendingDeleteItem: InventoryItem?
    @State private var inlineEditId: String?
    @State private var inlineQtyText = ""
    @State private var hapticTick = 0
    @State private var batchHapticTick = 0
    @FocusState private var qtyFieldFocused: Bool
    @State private var isBatchMode = false
    @State private var selectedIds: Set<String> = []
    @State private var showBatchMoveSheet = false
    @State private var showBatchDeleteConfirm = false

    private var visibleItemIds: [String] {
        filteredItems.map(\.id)
    }

    private var hiddenSelectedCount: Int {
        selectedIds.subtracting(visibleItemIds).count
    }

    private var allVisibleSelected: Bool {
        !visibleItemIds.isEmpty && visibleItemIds.allSatisfy { selectedIds.contains($0) }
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
            store.state.inventory
                .map { $0.category.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
        )
        var list = ["全部"]
        if store.state.inventory.contains(where: \.isLowStock) { list.append("仅看缺货") }
        var seen = Set(list)
        for raw in store.state.settings.inventoryCategories {
            let cat = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cat.isEmpty, usedCategories.contains(cat), !seen.contains(cat) else { continue }
            list.append(cat)
            seen.insert(cat)
        }
        // 兜底：若原料实际带有未登记在 inventoryCategories 中的分类，也显示在分类栏避免被隐藏
        for item in store.state.inventory {
            let cat = item.category.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cat.isEmpty, !seen.contains(cat) else { continue }
            list.append(cat)
            seen.insert(cat)
        }
        return list
    }

    private var filteredItems: [InventoryItem] {
        let q = searchText.trimmingCharacters(in: .whitespaces).lowercased()
        let isSearching = !q.isEmpty
        let effectiveFilter = filters.contains(selectedFilter) ? selectedFilter : "全部"
        return store.state.inventory.filter { item in
            if !isSearching {
                if effectiveFilter == "仅看缺货" && !item.isLowStock { return false }
                if effectiveFilter != "全部" && effectiveFilter != "仅看缺货" && item.category.trimmingCharacters(in: .whitespacesAndNewlines) != effectiveFilter { return false }
                return true
            }
            return item.name.lowercased().contains(q) || item.category.lowercased().contains(q)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                // 概览统计与筛选（与「我的」页统一为单层一体化磨砂卡片）
                Section {
                    VStack(spacing: 0) {
                        HStack(spacing: 12) {
                            VStack(alignment: .center, spacing: 2) {
                                Text("原料总种类")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                HStack(alignment: .firstTextBaseline, spacing: 4) {
                                    Text("\(store.state.inventory.count)")
                                        .font(.title2.bold())
                                    Text("种")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .center)

                            Rectangle()
                                .fill(Color.primary.opacity(scheme == .dark ? 0.08 : 0.055))
                                .frame(width: 0.5, height: 34)

                            VStack(alignment: .center, spacing: 2) {
                                Text("库存偏低")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                HStack(alignment: .firstTextBaseline, spacing: 4) {
                                    Text("\(store.lowStockCount)")
                                        .font(.title2.bold())
                                        .foregroundStyle(store.lowStockCount > 0 ? AppTheme.statusDanger(for: scheme) : .primary)
                                    Text("项")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .center)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 14)

                        SoftCardDivider()

                        FilterBarView(options: filters, selection: $selectedFilter)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)

                        if !isBatchMode {
                        SoftCardDivider()

                        HStack(spacing: 12) {
                            if !filteredItems.isEmpty && !store.isCloudReadOnly {
                                Button {
                                    showStocktake = true
                                } label: {
                                    HStack(spacing: 5) {
                                        Image(systemName: "checklist")
                                            .font(.subheadline.weight(.semibold))
                                        Text(selectedFilter == "全部" && searchText.trimmingCharacters(in: .whitespaces).isEmpty
                                             ? "开始盘点（\(filteredItems.count)）"
                                             : "盘点筛选（\(filteredItems.count)）")
                                            .font(.subheadline.weight(.semibold))
                                    }
                                    .foregroundStyle(AppTheme.brand(for: scheme))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 6)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)

                                Rectangle()
                                    .fill(Color.primary.opacity(scheme == .dark ? 0.08 : 0.055))
                                    .frame(width: 0.5, height: 22)
                            }

                            Button {
                                showStocktakeHistory = true
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: "clock.arrow.circlepath")
                                        .font(.subheadline.weight(.semibold))
                                    Text(store.stocktakeLogs.isEmpty ? "盘点记录" : "盘点记录（\(store.stocktakeLogs.count)）")
                                        .font(.subheadline.weight(.semibold))
                                }
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)

                        if !store.isCloudReadOnly, let draft = savedStocktakeDraft {
                            let dc = draft.validCount(in: store.state.inventory)
                            if dc > 0 {
                                SoftCardDivider()
                                HStack(spacing: 10) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("有未完成的盘点暂存")
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(AppTheme.brand(for: scheme))
                                        Text("\(draft.selectedCategory == "全部" ? "全部原料" : draft.selectedCategory) · 已核对 \(dc) 项 · \(draft.savedAt)（以暂存时账面为基准）")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                    Spacer(minLength: 4)
                                    Button("继续") {
                                        activeResumeDraft = draft
                                        showStocktake = true
                                    }
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(AppTheme.onBrand(for: scheme))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(AppTheme.brand(for: scheme), in: Capsule())
                                    .buttonStyle(.plain)

                                    Button("丢弃") {
                                        showDiscardDraftConfirm = true
                                    }
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 6)
                                    .softActionPill()
                                    .buttonStyle(.plain)
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 10)
                            }
                        }
                        }
                    }
                    .background {
                        UnifiedCardBackground(hasCustomBg: !store.state.settings.customBg.isEmpty)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                }

                // 原料清单
                if filteredItems.isEmpty {
                    Section {
                        ContentUnavailableView(
                            store.state.inventory.isEmpty ? "还没有原料" : "没有匹配的原料",
                            systemImage: "shippingbox",
                            description: Text(store.state.inventory.isEmpty ? "点击右上角「+」添加库存原料" : "换个关键词或筛选条件试试")
                        )
                        .listRowBackground(Color.clear)
                    }
                } else {
                    ForEach(filteredItems) { item in
                        Section {
                            inventoryRow(item)
                                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                    if !store.isCloudReadOnly && !isBatchMode {
                                        Button(role: .destructive) {
                                            pendingDeleteItem = item
                                        } label: {
                                            Label("删除", systemImage: "trash")
                                        }
                                        Button {
                                            editorTarget = .edit(item)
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
                                                inlineEditId = nil
                                                qtyFieldFocused = false
                                                isBatchMode = true
                                                selectedIds.insert(item.id)
                                            }
                                            batchHapticTick += 1
                                        } label: {
                                            Label("选择", systemImage: "checkmark.circle")
                                        }

                                        Divider()

                                        Button {
                                            editorTarget = .edit(item)
                                        } label: {
                                            Label("编辑原料", systemImage: "pencil")
                                        }

                                        Divider()

                                        Button(role: .destructive) {
                                            pendingDeleteItem = item
                                        } label: {
                                            Label("删除", systemImage: "trash")
                                        }
                                    }
                                }
                                .adaptiveRowBackground(!store.state.settings.customBg.isEmpty)
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .listSectionSpacing(10)
            .contentMargins(.top, 4, for: .scrollContent)
            .customBackgroundIfNeeded(!store.state.settings.customBg.isEmpty)
            .searchableBatchToolbar(
                isBatchMode: isBatchMode,
                selectedCount: selectedIds.count,
                hiddenSelectedCount: hiddenSelectedCount,
                allVisibleSelected: allVisibleSelected,
                hasVisibleItems: !visibleItemIds.isEmpty,
                searchPrompt: "搜索原料名或分类...",
                searchText: $searchText,
                onToggleSelectAll: {
                    if allVisibleSelected {
                        for id in visibleItemIds { selectedIds.remove(id) }
                    } else {
                        selectedIds.formUnion(visibleItemIds)
                    }
                },
                onCancelBatch: { exitBatchMode() }
            ) {
                if !store.isCloudReadOnly {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            editorTarget = .create
                        } label: {
                            Label("新增原料", systemImage: "plus")
                        }
                    }
                }
            }
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    if let id = inlineEditId,
                       let item = store.state.inventory.first(where: { $0.id == id }) {
                        Button("取消") {
                            inlineEditId = nil
                            qtyFieldFocused = false
                        }
                        Spacer()
                        Button("完成") {
                            commitInlineEdit(item)
                        }
                        .fontWeight(.semibold)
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
        }
        .sensoryFeedback(.impact(flexibility: .soft), trigger: hapticTick)
        .sensoryFeedback(.impact(weight: .medium), trigger: batchHapticTick)
        .sheet(item: $editorTarget) { target in
            InventoryEditorSheet(
                existing: target.existing,
                categories: store.state.settings.inventoryCategories
            ) { saved in
                store.upsertInventory(saved)
            } onDelete: { id in
                store.deleteInventory(id)
            }
            .presentationDetents([.medium, .large])
            .glassSheetStyle()
            .tint(AppTheme.brand(for: scheme))
        }
        .sheet(isPresented: $showStocktake, onDismiss: {
            savedStocktakeDraft = StocktakeDraft.load()
            activeResumeDraft = nil
        }) {
            StocktakeSheet(
                allItems: store.state.inventory,
                categories: store.state.settings.inventoryCategories,
                initialCategory: (selectedFilter == "全部" || selectedFilter == "仅看缺货") ? "全部" : selectedFilter,
                initialDraft: activeResumeDraft
            )
            .environmentObject(store)
            .glassSheetStyle()
            .tint(AppTheme.brand(for: scheme))
        }
        .confirmationDialog(
            "确认丢弃盘点暂存？",
            isPresented: $showDiscardDraftConfirm,
            titleVisibility: .visible
        ) {
            Button("丢弃暂存", role: .destructive) {
                StocktakeDraft.clear()
                savedStocktakeDraft = nil
                store.showToast("已丢弃盘点暂存")
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("丢弃后已暂存的实盘进度无法恢复。")
        }
        .sheet(isPresented: $showStocktakeHistory) {
            StocktakeHistorySheet()
                .environmentObject(store)
                .glassSheetStyle()
                .tint(AppTheme.brand(for: scheme))
        }
        .alert(
            "删除原料",
            isPresented: Binding(
                get: { pendingDeleteItem != nil },
                set: { if !$0 { pendingDeleteItem = nil } }
            ),
            presenting: pendingDeleteItem
        ) { item in
            Button("取消", role: .cancel) {
                pendingDeleteItem = nil
            }
            Button("删除", role: .destructive) {
                store.deleteInventory(item.id)
                pendingDeleteItem = nil
            }
        } message: { item in
            Text("确定删除「\(item.name)」吗？删除后将无法恢复。")
        }
        .sheet(isPresented: $showBatchMoveSheet) {
            BatchMoveCategorySheet(
                title: "移动原料分类",
                selectedCount: selectedIds.count,
                categories: store.state.settings.inventoryCategories
            ) { targetCat in
                store.batchMoveInventory(ids: selectedIds, to: targetCat)
                exitBatchMode()
            }
            .presentationDetents([.medium, .large])
            .glassSheetStyle()
            .tint(AppTheme.brand(for: scheme))
        }
        .alert("批量删除原料", isPresented: $showBatchDeleteConfirm) {
            Button("取消", role: .cancel) {}
            Button("删除(\(selectedIds.count))", role: .destructive) {
                store.batchDeleteInventory(ids: selectedIds)
                exitBatchMode()
            }
        } message: {
            Text(hiddenSelectedCount > 0
                 ? "确定删除选中的 \(selectedIds.count) 项原料吗？（其中 \(hiddenSelectedCount) 项不在当前筛选结果中）删除后将无法恢复。"
                 : "确定删除选中的 \(selectedIds.count) 项原料吗？删除后将无法恢复。")
        }
        .onDisappear {
            if isBatchMode { exitBatchMode() }
        }
        .onChange(of: store.isCloudReadOnly) { _, ro in
            if ro && isBatchMode { exitBatchMode() }
        }
        .onChange(of: store.state.inventory.map(\.id)) { _, ids in
            guard isBatchMode else { return }
            if ids.isEmpty {
                exitBatchMode()
            } else {
                selectedIds.formIntersection(ids)
            }
        }
    }

    private func inventoryRow(_ item: InventoryItem) -> some View {
        let isSelected = selectedIds.contains(item.id)
        let rowInfo = VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(item.name)
                    .font(.headline)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                if item.isLowStock {
                    StatusBadge(text: "需补货", color: AppTheme.statusDanger(for: scheme))
                }
            }
            HStack(spacing: 6) {
                Text(item.category)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("·")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                Text("警戒 ≤ \(item.formattedMinQty) \(item.unit)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }

        return Group {
            if isBatchMode {
                Button {
                    toggleSelection(item.id)
                } label: {
                    HStack(spacing: 10) {
                        BatchCheckCircle(isSelected: isSelected)
                        rowInfo
                        Spacer(minLength: 4)
                        HStack(alignment: .firstTextBaseline, spacing: 2) {
                            Text(item.formattedQty)
                                .font(.headline.bold())
                                .foregroundStyle(item.isLowStock ? AppTheme.statusDanger(for: scheme) : .primary)
                            Text(item.unit)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 6)
                    }
                    .padding(.vertical, 2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else {
                HStack(spacing: 10) {
                    Button {
                        guard store.guardCloudWritable("编辑原料") else { return }
                        editorTarget = .edit(item)
                    } label: {
                        rowInfo
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    Spacer(minLength: 4)

                    if store.isCloudReadOnly {
                        HStack(alignment: .firstTextBaseline, spacing: 2) {
                            Text(item.formattedQty)
                                .font(.headline.bold())
                                .foregroundStyle(item.isLowStock ? AppTheme.statusDanger(for: scheme) : .primary)
                            Text(item.unit)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 6)
                    } else {
                        HStack(spacing: 6) {
                            Button {
                                hapticTick += 1
                                store.adjustStock(id: item.id, delta: -1)
                            } label: {
                                Image(systemName: "minus")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundStyle(.primary)
                                    .frame(width: 34, height: 34)
                                    .softActionPill(in: Circle())
                                    .frame(minWidth: 44, minHeight: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("减少\(item.name)库存")

                            if inlineEditId == item.id {
                                TextField("", text: $inlineQtyText)
                                    .keyboardType(.decimalPad)
                                    .multilineTextAlignment(.center)
                                    .font(.subheadline.bold())
                                    .frame(width: 54)
                                    .padding(.vertical, 6)
                                    .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 8))
                                    .focused($qtyFieldFocused)
                                    .onSubmit {
                                        commitInlineEdit(item)
                                    }
                                    .onChange(of: qtyFieldFocused) { _, focused in
                                        if !focused && inlineEditId == item.id {
                                            commitInlineEdit(item)
                                        }
                                    }
                            } else {
                                Button {
                                    inlineQtyText = item.formattedQty
                                    inlineEditId = item.id
                                    qtyFieldFocused = true
                                } label: {
                                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                                        Text(item.formattedQty)
                                            .font(.headline.bold())
                                            .foregroundStyle(item.isLowStock ? AppTheme.statusDanger(for: scheme) : .primary)
                                        Text(item.unit)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                    .frame(minWidth: 44, minHeight: 34)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("修改\(item.name)库存数量，当前\(item.formattedQty)\(item.unit)")
                            }

                            Button {
                                hapticTick += 1
                                store.adjustStock(id: item.id, delta: 1)
                            } label: {
                                Image(systemName: "plus")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundStyle(AppTheme.onBrand(for: scheme))
                                    .frame(width: 34, height: 34)
                                    .background(AppTheme.brand(for: scheme), in: Circle())
                                    .frame(minWidth: 44, minHeight: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("增加\(item.name)库存")
                        }
                    }
                }
                .padding(.vertical, 2)
            }
        }
        .accessibilityAction(named: "多选") {
            guard !store.isCloudReadOnly && !isBatchMode else { return }
            withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                inlineEditId = nil
                qtyFieldFocused = false
                isBatchMode = true
                selectedIds.insert(item.id)
            }
        }
    }

    private func commitInlineEdit(_ item: InventoryItem) {
        let cleaned = inlineQtyText.trimmingCharacters(in: .whitespaces)
        if let value = Double(cleaned), value >= 0 {
            store.setStock(id: item.id, qty: value)
        }
        inlineEditId = nil
        qtyFieldFocused = false
    }
}

struct InventoryEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: ShopStore

    let existing: InventoryItem?
    let categories: [String]
    let onSave: (InventoryItem) -> Void
    let onDelete: (String) -> Void

    @State private var name: String
    @State private var category: String
    @State private var qtyText: String
    @State private var unit: String
    @State private var minQtyText: String
    @State private var showCatalogPicker = false
    @State private var isSyncingCatalog = false

    private var materialCatalog: [MaterialCatalogItem] {
        store.state.materialCatalog ?? []
    }
    

    private var isDirty: Bool {
        if let existing {
            return name != existing.name
                || category != existing.category
                || qtyText != existing.formattedQty
                || unit != existing.unit
                || minQtyText != existing.formattedMinQty
        }
        return !name.trimmingCharacters(in: .whitespaces).isEmpty
    }

    private var displayCategories: [String] {
        var list = categories.isEmpty ? ["小料"] : categories
        if let existing, !existing.category.isEmpty, !list.contains(existing.category) {
            list.insert(existing.category, at: 0)
        }
        if !category.isEmpty, !list.contains(category) {
            list.insert(category, at: 0)
        }
        return list
    }

    init(
        existing: InventoryItem?,
        categories: [String],
        onSave: @escaping (InventoryItem) -> Void,
        onDelete: @escaping (String) -> Void
    ) {
        self.existing = existing
        self.categories = categories
        self.onSave = onSave
        self.onDelete = onDelete

        if let item = existing {
            _name = State(initialValue: item.name)
            _category = State(initialValue: categories.contains(item.category) ? item.category : item.category)
            _qtyText = State(initialValue: item.formattedQty)
            _unit = State(initialValue: item.unit)
            _minQtyText = State(initialValue: item.formattedMinQty)
        } else {
            _name = State(initialValue: "")
            _category = State(initialValue: categories.first ?? "小料")
            _qtyText = State(initialValue: "0")
            _unit = State(initialValue: "个")
            _minQtyText = State(initialValue: "2")
        }
    }

    var body: some View {
        GlassEditorSheet(
            title: existing == nil ? "新增原料" : "编辑原料",
            saveLabel: existing == nil ? "保存" : "保存修改",
            saveDisabled: name.trimmingCharacters(in: .whitespaces).isEmpty,
            isDirty: isDirty,
            deleteTitle: existing != nil ? "删除原料" : nil,
            deleteConfirmTitle: "确认删除原料？",
            onSave: submitSave,
            onDelete: existing.map { item in { onDelete(item.id) } }
        ) {
                if existing == nil && (!materialCatalog.isEmpty || store.isCloudSignedIn) {
                    Section("总部物料库") {
                        if !materialCatalog.isEmpty {
                            Button {
                                showCatalogPicker = true
                            } label: {
                                HStack {
                                    Label("从总部物料库获取参数", systemImage: "shippingbox.and.arrow.backward")
                                        .font(.subheadline.weight(.medium))
                                    Spacer()
                                    Text("\(materialCatalog.count) 项")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                    Image(systemName: "chevron.right")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.tertiary)
                                }
                            }
                        } else {
                            Button {
                                syncCatalogFromCloud()
                            } label: {
                                HStack {
                                    if isSyncingCatalog {
                                        ProgressView()
                                            .scaleEffect(0.85)
                                    } else {
                                        Image(systemName: "arrow.triangle.2.circlepath")
                                    }
                                    Text(isSyncingCatalog ? "正在同步总部物料…" : "暂无本地总部物料 · 点击同步")
                                        .font(.subheadline)
                                    Spacer()
                                }
                                .foregroundStyle(.secondary)
                            }
                            .disabled(isSyncingCatalog)
                        }
                    }
                    .glassSheetRowBackground()
                }

                Section("原料信息") {
                    TextField("原料名称 *", text: $name)
                    Picker("分类", selection: $category) {
                        ForEach(displayCategories, id: \.self) { cat in
                            Text(cat).tag(cat)
                        }
                    }
                    TextField("单位（如：盒/袋/个）", text: $unit)
                }
                .glassSheetRowBackground()

                Section("库存数量（支持小数）") {
                    HStack {
                        Text("当前库存")
                        Spacer()
                        TextField("0", text: $qtyText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                    }
                    HStack {
                        Text("补货警戒值")
                        Spacer()
                        TextField("2", text: $minQtyText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                    }
                }

                .glassSheetRowBackground()
        }
        .sheet(isPresented: $showCatalogPicker) {
            MaterialCatalogPickerSheet { mat in
                applyCatalogItem(mat)
            }
            .environmentObject(store)
        }
    }

    private func applyCatalogItem(_ mat: MaterialCatalogItem) {
        name = mat.name
        unit = mat.unit.trimmingCharacters(in: .whitespaces).isEmpty ? "袋" : mat.unit
        if !mat.category.trimmingCharacters(in: .whitespaces).isEmpty {
            category = mat.category
        }
        if mat.minQty.truncatingRemainder(dividingBy: 1) == 0 {
            minQtyText = String(Int(mat.minQty))
        } else {
            minQtyText = String(mat.minQty)
        }
        store.showToast("已填入「\(mat.name)」参数")
    }

    private func syncCatalogFromCloud() {
        guard !isSyncingCatalog else { return }
        Task {
            isSyncingCatalog = true
            defer { isSyncingCatalog = false }
            let res = await store.cloudIncrementalPull(silent: true, preferRemote: true)
            if !res.ok {
                store.showToast(res.message.isEmpty ? "同步总部物料失败，请重试" : res.message, isError: true)
                return
            }
            let cnt = (store.state.materialCatalog ?? []).count
            if cnt > 0 {
                store.showToast("已同步总部物料库（共 \(cnt) 项）")
                showCatalogPicker = true
            } else {
                store.showToast("同步完成，云端总部物料库暂无数据")
            }
        }
    }

    private func submitSave() {
        let q = max(0, Double(qtyText) ?? 0)
        let m = max(0, Double(minQtyText) ?? 0)
        let item = InventoryItem(
            id: existing?.id ?? "i_\(UUID().uuidString.prefix(8))",
            name: name.trimmingCharacters(in: .whitespaces),
            category: category,
            qty: (q * 100).rounded() / 100,
            unit: unit.trimmingCharacters(in: .whitespaces).isEmpty ? "个" : unit.trimmingCharacters(in: .whitespaces),
            minQty: (m * 100).rounded() / 100
        )
        onSave(item)
        dismiss()
    }
}

private struct StocktakeDraft: Codable {
    static let storageKey = "teaspace_stocktake_draft_v1"

    let savedAt: String
    let selectedCategory: String
    let bookMap: [String: Double]
    let counts: [String: String]
    let filterMode: String

    func validCount(in items: [InventoryItem]) -> Int {
        let validIds = Set(items.map(\.id))
        var count = 0
        for (id, raw) in counts {
            guard validIds.contains(id) else { continue }
            let trimmed = raw.trimmingCharacters(in: .whitespaces)
            if let v = Double(trimmed), v >= 0 { count += 1 }
        }
        return count
    }

    static func load() -> StocktakeDraft? {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let draft = try? JSONDecoder().decode(StocktakeDraft.self, from: data),
              !draft.counts.isEmpty else { return nil }
        return draft
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }

    static func clear() {
        UserDefaults.standard.removeObject(forKey: storageKey)
    }
}

private struct StocktakeSheet: View {
    @EnvironmentObject private var store: ShopStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    let allItems: [InventoryItem]
    let categories: [String]

    let bookMap: [String: Double]
    @State private var selectedCategory: String
    @State private var counts: [String: String]
    @State private var filterMode: String
    @State private var searchText = ""
    @State private var showSubmitConfirm = false
    @FocusState private var focusedItemId: String?

    private let filterModes = ["全部", "待盘", "差异"]

    init(allItems: [InventoryItem], categories: [String], initialCategory: String = "全部", initialDraft: StocktakeDraft? = nil) {
        self.allItems = allItems
        self.categories = categories
        var snapshot: [String: Double] = [:]
        for item in allItems {
            if let draftVal = initialDraft?.bookMap[item.id] {
                snapshot[item.id] = draftVal
            } else {
                snapshot[item.id] = (item.qty * 100).rounded() / 100
            }
        }
        self.bookMap = snapshot
        if let draft = initialDraft {
            let validIds = Set(allItems.map(\.id))
            let filteredCounts = draft.counts.filter { validIds.contains($0.key) }
            let validCats = ["全部"] + categories
            _selectedCategory = State(initialValue: validCats.contains(draft.selectedCategory) ? draft.selectedCategory : "全部")
            _counts = State(initialValue: filteredCounts)
            _filterMode = State(initialValue: ["全部", "待盘", "差异"].contains(draft.filterMode) ? draft.filterMode : "全部")
        } else {
            _selectedCategory = State(initialValue: initialCategory)
            _counts = State(initialValue: [:])
            _filterMode = State(initialValue: "全部")
        }
    }

    private var categoryOptions: [String] {
        ["全部"] + categories
    }

    private var scopedItems: [InventoryItem] {
        if selectedCategory == "全部" { return allItems }
        return allItems.filter { $0.category == selectedCategory }
    }

    private var currentScopeLabel: String {
        selectedCategory == "全部" ? "全部原料" : selectedCategory
    }

    private func round2(_ v: Double) -> Double {
        (v * 100).rounded() / 100
    }

    private func formatNum(_ v: Double) -> String {
        let r = round2(v)
        return r.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(r)) : String(format: "%g", r)
    }

    private func parsedCount(_ id: String) -> Double? {
        guard let raw = counts[id]?.trimmingCharacters(in: .whitespaces), !raw.isEmpty,
              let val = Double(raw), val >= 0 else { return nil }
        return round2(val)
    }

    private var stats: (counted: Int, diff: Int, gain: Int, loss: Int) {
        var counted = 0, diff = 0, gain = 0, loss = 0
        for item in scopedItems {
            guard let actual = parsedCount(item.id) else { continue }
            counted += 1
            let d = round2(actual - round2(item.qty))
            if d != 0 {
                diff += 1
                if d > 0 { gain += 1 } else { loss += 1 }
            }
        }
        return (counted, diff, gain, loss)
    }

    private var visibleItems: [InventoryItem] {
        let q = searchText.trimmingCharacters(in: .whitespaces).lowercased()
        let baseItems = q.isEmpty ? scopedItems : allItems
        return baseItems.filter { item in
            if !q.isEmpty {
                let matched = item.name.lowercased().contains(q)
                    || item.category.lowercased().contains(q)
                    || item.unit.lowercased().contains(q)
                if !matched { return false }
            }
            let actual = parsedCount(item.id)
            if filterMode == "待盘" { return actual == nil }
            if filterMode == "差异" {
                guard let actual else { return false }
                return round2(actual - round2(item.qty)) != 0
            }
            return true
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 10) {
                        HStack(spacing: 4) {
                            Text("已核对")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text("\(stats.counted)/\(scopedItems.count)")
                                .font(.subheadline.bold())
                                .monospacedDigit()
                        }
                        Text("·").foregroundStyle(.tertiary)
                        HStack(spacing: 4) {
                            Text("盘盈")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text("\(stats.gain)")
                                .font(.subheadline.bold())
                                .monospacedDigit()
                                .foregroundStyle(stats.gain > 0 ? AppTheme.statusSuccess(for: scheme) : .primary)
                        }
                        Text("·").foregroundStyle(.tertiary)
                        HStack(spacing: 4) {
                            Text("盘亏")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text("\(stats.loss)")
                                .font(.subheadline.bold())
                                .monospacedDigit()
                                .foregroundStyle(stats.loss > 0 ? AppTheme.statusDanger(for: scheme) : .primary)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 2)

                    FilterBarView(options: categoryOptions, selection: $selectedCategory)

                    Picker("盘点筛选", selection: $filterMode) {
                        ForEach(filterModes, id: \.self) { m in
                            Text(m).tag(m)
                        }
                    }
                    .pickerStyle(.segmented)

                    HStack(spacing: 12) {
                        Button {
                            saveDraftAndDismiss()
                        } label: {
                            Label("暂存进度", systemImage: "bookmark")
                                .font(.subheadline.weight(.medium))
                                .frame(maxWidth: .infinity)
                        }
                        .disabled(stats.counted == 0)

                        Divider().frame(height: 18)

                        Button {
                            UIPasteboard.general.string = buildReport()
                            store.showToast("已复制盘点报告")
                        } label: {
                            Label("复制报告", systemImage: "doc.on.doc")
                                .font(.subheadline.weight(.medium))
                                .frame(maxWidth: .infinity)
                        }
                    }
                }
                .glassSheetRowBackground()

                if visibleItems.isEmpty {
                    Section {
                        ContentUnavailableView(
                            searchText.trimmingCharacters(in: .whitespaces).isEmpty ? "当前筛选下无盘点项" : "没有匹配的盘点原料",
                            systemImage: searchText.trimmingCharacters(in: .whitespaces).isEmpty ? "checkmark.circle" : "magnifyingglass"
                        )
                        .listRowBackground(Color.clear)
                    }
                } else {
                    Section("原料清单（\(currentScopeLabel)）") {
                        ForEach(visibleItems) { item in
                            stocktakeRow(item)
                        }
                    }
                    .glassSheetRowBackground()
                }
            }
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("仓库盘点")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $searchText, prompt: "搜索盘点原料名、分类或单位...")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(stats.diff > 0 ? "提交(\(stats.diff))" : "完成") {
                        showSubmitConfirm = true
                    }
                    .fontWeight(.semibold)
                    .disabled(stats.counted == 0)
                }
            }
            .confirmationDialog(
                "确认提交盘点结果？",
                isPresented: $showSubmitConfirm,
                titleVisibility: .visible
            ) {
                Button("确认提交") {
                    commitStocktake()
                }
                Button("暂存进度，稍后继续") {
                    saveDraftAndDismiss()
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text(stats.diff > 0
                     ? "范围「\(currentScopeLabel)」已核对 \(stats.counted)/\(scopedItems.count) 项，将更新 \(stats.diff) 项有差异原料（盘盈 \(stats.gain) / 盘亏 \(stats.loss)）。"
                     : "范围「\(currentScopeLabel)」已核对 \(stats.counted)/\(scopedItems.count) 项，全部账实相符，无需调整库存。")
            }
        }
        .interactiveDismissDisabled(stats.counted > 0)
    }

    private func stocktakeRow(_ item: InventoryItem) -> some View {
        let actual = parsedCount(item.id)
        let diff = actual.map { round2($0 - round2(item.qty)) }
        let badgeText: String = {
            guard let diff else { return "待盘" }
            if diff == 0 { return "无差异" }
            return diff > 0 ? "盘盈 +\(formatNum(diff))" : "盘亏 \(formatNum(diff))"
        }()
        let badgeColor: Color = {
            guard let diff else { return .secondary }
            if diff == 0 { return AppTheme.statusSuccess(for: scheme) }
            return diff > 0 ? AppTheme.statusSuccess(for: scheme) : AppTheme.statusDanger(for: scheme)
        }()

        return HStack(spacing: 8) {
            Button {
                focusedItemId = nil
            } label: {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(item.name)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Text(item.category)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    HStack(spacing: 6) {
                        Text("账面 \(item.formattedQty) \(item.unit)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        StatusBadge(text: badgeText, color: badgeColor)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Spacer(minLength: 4)

            Button("= 账面") {
                counts[item.id] = item.formattedQty
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(AppTheme.brand(for: scheme))
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .softActionPill(tint: AppTheme.brand(for: scheme), in: RoundedRectangle(cornerRadius: 8))
            .buttonStyle(.plain)

            let isFocused = focusedItemId == item.id
            let inputBorderColor: Color = {
                if isFocused { return AppTheme.brand(for: scheme) }
                guard let diff else { return Color.primary.opacity(scheme == .dark ? 0.16 : 0.12) }
                if diff == 0 { return AppTheme.statusSuccess(for: scheme).opacity(0.45) }
                return (diff > 0 ? AppTheme.statusSuccess(for: scheme) : AppTheme.statusDanger(for: scheme)).opacity(0.6)
            }()
            let inputFillColor: Color = {
                guard let diff else { return Color(.tertiarySystemFill) }
                if diff == 0 { return AppTheme.statusSuccess(for: scheme).opacity(0.08) }
                return (diff > 0 ? AppTheme.statusSuccess(for: scheme) : AppTheme.statusDanger(for: scheme)).opacity(0.11)
            }()

            TextField("实盘", text: Binding(
                get: { counts[item.id] ?? "" },
                set: { counts[item.id] = $0 }
            ))
            .keyboardType(.decimalPad)
            .multilineTextAlignment(.center)
            .font(.subheadline.bold())
            .frame(width: 66)
            .padding(.vertical, 6)
            .background(inputFillColor, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(inputBorderColor, lineWidth: isFocused ? 1.5 : 1)
            )
            .focused($focusedItemId, equals: item.id)
        }
        .padding(.vertical, 2)
    }

    private func buildReport() -> String {
        let s = stats
        var lines = [
            "仓库盘点报告（\(DateHelper.offsetDate(0))）",
            "范围：\(currentScopeLabel)",
            "已核对：\(s.counted)/\(scopedItems.count) 项 · 有差异：\(s.diff) 项（盘盈 \(s.gain) / 盘亏 \(s.loss)）"
        ]
        var diffLines: [String] = []
        for item in scopedItems {
            guard let actual = parsedCount(item.id) else { continue }
            let d = round2(actual - round2(item.qty))
            guard d != 0 else { continue }
            let sign = d > 0 ? "+\(formatNum(d))" : formatNum(d)
            diffLines.append("• \(item.name)：账面 \(item.formattedQty)\(item.unit) → 实盘 \(formatNum(actual))\(item.unit)（\(sign)）")
        }
        if !diffLines.isEmpty {
            lines.append("")
            lines.append("差异明细：")
            lines.append(contentsOf: diffLines)
        } else if s.counted > 0 {
            lines.append("")
            lines.append("所有已核对原料均账实相符。")
        }
        return lines.joined(separator: "\n")
    }

    private func saveDraftAndDismiss() {
        let s = stats
        guard s.counted > 0 else {
            store.showToast("请至少核对 1 项原料后再暂存")
            return
        }
        let formatter = DateFormatter()
        formatter.dateFormat = "MM-dd HH:mm"
        let draft = StocktakeDraft(
            savedAt: formatter.string(from: Date()),
            selectedCategory: selectedCategory,
            bookMap: bookMap,
            counts: counts,
            filterMode: filterMode
        )
        draft.save()
        store.showToast("已暂存盘点进度（已核对 \(s.counted) 项），可随时继续")
        dismiss()
    }

    private func commitStocktake() {
        let s = stats
        var diffs: [StocktakeDiffItem] = []
        for item in scopedItems {
            guard let actual = parsedCount(item.id) else { continue }
            let book = round2(item.qty)
            let d = round2(actual - book)
            if d != 0 {
                diffs.append(StocktakeDiffItem(
                    name: item.name,
                    category: item.category,
                    unit: item.unit,
                    bookQty: book,
                    actualQty: actual,
                    diffQty: d
                ))
            }
            store.setStock(id: item.id, qty: actual)
        }
        let record = StocktakeRecord(
            scopeLabel: currentScopeLabel,
            total: scopedItems.count,
            counted: s.counted,
            diffCount: s.diff,
            gainCount: s.gain,
            lossCount: s.loss,
            diffs: diffs
        )
        store.addStocktakeLog(record)
        StocktakeDraft.clear()
        store.showToast(s.diff > 0
            ? "盘点完成：核对 \(s.counted) 项，更新 \(s.diff) 项（已留档）"
            : "盘点完成：核对 \(s.counted) 项，账实相符（已留档）")
        dismiss()
    }
}

private struct StocktakeHistorySheet: View {
    @EnvironmentObject private var store: ShopStore
    @Environment(\.colorScheme) private var scheme

    @State private var pendingDelete: StocktakeRecord?

    var body: some View {
        HistoryRecordSheet(
            title: "盘点记录",
            sectionTitle: store.stocktakeLogs.isEmpty ? "历史记录" : "共 \(store.stocktakeLogs.count) 条（最多保留 30 条）",
            items: store.stocktakeLogs,
            emptyTitle: "暂无盘点记录",
            emptySystemImage: "clock.arrow.circlepath",
            emptyDescription: "提交仓库盘点后会自动保存，最多保留最近 30 条。",
            onSwipeDelete: { rec in
                pendingDelete = rec
            },
            rowSummary: { rec in
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(rec.savedAt)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                        StatusBadge(text: rec.scopeLabel, color: .secondary)
                    }
                    HStack(spacing: 8) {
                        Text("已核对 \(rec.counted)/\(rec.total)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        if rec.diffCount == 0 {
                            Text("账实相符")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(AppTheme.statusSuccess(for: scheme))
                        } else {
                            Text("盘盈 \(rec.gainCount) · 盘亏 \(rec.lossCount)")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(AppTheme.statusDanger(for: scheme))
                        }
                    }
                }
            },
            detail: { rec in
                VStack(alignment: .leading, spacing: 8) {
                    if rec.diffs.isEmpty {
                        Text("所有已核对原料均账实相符。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(10)
                            .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10))
                    } else {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(rec.diffs) { d in
                                HStack(spacing: 6) {
                                    Text(d.name)
                                        .font(.caption.weight(.semibold))
                                    Spacer()
                                    Text("\(InventoryItem.formatNumber(d.bookQty)) → \(InventoryItem.formatNumber(d.actualQty))\(d.unit)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    Text(d.formattedDiff)
                                        .font(.caption.bold())
                                        .foregroundStyle(d.diffQty > 0 ? AppTheme.statusSuccess(for: scheme) : AppTheme.statusDanger(for: scheme))
                                }
                            }
                        }
                        .padding(10)
                        .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10))
                    }

                    HStack(spacing: 8) {
                        Button {
                            UIPasteboard.general.string = rec.reportText
                            store.showToast("已复制盘点报告")
                        } label: {
                            Label("复制报告", systemImage: "doc.on.doc")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(AppTheme.brand(for: scheme))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .softActionPill(tint: AppTheme.brand(for: scheme))
                        }
                        .buttonStyle(.plain)

                        Spacer()

                        Button(role: .destructive) {
                            pendingDelete = rec
                        } label: {
                            Label("删除", systemImage: "trash")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(AppTheme.statusDanger(for: scheme))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .softActionPill(tint: AppTheme.statusDanger(for: scheme))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.top, 2)
                }
            }
        )
        .confirmationDialog(
            "确认删除这条盘点记录？",
            isPresented: Binding(
                get: { pendingDelete != nil },
                set: { if !$0 { pendingDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("删除记录", role: .destructive) {
                if let target = pendingDelete {
                    store.deleteStocktakeLog(target.id)
                }
                pendingDelete = nil
            }
            Button("取消", role: .cancel) {
                pendingDelete = nil
            }
        } message: {
            if let target = pendingDelete {
                Text("\(target.savedAt) · \(target.scopeLabel)")
            }
        }
    }
}


private struct MaterialCatalogPickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: ShopStore

    let onSelect: (MaterialCatalogItem) -> Void

    @State private var searchText = ""
    @State private var isSyncing = false

    private var filteredItems: [MaterialCatalogItem] {
        let all = store.state.materialCatalog ?? []
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return all }
        return all.filter {
            $0.name.lowercased().contains(q)
                || $0.category.lowercased().contains(q)
                || $0.spec.lowercased().contains(q)
                || $0.note.lowercased().contains(q)
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if filteredItems.isEmpty {
                    ContentUnavailableView {
                        Label(
                            searchText.isEmpty ? "暂无总部标准物料" : "未找到匹配物料",
                            systemImage: "shippingbox"
                        )
                    } description: {
                        Text(searchText.isEmpty ? "确认总部已推送物料库后，可点击下方按钮重新拉取。" : "请尝试其他关键词搜索。")
                    } actions: {
                        if searchText.isEmpty && store.isCloudSignedIn {
                            Button {
                                refreshCatalog()
                            } label: {
                                if isSyncing {
                                    ProgressView()
                                } else {
                                    Text("从云端同步")
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(isSyncing)
                        }
                    }
                } else {
                    List(filteredItems) { item in
                        Button {
                            onSelect(item)
                            dismiss()
                        } label: {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(item.name)
                                        .font(.body.weight(.semibold))
                                        .foregroundStyle(.primary)
                                    Text(metaLine(for: item))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    if !item.note.trimmingCharacters(in: .whitespaces).isEmpty {
                                        Text(item.note)
                                            .font(.caption2)
                                            .foregroundStyle(.tertiary)
                                            .lineLimit(1)
                                    }
                                }
                                Spacer()
                                Text("填入")
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(.tint.opacity(0.14), in: Capsule())
                                    .foregroundStyle(.tint)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    .listStyle(.insetGrouped)
                }
            }
            .navigationTitle("从总部物料库获取")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $searchText, prompt: "搜索物料名称、分类或规格")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
                if store.isCloudSignedIn {
                    ToolbarItem(placement: .primaryAction) {
                        Button {
                            refreshCatalog()
                        } label: {
                            if isSyncing {
                                ProgressView()
                            } else {
                                Image(systemName: "arrow.triangle.2.circlepath")
                            }
                        }
                        .disabled(isSyncing)
                        .accessibilityLabel("同步总部物料")
                    }
                }
            }
        }
    }

    private func metaLine(for item: MaterialCatalogItem) -> String {
        var parts = [
            item.category.isEmpty ? "其他" : item.category,
            item.unit.isEmpty ? "袋" : item.unit
        ]
        if !item.spec.trimmingCharacters(in: .whitespaces).isEmpty {
            parts.append(item.spec)
        }
        if !item.shelfLife.trimmingCharacters(in: .whitespaces).isEmpty {
            parts.append("保质期 \(item.shelfLife)")
        }
        return parts.joined(separator: " · ")
    }

    private func refreshCatalog() {
        guard !isSyncing else { return }
        Task {
            isSyncing = true
            defer { isSyncing = false }
            let res = await store.cloudIncrementalPull(silent: true, preferRemote: true)
            if !res.ok {
                store.showToast(res.message.isEmpty ? "同步总部物料失败，请重试" : res.message, isError: true)
            } else {
                let cnt = (store.state.materialCatalog ?? []).count
                store.showToast(cnt > 0 ? "已同步总部物料库（共 \(cnt) 项）" : "同步完成，云端总部物料库暂无数据")
            }
        }
    }
}

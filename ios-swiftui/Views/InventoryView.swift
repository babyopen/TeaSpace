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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding var searchText: String
    @Binding var selectedFilter: String

    @State private var editorTarget: InventoryEditorTarget?
    @State private var showStocktake = false
    @State private var showStocktakeHistory = false
    @State private var savedStocktakeDraft: StocktakeDraft? = nil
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
    @State private var isFetchingCatalog = false
    @State private var showFetchCatalogConfirm = false
    @State private var fetchCatalogTotal = 0
    @State private var fetchCatalogNewCount = 0
    @State private var fetchCatalogSkipped = 0
    @State private var showHiddenBrandItems = false

    private var hiddenInventoryCount: Int {
        guard searchText.trimmingCharacters(in: .whitespaces).isEmpty else { return 0 }
        return store.state.inventory.filter { store.isInventoryHidden($0.id) }.count
    }

    private var selectedInventoryItems: [InventoryItem] {
        store.state.inventory.filter { selectedIds.contains($0.id) }
    }

    private var batchAllHidden: Bool {
        !selectedInventoryItems.isEmpty && selectedInventoryItems.allSatisfy { store.isInventoryHidden($0.id) }
    }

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

    /// 获取总部物料：拉取云端最新物料库后弹窗确认导入/取消；取消不导入，已拉取数据保留同步
    private func fetchMaterialCatalog() {
        guard !isFetchingCatalog else { return }
        guard store.isCloudSignedIn else {
            store.showToast("未登录云端，无法获取总部物料，请先登录", isError: true)
            return
        }
        isFetchingCatalog = true
        Task {
            let res = await store.cloudIncrementalPull(silent: true, preferRemote: true)
            isFetchingCatalog = false
            guard res.ok else {
                store.showToast(res.message.isEmpty ? "获取总部物料失败，请重试" : res.message, isError: true)
                return
            }
            let summary = store.materialCatalogImportSummary()
            guard summary.total > 0 else {
                store.showToast("获取完成，云端总部物料库暂无数据")
                return
            }
            fetchCatalogTotal = summary.total
            fetchCatalogNewCount = summary.newCount
            fetchCatalogSkipped = summary.skipped
            showFetchCatalogConfirm = true
        }
    }

    private func toggleSelection(_ id: String) {
        selectedIds.toggleMembership(id)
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
                if store.isInventoryHidden(item.id) { return false }
                if effectiveFilter == "仅看缺货" && !item.isLowStock { return false }
                if effectiveFilter != "全部" && effectiveFilter != "仅看缺货" && item.category.trimmingCharacters(in: .whitespacesAndNewlines) != effectiveFilter { return false }
                return true
            }
            return item.name.lowercased().contains(q) || item.category.lowercased().contains(q) || item.unit.lowercased().contains(q)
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
                                            withAnimation(AppMotion.spring(response: 0.28, dampingFraction: 0.85, reduceMotion: reduceMotion)) {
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

                                        if store.canHideInventory {
                                            let isHidden = store.isInventoryHidden(item.id)
                                            Button {
                                                store.setInventoryHidden(item.id, hidden: !isHidden)
                                            } label: {
                                                Label(isHidden ? "恢复显示" : "本店隐藏", systemImage: isHidden ? "eye" : "eye.slash")
                                            }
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
                if hiddenInventoryCount > 0 {
                    Section {
                        Button {
                            showHiddenBrandItems = true
                        } label: {
                            Text("已隐藏 \(hiddenInventoryCount) 项原料，点击查看并恢复显示")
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
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        // 获取总部物料：右上角 + 号旁；先拉取云端最新物料库，弹窗确认后才导入
                        let catalogCount = (store.state.materialCatalog ?? []).count
                        if catalogCount > 0 || store.isCloudSignedIn {
                            Button {
                                fetchMaterialCatalog()
                            } label: {
                                if isFetchingCatalog {
                                    ProgressView().controlSize(.small)
                                } else {
                                    Label("获取总部物料", systemImage: "square.and.arrow.down")
                                }
                            }
                            .disabled(isFetchingCatalog)
                            .accessibilityLabel("获取总部物料")
                        }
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
            .batchBottomToolbar(isActive: isBatchMode, items: {
                var items: [BatchActionItem] = [
                    BatchActionItem(
                        id: "move",
                        title: "移动",
                        isDisabled: selectedIds.isEmpty
                    ) {
                        showBatchMoveSheet = true
                    }
                ]
                if store.canHideInventory {
                    items.append(
                        BatchActionItem(
                            id: "hide",
                            title: batchAllHidden ? "恢复" : "隐藏",
                            isDisabled: selectedIds.isEmpty
                        ) {
                            store.batchSetInventoryHidden(ids: selectedIds, hidden: !batchAllHidden)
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
            }())
        }
        .task(id: store.activeStoreId) {
            savedStocktakeDraft = StocktakeDraft.load(storeId: store.activeStoreId)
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
            .presentationDetents([.large])
            .glassSheetStyle()
            .tint(AppTheme.brand(for: scheme))
        }
        .sheet(isPresented: $showStocktake, onDismiss: {
            savedStocktakeDraft = StocktakeDraft.load(storeId: store.activeStoreId)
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
                StocktakeDraft.clear(storeId: store.activeStoreId)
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
        .alert("已获取总部物料", isPresented: $showFetchCatalogConfirm) {
            Button("取消", role: .cancel) {}
            Button("导入") {
                store.batchImportMaterialCatalog()
            }
        } message: {
            Text("总部物料共 \(fetchCatalogTotal) 项，可新增 \(fetchCatalogNewCount) 项，已存在跳过 \(fetchCatalogSkipped) 项。是否导入到本店仓库？（新增初始库存 0）")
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
                if store.isInventoryHidden(item.id) {
                    HiddenBrandBadge()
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
            withAnimation(AppMotion.spring(response: 0.28, dampingFraction: 0.85, reduceMotion: reduceMotion)) {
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


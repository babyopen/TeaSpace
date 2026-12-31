import SwiftUI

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
    // 按门店隔离的暂存键，防止 A 店暂存被带到 B 店提交改错库存（与 Web getStocktakeDraftKey 对齐）
    static func storageKey(storeId: String) -> String {
        "teaspace_stocktake_draft_v1_\(ShopStore.sanitizeStoreId(storeId))"
    }

    let savedAt: String
    let selectedCategory: String
    let bookMap: [String: Double]
    let counts: [String: String]
    let filterMode: String
    let searchText: String?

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

    static func load(storeId: String) -> StocktakeDraft? {
        guard let data = UserDefaults.standard.data(forKey: storageKey(storeId: storeId)),
              let draft = try? JSONDecoder().decode(StocktakeDraft.self, from: data),
              !draft.counts.isEmpty else { return nil }
        return draft
    }

    func save(storeId: String) {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: Self.storageKey(storeId: storeId))
        }
    }

    static func clear(storeId: String) {
        UserDefaults.standard.removeObject(forKey: storageKey(storeId: storeId))
    }
}

struct StocktakeSheet: View {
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
    @State private var showExitConfirm = false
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
            _searchText = State(initialValue: draft.searchText ?? "")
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

    // 账面基准：恢复暂存时以暂存 bookMap 为准，新盘点为打开时库存快照；
    // 盘点期间库存被改动（同步/其他端）不影响差异计算，与 Web 一致
    private func bookQty(_ item: InventoryItem) -> Double {
        round2(bookMap[item.id] ?? item.qty)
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
            let d = round2(actual - bookQty(item))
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
                return round2(actual - bookQty(item)) != 0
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
            .insetGroupedSheetList()
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("仓库盘点")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $searchText, prompt: "搜索盘点原料名、分类或单位...")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        if stats.counted > 0 {
                            showExitConfirm = true
                        } else {
                            dismiss()
                        }
                    }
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
        .confirmationDialog(
            "已录入 \(stats.counted) 项实盘，确定退出盘点？",
            isPresented: $showExitConfirm,
            titleVisibility: .visible
        ) {
            Button("暂存进度，稍后继续") {
                saveDraftAndDismiss()
            }
            Button("直接退出，丢弃已录入", role: .destructive) {
                dismiss()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("直接退出将丢弃本次已录入的实盘数量（已保存的暂存不受影响）。")
        }
        .interactiveDismissDisabled(stats.counted > 0)
    }

    private func stocktakeRow(_ item: InventoryItem) -> some View {
        let actual = parsedCount(item.id)
        let diff = actual.map { round2($0 - bookQty(item)) }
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
                        Text("账面 \(formatNum(bookQty(item))) \(item.unit)")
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
                counts[item.id] = formatNum(bookQty(item))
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
            let d = round2(actual - bookQty(item))
            guard d != 0 else { continue }
            let sign = d > 0 ? "+\(formatNum(d))" : formatNum(d)
            diffLines.append("• \(item.name)：账面 \(formatNum(bookQty(item)))\(item.unit) → 实盘 \(formatNum(actual))\(item.unit)（\(sign)）")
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
            filterMode: filterMode,
            searchText: searchText
        )
        draft.save(storeId: store.activeStoreId)
        store.showToast("已暂存盘点进度（已核对 \(s.counted) 项），可随时继续")
        dismiss()
    }

    private func commitStocktake() {
        let s = stats
        var diffs: [StocktakeDiffItem] = []
        for item in scopedItems {
            guard let actual = parsedCount(item.id) else { continue }
            let book = bookQty(item)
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
        StocktakeDraft.clear(storeId: store.activeStoreId)
        store.showToast(s.diff > 0
            ? "盘点完成：核对 \(s.counted) 项，更新 \(s.diff) 项（已留档）"
            : "盘点完成：核对 \(s.counted) 项，账实相符（已留档）")
        dismiss()
    }
}

struct StocktakeHistorySheet: View {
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



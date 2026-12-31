import SwiftUI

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
    @State private var summary: String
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
    @State private var pendingRemovePortionIndex: Int?

    private var isDirty: Bool {
        if let existing {
            return title != existing.title
                || category != existing.category
                || storage != existing.storage
                || shelfLife != existing.shelfLife
                || yieldInfo != existing.yieldInfo
                || summary != existing.summary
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
            || !summary.trimmingCharacters(in: .whitespaces).isEmpty
            || !tips.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    // 与 Web 必填对齐：标题与制作步骤必填；份量名不可为空
    private var isFormValid: Bool {
        !title.trimmingCharacters(in: .whitespaces).isEmpty
            && !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && variants.allSatisfy { !$0.size.trimmingCharacters(in: .whitespaces).isEmpty }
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
            _summary = State(initialValue: d.summary)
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
            _summary = State(initialValue: "")
            _content = State(initialValue: "")
            _tips = State(initialValue: "")
            _variants = State(initialValue: [])
        }
    }

    var body: some View {
        GlassEditorSheet(
            title: existing == nil ? "新增备料" : "编辑备料",
            saveLabel: existing == nil ? "保存" : "保存修改",
            saveDisabled: !isFormValid,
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
                TextField("摘要说明（一句话概括备料重点）", text: $summary)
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
                                    requestRemovePortion(at: idx)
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
                                requestRemovePortion(at: idx)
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
                    .disabled(!isFormValid)
                }
                .glassSheetRowBackground()
            }
        }
        .alert(
            "移除份量",
            isPresented: Binding(
                get: { pendingRemovePortionIndex != nil },
                set: { if !$0 { pendingRemovePortionIndex = nil } }
            )
        ) {
            Button("取消", role: .cancel) {
                pendingRemovePortionIndex = nil
            }
            Button("移除", role: .destructive) {
                if let idx = pendingRemovePortionIndex {
                    removePortion(at: idx)
                }
                pendingRemovePortionIndex = nil
            }
        } message: {
            let size = pendingRemovePortionIndex.flatMap { variants.indices.contains($0) ? variants[$0].size : nil } ?? ""
            Text("确定移除份量「\(size)」吗？该份量的配比与参考出杯将一并删除。")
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

    private func requestRemovePortion(at idx: Int) {
        guard variants.indices.contains(idx) else { return }
        let v = variants[idx]
        let hasContent = !v.ingredients.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !v.yieldInfo.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if hasContent {
            pendingRemovePortionIndex = idx
        } else {
            removePortion(at: idx)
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
            summary: summary.trimmingCharacters(in: .whitespaces),
            content: content,
            tips: tips,
            yieldInfo: yieldInfo,
            variants: variants,
            version: existing?.version,
            revisions: existing?.revisions
        )
    }
}

struct PrepHistorySheet: View {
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

/// 备料二级页底部弹出 Sheet 包装容器
struct PrepSheetWrapper: View {
    @Environment(\.dismiss) private var dismiss
    var onBatchModeChange: ((Bool) -> Void)? = nil
    @State private var selectedDetent: PresentationDetent = .large
    @State private var isBatchMode = false

    var body: some View {
        NavigationStack {
            PrepView(onBatchModeChange: { active in
                isBatchMode = active
                onBatchModeChange?(active)
            })
                .navigationTitle("备料标准")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    if !isBatchMode {
                        ToolbarItem(placement: .topBarLeading) {
                            Button {
                                dismiss()
                            } label: {
                                Image(systemName: "chevron.left")
                                    .font(.body.weight(.semibold))
                            }
                            .accessibilityLabel("返回")
                        }
                    }
                }
        }
        .presentationDetents([.large], selection: $selectedDetent)
        .glassSheetStyle()
    }
}

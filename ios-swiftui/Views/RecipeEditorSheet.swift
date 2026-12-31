import SwiftUI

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


import SwiftUI
import PhotosUI

struct MaterialCatalogSettingsPage: View {
    @EnvironmentObject private var store: ShopStore

    @State private var name = ""
    @State private var category = ""
    @State private var unit = "袋"
    @State private var spec = ""
    @State private var shelfLife = ""
    @State private var minQtyText = "3"
    @State private var note = ""
    @State private var editingItem: MaterialCatalogItem?

    private var isDirty: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !spec.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !shelfLife.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var catalog: [MaterialCatalogItem] {
        store.state.materialCatalog ?? []
    }

    private var categories: [String] {
        let list = store.state.settings.inventoryCategories
        return list.isEmpty ? ["小料"] : list
    }

    var body: some View {
        InsetSheetContainer(
            title: "总部物料库",
            detents: [.medium, .large],
            initialDetent: .large,
            isDirty: isDirty
        ) {
            Section {
                Label(store.brandDataEditNotice, systemImage: "building.2")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .insetGroupedRow()

            Section {
                TextField("物料名称 *", text: $name)
                Picker("分类", selection: $category) {
                    ForEach(categories, id: \.self) { cat in
                        Text(cat).tag(cat)
                    }
                }
                TextField("单位（如：袋/瓶/盒）", text: $unit)
                TextField("规格（选填）", text: $spec)
                TextField("保质期（选填）", text: $shelfLife)
                HStack {
                    Text("建议预警值")
                    Spacer()
                    TextField("3", text: $minQtyText)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                }
                TextField("备注（选填）", text: $note)
                Button {
                    addItem()
                } label: {
                    Text("添加到总部物料库")
                        .frame(maxWidth: .infinity)
                        .fontWeight(.semibold)
                }
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .insetGroupedRow()

            Section {
                if catalog.isEmpty {
                    Text("暂无标准物料。添加后，各门店可在仓库中一键拉取与导入。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(catalog) { item in
                        Button {
                            editingItem = item
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack {
                                    Text(item.name)
                                        .font(.body.weight(.semibold))
                                        .foregroundStyle(.primary)
                                    Spacer()
                                    Text(item.category)
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(.primary)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 2)
                                        .background(.secondary.opacity(0.14), in: Capsule())
                                }
                                Text(metaLine(for: item))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button(role: .destructive) {
                                deleteItem(id: item.id)
                            } label: {
                                Label("删除", systemImage: "trash")
                            }
                            Button {
                                editingItem = item
                            } label: {
                                Label("修改", systemImage: "pencil")
                            }
                            .tint(.orange)
                        }
                    }
                }
            }
            .insetGroupedRow()
        }
        .onAppear {
            if category.isEmpty {
                category = categories.first ?? "小料"
            }
        }
        .sheet(item: $editingItem) { item in
            MaterialCatalogEditSheet(
                item: item,
                categories: categories
            ) { updated in
                updateItem(updated)
            }
            .glassSheetStyle()
        }
    }

    private func metaLine(for item: MaterialCatalogItem) -> String {
        var parts = ["单位：\(item.unit.isEmpty ? "袋" : item.unit)"]
        if !item.spec.isEmpty { parts.append("规格：\(item.spec)") }
        if !item.shelfLife.isEmpty { parts.append("保质期：\(item.shelfLife)") }
        if item.minQty > 0 {
            let q = item.minQty.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(item.minQty)) : String(item.minQty)
            parts.append("预警≤\(q)")
        }
        return parts.joined(separator: " · ")
    }

    private func addItem() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let newItem = MaterialCatalogItem(
            id: "mc_\(UUID().uuidString.prefix(8))",
            name: trimmed,
            category: category.isEmpty ? (categories.first ?? "小料") : category,
            unit: unit.trimmingCharacters(in: .whitespaces).isEmpty ? "袋" : unit.trimmingCharacters(in: .whitespaces),
            spec: spec.trimmingCharacters(in: .whitespaces),
            shelfLife: shelfLife.trimmingCharacters(in: .whitespaces),
            minQty: max(0, Double(minQtyText) ?? 0),
            note: note.trimmingCharacters(in: .whitespaces)
        )
        var list = store.state.materialCatalog ?? []
        list.insert(newItem, at: 0)
        store.state.materialCatalog = list
        store.saveNow(triggerCloudPush: true)
        name = ""
        spec = ""
        shelfLife = ""
        note = ""
        store.showToast("已添加到总部物料库：\(trimmed)")
    }

    private func updateItem(_ updated: MaterialCatalogItem) {
        var list = store.state.materialCatalog ?? []
        guard let idx = list.firstIndex(where: { $0.id == updated.id }) else { return }
        list[idx] = updated
        store.state.materialCatalog = list
        store.saveNow(triggerCloudPush: true)
        store.showToast("已修改总部物料：\(updated.name)")
    }

    private func deleteItem(id: String) {
        var list = store.state.materialCatalog ?? []
        list.removeAll { $0.id == id }
        store.state.materialCatalog = list
        store.saveNow(triggerCloudPush: true)
        store.showToast("已删除总部物料")
    }
}

private struct MaterialCatalogEditSheet: View {
    @Environment(\.dismiss) private var dismiss

    let item: MaterialCatalogItem
    let categories: [String]
    let onSave: (MaterialCatalogItem) -> Void

    @State private var name: String
    @State private var category: String
    @State private var unit: String
    @State private var spec: String
    @State private var shelfLife: String
    @State private var minQtyText: String
    @State private var note: String

    private var displayCategories: [String] {
        if !item.category.isEmpty && !categories.contains(item.category) {
            return [item.category] + categories
        }
        return categories
    }

    private var isDirty: Bool {
        name != item.name
            || category != item.category
            || unit != item.unit
            || spec != item.spec
            || shelfLife != item.shelfLife
            || note != item.note
            || (max(0, Double(minQtyText) ?? 0)) != item.minQty
    }

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    init(
        item: MaterialCatalogItem,
        categories: [String],
        onSave: @escaping (MaterialCatalogItem) -> Void
    ) {
        self.item = item
        self.categories = categories
        self.onSave = onSave
        _name = State(initialValue: item.name)
        _category = State(initialValue: item.category.isEmpty ? (categories.first ?? "小料") : item.category)
        _unit = State(initialValue: item.unit)
        _spec = State(initialValue: item.spec)
        _shelfLife = State(initialValue: item.shelfLife)
        let q = item.minQty.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(item.minQty)) : String(item.minQty)
        _minQtyText = State(initialValue: item.minQty > 0 ? q : "0")
        _note = State(initialValue: item.note)
    }

    var body: some View {
        InsetSheetContainer(
            title: "修改总部物料",
            detents: [.medium, .large],
            initialDetent: .large,
            isDirty: isDirty,
            leadingToolbar: {
                Button("保存") {
                    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmed.isEmpty else { return }
                    let updated = MaterialCatalogItem(
                        id: item.id,
                        name: trimmed,
                        category: category.isEmpty ? (displayCategories.first ?? "小料") : category,
                        unit: unit.trimmingCharacters(in: .whitespaces).isEmpty ? "袋" : unit.trimmingCharacters(in: .whitespaces),
                        spec: spec.trimmingCharacters(in: .whitespaces),
                        shelfLife: shelfLife.trimmingCharacters(in: .whitespaces),
                        minQty: max(0, Double(minQtyText) ?? 0),
                        note: note.trimmingCharacters(in: .whitespaces)
                    )
                    onSave(updated)
                    dismiss()
                }
                .fontWeight(.semibold)
                .disabled(!canSave)
            }
        ) {
            Section {
                TextField("物料名称 *", text: $name)
                Picker("分类", selection: $category) {
                    ForEach(displayCategories, id: \.self) { cat in
                        Text(cat).tag(cat)
                    }
                }
                TextField("单位（如：袋/瓶/盒）", text: $unit)
                TextField("规格（选填）", text: $spec)
                TextField("保质期（选填）", text: $shelfLife)
                HStack {
                    Text("建议预警值")
                    Spacer()
                    TextField("3", text: $minQtyText)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                }
                TextField("备注（选填）", text: $note)
            }
            .insetGroupedRow()
        }
    }
}

// MARK: - 外观与主题二级页（纯原生 SwiftUI Inset Grouped Form）

struct AppearanceSettingsView: View {
    @EnvironmentObject private var store: ShopStore
    @Environment(\.colorScheme) private var scheme
    @AppStorage(AppTheme.cardOpacityStorageKey) private var storedCardOpacity: Double = 0
    @State private var pickedPhoto: PhotosPickerItem?

    private let accentPresets: [(hex: String, color: Color, label: String)] = [
        (hex: "", color: Color(hex: "#007AFF", scheme: .light) ?? .accentColor, label: "默认蓝"),
        (hex: "#C86D2D", color: Color(hex: "#C86D2D", scheme: .light) ?? .orange, label: "琥珀橙"),
        (hex: "#2F7D5B", color: Color(hex: "#2F7D5B", scheme: .light) ?? .green, label: "茶韵青"),
        (hex: "#C2416C", color: Color(hex: "#C2416C", scheme: .light) ?? .pink, label: "洛神粉"),
        (hex: "#6D4CC2", color: Color(hex: "#6D4CC2", scheme: .light) ?? .purple, label: "香芋紫"),
        (hex: "#4A433D", color: Color(hex: "#4A433D", scheme: .light) ?? .gray, label: "焙茶灰")
    ]

    private var hasCustomBg: Bool {
        !store.state.settings.customBg.isEmpty
    }

    var body: some View {
        InsetSheetContainer(
            title: "外观与主题",
            detents: [.medium, .large],
            initialDetent: .medium
        ) {
            Section {
                Picker("外观模式", selection: Binding(
                    get: { store.state.settings.themeMode },
                    set: { newMode in
                        let prevSuppress = store.suppressCloudAutoPush
                        store.suppressCloudAutoPush = true
                        store.state.settings.themeMode = newMode
                        store.suppressCloudAutoPush = prevSuppress
                    }
                )) {
                    Text("自动").tag("auto")
                    Text("浅色").tag("light")
                    Text("深色").tag("dark")
                }
                .pickerStyle(.segmented)
                .onChange(of: store.state.settings.themeMode) { _, newMode in
                    if store.isCloudSignedIn && !store.isApplyingCloudPull && newMode != (store.cloudUser?.prefs?.themeMode ?? "") {
                        store.markUserSyncPending("themeMode")
                        Task { _ = await store.cloudUpdateUserPrefs(themeMode: newMode) }
                    }
                }
            }
            .insetGroupedRow()

            Section {
                HStack(spacing: 12) {
                    Text("自定义主题色")
                    Spacer()
                    if !store.state.settings.accentColor.isEmpty {
                        Button("恢复默认") {
                            applyAccent("", toast: "已恢复默认主题色")
                        }
                        .font(.caption.weight(.semibold))
                        .buttonStyle(.borderless)
                    }
                    ColorPicker(
                        "",
                        selection: Binding(
                            get: { AppTheme.brand(for: scheme) },
                            set: { newColor in
                                let hex = newColor.toHexString
                                if !hex.isEmpty {
                                    applyAccent(hex, toast: nil)
                                }
                            }
                        ),
                        supportsOpacity: false
                    )
                    .labelsHidden()
                }

                HStack(spacing: 14) {
                    ForEach(accentPresets, id: \.hex) { preset in
                        let isSelected = AppTheme.sanitizeHex(store.state.settings.accentColor) == preset.hex
                        Button {
                            applyAccent(preset.hex, toast: preset.hex.isEmpty ? "已恢复默认主题色" : "已更换主题色")
                        } label: {
                            Circle()
                                .fill(preset.color)
                                .frame(width: 28, height: 28)
                                .overlay(
                                    Circle()
                                        .strokeBorder(
                                            scheme == .dark ? Color.white : Color.primary.opacity(0.65),
                                            lineWidth: isSelected ? 2 : 0
                                        )
                                )
                                .overlay(
                                    Circle()
                                        .stroke(preset.color.opacity(0.65), lineWidth: isSelected ? 2 : 0)
                                        .padding(-3)
                                )
                                .contentShape(Circle().inset(by: -6))
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(preset.label)
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                    Spacer()
                }
                .padding(.vertical, 4)
            }
            .insetGroupedRow()

            Section {
                HStack {
                    PhotosPicker(selection: $pickedPhoto, matching: .images) {
                        Label("更换背景照片", systemImage: "photo")
                            .foregroundStyle(.primary)
                    }
                    .buttonStyle(.plain)
                    Spacer()
                    if hasCustomBg {
                        Button("恢复默认") {
                            store.clearCustomBackground()
                        }
                        .font(.caption.weight(.semibold))
                        .buttonStyle(.borderless)
                    }
                }

                if hasCustomBg {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("卡片背景不透明度")
                            Spacer()
                            Text("\(Int(round(AppTheme.resolvedCardOpacity(stored: storedCardOpacity, scheme: scheme) * 100)))%")
                                .font(.caption.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                            if storedCardOpacity >= 0.40 {
                                Button("默认") {
                                    storedCardOpacity = 0
                                }
                                .font(.caption.weight(.semibold))
                                .buttonStyle(.borderless)
                            }
                        }
                        Slider(
                            value: Binding(
                                get: { AppTheme.resolvedCardOpacity(stored: storedCardOpacity, scheme: scheme) },
                                set: { storedCardOpacity = $0 }
                            ),
                            in: 0.45...0.95,
                            step: 0.05
                        )
                    }
                    .padding(.vertical, 2)
                }
            } footer: {
                Text("仅在使用自定义背景照片时可调节卡片背景不透明度。")
            }
            .insetGroupedRow()
        }
        .onChange(of: pickedPhoto) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self) {
                    store.setCustomBackground(data)
                }
                pickedPhoto = nil
            }
        }
    }

    private func applyAccent(_ hex: String, toast: String?) {
        let prevSuppress = store.suppressCloudAutoPush
        store.suppressCloudAutoPush = true
        store.state.settings.accentColor = hex
        store.suppressCloudAutoPush = prevSuppress
        if let toast { store.showToast(toast) }
        if store.isCloudSignedIn {
            store.markUserSyncPending("accentColor")
            Task { _ = await store.cloudUpdateUserPrefs(accentColor: hex) }
        }
    }
}

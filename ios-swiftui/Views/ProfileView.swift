import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

struct ProfileView: View {
    @EnvironmentObject private var store: ShopStore
    @Environment(\.colorScheme) private var scheme

    @State private var showAccountSheet = false
    @State private var showPrinterSheet = false
    @State private var showAISettingsSheet = false
    @State private var activeCategoryDomain: CategoryDomainSheet?
    @State private var showCloudSyncSheet = false
    @State private var showWebDAVSheet = false
    @State private var showExportSheet = false
    @State private var includePrinterSecret = false
    @State private var showImporter = false
    @State private var importMode: ImportMode = .merge
    @State private var showImportModeDialog = false
    @State private var pendingImport: PendingImportFile?
    @State private var pendingImportError: String?

    private enum ImportMode {
        case merge
        case replace
    }
    @State private var showResetConfirm = false
    @State private var showAbout = false
    @State private var showUpdateSheet = false
    @State private var pickedPhoto: PhotosPickerItem?

    private let warnOptions: [(label: String, minutes: Int)] = [
        ("15 分钟", 15),
        ("30 分钟", 30),
        ("1 小时", 60),
        ("2 小时", 120),
        ("4 小时", 240),
        ("8 小时", 480),
        ("12 小时", 720),
        ("24 小时", 1440)
    ]

    private let accentPresets: [(hex: String, color: Color, label: String)] = [
        (hex: "", color: Color(red: 0.784, green: 0.427, blue: 0.176), label: "默认琥珀"),
        (hex: "#2F7D5B", color: Color(red: 0.184, green: 0.490, blue: 0.357), label: "茶韵青"),
        (hex: "#3B6FD8", color: Color(red: 0.231, green: 0.435, blue: 0.847), label: "海盐蓝"),
        (hex: "#C2416C", color: Color(red: 0.761, green: 0.255, blue: 0.424), label: "洛神粉"),
        (hex: "#6D4CC2", color: Color(red: 0.427, green: 0.298, blue: 0.761), label: "香芋紫"),
        (hex: "#4A433D", color: Color(red: 0.290, green: 0.263, blue: 0.239), label: "焙茶灰")
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    // 账号卡片
                    profileSection {
                        if store.isCloudSignedIn {
                            HStack(spacing: 8) {
                                Button {
                                    showAccountSheet = true
                                } label: {
                                    HStack(spacing: 14) {
                                        AccountAvatarView(
                                            avatarRaw: store.state.account.avatar,
                                            fallbackName: store.state.account.userName,
                                            size: 56
                                        )

                                        VStack(alignment: .leading, spacing: 3) {
                                            HStack(spacing: 8) {
                                                Text(store.state.account.userName.isEmpty ? (store.cloudUser?.displayName ?? "店长") : store.state.account.userName)
                                                    .font(.headline.weight(.bold))
                                                    .foregroundStyle(.primary)
                                                    .lineLimit(1)
                                                Text(store.cloudUser?.roleLabel ?? (store.state.account.role.isEmpty ? "店长" : store.state.account.role))
                                                    .font(.caption2.weight(.semibold))
                                                    .foregroundStyle(AppTheme.brand(for: scheme))
                                                    .padding(.horizontal, 8)
                                                    .padding(.vertical, 2)
                                                    .background(AppTheme.brand(for: scheme).opacity(0.14), in: Capsule())
                                            }
                                            Text(store.cloudStore?.name ?? store.state.account.storeName)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                            Text("账号：\(store.cloudUser?.username ?? (store.state.account.phone.isEmpty ? "未绑定" : store.state.account.phone))")
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                        }
                                        Spacer()
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)

                                if let offlineMsg = store.cloudOfflineBanner {
                                    Button {
                                        store.showToast(offlineMsg, isError: false)
                                    } label: {
                                        Image(systemName: "wifi.slash")
                                            .font(.system(size: 13, weight: .semibold))
                                            .foregroundStyle(AppTheme.statusWarning(for: scheme))
                                            .frame(width: 28, height: 28)
                                            .background(AppTheme.statusWarning(for: scheme).opacity(0.22), in: Circle())
                                            .overlay(
                                                Circle()
                                                    .strokeBorder(AppTheme.statusWarning(for: scheme).opacity(0.35), lineWidth: 0.75)
                                            )
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel(offlineMsg)
                                }

                                Button {
                                    showAccountSheet = true
                                } label: {
                                    Image(systemName: "chevron.right")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.tertiary)
                                        .padding(.leading, 2)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 14)
                        } else {
                            VStack(spacing: 10) {
                                Image(systemName: "person.circle")
                                    .font(.system(size: 44))
                                    .foregroundStyle(.secondary)
                                Text("当前未登录")
                                    .font(.headline)
                                Text("登录后可显示门店与员工身份，便于交接班管理。")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .multilineTextAlignment(.center)
                                Button {
                                    store.offlineGuestMode = false
                                } label: {
                                    Text("立即登录 / 绑定门店")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(AppTheme.onBrand(for: scheme))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 10)
                                        .background(AppTheme.brand(for: scheme), in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 16)
                        }
                    }

                    // 门店数据概览
                    profileSection {
                        HStack(spacing: 10) {
                            statColumn(label: "配方数", value: store.state.recipes.count)
                            Rectangle()
                                .fill(Color.primary.opacity(scheme == .dark ? 0.08 : 0.06))
                                .frame(width: 0.5, height: 32)
                            statColumn(label: "原料种数", value: store.state.inventory.count)
                            Rectangle()
                                .fill(Color.primary.opacity(scheme == .dark ? 0.08 : 0.06))
                                .frame(width: 0.5, height: 32)
                            statColumn(label: "效期批次", value: store.state.batches.count)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 14)
                    }

                    // 常规与外观
                    profileSection("常规与外观") {
                        HStack {
                            Label("外观主题", systemImage: "paintbrush")
                            Spacer()
                            Picker("", selection: $store.state.settings.themeMode) {
                                Text("自动").tag("auto")
                                Text("浅色").tag("light")
                                Text("深色").tag("dark")
                            }
                            .pickerStyle(.segmented)
                            .frame(width: 170)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 11)

                        softDivider

                        HStack {
                            Label("临期提醒阈值", systemImage: "bell.badge")
                            Spacer()
                            Picker("", selection: $store.state.settings.expiryWarningMinutes) {
                                ForEach(warnOptions, id: \.minutes) { opt in
                                    Text(opt.label).tag(opt.minutes)
                                }
                            }
                            .pickerStyle(.menu)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)

                        softDivider

                        HStack {
                            PhotosPicker(selection: $pickedPhoto, matching: .images) {
                                Label("更换背景照片", systemImage: "photo")
                                    .foregroundStyle(.primary)
                            }
                            Spacer()
                            if !store.state.settings.customBg.isEmpty {
                                Button("恢复默认") {
                                    store.clearCustomBackground()
                                }
                                .font(.caption.weight(.semibold))
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)

                        softDivider

                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Label("自定义主题色", systemImage: "paintpalette")
                                Spacer()
                                if !store.state.settings.accentColor.isEmpty {
                                    Button("恢复默认") {
                                        store.state.settings.accentColor = ""
                                        store.showToast("已恢复默认主题色")
                                    }
                                    .font(.caption.weight(.semibold))
                                }
                                ColorPicker(
                                    "",
                                    selection: Binding(
                                        get: { AppTheme.brand(for: scheme) },
                                        set: { newColor in
                                            let hex = newColor.toHexString
                                            if !hex.isEmpty {
                                                store.state.settings.accentColor = hex
                                            }
                                        }
                                    ),
                                    supportsOpacity: false
                                )
                                .labelsHidden()
                            }

                            HStack(spacing: 10) {
                                ForEach(accentPresets, id: \.hex) { preset in
                                    let isSelected = AppTheme.sanitizeHex(store.state.settings.accentColor) == preset.hex
                                    Button {
                                        store.state.settings.accentColor = preset.hex
                                        store.showToast(preset.hex.isEmpty ? "已恢复默认主题色" : "已更换主题色")
                                    } label: {
                                        Circle()
                                            .fill(preset.color)
                                            .frame(width: 24, height: 24)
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
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel(preset.label)
                                }
                                Spacer()
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                    }

                    // 分类设置
                    profileSection("分类设置") {
                        menuRow(icon: "book.closed", color: .brown, title: "配方设置 · 分类管理") {
                            activeCategoryDomain = CategoryDomainSheet(domain: .recipe, title: "配方分类管理")
                        }
                        softDivider
                        menuRow(icon: "shippingbox", color: .teal, title: "仓库设置 · 分类管理") {
                            activeCategoryDomain = CategoryDomainSheet(domain: .inventory, title: "仓库分类管理")
                        }
                        softDivider
                        menuRow(icon: "tray.full", color: .indigo, title: "备料设置 · 分类管理") {
                            activeCategoryDomain = CategoryDomainSheet(domain: .prep, title: "备料分类管理")
                        }
                    }

                    // 打印与 AI
                    profileSection("打印与 AI") {
                        menuRow(icon: "printer", color: .blue, title: "飞鹅云标签打印") {
                            showPrinterSheet = true
                        }
                        softDivider
                        menuRow(icon: "sparkles", color: .purple, title: "AI 助手与模型") {
                            showAISettingsSheet = true
                        }
                    }

                    // 数据管理
                    profileSection("数据管理") {
                        if store.isCloudSignedIn, let u = store.cloudUser {
                            let name = store.cloudStore?.name ?? store.state.account.storeName
                            menuRow(
                                icon: "arrow.triangle.2.circlepath.icloud",
                                color: .orange,
                                title: "门店云同步",
                                subtitle: "\(u.roleLabel) · \(name)（v\(store.cloudConfig.dataVersion)）"
                            ) {
                                showCloudSyncSheet = true
                            }
                            softDivider
                        }
                        let webdavLast = store.loadWebDAVConfig().config.lastBackupAt
                        menuRow(
                            icon: "icloud.and.arrow.up",
                            color: .indigo,
                            title: "WebDAV 云备份",
                            subtitle: webdavLast.isEmpty ? nil : "上次备份：\(webdavLast)"
                        ) {
                            showWebDAVSheet = true
                        }
                        softDivider
                        menuRow(icon: "square.and.arrow.up", color: .blue, title: "导出 JSON 备份") {
                            includePrinterSecret = false
                            showExportSheet = true
                        }
                        softDivider
                        menuRow(icon: "doc.badge.plus", color: .green, title: "增量导入数据") {
                            pendingImport = nil
                            pendingImportError = nil
                            showImportModeDialog = false
                            importMode = .merge
                            showImporter = true
                        }
                        softDivider
                        menuRow(icon: "square.and.arrow.down", color: .purple, title: "恢复数据备份（覆盖）") {
                            pendingImport = nil
                            pendingImportError = nil
                            showImportModeDialog = false
                            importMode = .replace
                            showImporter = true
                        }
                        softDivider
                        menuRow(icon: "arrow.counterclockwise", color: .red, title: "重置为默认示范数据", isDestructive: true) {
                            showResetConfirm = true
                        }
                    }

                    // 关于
                    profileSection("关于") {
                        menuRow(icon: "arrow.triangle.2.circlepath", color: .mint, title: "检查新版本") {
                            showUpdateSheet = true
                        }
                        softDivider
                        menuRow(icon: "info.circle", color: .gray, title: "关于 Tea Space") {
                            showAbout = true
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .background { AmbientBackgroundView() }
            .navigationTitle("我的")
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
        .sheet(isPresented: $showAccountSheet) {
            AccountEditorSheet(account: $store.state.account)
                .glassSheetStyle()
                .tint(AppTheme.brand(for: scheme))
        }
        .sheet(isPresented: $showPrinterSheet) {
            PrinterSettingsSheet(printer: $store.state.settings.printer) {
                await store.printTestLabel()
            }
            .glassSheetStyle()
            .tint(AppTheme.brand(for: scheme))
        }
        .sheet(isPresented: $showAISettingsSheet) {
            AISettingsSheet(ai: $store.state.settings.ai)
                .glassSheetStyle()
                .tint(AppTheme.brand(for: scheme))
        }
        .sheet(item: $activeCategoryDomain) { item in
            CategoryManagerSheet(domain: item.domain, title: item.title)
                .glassSheetStyle()
                .tint(AppTheme.brand(for: scheme))
        }
        .sheet(isPresented: $showCloudSyncSheet) {
            CloudSyncSheet()
                .glassSheetStyle()
                .tint(AppTheme.brand(for: scheme))
        }
        .sheet(isPresented: $showWebDAVSheet) {
            WebDAVSettingsSheet()
                .glassSheetStyle()
                .tint(AppTheme.brand(for: scheme))
        }
        .sheet(isPresented: $showExportSheet) {
            ExportBackupSheet(includePrinterSecret: $includePrinterSecret)
                .presentationDetents([.medium, .large])
                .glassSheetStyle()
                .tint(AppTheme.brand(for: scheme))
        }
        .sheet(isPresented: $showUpdateSheet) {
            AppUpdateSheet()
                .presentationDetents([.medium, .large])
                .glassSheetStyle()
                .tint(AppTheme.brand(for: scheme))
        }
        .sheet(isPresented: $showImporter, onDismiss: {
            // 等待 sheet 转场动画彻底结束再弹 alert，避免 SwiftUI 首次导入吞掉弹窗
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.28) {
                if let err = pendingImportError {
                    pendingImportError = nil
                    store.showToast(err, isError: true)
                } else if pendingImport != nil {
                    showImportModeDialog = true
                }
            }
        }) {
            JSONDocumentPicker { result in
                switch result {
                case .success(let file):
                    pendingImport = file
                    pendingImportError = nil
                case .failure(let error):
                    pendingImport = nil
                    pendingImportError = "读取文件失败：\(error.localizedDescription)"
                }
                showImporter = false
            } onCancel: {
                pendingImport = nil
                pendingImportError = nil
                showImporter = false
            }
            .ignoresSafeArea()
        }
        .alert(
            importMode == .merge ? "增量合并数据" : "覆盖恢复数据",
            isPresented: $showImportModeDialog,
            presenting: pendingImport
        ) { file in
            if importMode == .merge {
                Button("确认合并") {
                    _ = store.importJSON(file.data, merge: true)
                    pendingImport = nil
                }
            } else {
                Button("确认覆盖", role: .destructive) {
                    _ = store.importJSON(file.data, merge: false)
                    pendingImport = nil
                }
            }
            Button("取消", role: .cancel) {
                pendingImport = nil
            }
        } message: { file in
            if importMode == .merge {
                Text("已读取「\(file.name)」（\(file.formattedSize)）。将保留本地已有内容，仅合并新增的配方、原料、效期批次、备料和分类。")
            } else {
                Text("已读取「\(file.name)」（\(file.formattedSize)）。将用备份文件内容覆盖当前数据，未导出的改动会被替换。")
            }
        }
        .confirmationDialog("确定重置为默认示范数据？", isPresented: $showResetConfirm, titleVisibility: .visible) {
            Button("重置为示范数据", role: .destructive) {
                store.resetDemoData()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("当前自定义配方、库存与效期记录将被示范数据覆盖。")
        }
        .alert("Tea Space", isPresented: $showAbout) {
            Button("知道了", role: .cancel) {}
        } message: {
            Text("版本 v\(ShopState.appVersion)（\(ShopState.appBuildDate)）\n纯原生 SwiftUI · Apple HIG & Liquid Glass\n飞鹅云 UKEY 已启用 Keychain 安全存储\n数据键：\(ShopState.storageKey)")
        }
    }

    private func statColumn(label: String, value: Int) -> some View {
        VStack(spacing: 2) {
            Text(label)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
            Text("\(value)")
                .font(.title3.weight(.bold))
                .foregroundStyle(.primary)
        }
        .frame(maxWidth: .infinity)
    }

    private func profileSection<Content: View>(
        _ title: String? = nil,
        @ViewBuilder content: () -> Content
    ) -> some View {
        let hasCustomBg = !store.state.settings.customBg.isEmpty
        return VStack(alignment: .leading, spacing: 8) {
            if let title {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(hasCustomBg ? Color.primary.opacity(0.90) : .secondary)
                    .padding(.horizontal, hasCustomBg ? 10 : 14)
                    .padding(.vertical, hasCustomBg ? 3 : 0)
                    .background {
                        if hasCustomBg {
                            Capsule()
                                .fill(.ultraThinMaterial)
                                .overlay(
                                    Capsule()
                                        .fill(scheme == .dark ? Color.black.opacity(0.28) : Color.white.opacity(0.55))
                                )
                        }
                    }
                    .padding(.horizontal, hasCustomBg ? 4 : 0)
            }
            VStack(spacing: 0) {
                content()
            }
            .background {
                UnifiedCardBackground(hasCustomBg: hasCustomBg)
            }
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
    }

    private var softDivider: some View {
        SoftCardDivider(leading: 56, trailing: 16)
    }

    private func menuRow(
        icon: String,
        color: Color,
        title: String,
        subtitle: String? = nil,
        isDestructive: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(color)
                    .frame(width: 28, height: 28)
                    .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .foregroundStyle(isDestructive ? Color(.systemRed) : .primary)
                    if let subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 通用头像渲染组件（缓存解码 Base64 图片或回退首字）

struct AccountAvatarView: View {
    @Environment(\.colorScheme) private var scheme
    let avatarRaw: String
    let fallbackName: String
    let size: CGFloat

    @State private var avatarImage: UIImage?

    var body: some View {
        Group {
            if let avatarImage {
                Image(uiImage: avatarImage)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size, height: size)
                    .clipShape(Circle())
            } else {
                Circle()
                    .fill(AppTheme.brand(for: scheme))
                    .frame(width: size, height: size)
                    .overlay(
                        Text(String((fallbackName.isEmpty ? "茶" : fallbackName).prefix(1)))
                            .font(.system(size: size * 0.42, weight: .bold))
                            .foregroundStyle(AppTheme.onBrand(for: scheme))
                    )
            }
        }
        .task(id: avatarRaw) {
            let trimmed = avatarRaw.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                avatarImage = nil
            } else {
                avatarImage = await Base64ImageHelper.decodeAsync(trimmed)
            }
        }
    }
}

struct ExportBackupSheet: View {
    @EnvironmentObject private var store: ShopStore
    @Environment(\.dismiss) private var dismiss
    @Binding var includePrinterSecret: Bool

    private var jsonText: String {
        store.exportJSONString(includePrinterSecret: includePrinterSecret) ?? ""
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Toggle("包含飞鹅云打印机密钥（UKEY）", isOn: $includePrinterSecret)
                    .font(.subheadline)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)

                Text("备份已包含账号头像与自定义背景图数据（Base64），默认不包含飞鹅云 UKEY。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 10)

                Divider()

                ScrollView {
                    Text(jsonText)
                        .font(.system(.caption, design: .monospaced))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                        .textSelection(.enabled)
                }
            }
            .navigationTitle("导出 JSON 备份")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    Button("复制") {
                        UIPasteboard.general.string = jsonText
                        store.showToast("已复制 JSON 备份")
                    }
                    ShareLink(
                        item: jsonText,
                        preview: SharePreview("teaspace-backup.json")
                    ) {
                        Image(systemName: "square.and.arrow.up")
                    }
                }
            }
        }
    }
}

struct CategoryDomainSheet: Identifiable {
    let id = UUID()
    let domain: ShopStore.CategoryDomain
    let title: String
}

struct CategoryManagerSheet: View {
    @EnvironmentObject private var store: ShopStore
    @Environment(\.dismiss) private var dismiss

    let domain: ShopStore.CategoryDomain
    let title: String

    @State private var newName = ""
    @State private var renamingOld: String?
    @State private var renamingText = ""
    @State private var editMode: EditMode = .inactive

    private var list: [String] {
        store.categories(for: domain)
    }

    var body: some View {
        NavigationStack {
            List {
                Section("新增分类") {
                    HStack {
                        TextField("输入新分类名称...", text: $newName)
                        Button("添加") {
                            store.addCategory(newName, domain: domain)
                            newName = ""
                        }
                        .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
                .glassSheetRowBackground()

                Section(editMode == .active ? "按住右侧手柄上下拖动排序" : "左滑重命名/删除，或点击右上角「排序」") {
                    ForEach(list, id: \.self) { cat in
                        HStack {
                            Text(cat)
                                .font(.body)
                            Spacer()
                        }
                        .contentShape(Rectangle())
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button(role: .destructive) {
                                store.deleteCategory(cat, domain: domain)
                            } label: {
                                Label("删除", systemImage: "trash")
                            }
                            Button {
                                renamingOld = cat
                                renamingText = cat
                            } label: {
                                Label("重命名", systemImage: "pencil")
                            }
                            .tint(.orange)
                        }
                    }
                    .onMove { source, destination in
                        store.moveCategories(from: source, to: destination, domain: domain)
                    }
                    .onDelete { offsets in
                        for idx in offsets {
                            store.deleteCategory(list[idx], domain: domain)
                        }
                    }
                }
                .glassSheetRowBackground()
            }
            .scrollContentBackground(.hidden)
            .environment(\.editMode, $editMode)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(editMode == .active ? "完成排序" : "排序") {
                        withAnimation {
                            editMode = (editMode == .active) ? .inactive : .active
                        }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
            .alert("重命名分类", isPresented: Binding(
                get: { renamingOld != nil },
                set: { if !$0 { renamingOld = nil } }
            )) {
                TextField("新名称", text: $renamingText)
                Button("取消", role: .cancel) { renamingOld = nil }
                Button("确定") {
                    if let old = renamingOld {
                        store.renameCategory(from: old, to: renamingText, domain: domain)
                    }
                    renamingOld = nil
                }
            }
        }
    }
}

struct AccountEditorSheet: View {
    @EnvironmentObject private var store: ShopStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @Binding var account: AccountInfo

    @State private var pickedAvatar: PhotosPickerItem?
    @State private var showLogoutConfirm = false
    @State private var showChangePwdSheet = false
    @State private var showBindEmailSheet = false
    @State private var showCreateMemberSheet = false
    @State private var members: [CloudMember] = []
    @State private var resetPwdMember: CloudMember? = nil
    @State private var resetPwdText = ""
    @State private var memberStatusMsg: (ok: Bool, text: String)? = nil

    private var displayName: String {
        let trimmed = account.userName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? (store.cloudUser?.displayName ?? "店长") : trimmed
    }

    private var subtitleText: String {
        let storeLabel = store.cloudStore?.name ?? account.storeName
        let userLabel = store.cloudUser?.username ?? account.phone
        let parts = [storeLabel, userLabel]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return parts.isEmpty ? "未绑定门店与账号" : parts.joined(separator: " · ")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(spacing: 10) {
                        PhotosPicker(selection: $pickedAvatar, matching: .images) {
                            ZStack(alignment: .bottomTrailing) {
                                AccountAvatarView(
                                    avatarRaw: account.avatar,
                                    fallbackName: account.userName,
                                    size: 92
                                )
                                Image(systemName: "camera.fill")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(.primary)
                                    .frame(width: 28, height: 28)
                                    .background(.regularMaterial, in: Circle())
                                    .overlay(
                                        Circle()
                                            .strokeBorder(Color.primary.opacity(scheme == .dark ? 0.2 : 0.12), lineWidth: 0.75)
                                    )
                                    .offset(x: 2, y: 2)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("更换头像图片")

                        VStack(spacing: 4) {
                            Text(displayName)
                                .font(.title2.weight(.bold))
                                .foregroundStyle(.primary)
                                .multilineTextAlignment(.center)
                            Text(subtitleText)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }

                        if !account.avatar.isEmpty {
                            Button("恢复默认文字头像", role: .destructive) {
                                store.clearAccountAvatar()
                            }
                            .font(.caption.weight(.medium))
                            .padding(.top, 2)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 10, trailing: 16))
                }

                Section {
                    accountFieldRow(
                        icon: "storefront.fill",
                        title: "门店名称",
                        placeholder: "输入门店名称",
                        text: $account.storeName
                    )
                    accountFieldRow(
                        icon: "person.text.rectangle.fill",
                        title: "店员昵称",
                        placeholder: "输入昵称",
                        text: $account.userName
                    )
                    if store.isCloudSignedIn {
                        HStack(spacing: 12) {
                            Image(systemName: "briefcase.fill")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .frame(width: 28, height: 28)
                                .background(Color.primary.opacity(scheme == .dark ? 0.1 : 0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            Text("职位/角色")
                                .font(.body)
                                .foregroundStyle(.primary)
                            Spacer()
                            Text(store.cloudUser?.roleLabel ?? (account.role.isEmpty ? "店长" : account.role))
                                .font(.body)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 2)
                    } else {
                        accountFieldRow(
                            icon: "briefcase.fill",
                            title: "职位/角色",
                            placeholder: "如：店长",
                            text: $account.role
                        )
                    }
                    accountFieldRow(
                        icon: "phone.fill",
                        title: "联系电话",
                        placeholder: "电话 / 员工账号",
                        text: $account.phone,
                        keyboardType: .phonePad
                    )
                }
                .glassSheetRowBackground()

                if store.isCloudSignedIn {
                    Section("账号安全") {
                        HStack {
                            Label("绑定邮箱", systemImage: "envelope")
                            Spacer()
                            if let email = store.cloudUser?.email, !email.isEmpty, store.cloudUser?.emailVerified == true {
                                Text(email)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            } else {
                                Text("未绑定邮箱")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Button {
                            showBindEmailSheet = true
                        } label: {
                            Label((store.cloudUser?.emailVerified == true && !(store.cloudUser?.email ?? "").isEmpty) ? "更换绑定邮箱" : "绑定验证邮箱", systemImage: "envelope.badge")
                        }
                        Button {
                            showChangePwdSheet = true
                        } label: {
                            Label("修改登录密码", systemImage: "key")
                        }
                    }
                    .glassSheetRowBackground()
                }

                if store.isCloudSignedIn, store.isCloudOwner, let user = store.cloudUser {
                    Section("成员与角色管理") {
                        Button {
                            showCreateMemberSheet = true
                        } label: {
                            Label("新增成员 / 角色账号", systemImage: "person.badge.plus")
                        }

                        Button {
                            Task { await refreshMembers() }
                        } label: {
                            Label("刷新成员列表", systemImage: "arrow.clockwise")
                        }

                        if let memberStatusMsg {
                            Label(
                                memberStatusMsg.text,
                                systemImage: memberStatusMsg.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
                            )
                            .font(.caption)
                            .foregroundStyle(memberStatusMsg.ok ? .green : .red)
                        }

                        if members.isEmpty {
                            Text("暂无成员数据，点击「刷新成员列表」或新增成员。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(members) { m in
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack(spacing: 8) {
                                        Text(m.displayName)
                                            .font(.subheadline.weight(.medium))
                                        Text(m.roleLabel)
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(m.isOwner ? AppTheme.brand(for: scheme) : .secondary)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background((m.isOwner ? AppTheme.brand(for: scheme) : Color.secondary).opacity(0.14), in: Capsule())
                                        if !m.active {
                                            Text("已停用")
                                                .font(.caption2)
                                                .foregroundStyle(.red)
                                        }
                                        Spacer()
                                        Text(m.username)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                    if m.userId != user.userId {
                                        HStack(spacing: 12) {
                                            Button(m.isOwner ? "设为只读" : "设为店长") {
                                                let nextRole = m.isOwner ? "viewer" : "owner"
                                                Task {
                                                    let r = await store.cloudUpdateMember(userId: m.userId, role: nextRole)
                                                    memberStatusMsg = (r.ok, r.message)
                                                    if r.ok { await refreshMembers() }
                                                }
                                            }
                                            .font(.caption)
                                            .buttonStyle(.borderless)

                                            Button(m.active ? "停用" : "启用") {
                                                Task {
                                                    let r = await store.cloudUpdateMember(userId: m.userId, active: !m.active)
                                                    memberStatusMsg = (r.ok, r.message)
                                                    if r.ok { await refreshMembers() }
                                                }
                                            }
                                            .font(.caption)
                                            .foregroundStyle(m.active ? Color.orange : Color.green)
                                            .buttonStyle(.borderless)

                                            Button("重设密码") {
                                                resetPwdMember = m
                                                resetPwdText = ""
                                            }
                                            .font(.caption)
                                            .buttonStyle(.borderless)
                                        }
                                    }
                                }
                                .padding(.vertical, 2)
                            }
                        }
                    }
                    .glassSheetRowBackground()
                }

                Section {
                    Button(role: .destructive) {
                        showLogoutConfirm = true
                    } label: {
                        Text("切换门店 / 退出登录")
                            .font(.body.weight(.medium))
                            .frame(maxWidth: .infinity, alignment: .center)
                    }
                }
                .glassSheetRowBackground()
            }
            .scrollContentBackground(.hidden)
            .navigationTitle("门店与账号")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        let nextStoreName = account.storeName.trimmingCharacters(in: .whitespacesAndNewlines)
                        let oldCloudStoreName = (store.cloudStore?.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                        store.saveNow()
                        if store.isCloudSignedIn && store.isCloudOwner && !nextStoreName.isEmpty && nextStoreName != oldCloudStoreName {
                            Task {
                                _ = await store.cloudUpdateStoreName(nextStoreName)
                            }
                        }
                        dismiss()
                    }
                }
            }
            .onAppear {
                if store.isCloudSignedIn && store.isCloudOwner {
                    Task { await refreshMembers() }
                }
            }
            .onChange(of: pickedAvatar) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self) {
                        store.setAccountAvatar(data)
                    }
                    pickedAvatar = nil
                }
            }
            .sheet(isPresented: $showCreateMemberSheet) {
                CloudCreateMemberSheet {
                    Task { await refreshMembers() }
                }
                .glassSheetStyle()
                .tint(AppTheme.brand(for: scheme))
            }
            .sheet(isPresented: $showChangePwdSheet) {
                CloudChangePasswordSheet()
                    .glassSheetStyle()
                    .tint(AppTheme.brand(for: scheme))
            }
            .sheet(isPresented: $showBindEmailSheet) {
                CloudBindEmailSheet()
                    .glassSheetStyle()
                    .tint(AppTheme.brand(for: scheme))
            }
            .alert("重设成员密码", isPresented: Binding(
                get: { resetPwdMember != nil },
                set: { if !$0 { resetPwdMember = nil; resetPwdText = "" } }
            )) {
                SecureField("新密码（至少 6 位）", text: $resetPwdText)
                Button("取消", role: .cancel) {
                    resetPwdMember = nil
                    resetPwdText = ""
                }
                Button("确认重设") {
                    guard let member = resetPwdMember else { return }
                    let pwd = resetPwdText
                    resetPwdMember = nil
                    resetPwdText = ""
                    Task {
                        let r = await store.cloudUpdateMember(userId: member.userId, password: pwd)
                        memberStatusMsg = (r.ok, r.message)
                        if r.ok { store.showToast("已重设「\(member.displayName)」密码") }
                    }
                }
            } message: {
                Text("将为成员「\(resetPwdMember?.displayName ?? "")」设置新密码。")
            }
            .confirmationDialog("确定退出当前门店账号？", isPresented: $showLogoutConfirm, titleVisibility: .visible) {
                Button("切换门店 / 退出登录", role: .destructive) {
                    Task {
                        await store.cloudLogout()
                        dismiss()
                    }
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("当前门店数据已保存在独立沙盒中，下次登录可继续恢复。")
            }
        }
    }

    private func refreshMembers() async {
        let res = await store.cloudListMembers()
        if res.ok {
            members = res.members
            if let current = memberStatusMsg, !current.ok {
                memberStatusMsg = nil
            }
        } else {
            memberStatusMsg = (false, res.message)
        }
    }

    private func accountFieldRow(
        icon: String,
        title: String,
        placeholder: String,
        text: Binding<String>,
        keyboardType: UIKeyboardType = .default
    ) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 28, height: 28)
                .background(
                    Color.primary.opacity(scheme == .dark ? 0.14 : 0.07),
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                )
            Text(title)
                .foregroundStyle(.primary)
            Spacer(minLength: 12)
            TextField(placeholder, text: text)
                .multilineTextAlignment(.trailing)
                .foregroundStyle(.secondary)
                .keyboardType(keyboardType)
        }
    }
}

struct PrinterSettingsSheet: View {
    @EnvironmentObject private var store: ShopStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @Binding var printer: PrinterSettings
    let onTestPrint: () async -> (ok: Bool, message: String)

    @State private var bindKey = ""
    @State private var isTesting = false
    @State private var showEmergencyDirect = false
    @State private var testResult: (ok: Bool, message: String)? = nil

    private var canEditBinding: Bool {
        !store.isCloudSignedIn || store.isCloudOwner
    }

    private var hasDirectCreds: Bool {
        !printer.user.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !printer.ukey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var regionBinding: Binding<String> {
        Binding(
            get: { printer.regionValue },
            set: { next in
                printer.region = (next == "cn") ? "cn" : "intl"
            }
        )
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("启用标签打印", isOn: $printer.enabled)
                        .disabled(!canEditBinding)

                    HStack {
                        Text("接口节点")
                        Spacer()
                        Picker("", selection: regionBinding) {
                            Text("国内节点").tag("cn")
                            Text("国际节点").tag("intl")
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 170)
                        .disabled(!canEditBinding)
                    }

                    TextField("SN（打印机编号）", text: $printer.sn)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .disabled(!canEditBinding)

                    if canEditBinding {
                        SecureField("KEY（打印机识别码，绑定用）", text: $bindKey)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                } header: {
                    HStack {
                        Text("飞鹅云打印机")
                        Spacer()
                        if canEditBinding {
                            Button {
                                withAnimation(.easeInOut(duration: 0.18)) {
                                    showEmergencyDirect.toggle()
                                }
                            } label: {
                                Image(systemName: hasDirectCreds ? "key.horizontal.fill" : "key.horizontal")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(hasDirectCreds ? AppTheme.brand(for: scheme) : .secondary)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("应急直连")
                        }
                    }
                } footer: {
                    if store.isCloudSignedIn && !store.isCloudOwner {
                        Text("当前为只读成员，仅可查询状态与发送打印任务；绑定或修改节点需由店长操作。")
                    } else {
                        Text("开发者账号与密钥已托管于云端，无需在此填写；首次使用请填入机身背面的 SN 与 KEY 点击「绑定并测试」。")
                    }
                }
                .glassSheetRowBackground()

                if canEditBinding && showEmergencyDirect {
                    Section {
                        TextField("USER", text: $printer.user)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        SecureField("UKEY", text: $printer.ukey)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        TextField("API URL（选填）", text: $printer.apiUrl)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.URL)
                    }
                    .glassSheetRowBackground()
                }

                Section("标签纸规格") {
                    Stepper("纸宽：\(printer.paperWidth) mm", value: $printer.paperWidth, in: 20...120, step: 5)
                    Stepper("纸高：\(printer.paperHeight) mm", value: $printer.paperHeight, in: 15...120, step: 5)
                    Stepper("打印份数：\(printer.copies)", value: $printer.copies, in: 1...20)
                    Picker("方向", selection: $printer.direction) {
                        Text("正向（1）").tag(1)
                        Text("反向（0）").tag(0)
                    }
                }
                .glassSheetRowBackground()

                if let result = testResult {
                    Section("检测结果") {
                        Label(
                            result.message,
                            systemImage: result.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
                        )
                        .font(.subheadline)
                        .foregroundStyle(result.ok ? .green : .red)
                    }
                    .glassSheetRowBackground()
                }

                Section {
                    if store.isCloudSignedIn && store.isCloudOwner {
                        Button {
                            runBindAndTest()
                        } label: {
                            HStack {
                                Label("绑定并测试连接", systemImage: "link.badge.plus")
                                if isTesting {
                                    Spacer()
                                    ProgressView()
                                }
                            }
                        }
                        .disabled(isTesting || printer.sn.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || bindKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }

                    Button {
                        runTest(isStatus: true)
                    } label: {
                        HStack {
                            Label("测试连接（查询状态）", systemImage: "wifi")
                            if isTesting && (!store.isCloudOwner || bindKey.isEmpty) {
                                Spacer()
                                ProgressView()
                            }
                        }
                    }
                    .disabled(isTesting || !printer.isConfigured)

                    Button {
                        runTest(isStatus: false)
                    } label: {
                        Label("发送测试标签", systemImage: "printer")
                    }
                    .disabled(isTesting || !printer.isConfigured)
                }
                .glassSheetRowBackground()
            }
            .scrollContentBackground(.hidden)
            .navigationTitle("飞鹅云标签打印")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        trimFields()
                        store.saveNow()
                        dismiss()
                    }
                }
            }
        }
    }

    private func trimFields() {
        printer.sn = printer.sn.trimmingCharacters(in: .whitespacesAndNewlines)
        bindKey = bindKey.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func runBindAndTest() {
        trimFields()
        isTesting = true
        testResult = nil
        let sn = printer.sn
        let key = bindKey
        let region = printer.regionValue
        Task {
            let bindRes = await store.bindFeiePrinter(sn: sn, key: key, region: region)
            if bindRes.ok {
                let statusRes = await store.queryPrinterStatus()
                await MainActor.run {
                    bindKey = ""
                    testResult = (statusRes.ok, statusRes.ok ? "\(bindRes.message) · \(statusRes.message)" : "\(bindRes.message)（状态查询：\(statusRes.message)）")
                    isTesting = false
                }
            } else {
                await MainActor.run {
                    testResult = (false, bindRes.message)
                    isTesting = false
                }
            }
        }
    }

    private func runTest(isStatus: Bool) {
        trimFields()
        isTesting = true
        testResult = nil
        Task {
            let res = isStatus ? await store.queryPrinterStatus() : await onTestPrint()
            await MainActor.run {
                testResult = res
                isTesting = false
            }
        }
    }
}


struct AppUpdateSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    private enum UpdateState {
        case checking
        case upToDate(remoteVersion: String, build: Int?)
        case available(remoteVersion: String, build: Int?, notes: String, releaseURL: URL?, ipaURL: URL?)
        case failed(String)
    }

    @State private var state: UpdateState = .checking
    @State private var apiURLText: String = UserDefaults.standard.string(forKey: "teaspace_release_api_url") ?? ""

    /// 默认仓库 latest Releases API（apiURLText 为空时回退到此地址）
    private static let defaultReleaseAPIURL = "https://api.github.com/repos/babyopen/TeaSpace/releases/latest"

    private var currentVersion: String { ShopState.appVersion }
    private var currentBuild: Int {
        Int(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0") ?? 0
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("当前版本") {
                    HStack {
                        Text("Tea Space iOS")
                        Spacer()
                        Text("v\(currentVersion)\(currentBuild > 0 ? " (b\(currentBuild))" : "")")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(AppTheme.brand(for: scheme))
                    }
                }

                .glassSheetRowBackground()

                Section("检查结果") {
                    switch state {
                    case .checking:
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("正在检查新版本…")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    case .upToDate(let v, let b):
                        Label("已是最新版本 v\(v)\(b.map { " (b\($0))" } ?? "")", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    case .available(let v, let b, let notes, let releaseURL, let ipaURL):
                        VStack(alignment: .leading, spacing: 8) {
                            Label("发现新版本 v\(v)\(b.map { " (b\($0))" } ?? "")", systemImage: "arrow.down.circle.fill")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(AppTheme.brand(for: scheme))
                            if !notes.isEmpty {
                                Text(notes)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(6)
                            }
                            if let ipaURL {
                                Link(destination: ipaURL) {
                                    Label("下载最新 IPA", systemImage: "arrow.down.doc")
                                        .font(.subheadline.weight(.semibold))
                                }
                            } else if let releaseURL {
                                Link(destination: releaseURL) {
                                    Label("前往 Release 页面下载", systemImage: "safari")
                                        .font(.subheadline.weight(.semibold))
                                }
                            }
                            Text("提示：iOS 原生 SwiftUI 无法在 App 内热更新界面代码，下载 IPA 后仍需重新签名安装。")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 4)
                    case .failed(let message):
                        VStack(alignment: .leading, spacing: 6) {
                            Label(message, systemImage: "info.circle")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            Button("重新检查") {
                                Task { await checkForUpdate() }
                            }
                            .font(.subheadline.weight(.semibold))
                        }
                    }
                }
                .glassSheetRowBackground()

                Section {
                    DisclosureGroup("高级：自定义更新源（可选）") {
                        VStack(alignment: .leading, spacing: 8) {
                            TextField("填入 GitHub Releases latest API 地址", text: $apiURLText)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .font(.caption)
                            Button("保存并重新检查") {
                                let cleaned = apiURLText.trimmingCharacters(in: .whitespacesAndNewlines)
                                if !cleaned.isEmpty,
                                   (URL(string: cleaned)?.scheme?.lowercased() != "https" || (URL(string: cleaned)?.host ?? "").isEmpty) {
                                    state = .failed("更新接口必须为有效的 https:// 地址")
                                    return
                                }
                                UserDefaults.standard.set(cleaned, forKey: "teaspace_release_api_url")
                                Task { await checkForUpdate() }
                            }
                            .font(.caption.weight(.semibold))
                        }
                        .padding(.top, 4)
                    }
                }
                .glassSheetRowBackground()
            }
            .scrollContentBackground(.hidden)
            .navigationTitle("检查新版本")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
            .task {
                await checkForUpdate()
            }
        }
    }

    private func compareSemver(_ a: String, _ b: String) -> Int {
        let pa = a.trimmingCharacters(in: CharacterSet(charactersIn: "vV")).split(separator: ".").map { Int($0) ?? 0 }
        let pb = b.trimmingCharacters(in: CharacterSet(charactersIn: "vV")).split(separator: ".").map { Int($0) ?? 0 }
        let count = max(pa.count, pb.count)
        for i in 0..<count {
            let da = i < pa.count ? pa[i] : 0
            let db = i < pb.count ? pb[i] : 0
            if da != db { return da - db }
        }
        return 0
    }

    private func checkForUpdate() async {
        let customURL = apiURLText.trimmingCharacters(in: .whitespacesAndNewlines)
        let rawURL = customURL.isEmpty ? Self.defaultReleaseAPIURL : customURL
        guard let url = URL(string: rawURL), url.scheme == "https" else {
            state = .failed("更新地址无效，请检查「高级：自定义更新源」配置。")
            return
        }

        state = .checking
        do {
            var request = URLRequest(url: url)
            request.timeoutInterval = 8
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                state = .failed("更新接口返回异常状态，请稍后再试。")
                return
            }

            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                state = .failed("更新信息解析失败。")
                return
            }

            let tag = (json["tag_name"] as? String) ?? ""
            let notes = (json["body"] as? String) ?? ""
            let htmlURL = (json["html_url"] as? String).flatMap { URL(string: $0) }
            let assets = (json["assets"] as? [[String: Any]]) ?? []

            var latestBuild: Int? = nil
            var ipaURL: URL? = nil
            for asset in assets {
                let name = (asset["name"] as? String) ?? ""
                if name.lowercased().hasSuffix(".ipa") {
                    if let dl = asset["browser_download_url"] as? String, let u = URL(string: dl) {
                        ipaURL = u
                    }
                    if let range = name.range(of: #"-b(\d+)-"#, options: .regularExpression) {
                        let digits = name[range].filter(\.isNumber)
                        if let n = Int(digits) {
                            latestBuild = max(latestBuild ?? 0, n)
                        }
                    }
                }
            }

            let cleanRemote = tag.trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
            let cmp = compareSemver(cleanRemote, currentVersion)
            let hasNew = cmp > 0 || (cmp == 0 && (latestBuild ?? 0) > currentBuild && (latestBuild ?? 0) > 0)

            if hasNew {
                state = .available(
                    remoteVersion: cleanRemote.isEmpty ? currentVersion : cleanRemote,
                    build: latestBuild,
                    notes: notes,
                    releaseURL: htmlURL,
                    ipaURL: ipaURL
                )
            } else {
                state = .upToDate(remoteVersion: cleanRemote.isEmpty ? currentVersion : cleanRemote, build: latestBuild)
            }
        } catch {
            state = .failed("无法连接更新服务：\(error.localizedDescription)")
        }
    }
}

// MARK: - 原生 UIDocumentPicker（asCopy: true 规避 iOS 26 最近项目与侧载权限问题）

private struct PendingImportFile {
    let name: String
    let data: Data

    var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: Int64(data.count), countStyle: .file)
    }
}

private struct JSONDocumentPicker: UIViewControllerRepresentable {
    let onComplete: (Result<PendingImportFile, Error>) -> Void
    let onCancel: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onComplete: onComplete, onCancel: onCancel)
    }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        var types: [UTType] = [.json, .plainText, .text]
        if let jsonExt = UTType(filenameExtension: "json"), !types.contains(jsonExt) {
            types.insert(jsonExt, at: 0)
        }
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
        picker.allowsMultipleSelection = false
        picker.shouldShowFileExtensions = true
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onComplete: (Result<PendingImportFile, Error>) -> Void
        let onCancel: () -> Void
        private var didFinish = false

        init(onComplete: @escaping (Result<PendingImportFile, Error>) -> Void, onCancel: @escaping () -> Void) {
            self.onComplete = onComplete
            self.onCancel = onCancel
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            guard !didFinish else { return }
            didFinish = true
            guard let url = urls.first else {
                onComplete(.failure(NSError(domain: "TeaSpaceImport", code: -1, userInfo: [NSLocalizedDescriptionKey: "未选中任何文件"])))
                return
            }
            let fileName = url.lastPathComponent
            let didAccess = url.startAccessingSecurityScopedResource()
            DispatchQueue.global(qos: .userInitiated).async { [onComplete] in
                defer { if didAccess { url.stopAccessingSecurityScopedResource() } }
                do {
                    let data = try Data(contentsOf: url)
                    DispatchQueue.main.async {
                        onComplete(.success(PendingImportFile(name: fileName, data: data)))
                    }
                } catch {
                    DispatchQueue.main.async {
                        onComplete(.failure(error))
                    }
                }
            }
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            guard !didFinish else { return }
            didFinish = true
            onCancel()
        }
    }
}




struct WebDAVSettingsSheet: View {
    @EnvironmentObject private var store: ShopStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    @State private var config = WebDAVConfig()
    @State private var selection = WebDAVBackupSelection.businessOnly
    @State private var customBackupName = ""
    @State private var showUploadNameAlert = false
    @State private var password = ""
    @State private var isBusy = false
    @State private var statusResult: (ok: Bool, message: String)? = nil
    @State private var remoteFiles: [WebDAVRemoteFile] = []
    @State private var pendingRestore: (file: WebDAVRemoteFile, data: Data, merge: Bool)? = nil
    @State private var showRestoreAlert = false

    private var hasSensitiveAccountSelected: Bool {
        selection.aiConfig || selection.webdavConfig || selection.printerConfig
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("服务器配置（密码存储于 Keychain）") {
                    TextField("https://dav.jianguoyun.com/dav/", text: $config.serverUrl)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                    HStack(spacing: 8) {
                        Button {
                            config.serverUrl = "https://dav.jianguoyun.com/dav/"
                            store.showToast("已填入坚果云地址")
                        } label: {
                            Text("填入坚果云")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(AppTheme.brand(for: scheme))
                                .padding(.horizontal, 11)
                                .padding(.vertical, 6)
                                .glassControl(in: Capsule(), interactive: true)
                        }
                        .buttonStyle(.plain)
                    }
                    TextField("备份目录名（如 TeaSpaceBackups）", text: $config.remoteDir)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("账号 / 邮箱", text: $config.username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("密码 / 第三方应用密码", text: $password)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                .glassSheetRowBackground()

                Section {
                    HStack(spacing: 8) {
                        Button {
                            selection = .businessOnly
                        } label: {
                            Text("仅业务数据")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(AppTheme.brand(for: scheme))
                                .padding(.horizontal, 11)
                                .padding(.vertical, 5)
                                .glassControl(in: Capsule(), interactive: true)
                        }
                        .buttonStyle(.borderless)
                        Button {
                            selection = .all
                        } label: {
                            Text("全选")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.primary)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 5)
                                .glassControl(in: Capsule(), interactive: true)
                        }
                        .buttonStyle(.borderless)
                        Button {
                            selection = .none
                        } label: {
                            Text("清空")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 5)
                                .glassControl(in: Capsule(), interactive: true)
                        }
                        .buttonStyle(.borderless)
                        Spacer()
                        Text("已选 \(selection.selectedCount)/9")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 2)

                    Toggle(isOn: $selection.recipes) {
                        Label("配方（含分类与标签）", systemImage: "book.closed")
                    }
                    Toggle(isOn: $selection.inventory) {
                        Label("仓库（含分类与盘点）", systemImage: "shippingbox")
                    }
                    Toggle(isOn: $selection.batches) {
                        Label("效期批次", systemImage: "calendar.badge.clock")
                    }
                    Toggle(isOn: $selection.sopDocs) {
                        Label("备料 / SOP（含分类）", systemImage: "tray.full")
                    }
                    Toggle(isOn: $selection.account) {
                        Label("门店账号（含头像）", systemImage: "person.crop.circle")
                    }
                    Toggle(isOn: $selection.customBg) {
                        Label("自定义背景图", systemImage: "photo")
                    }
                    Toggle(isOn: $selection.aiConfig) {
                        Label("AI 模型账号与 Key", systemImage: "sparkles")
                    }
                    Toggle(isOn: $selection.webdavConfig) {
                        Label("WebDAV 账号与密码", systemImage: "externaldrive.badge.icloud")
                    }
                    Toggle(isOn: $selection.printerConfig) {
                        Label("飞鹅打印机账号与 UKEY", systemImage: "printer")
                    }
                } header: {
                    Text("上传模块筛选")
                } footer: {
                    if hasSensitiveAccountSelected {
                        Text("已勾选包含密钥/密码的账号模块，仅建议上传到你本人控制的私人网盘或 NAS。")
                    } else {
                        Text("默认不上传 AI Key、WebDAV 密码与打印机 UKEY；恢复时仅会更新备份内包含的模块。")
                    }
                }
                .glassSheetRowBackground()

                Section {
                    Button {
                        runTest()
                    } label: {
                        HStack {
                            Label("测试连接", systemImage: "wifi")
                            if isBusy { Spacer(); ProgressView() }
                        }
                    }
                    .disabled(isBusy)

                    Button {
                        guard selection.hasAnySelected else {
                            statusResult = (false, "请先勾选至少 1 个需要上传的模块")
                            return
                        }
                        if config.serverUrl.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            statusResult = (false, "请先填写 WebDAV 服务器地址")
                            return
                        }
                        if config.username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || password.isEmpty {
                            statusResult = (false, "请先填写账号和应用密码")
                            return
                        }
                        customBackupName = ""
                        showUploadNameAlert = true
                    } label: {
                        Label(
                            selection.hasAnySelected ? "立即上传备份（已选 \(selection.selectedCount) 项）" : "请先勾选至少 1 个模块",
                            systemImage: "icloud.and.arrow.up"
                        )
                    }
                    .disabled(isBusy || !selection.hasAnySelected)
                } header: {
                    if !config.lastBackupAt.isEmpty {
                        Text("上次备份：\(config.lastBackupAt)")
                    }
                } footer: {
                    Text("公网地址仅支持 HTTPS（局域网 NAS 支持 HTTP）。未勾选的模块不会上传，也不会在恢复时覆盖本地数据。")
                }
                .glassSheetRowBackground()

                if let statusResult {
                    Section("状态") {
                        Label(
                            statusResult.message,
                            systemImage: statusResult.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
                        )
                        .font(.subheadline)
                        .foregroundStyle(statusResult.ok ? .green : .red)
                    }
                    .glassSheetRowBackground()
                }

                Section {
                    Button {
                        runRefreshList()
                    } label: {
                        Label("刷新云端备份列表", systemImage: "arrow.clockwise")
                    }
                    .disabled(isBusy)

                    if remoteFiles.isEmpty {
                        Text("暂无已读取的云端备份")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(remoteFiles) { file in
                            VStack(alignment: .leading, spacing: 8) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(file.name)
                                        .font(.subheadline.weight(.medium))
                                        .lineLimit(1)
                                    let meta = [file.formattedSize, file.lastModified].filter { !$0.isEmpty }.joined(separator: " · ")
                                    if !meta.isEmpty {
                                        Text(meta)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                }
                                HStack(spacing: 10) {
                                    Button {
                                        runDownload(file: file, merge: true)
                                    } label: {
                                        Text("合并")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(AppTheme.brand(for: scheme))
                                            .padding(.horizontal, 14)
                                            .padding(.vertical, 6)
                                            .contentShape(Capsule())
                                            .glassControl(in: Capsule(), interactive: true)
                                    }
                                    .buttonStyle(.borderless)
                                    .opacity(isBusy ? 0.5 : 1)
                                    .disabled(isBusy)

                                    Button {
                                        runDownload(file: file, merge: false)
                                    } label: {
                                        Text("覆盖")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(Color(.systemRed))
                                            .padding(.horizontal, 14)
                                            .padding(.vertical, 6)
                                            .contentShape(Capsule())
                                            .glassControl(in: Capsule(), interactive: true)
                                    }
                                    .buttonStyle(.borderless)
                                    .opacity(isBusy ? 0.5 : 1)
                                    .disabled(isBusy)

                                    Spacer()
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                } header: {
                    Text("云端备份列表")
                }
                .glassSheetRowBackground()
            }
            .scrollContentBackground(.hidden)
            .navigationTitle("WebDAV 云备份")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        var toSave = config
                        toSave.backupSelection = selection
                        toSave.includeCustomBg = selection.customBg
                        _ = store.saveWebDAVConfig(toSave, password: password)
                        store.showToast("WebDAV 配置已保存")
                        dismiss()
                    }
                }
            }
            .onAppear {
                let loaded = store.loadWebDAVConfig()
                config = loaded.config
                selection = loaded.config.effectiveSelection
                password = loaded.password
            }
            .alert("上传云端备份", isPresented: $showUploadNameAlert) {
                TextField("自定义名称（选填，留空自动命名）", text: $customBackupName)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button("取消", role: .cancel) {}
                Button("开始上传") {
                    runUpload(fileName: customBackupName)
                }
            } message: {
                Text("填写后自动附加时间戳，如：配方备份_YYYYMMDD_HHMMSS.json")
            }
            .alert(
                pendingRestore?.merge == true ? "增量合并云端备份" : "覆盖恢复云端备份",
                isPresented: $showRestoreAlert
            ) {
                if let p = pendingRestore {
                    Button(p.merge ? "确认合并" : "确认覆盖", role: p.merge ? nil : .destructive) {
                        _ = store.importJSON(p.data, merge: p.merge)
                        pendingRestore = nil
                        dismiss()
                    }
                }
                Button("取消", role: .cancel) {
                    pendingRestore = nil
                }
            } message: {
                if let p = pendingRestore {
                    let modLabelMap: [String: String] = [
                        "recipes": "配方",
                        "inventory": "仓库",
                        "batches": "效期",
                        "sopDocs": "备料",
                        "account": "账号",
                        "customBg": "背景图",
                        "aiConfig": "AI 模型账号",
                        "webdavConfig": "WebDAV 账号",
                        "printerConfig": "打印机账号"
                    ]
                    let rootObj = (try? JSONSerialization.jsonObject(with: p.data)) as? [String: Any]
                    let rawMods = (rootObj?["_backupModules"] as? [String])?.filter { !$0.isEmpty }
                    if let rawMods, !rawMods.isEmpty {
                        let names = rawMods.compactMap { modLabelMap[$0] }.joined(separator: "、")
                        let targetDesc = names.isEmpty ? "指定模块" : names
                        if p.merge {
                            Text("检测到分模块备份「\(p.file.name)」，将按模块合并：\(targetDesc)。未包含的本地模块保持不变。")
                        } else {
                            Text("检测到分模块备份「\(p.file.name)」，将仅覆盖：\(targetDesc)。未包含的本地模块保持不变。")
                        }
                    } else if p.merge {
                        Text("将保留本地已有数据，并从「\(p.file.name)」合并新增的配方、原料、效期、备料与分类。")
                    } else {
                        Text("将用「\(p.file.name)」覆盖当前所有门店数据，未备份的本地修改会被替换。")
                    }
                }
            }
        }
    }

    private func runTest() {
        var toUse = config
        toUse.backupSelection = selection
        toUse.includeCustomBg = selection.customBg
        let saved = store.saveWebDAVConfig(toUse, password: password)
        config = saved
        isBusy = true
        statusResult = nil
        Task {
            let res = await store.testWebDAVConnection(saved, password: password)
            await MainActor.run {
                statusResult = res
                isBusy = false
            }
        }
    }

    private func runUpload(fileName: String = "") {
        guard selection.hasAnySelected else {
            statusResult = (false, "请先勾选至少 1 个需要上传的模块")
            return
        }
        var toUse = config
        toUse.backupSelection = selection
        toUse.includeCustomBg = selection.customBg
        let saved = store.saveWebDAVConfig(toUse, password: password)
        config = saved
        isBusy = true
        statusResult = (true, "正在上传备份…")
        Task {
            let res = await store.uploadWebDAVBackup(saved, password: password, customFileName: fileName)
            var refreshedFiles: [WebDAVRemoteFile]? = nil
            if res.ok {
                let listRes = await store.listWebDAVBackups(saved, password: password)
                if listRes.ok {
                    refreshedFiles = listRes.files
                }
            }
            await MainActor.run {
                statusResult = (res.ok, res.message)
                if let t = res.lastBackupAt { config.lastBackupAt = t }
                if let files = refreshedFiles { remoteFiles = files }
                isBusy = false
                if res.ok {
                    store.showToast("已上传云端备份")
                }
            }
        }
    }

    private func runRefreshList() {
        var toUse = config
        toUse.backupSelection = selection
        toUse.includeCustomBg = selection.customBg
        let saved = store.saveWebDAVConfig(toUse, password: password)
        config = saved
        isBusy = true
        Task {
            let res = await store.listWebDAVBackups(saved, password: password)
            await MainActor.run {
                statusResult = (res.ok, res.message)
                if res.ok { remoteFiles = res.files }
                isBusy = false
            }
        }
    }

    private func runDownload(file: WebDAVRemoteFile, merge: Bool) {
        isBusy = true
        statusResult = (true, "正在下载 \(file.name)…")
        Task {
            let res = await store.downloadWebDAVBackup(url: file.url, username: config.username, password: password)
            await MainActor.run {
                isBusy = false
                if res.ok, let data = res.data {
                    statusResult = (true, "已下载 \(file.name)")
                    pendingRestore = (file: file, data: data, merge: merge)
                    showRestoreAlert = true
                } else {
                    statusResult = (false, res.message)
                }
            }
        }
    }
}

// MARK: - CloudBase V2 门店云同步与多角色管理 Sheet

struct CloudSyncSheet: View {
    @EnvironmentObject private var store: ShopStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    @State private var statusMsg: (ok: Bool, text: String)? = nil
    @State private var showConflictAlert = false
    @State private var conflictRemoteVersion: Int? = nil

    var body: some View {
        NavigationStack {
            Form {
                if store.isCloudSignedIn, let user = store.cloudUser {
                    Section("同步状态") {
                        HStack {
                            Text("当前门店")
                                .font(.subheadline)
                            Spacer()
                            Text(store.cloudStore?.name ?? store.state.account.storeName)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        HStack {
                            Text("数据版本")
                                .font(.subheadline)
                            Spacer()
                            Text("v\(store.cloudConfig.dataVersion)")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(AppTheme.brand(for: scheme))
                        }
                        HStack {
                            Text("上次同步")
                                .font(.subheadline)
                            Spacer()
                            Text(store.cloudConfig.lastSyncAt.isEmpty ? "尚未同步" : store.cloudConfig.lastSyncAt)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        if store.cloudConfig.hasPendingPush {
                            Label("本地有待同步改动，网络恢复后将自动推送", systemImage: "clock.badge.exclamationmark")
                                .font(.caption)
                                .foregroundStyle(AppTheme.statusWarning(for: scheme))
                        }
                        if !user.isOwner {
                            Label("当前为只读成员，仅可拉取最新门店数据。", systemImage: "lock.fill")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .glassSheetRowBackground()

                    Section("数据同步") {
                        Button {
                            Task {
                                let r = await store.cloudIncrementalPull()
                                statusMsg = (r.ok, r.message)
                            }
                        } label: {
                            HStack {
                                Label("立即拉取云端增量", systemImage: "icloud.and.arrow.down")
                                if store.cloudSyncBusy { Spacer(); ProgressView() }
                            }
                        }
                        .disabled(store.cloudSyncBusy)

                        if user.isOwner {
                            Button {
                                Task {
                                    let r = await store.cloudIncrementalPush()
                                    if r.conflictCount > 0 {
                                        conflictRemoteVersion = store.cloudConfig.conflictVersion
                                        showConflictAlert = true
                                    } else {
                                        statusMsg = (r.ok, r.message)
                                    }
                                }
                            } label: {
                                Label("立即推送本地变更", systemImage: "icloud.and.arrow.up")
                            }
                            .disabled(store.cloudSyncBusy)

                            Toggle(
                                "数据变更后自动推送（2 秒防抖）",
                                isOn: Binding(
                                    get: { store.cloudConfig.autoSync },
                                    set: { enabled in
                                        var cfg = store.cloudConfig
                                        cfg.autoSync = enabled
                                        store.saveCloudConfig(cfg)
                                    }
                                )
                            )
                        }
                    }
                    .glassSheetRowBackground()
                } else {
                    Section {
                        Text("账号登录、改密与成员管理请点击「我的」页面顶部的账号卡片操作。")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .glassSheetRowBackground()
                }

                if let statusMsg {
                    Section("状态") {
                        Label(
                            statusMsg.text,
                            systemImage: statusMsg.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
                        )
                        .font(.subheadline)
                        .foregroundStyle(statusMsg.ok ? .green : .red)
                    }
                    .glassSheetRowBackground()
                }
            }
            .scrollContentBackground(.hidden)
            .navigationTitle("门店云同步")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
            .alert("云端版本冲突", isPresented: $showConflictAlert) {
                Button("先拉取云端") {
                    Task {
                        let r = await store.cloudIncrementalPull()
                        statusMsg = (r.ok, r.message)
                    }
                }
                Button("强制覆盖云端", role: .destructive) {
                    Task {
                        let r = await store.cloudPushData(force: true)
                        statusMsg = (r.ok, r.message)
                    }
                }
                Button("取消", role: .cancel) {}
            } message: {
                let remoteVer = conflictRemoteVersion.map { "v\($0)" } ?? "更高版本"
                Text("云端数据已更新为 \(remoteVer)，本地仍基于 v\(store.cloudConfig.dataVersion)。请选择先拉取最新云端数据，或强制用本机数据覆盖云端。")
            }
        }
    }
}

private struct CloudCreateMemberSheet: View {
    @EnvironmentObject private var store: ShopStore
    @Environment(\.dismiss) private var dismiss
    let onCreated: () -> Void

    @State private var username = ""
    @State private var displayName = ""
    @State private var password = ""
    @State private var role = "viewer"
    @State private var errorMsg = ""
    @State private var isBusy = false

    var body: some View {
        NavigationStack {
            Form {
                Section("成员账号信息") {
                    TextField("用户名（英文字母/数字）", text: $username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("显示昵称（如：吧台小李）", text: $displayName)
                    SecureField("初始密码（至少 6 位）", text: $password)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Picker("角色权限", selection: $role) {
                        Text("只读成员（仅查看/搜索/拉取）").tag("viewer")
                        Text("店长（完整编辑 + 成员管理）").tag("owner")
                    }
                }
                .glassSheetRowBackground()

                if !errorMsg.isEmpty {
                    Section {
                        Text(errorMsg)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                    .glassSheetRowBackground()
                }
            }
            .scrollContentBackground(.hidden)
            .navigationTitle("新增成员")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("创建") {
                        isBusy = true
                        errorMsg = ""
                        Task {
                            let r = await store.cloudCreateMember(
                                username: username,
                                password: password,
                                displayName: displayName.isEmpty ? username : displayName,
                                role: role
                            )
                            isBusy = false
                            if r.ok {
                                store.showToast("已创建成员账号")
                                onCreated()
                                dismiss()
                            } else {
                                errorMsg = r.message
                            }
                        }
                    }
                    .disabled(isBusy || username.trimmingCharacters(in: .whitespaces).isEmpty || password.count < 6)
                }
            }
        }
    }
}

private struct CloudChangePasswordSheet: View {
    @EnvironmentObject private var store: ShopStore
    @Environment(\.dismiss) private var dismiss

    @State private var oldPassword = ""
    @State private var newPassword = ""
    @State private var errorMsg = ""
    @State private var isBusy = false

    var body: some View {
        NavigationStack {
            Form {
                Section("修改当前账号密码") {
                    SecureField("原密码", text: $oldPassword)
                    SecureField("新密码（至少 6 位）", text: $newPassword)
                }
                .glassSheetRowBackground()

                if !errorMsg.isEmpty {
                    Section {
                        Text(errorMsg)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                    .glassSheetRowBackground()
                }
            }
            .scrollContentBackground(.hidden)
            .navigationTitle("修改密码")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        isBusy = true
                        errorMsg = ""
                        Task {
                            let r = await store.cloudChangePassword(oldPassword: oldPassword, newPassword: newPassword)
                            isBusy = false
                            if r.ok {
                                store.showToast("密码已修改")
                                dismiss()
                            } else {
                                errorMsg = r.message
                            }
                        }
                    }
                    .disabled(isBusy || oldPassword.isEmpty || newPassword.count < 6)
                }
            }
        }
    }
}

private struct CloudBindEmailSheet: View {
    @EnvironmentObject private var store: ShopStore
    @Environment(\.dismiss) private var dismiss

    @State private var email = ""
    @State private var code = ""
    @State private var sendCooldown = 0
    @State private var sendingCode = false
    @State private var isBusy = false
    @State private var errorMsg = ""

    private var currentVerifiedEmail: String? {
        guard store.cloudUser?.emailVerified == true,
              let current = store.cloudUser?.email,
              !current.isEmpty else { return nil }
        return current
    }

    private var canSubmit: Bool {
        !isBusy
            && !email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && code.trimmingCharacters(in: .whitespacesAndNewlines).count >= 4
    }

    var body: some View {
        NavigationStack {
            Form {
                if let current = currentVerifiedEmail {
                    Section("当前已绑定邮箱") {
                        Text(current)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .glassSheetRowBackground()
                }

                Section(currentVerifiedEmail == nil ? "绑定验证邮箱" : "更换绑定邮箱") {
                    TextField("请输入邮箱（163/QQ 等）", text: $email)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .textContentType(.emailAddress)

                    HStack {
                        TextField("6 位验证码", text: $code)
                            .keyboardType(.numberPad)
                            .textContentType(.oneTimeCode)
                        Button(sendCooldown > 0 ? "\(sendCooldown)s" : (sendingCode ? "发送中" : "发送验证码")) {
                            sendCode()
                        }
                        .font(.caption.weight(.semibold))
                        .disabled(sendingCode || sendCooldown > 0 || email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
                .glassSheetRowBackground()

                if !errorMsg.isEmpty {
                    Section {
                        Text(errorMsg)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                    .glassSheetRowBackground()
                }
            }
            .scrollContentBackground(.hidden)
            .navigationTitle(currentVerifiedEmail == nil ? "绑定邮箱" : "更换邮箱")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("确认绑定") {
                        submit()
                    }
                    .disabled(!canSubmit)
                }
            }
        }
    }

    private func startCooldown() {
        sendCooldown = 60
        Task {
            while sendCooldown > 0 {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                if sendCooldown > 0 { sendCooldown -= 1 }
            }
        }
    }

    private func sendCode() {
        let trimmed = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        errorMsg = ""
        sendingCode = true
        Task {
            let res = await store.cloudSendEmailCode(email: trimmed, purpose: "bind")
            sendingCode = false
            if res.ok {
                startCooldown()
                store.showToast(res.message)
            } else {
                errorMsg = res.message
            }
        }
    }

    private func submit() {
        errorMsg = ""
        isBusy = true
        Task {
            let res = await store.cloudBindEmail(email: email, code: code)
            isBusy = false
            if res.ok {
                store.showToast("邮箱已绑定")
                dismiss()
            } else {
                errorMsg = res.message
            }
        }
    }
}

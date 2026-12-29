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
    @State private var showSyncConflictAlert = false
    @State private var conflictRemoteVersion: Int? = nil
    @State private var showWebDAVSheet = false
    @State private var showExportSheet = false
    @State private var includePrinterSecret = false
    @State private var includeCustomBg = false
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
        (hex: "", color: Color(red: 0.000, green: 0.478, blue: 1.000), label: "默认蓝"),
        (hex: "#C86D2D", color: Color(red: 0.784, green: 0.427, blue: 0.176), label: "琥珀橙"),
        (hex: "#2F7D5B", color: Color(red: 0.184, green: 0.490, blue: 0.357), label: "茶韵青"),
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
                            .onChange(of: store.state.settings.themeMode) { _, newMode in
                                if store.isCloudSignedIn && !store.isApplyingCloudPull && newMode != (store.cloudUser?.prefs?.themeMode ?? "") {
                                    store.markUserSyncPending("themeMode")
                                    Task { _ = await store.cloudUpdateUserPrefs(themeMode: newMode) }
                                }
                            }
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
                                        if store.isCloudSignedIn {
                                            store.markUserSyncPending("accentColor")
                                            Task { _ = await store.cloudUpdateUserPrefs(accentColor: "") }
                                        }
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
                                                if store.isCloudSignedIn {
                                                    store.markUserSyncPending("accentColor")
                                                    Task { _ = await store.cloudUpdateUserPrefs(accentColor: hex) }
                                                }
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
                                        if store.isCloudSignedIn {
                                            store.markUserSyncPending("accentColor")
                                            Task { _ = await store.cloudUpdateUserPrefs(accentColor: preset.hex) }
                                        }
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
                        if store.isCloudSignedIn {
                            let lastSync = store.cloudConfig.lastSyncAt
                            let pending = store.cloudConfig.hasPendingPush ? " · 待同步" : ""
                            let verLabel = "品牌 v\(store.cloudConfig.brandRev ?? 0) · 门店 v\(store.cloudConfig.storeRev ?? store.cloudConfig.dataVersion)"
                            let subtitle = "\(verLabel) · \(lastSync.isEmpty ? "尚未同步" : lastSync)\(pending)"
                            HStack(spacing: 12) {
                                Image(systemName: "arrow.triangle.2.circlepath.icloud")
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .frame(width: 34, height: 34)
                                    .background(Color.orange, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                                VStack(alignment: .leading, spacing: 2) {
                                    Text("云同步")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.primary)
                                    Text(subtitle)
                                        .font(.caption)
                                        .foregroundStyle(store.cloudConfig.hasPendingPush ? AppTheme.statusWarning(for: scheme) : .secondary)
                                        .lineLimit(1)
                                }

                                Spacer(minLength: 6)

                                Button {
                                    Task {
                                        let pullRes = await store.cloudIncrementalPull()
                                        if pullRes.ok && !store.isCloudReadOnly {
                                            let pushRes = await store.cloudIncrementalPush()
                                            if pushRes.conflictCount > 0 {
                                                conflictRemoteVersion = store.cloudConfig.conflictVersion
                                                showSyncConflictAlert = true
                                            }
                                        }
                                    }
                                } label: {
                                    if store.cloudSyncBusy {
                                        ProgressView()
                                            .scaleEffect(0.8)
                                            .frame(width: 44, height: 28)
                                    } else {
                                        Text("同步")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(AppTheme.brand(for: scheme))
                                            .padding(.horizontal, 12)
                                            .frame(height: 28)
                                            .background(AppTheme.brand(for: scheme).opacity(0.12), in: Capsule())
                                    }
                                }
                                .buttonStyle(.plain)
                                .disabled(store.cloudSyncBusy)

                                Menu {
                                    Button {
                                        Task { _ = await store.cloudIncrementalPull() }
                                    } label: {
                                        Label("立即拉取云端增量", systemImage: "icloud.and.arrow.down")
                                    }
                                    if !store.isCloudReadOnly {
                                        Button {
                                            Task {
                                                let r = await store.cloudIncrementalPush()
                                                if r.conflictCount > 0 {
                                                    conflictRemoteVersion = store.cloudConfig.conflictVersion
                                                    showSyncConflictAlert = true
                                                }
                                            }
                                        } label: {
                                            Label("立即推送本地变更", systemImage: "icloud.and.arrow.up")
                                        }
                                        Toggle(
                                            "自动推送（2 秒防抖）",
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
                                } label: {
                                    Image(systemName: "ellipsis.circle")
                                        .font(.body)
                                        .foregroundStyle(.secondary)
                                        .frame(minWidth: 44, minHeight: 44)
                                        .contentShape(Rectangle())
                                }
                                .accessibilityLabel("更多同步选项")
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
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
                            includeCustomBg = false
                            showExportSheet = true
                        }
                        softDivider
                        menuRow(icon: "doc.badge.plus", color: .green, title: "增量导入数据") {
                            if store.isCloudSignedIn && !store.isCloudOwner {
                                store.showToast("当前为只读成员，无权修改门店数据", isError: true)
                                return
                            }
                            pendingImport = nil
                            pendingImportError = nil
                            showImportModeDialog = false
                            importMode = .merge
                            showImporter = true
                        }
                        softDivider
                        menuRow(icon: "square.and.arrow.down", color: .purple, title: "恢复数据备份（覆盖）") {
                            if store.isCloudSignedIn && !store.isCloudOwner {
                                store.showToast("当前为只读成员，无权修改门店数据", isError: true)
                                return
                            }
                            pendingImport = nil
                            pendingImportError = nil
                            showImportModeDialog = false
                            importMode = .replace
                            showImporter = true
                        }
                        softDivider
                        menuRow(icon: "trash", color: .red, title: "清空所有数据", isDestructive: true) {
                            if store.isCloudSignedIn && !store.isCloudOwner {
                                store.showToast("当前为只读成员，无权修改门店数据", isError: true)
                                return
                            }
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
        .alert("云端版本冲突", isPresented: $showSyncConflictAlert) {
            Button("采用云端数据") {
                Task { _ = await store.cloudIncrementalPull(preferRemote: true) }
            }
            Button("强制覆盖云端", role: .destructive) {
                Task { _ = await store.cloudIncrementalPush(force: true) }
            }
            Button("取消", role: .cancel) {}
        } message: {
            let remoteVer = conflictRemoteVersion.map { "v\($0)" } ?? "更高版本"
            Text("云端数据已更新为 \(remoteVer)，本地仍基于 v\(store.cloudConfig.dataVersion)。请选择采用最新云端数据，或强制用本机冲突项覆盖云端。")
        }
        .sheet(isPresented: $showWebDAVSheet) {
            WebDAVSettingsSheet()
                .glassSheetStyle()
                .tint(AppTheme.brand(for: scheme))
        }
        .sheet(isPresented: $showExportSheet) {
            ExportBackupSheet(
                includePrinterSecret: $includePrinterSecret,
                includeCustomBg: $includeCustomBg
            )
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
        .confirmationDialog(
            store.isCloudSignedIn && store.isCloudOwner ? "确认清空门店所有数据？" : "确认清空所有数据？",
            isPresented: $showResetConfirm,
            titleVisibility: .visible
        ) {
            Button("清空所有数据", role: .destructive) {
                store.clearAllData()
            }
            Button("取消", role: .cancel) {}
        } message: {
            if store.isCloudSignedIn && store.isCloudOwner {
                Text("清空后当前门店的配方、原料、效期批次与备料 SOP 将全部删除，并同步覆盖至云端（保留打印机配置）。此操作不可撤销。")
            } else {
                Text("当前本地的配方、原料、效期批次、备料 SOP 与盘点记录将被全部清空（保留打印机配置）。此操作不可撤销。")
            }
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
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 14)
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





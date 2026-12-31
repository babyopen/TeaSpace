import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

// MARK: - 设置页路由与统一骨架（参考 Coda SettingsView 分层）

enum ProfileSettingsPage: Hashable, Identifiable {
    case appearance
    case account
    case loginSecurity
    case brandAndStores
    case members
    case materialCatalog

    var id: Self { self }
}

extension View {
    @ViewBuilder
    func hideTabBarWhenPushed() -> some View {
        if #available(iOS 18.0, *) {
            self.toolbarVisibility(.hidden, for: .tabBar)
        } else {
            self.toolbar(.hidden, for: .tabBar)
        }
    }
}

struct ProfileSettingsPageForm<Content: View>: View {
    let hasCustomBg: Bool
    var hidesTabBar: Bool = false
    @ViewBuilder var content: Content

    var body: some View {
        if hidesTabBar {
            // 所有二级/三级设置页统一使用样板页的系统实底分组背景与间距
            List {
                content
            }
            .insetGroupedSheetList()
            .background(InsetSheetLayout.sheetBackground.ignoresSafeArea())
            .hideTabBarWhenPushed()
        } else {
            List {
                content
            }
            .listStyle(.insetGrouped)
            .listSectionSpacing(InsetSheetLayout.sectionSpacing)
            .customBackgroundIfNeeded(hasCustomBg)
        }
    }
}

struct ProfileSettingsLink<Status: View>: View {
    let page: ProfileSettingsPage
    let icon: String
    let color: Color
    let title: LocalizedStringKey
    var onSelect: ((ProfileSettingsPage) -> Void)? = nil
    @ViewBuilder var status: Status

    private var rowContent: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: 28, height: 28)
                .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            Text(title)
                .foregroundStyle(.primary)
            Spacer(minLength: 4)
            status
                .foregroundStyle(.secondary)
        }
    }

    var body: some View {
        if let onSelect {
            Button {
                onSelect(page)
            } label: {
                HStack(spacing: 4) {
                    rowContent
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] + 40 }
        } else {
            NavigationLink(value: page) {
                rowContent
            }
            .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] + 40 }
        }
    }
}

struct ProfileView: View {
    @EnvironmentObject private var store: ShopStore
    @Environment(\.colorScheme) private var scheme

    @State private var activeSettingsSheet: ProfileSettingsPage?
    @State private var showPrinterSheet = false
    @State private var showAISettingsSheet = false
    @State private var activeCategoryDomain: CategoryDomainSheet?
    @State private var showSyncConflictAlert = false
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

    private var themeModeLabel: String {
        switch store.state.settings.themeMode {
        case "light": return "浅色"
        case "dark": return "深色"
        default: return "自动"
        }
    }

    private var signedInAccountRow: some View {
        let userName = store.state.account.userName.isEmpty
            ? (store.cloudUser?.displayName ?? "店长")
            : store.state.account.userName
        let roleLabel = store.cloudUser?.roleLabel
            ?? (store.state.account.role.isEmpty ? "店长" : store.state.account.role)
        let accountText = store.cloudUser?.username
            ?? (store.state.account.phone.isEmpty ? "未绑定" : store.state.account.phone)
        let brandColor = AppTheme.brand(for: scheme)
        let showStoreInSubtitle = store.availableCloudStores.count <= 1 && !store.currentCloudStoreName.isEmpty

        return HStack(spacing: 12) {
            Button {
                activeSettingsSheet = .account
            } label: {
                HStack(spacing: 12) {
                    AccountAvatarView(
                        avatarRaw: store.state.account.avatar,
                        fallbackName: store.state.account.userName,
                        size: 52
                    )

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(userName)
                                .font(.headline.weight(.semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            Text(roleLabel)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(brandColor)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(brandColor.opacity(0.14), in: Capsule())
                        }
                        Text(showStoreInSubtitle ? "\(store.currentCloudStoreName) · \(accountText)" : accountText)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)

                    if let offlineMsg = store.cloudOfflineBanner {
                        offlineBadgeButton(offlineMsg)
                    }

                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 2)
    }

    private func offlineBadgeButton(_ offlineMsg: String) -> some View {
        let warningColor = AppTheme.statusWarning(for: scheme)
        return Button {
            store.showToast(offlineMsg, isError: false)
        } label: {
            Image(systemName: "wifi.slash")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(warningColor)
                .frame(width: 28, height: 28)
                .background(warningColor.opacity(0.22), in: Circle())
                .overlay(
                    Circle()
                        .strokeBorder(warningColor.opacity(0.35), lineWidth: 0.75)
                )
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(offlineMsg)
    }

    private var storeSwitcherRow: some View {
        Menu {
            ForEach(store.availableCloudStores) { s in
                Button {
                    guard s.storeId != store.cloudStore?.storeId else { return }
                    Task { _ = await store.cloudSwitchStore(storeId: s.storeId) }
                } label: {
                    if s.storeId == store.cloudStore?.storeId {
                        Label(s.name, systemImage: "checkmark")
                    } else {
                        Text(s.name)
                    }
                }
            }
        } label: {
            HStack(spacing: 12) {
                rowIcon("arrow.left.arrow.right", color: .teal)
                Text("切换门店")
                    .foregroundStyle(.primary)
                Spacer(minLength: 4)
                if store.cloudSyncBusy {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Text(store.currentCloudStoreName)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
            }
            .contentShape(Rectangle())
        }
        .disabled(store.cloudSyncBusy)
        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] + 40 }
        .accessibilityLabel("切换门店，当前\(store.currentCloudStoreName)")
    }

    private func accountSection(hasCustomBg: Bool) -> some View {
        Section {
            if store.isCloudSignedIn {
                signedInAccountRow
                if store.availableCloudStores.count > 1 {
                    storeSwitcherRow
                }
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "person.circle")
                        .font(.system(size: 44))
                        .foregroundStyle(.secondary)
                    VStack(spacing: 4) {
                        Text("当前未登录")
                            .font(.headline)
                        Text("登录后可显示门店与员工身份，便于交接班管理。")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    Button {
                        store.offlineGuestMode = false
                    } label: {
                        Text("立即登录 / 绑定门店")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            }
        }
        .adaptiveRowBackground(hasCustomBg)
    }

    private func cloudSyncRow() -> some View {
        let lastSync = formatShortSyncTime(store.cloudConfig.lastSyncAt)
        let hasConflict = (store.cloudConfig.conflictVersion ?? 0) > 0
        let pending = store.cloudConfig.hasPendingPush ? " · 待同步" : ""
        let subtitle = hasConflict
            ? "云端版本冲突 · 点击处理"
            : "\(lastSync.isEmpty ? "尚未同步" : "上次 \(lastSync)")\(pending)"

        return HStack(spacing: 12) {
            Button {
                if hasConflict {
                    Task {
                        if await store.cloudManualSync() > 0 {
                            store.refreshCloudConflictSummary()
                            showSyncConflictAlert = true
                        }
                    }
                } else {
                    let detail = lastSync.isEmpty ? "尚未完成首次同步" : "上次同步：\(store.cloudConfig.lastSyncAt)"
                    store.showToast(detail)
                }
            } label: {
                HStack(spacing: 12) {
                    rowIcon(hasConflict ? "exclamationmark.icloud" : "arrow.triangle.2.circlepath.icloud", color: hasConflict ? .red : .orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("云同步")
                            .foregroundStyle(.primary)
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(
                                hasConflict
                                    ? Color(.systemRed)
                                    : (store.cloudConfig.hasPendingPush ? AppTheme.statusWarning(for: scheme) : .secondary)
                            )
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            HStack(spacing: 6) {
                Button {
                    Task {
                        if await store.cloudManualSync() > 0 {
                            showSyncConflictAlert = true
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
                            .softActionPill(tint: AppTheme.brand(for: scheme))
                    }
                }
                .buttonStyle(.borderless)
                .disabled(store.cloudSyncBusy)

                Menu {
                    Button {
                        Task { _ = await store.cloudIncrementalPull() }
                    } label: {
                        Label("拉取云端增量", systemImage: "icloud.and.arrow.down")
                    }
                    if !store.isCloudReadOnly {
                        Button {
                            Task {
                                let r = await store.cloudIncrementalPush()
                                if r.conflictCount > 0 {
                                    showSyncConflictAlert = true
                                }
                            }
                        } label: {
                            Label("推送本地变更", systemImage: "icloud.and.arrow.up")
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
                        .font(.system(size: 18, weight: .regular))
                        .symbolRenderingMode(.monochrome)
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle().inset(by: -8))
                }
                .buttonStyle(.borderless)
                .tint(.secondary)
                .accessibilityLabel("更多同步选项")
            }
        }
        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] + 40 }
    }

    var body: some View {
        let hasCustomBg = !store.state.settings.customBg.isEmpty
        let isReadOnlyLocked = store.isCloudSignedIn && !store.isCloudOwner
        let printerReady = !store.state.settings.printer.sn.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let aiReady = store.state.settings.ai.enabled && !store.state.settings.ai.apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let webdavCfg = store.loadWebDAVConfig().config
        let webdavReady = !webdavCfg.serverUrl.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !webdavCfg.username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

        NavigationStack {
            ProfileSettingsPageForm(hasCustomBg: hasCustomBg) {
                accountSection(hasCustomBg: hasCustomBg)

                // 数据概览
                Section {
                    HStack(spacing: 0) {
                        statColumn(label: "配方", value: store.state.recipes.count)
                        Divider()
                            .frame(height: 28)
                        statColumn(label: "原料", value: store.state.inventory.count)
                        Divider()
                            .frame(height: 28)
                        statColumn(label: "效期", value: store.state.batches.count)
                    }
                    .padding(.vertical, 2)
                }
                .adaptiveRowBackground(hasCustomBg)

                // 偏好设置（复杂外观控件收进二级页，保持首屏清爽）
                Section {
                    ProfileSettingsLink(
                        page: .appearance,
                        icon: "paintbrush",
                        color: .blue,
                        title: "外观与主题",
                        onSelect: { activeSettingsSheet = $0 }
                    ) {
                        Text(themeModeLabel)
                            .font(.subheadline)
                    }

                    Picker(selection: $store.state.settings.expiryWarningMinutes) {
                        ForEach(warnOptions, id: \.minutes) { opt in
                            Text(opt.label).tag(opt.minutes)
                        }
                    } label: {
                        HStack(spacing: 12) {
                            rowIcon("bell.badge", color: .orange)
                            Text("临期提醒阈值")
                        }
                    }
                    .pickerStyle(.menu)
                    .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] + 40 }
                }
                .adaptiveRowBackground(hasCustomBg)

                // 门店与分类
                Section {
                    if store.isCloudSignedIn {
                        ProfileSettingsLink(
                            page: .brandAndStores,
                            icon: "building.2",
                            color: .blue,
                            title: "品牌与门店",
                            onSelect: { activeSettingsSheet = $0 }
                        ) {
                            Text("\(store.cloudStores.count) 家门店")
                                .font(.subheadline)
                        }
                    }
                    menuRow(icon: "book.closed", color: .brown, title: "配方分类") {
                        activeCategoryDomain = CategoryDomainSheet(domain: .recipe, title: "配方分类管理")
                    }
                    menuRow(icon: "shippingbox", color: .teal, title: "仓库分类") {
                        activeCategoryDomain = CategoryDomainSheet(domain: .inventory, title: "仓库分类管理")
                    }
                    menuRow(icon: "tray.full", color: .indigo, title: "备料分类") {
                        activeCategoryDomain = CategoryDomainSheet(domain: .prep, title: "备料分类管理")
                    }
                    if store.isCloudSignedIn && store.hasCloudPermission("brandSettingsWrite") {
                        ProfileSettingsLink(
                            page: .materialCatalog,
                            icon: "shippingbox.and.arrow.backward",
                            color: .cyan,
                            title: "总部物料库",
                            onSelect: { activeSettingsSheet = $0 }
                        ) {
                            Text("\((store.state.materialCatalog ?? []).count) 项")
                                .font(.subheadline)
                        }
                    }
                }
                .adaptiveRowBackground(hasCustomBg)

                // 打印与 AI
                Section {
                    menuRow(
                        icon: "printer",
                        color: .blue,
                        title: "飞鹅云标签打印",
                        trailingValue: printerReady ? "已配置" : "未配置"
                    ) {
                        showPrinterSheet = true
                    }
                    menuRow(
                        icon: "sparkles",
                        color: .purple,
                        title: "AI 助手与模型",
                        trailingValue: aiReady ? "已开启" : "未配置"
                    ) {
                        showAISettingsSheet = true
                    }
                }
                .adaptiveRowBackground(hasCustomBg)

                // 数据与备份
                Section {
                    if store.isCloudSignedIn {
                        cloudSyncRow()
                    }

                    menuRow(
                        icon: "icloud.and.arrow.up",
                        color: .indigo,
                        title: "WebDAV 云备份",
                        subtitle: webdavCfg.lastBackupAt.isEmpty ? nil : "上次备份 \(webdavCfg.lastBackupAt)",
                        trailingValue: webdavReady ? "已配置" : "未配置"
                    ) {
                        showWebDAVSheet = true
                    }
                    menuRow(icon: "square.and.arrow.up", color: .blue, title: "导出 JSON 备份") {
                        includePrinterSecret = false
                        includeCustomBg = false
                        showExportSheet = true
                    }
                    menuRow(icon: "doc.badge.plus", color: .teal, title: "增量导入", isLocked: isReadOnlyLocked) {
                        if isReadOnlyLocked {
                            store.showToast("当前为只读成员，无权修改门店数据", isError: true)
                            return
                        }
                        pendingImport = nil
                        pendingImportError = nil
                        showImportModeDialog = false
                        importMode = .merge
                        showImporter = true
                    }
                    menuRow(icon: "square.and.arrow.down", color: .indigo, title: "覆盖恢复备份", isLocked: isReadOnlyLocked) {
                        if isReadOnlyLocked {
                            store.showToast("当前为只读成员，无权修改门店数据", isError: true)
                            return
                        }
                        pendingImport = nil
                        pendingImportError = nil
                        showImportModeDialog = false
                        importMode = .replace
                        showImporter = true
                    }
                }
                .adaptiveRowBackground(hasCustomBg)

                // 关于
                Section {
                    menuRow(icon: "arrow.triangle.2.circlepath", color: .mint, title: "检查新版本") {
                        showUpdateSheet = true
                    }
                    menuRow(icon: "info.circle", color: .gray, title: "关于 Tea Space") {
                        showAbout = true
                    }
                }
                .adaptiveRowBackground(hasCustomBg)

                // 危险操作（置底，符合 Apple HIG 惯例）
                Section {
                    menuRow(icon: "trash", color: .red, title: "清空所有数据", isDestructive: true, isLocked: isReadOnlyLocked) {
                        if isReadOnlyLocked {
                            store.showToast("当前为只读成员，无权修改门店数据", isError: true)
                            return
                        }
                        showResetConfirm = true
                    }
                } footer: {
                    Text(
                        isReadOnlyLocked
                            ? "当前为只读成员，无权导入、覆盖或清空门店数据。"
                            : "清空操作不可撤销，建议提前导出 JSON 备份或确认云同步已完成。"
                    )
                }
                .adaptiveRowBackground(hasCustomBg)
            }
            .navigationTitle("我的")
        }
        .sheet(item: $activeSettingsSheet) { page in
            Group {
                switch page {
                case .appearance:
                    AppearanceSettingsView()
                case .account:
                    AccountSettingsPage(account: $store.state.account)
                case .loginSecurity:
                    LoginSecuritySettingsPage()
                case .brandAndStores:
                    BrandAndStoresSettingsPage()
                case .members:
                    MembersSettingsPage()
                case .materialCatalog:
                    MaterialCatalogSettingsPage()
                }
            }
            .environmentObject(store)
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
            let summary = store.cloudConflictSummary.trimmingCharacters(in: .whitespacesAndNewlines)
            let detail = (store.cloudConfig.lastPushError ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !summary.isEmpty {
                Text("以下记录本地与云端不一致：\n\(summary)\n\n采用云端将丢弃这些记录的本地修改；强制覆盖将用本机版本覆盖云端。建议先导出 JSON 备份。")
            } else {
                Text("\(detail.isEmpty ? "部分记录存在并发冲突" : detail)。请选择采用最新云端数据，或强制用本机冲突项覆盖云端。建议先导出 JSON 备份。")
            }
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
            Text("\(value)")
                .font(.title3.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(.primary)
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private func rowIcon(_ icon: String, color: Color) -> some View {
        Image(systemName: icon)
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(color)
            .frame(width: 28, height: 28)
            .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func menuRow(
        icon: String,
        color: Color,
        title: String,
        subtitle: String? = nil,
        trailingValue: String? = nil,
        isDestructive: Bool = false,
        isLocked: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(role: isDestructive && !isLocked ? .destructive : nil, action: action) {
            HStack(spacing: 12) {
                rowIcon(icon, color: color)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .foregroundStyle(isDestructive ? Color(.systemRed) : .primary)
                    if let subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 4)
                if let trailingValue, !trailingValue.isEmpty {
                    Text(trailingValue)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Image(systemName: isLocked ? "lock.fill" : "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .opacity(isLocked ? 0.58 : 1.0)
            .contentShape(Rectangle())
        }
        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] + 40 }
    }
    private func formatShortSyncTime(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let normalized = trimmed.replacingOccurrences(of: "T", with: " ")
        if normalized.count >= 16, normalized[normalized.index(normalized.startIndex, offsetBy: 4)] == "-" {
            let start = normalized.index(normalized.startIndex, offsetBy: 5)
            let end = normalized.index(normalized.startIndex, offsetBy: 16)
            return String(normalized[start..<end])
        }
        return trimmed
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






private struct MaterialCatalogSettingsPage: View {
    @EnvironmentObject private var store: ShopStore

    @State private var name = ""
    @State private var category = ""
    @State private var unit = "袋"
    @State private var spec = ""
    @State private var shelfLife = ""
    @State private var minQtyText = "3"
    @State private var note = ""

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
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(item.name)
                                    .font(.body.weight(.semibold))
                                Spacer()
                                Text(item.category)
                                    .font(.caption2.weight(.semibold))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 2)
                                    .background(.secondary.opacity(0.14), in: Capsule())
                            }
                            Text(metaLine(for: item))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .onDelete(perform: deleteItems)
                }
            }
            .insetGroupedRow()
        }
        .onAppear {
            if category.isEmpty {
                category = categories.first ?? "小料"
            }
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

    private func deleteItems(at offsets: IndexSet) {
        var list = store.state.materialCatalog ?? []
        list.remove(atOffsets: offsets)
        store.state.materialCatalog = list
        store.saveNow(triggerCloudPush: true)
        store.showToast("已删除总部物料")
    }
}

// MARK: - 外观与主题二级页（纯原生 SwiftUI Inset Grouped Form）

private struct AppearanceSettingsView: View {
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

import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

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
    @Binding var includeCustomBg: Bool

    @State private var cachedJson: String = ""
    @State private var cachedPreview: String = ""
    @State private var cachedFileURL: URL?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("包含自定义背景图（Base64）", isOn: $includeCustomBg)
                    Toggle("包含飞鹅云打印机密钥（UKEY）", isOn: $includePrinterSecret)
                } header: {
                    Text("导出选项")
                } footer: {
                    Text("默认不包含背景图、AI Key 与飞鹅云 UKEY，避免导出文件过大或泄露密钥。")
                }
                .glassSheetRowBackground()

                Section("内容预览") {
                    Text(cachedPreview)
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                        .padding(.vertical, 4)
                }
                .glassSheetRowBackground()
            }
            .scrollContentBackground(.hidden)
            .navigationTitle("导出 JSON 备份")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    Button("复制") {
                        UIPasteboard.general.string = cachedJson
                        store.showToast("已复制 JSON 备份")
                    }
                    if let fileURL = cachedFileURL {
                        ShareLink(
                            item: fileURL,
                            preview: SharePreview(fileURL.lastPathComponent)
                        ) {
                            Image(systemName: "square.and.arrow.up")
                        }
                    } else {
                        ShareLink(
                            item: cachedJson,
                            preview: SharePreview("teaspace-backup.json")
                        ) {
                            Image(systemName: "square.and.arrow.up")
                        }
                    }
                }
            }
            .onAppear {
                rebuildExportCache()
            }
            .onChange(of: includePrinterSecret) { _, _ in
                rebuildExportCache()
            }
            .onChange(of: includeCustomBg) { _, _ in
                rebuildExportCache()
            }
            .onDisappear {
                if let url = cachedFileURL {
                    try? FileManager.default.removeItem(at: url)
                    cachedFileURL = nil
                }
            }
        }
    }

    private func rebuildExportCache() {
        let json = store.exportJSONString(
            includePrinterSecret: includePrinterSecret,
            includeCustomBg: includeCustomBg
        ) ?? ""
        cachedJson = json
        if json.count > 6000 {
            cachedPreview = String(json.prefix(6000)) + "\n\n...（内容较长，预览已截断；复制与分享仍为完整 .json 文件）"
        } else {
            cachedPreview = json
        }

        let prevURL = cachedFileURL
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        let name = "tea_shop_backup_\(formatter.string(from: Date())).json"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        Task.detached(priority: .userInitiated) {
            let writtenURL: URL? = {
                do {
                    try json.write(to: url, atomically: true, encoding: .utf8)
                    return url
                } catch {
                    return nil
                }
            }()
            await MainActor.run {
                if let prevURL, prevURL != writtenURL {
                    try? FileManager.default.removeItem(at: prevURL)
                }
                cachedFileURL = writtenURL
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
                if store.isCloudSignedIn {
                    Section {
                        Label(store.brandDataEditNotice, systemImage: "building.2")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .glassSheetRowBackground()
                }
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
        !store.isCloudSignedIn || store.hasCloudPermission("printerBind")
    }

    private var hasDirectCreds: Bool {
        printer.hasDirectCreds
    }

    private var regionBinding: Binding<String> {
        Binding(
            get: { printer.regionValue },
            set: { next in
                printer.region = (next == "intl") ? "intl" : "cn"
            }
        )
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("启用标签打印", isOn: $printer.enabled)
                        .disabled(!canEditBinding)

                    LabeledContent("接口节点") {
                        Picker("", selection: regionBinding) {
                            Text("国内节点").tag("cn")
                            Text("国际节点").tag("intl")
                        }
                        .labelsHidden()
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
                    if store.isCloudSignedIn && !store.hasCloudPermission("printerBind") {
                        Text("当前账号无绑定权限，仅可查询状态与发送打印任务；绑定或修改节点需由店长或总账号操作。")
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
                    if store.isCloudSignedIn && store.hasCloudPermission("printerBind") {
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
                            if isTesting && (!store.hasCloudPermission("printerBind") || bindKey.isEmpty) {
                                Spacer()
                                ProgressView()
                            }
                        }
                    }
                    .disabled(isTesting || !printer.canPrint(cloudSignedIn: store.isCloudSignedIn))

                    Button {
                        runTest(isStatus: false)
                    } label: {
                        Label("发送测试标签", systemImage: "printer")
                    }
                    .disabled(isTesting || !printer.canPrint(cloudSignedIn: store.isCloudSignedIn))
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

/// iOS SwiftUI 原生版更新管理。
///
/// 只处理原生 IPA 通道：检查 GitHub latest Release，精确筛选
/// `TeaSpace-vX.Y.Z-bN-unsigned.ipa`（见 AppUpdateService），
/// 绝不提供 Legacy Capacitor IPA 或其他文件。下载 IPA 不等于安装，
/// 未签名包必须由用户自行重签名（说明见页面内「重签名与安装说明」）。
/// 界面遵循 HIG 与项目 DESIGN_GUIDELINES：原生 Form 分组、语义色、
/// SF Symbols、≥44pt 触控区、Dynamic Type 下信息行自动纵向堆叠；
/// 无自定义动画（天然兼容减少动态效果），行背景为语义实色
/// （兼容降低透明度）。
struct AppUpdateSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    @State private var result: AppUpdateService.ReleaseEvaluation?
    @State private var isChecking = false
    @State private var errorMessage: String?
    @State private var installGuideExpanded = false
    @State private var apiURLText: String =
        UserDefaults.standard.string(forKey: "teaspace_release_api_url") ?? ""
    /// 上次成功检查时间（持久化，跨打开保留）；0 表示尚未成功检查过。
    @AppStorage("teaspace_native_update_last_checked_at")
    private var lastCheckedTimestamp: Double = 0

    /// 默认仓库 latest Releases API（apiURLText 为空时回退到此地址）
    private static let defaultReleaseAPIURL =
        "https://api.github.com/repos/babyopen/TeaSpace/releases/latest"

    private var appName: String {
        let display = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
        let bundle = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String
        let name = (display?.isEmpty == false ? display : bundle) ?? ""
        return name.isEmpty ? "Tea Space" : name
    }

    private var currentVersionText: String {
        let bundleVersion =
            Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        if let bundleVersion,
           AppUpdateService.SemanticVersion.parse(bundleVersion) != nil {
            return bundleVersion
        }
        return ShopState.appVersion
    }

    private var currentVersion: AppUpdateService.SemanticVersion {
        AppUpdateService.SemanticVersion.parse(currentVersionText)
            ?? AppUpdateService.SemanticVersion(major: 0, minor: 0, patch: 0)
    }

    private var currentBuild: Int {
        Int(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "") ?? 0
    }

    private var lastCheckedText: String {
        guard lastCheckedTimestamp > 0 else { return "尚未检查" }
        return Date(timeIntervalSince1970: lastCheckedTimestamp)
            .formatted(date: .abbreviated, time: .shortened)
    }

    var body: some View {
        NavigationStack {
            Form {
                currentAppSection
                checkSection
                resultSection
                installGuideSection
                advancedSection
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
                if result == nil, !isChecking {
                    await checkForUpdate()
                }
            }
        }
    }

    // MARK: - 当前应用

    private var currentAppSection: some View {
        Section("当前应用") {
            infoRow("应用名称", value: appName)
            infoRow("当前版本", value: "v\(currentVersion)")
            infoRow("当前 Build",
                    value: currentBuild > 0 ? "b\(currentBuild)" : "未知")
            infoRow("更新通道", value: "SwiftUI 原生版")
            infoRow("上次成功检查", value: lastCheckedText)
        }
        .glassSheetRowBackground()
    }

    /// 信息行：常规字号横向排布，Dynamic Type 放大后自动纵向堆叠防裁切。
    private func infoRow(_ title: String, value: String) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(title)
                Spacer(minLength: 12)
                Text(value)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .multilineTextAlignment(.trailing)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(value)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title)：\(value)")
    }

    // MARK: - 手动检查（常驻）

    private var checkSection: some View {
        Section {
            Button {
                Task { await checkForUpdate() }
            } label: {
                HStack(spacing: 10) {
                    if isChecking {
                        ProgressView()
                    } else {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .accessibilityHidden(true)
                    }
                    Text(isChecking ? "正在检查…" : "手动检查更新")
                        .font(.body.weight(.semibold))
                    Spacer()
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .disabled(isChecking)
            .accessibilityLabel(isChecking ? "正在检查更新" : "手动检查更新")
            .accessibilityHint("从 GitHub Releases 检查 SwiftUI 原生版最新版本")
        } footer: {
            Text("本页只管理 SwiftUI 原生版 IPA，不处理 Web 资源热更新；"
                 + "Legacy Capacitor 版 IPA 不会被选中或提供下载。")
        }
        .glassSheetRowBackground()
    }

    // MARK: - 检查结果

    @ViewBuilder
    private var resultSection: some View {
        if let errorMessage {
            Section("检查结果") {
                Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .glassSheetRowBackground()
        }

        if let result {
            Section("最新版本") {
                statusRow(for: result)
                infoRow("最新版本", value: "v\(result.remoteVersion)")
                infoRow("最新 Build",
                        value: result.remoteBuild.map { "b\($0)" } ?? "未知（资产缺失）")
                if let releaseDate = result.releaseDate {
                    infoRow("发布时间",
                            value: releaseDate.formatted(date: .abbreviated,
                                                          time: .shortened))
                }
                if result.isPrerelease {
                    Label("该 Release 标记为预发布（Pre-release）",
                          systemImage: "flask")
                        .foregroundStyle(.orange)
                }
                if let releaseURL = result.releaseURL {
                    Link(destination: releaseURL) {
                        Label("查看 GitHub Release 页面",
                              systemImage: "arrow.up.right.square")
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityHint("在浏览器中打开该版本的发布页面")
                }
            }
            .glassSheetRowBackground()

            Section("更新日志") {
                if result.changelog.isEmpty {
                    Text("该版本未填写更新日志。")
                        .foregroundStyle(.secondary)
                } else {
                    // 全文展示、不截断；可选中复制。
                    Text(result.changelog)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .glassSheetRowBackground()

            downloadSection(for: result)
        } else if isChecking, errorMessage == nil {
            Section("检查结果") {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("正在向 GitHub 检查新版本…")
                        .foregroundStyle(.secondary)
                }
                .frame(minHeight: 44)
                .accessibilityElement(children: .combine)
                .accessibilityLabel("正在检查新版本")
            }
            .glassSheetRowBackground()
        }
    }

    @ViewBuilder
    private func statusRow(for result: AppUpdateService.ReleaseEvaluation) -> some View {
        if result.isUpdateAvailable {
            Label("发现新版本 v\(result.remoteVersion)"
                  + (result.remoteBuild.map { " (b\($0))" } ?? ""),
                  systemImage: "arrow.down.circle.fill")
                .font(.body.weight(.semibold))
                .foregroundStyle(AppTheme.brand(for: scheme))
                .fixedSize(horizontal: false, vertical: true)
        } else if result.isAssetMissing,
                  result.remoteVersion == currentVersion {
            // 同版本但资产缺失：无法确认是否有更高 build，不宣称已是最新。
            Label("最新发布与当前同为 v\(result.remoteVersion)，"
                  + "但原生 IPA 资产缺失，无法确认是否有更高 Build。",
                  systemImage: "questionmark.circle.fill")
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            Label("已是最新版本（当前 v\(currentVersion)"
                  + (currentBuild > 0 ? " b\(currentBuild)" : "") + "）",
                  systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private func downloadSection(
        for result: AppUpdateService.ReleaseEvaluation
    ) -> some View {
        Section("原生 IPA 下载") {
            if let ipa = result.ipa {
                Link(destination: ipa.downloadURL) {
                    VStack(alignment: .leading, spacing: 2) {
                        Label(result.isUpdateAvailable
                              ? "下载最新 SwiftUI 原生 IPA"
                              : "下载 SwiftUI 原生 IPA（同版本重装）",
                              systemImage: "arrow.down.doc")
                            .font(.body.weight(.semibold))
                        Text(ipa.name)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .accessibilityHint("下载未签名 IPA，下载后仍需自行重签名才能安装")
                Text("下载的是未签名 IPA，下载完成不等于已安装，"
                     + "必须重签名后才能装到设备上（见下方说明）。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                // 资产缺失：明确提示，且不提供任何替代下载入口。
                Label("未找到与 v\(result.remoteVersion) 匹配的 SwiftUI 原生 IPA"
                      + "（TeaSpace-v\(result.remoteVersion)-bN-unsigned.ipa）。",
                      systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
                Text("该 Release 可能尚未上传原生 IPA，或资产命名不符合规范。"
                     + "为避免装错通道，这里不会提供 Legacy Capacitor 版"
                     + "或其他版本的 IPA 下载；请前往 Release 页面确认发布状态，"
                     + "或稍后重新检查。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .glassSheetRowBackground()
    }

    // MARK: - 重签名与安装说明

    private var installGuideSection: some View {
        Section {
            Label("下载 IPA ≠ 直接安装：未签名包必须重签名后才能安装。",
                  systemImage: "signature")
                .font(.body.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
            DisclosureGroup("重签名与安装说明", isExpanded: $installGuideExpanded) {
                VStack(alignment: .leading, spacing: 10) {
                    guideRow("1. 自行重签名",
                             "使用你自己的 Apple ID 或开发者账号，借助 AltStore、"
                             + "Sideloadly、Xcode 等自选工具对 IPA 重签名；"
                             + "本 App 不提供代签，也不承诺绕过 iOS 签名与系统限制。")
                    guideRow("2. 证书与描述文件",
                             "重签名需要有效证书与 provisioning profile，"
                             + "profile 必须包含目标设备的 UDID；免费账号的签名"
                             + "有效期、设备与 App 数量均有限制，"
                             + "以 Apple 当前规则为准，过期后需重新签名安装。")
                    guideRow("3. Bundle ID 与权限",
                             "Bundle ID 须与 profile 的 App ID 匹配；建议保持原 "
                             + "Bundle ID（com.teaspace.app）覆盖安装。"
                             + "若改动 Bundle ID，可能变成另一个 App、数据不互通；"
                             + "推送、App Groups、钥匙串等 entitlements 须与 "
                             + "profile 匹配，缺失可能导致安装失败或功能异常。")
                    guideRow("4. 先备份再覆盖",
                             "安装前先在 App 内完成数据备份或云同步，"
                             + "并直接覆盖安装，不要先删除旧 App"
                             + "（删除会一并清掉本地数据）。")
                    guideRow("5. 关于 itms-services",
                             "itms-services 企业分发需要 HTTPS 清单（manifest）、"
                             + "有效企业证书与设备信任设置，本页不提供该通道，"
                             + "也不承诺绕过签名限制；不要安装来源不明的证书或描述文件。")
                }
                .padding(.vertical, 4)
            }
            .frame(minHeight: 44)
        }
        .glassSheetRowBackground()
    }

    private func guideRow(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.subheadline.weight(.semibold))
            Text(detail)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: - 高级：自定义更新源

    private var advancedSection: some View {
        Section {
            DisclosureGroup("高级：自定义更新源（可选）") {
                VStack(alignment: .leading, spacing: 8) {
                    TextField("填入 GitHub Releases latest API 地址",
                              text: $apiURLText)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .font(.caption)
                        .frame(minHeight: 44)
                    Text("留空使用官方仓库；自定义源同样只筛选与 tag 版本一致的 "
                         + "SwiftUI 原生 IPA。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("保存并重新检查") {
                        let cleaned = apiURLText
                            .trimmingCharacters(in: .whitespacesAndNewlines)
                        if !cleaned.isEmpty,
                           !Self.isValidHTTPSURL(cleaned) {
                            errorMessage = AppUpdateService.AppUpdateError
                                .invalidUpdateSource.errorDescription
                            return
                        }
                        UserDefaults.standard.set(cleaned,
                                                  forKey: "teaspace_release_api_url")
                        Task { await checkForUpdate() }
                    }
                    .font(.subheadline.weight(.semibold))
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                    .disabled(isChecking)
                    if !apiURLText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Button("恢复默认更新源", role: .destructive) {
                            apiURLText = ""
                            UserDefaults.standard.removeObject(
                                forKey: "teaspace_release_api_url")
                            Task { await checkForUpdate() }
                        }
                        .font(.subheadline)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                        .disabled(isChecking)
                    }
                }
                .padding(.top, 4)
            }
            .frame(minHeight: 44)
        }
        .glassSheetRowBackground()
    }

    private static func isValidHTTPSURL(_ text: String) -> Bool {
        guard let url = URL(string: text),
              url.scheme?.lowercased() == "https",
              let host = url.host, !host.isEmpty else { return false }
        return true
    }

    // MARK: - 检查动作

    private func checkForUpdate() async {
        guard !isChecking else { return }
        let customURL = apiURLText.trimmingCharacters(in: .whitespacesAndNewlines)
        let rawURL = customURL.isEmpty ? Self.defaultReleaseAPIURL : customURL
        guard Self.isValidHTTPSURL(rawURL), let url = URL(string: rawURL) else {
            errorMessage = AppUpdateService.AppUpdateError
                .invalidUpdateSource.errorDescription
            return
        }

        isChecking = true
        errorMessage = nil
        defer { isChecking = false }
        do {
            let release = try await AppUpdateService.fetchLatestRelease(from: url)
            result = try AppUpdateService.evaluate(release: release,
                                                   currentVersion: currentVersion,
                                                   currentBuild: currentBuild)
            lastCheckedTimestamp = Date().timeIntervalSince1970
        } catch is CancellationError {
            // 页面关闭等主动取消：不打扰用户，保留上次结果。
        } catch let error as AppUpdateService.AppUpdateError {
            errorMessage = error.errorDescription
        } catch {
            errorMessage = "检查更新失败：\(error.localizedDescription)"
        }
    }
}

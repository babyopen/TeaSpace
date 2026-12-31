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
            List {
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
            .insetGroupedSheetList()
            .navigationTitle("导出 JSON 备份")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { dismiss() } label: {
                        Image(systemName: "chevron.left")
                            .font(.body.weight(.semibold))
                    }
                    .accessibilityLabel("返回")
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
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
        InsetSheetContainer(
            title: title,
            detents: [.medium, .large],
            initialDetent: .large,
            leadingToolbar: {
                Button(editMode == .active ? "完成排序" : "排序") {
                    withAnimation {
                        editMode = (editMode == .active) ? .inactive : .active
                    }
                }
            }
        ) {
            if store.isCloudSignedIn {
                InsetNoticeSection(text: store.brandDataEditNotice, systemImage: "building.2")
            }

            InsetInputSection(
                title: "新增分类",
                placeholder: "输入新分类名称...",
                text: $newName,
                actionTitle: "添加",
                actionDisabled: newName.trimmingCharacters(in: .whitespaces).isEmpty
            ) {
                store.addCategory(newName, domain: domain)
                newName = ""
            }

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
            .insetGroupedRow()
        }
        .environment(\.editMode, $editMode)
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
            List {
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
            .insetGroupedSheetList()
            .navigationTitle("飞鹅云标签打印")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        trimFields()
                        store.saveNow()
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
        case available(remoteVersion: String, build: Int?, notes: String, releaseURL: URL?, ipaURL: URL?, manifestURL: URL?)
        case failed(String)
    }

    @State private var state: UpdateState = .checking
    @State private var apiURLText: String = UserDefaults.standard.string(forKey: "teaspace_release_api_url") ?? ""
    @State private var manifestURLText: String = UserDefaults.standard.string(forKey: "teaspace_ota_manifest_url") ?? ""

    /// 默认仓库 latest Releases API（apiURLText 为空时回退到此地址）
    private static let defaultReleaseAPIURL = "https://api.github.com/repos/babyopen/TeaSpace/releases/latest"

    private var currentVersion: String { ShopState.appVersion }
    private var currentBuild: Int {
        Int(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0") ?? 0
    }

    private func otaInstallURL(for manifestURL: URL) -> URL? {
        guard manifestURL.scheme?.lowercased() == "https",
              let host = manifestURL.host, !host.isEmpty else {
            return nil
        }
        let allowed = CharacterSet.urlQueryAllowed.subtracting(CharacterSet(charactersIn: "&=+#"))
        guard let encoded = manifestURL.absoluteString.addingPercentEncoding(withAllowedCharacters: allowed) else {
            return nil
        }
        return URL(string: "itms-services://?action=download-manifest&url=\(encoded)")
    }

    var body: some View {
        NavigationStack {
            List {
                Section("当前版本") {
                    LabeledContent("Tea Space iOS") {
                        Text("v\(currentVersion)\(currentBuild > 0 ? " (b\(currentBuild))" : "")")
                            .font(.subheadline.weight(.semibold))
                            .monospacedDigit()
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
                    case .available(let v, let b, let notes, let releaseURL, let ipaURL, let manifestURL):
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
                            if let manifestURL, let installURL = otaInstallURL(for: manifestURL) {
                                Button {
                                    UIApplication.shared.open(installURL)
                                } label: {
                                    Label("立即安装更新（系统弹窗）", systemImage: "square.and.arrow.down.on.square")
                                        .font(.subheadline.weight(.semibold))
                                }
                                .buttonStyle(.borderedProminent)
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
                            Text(manifestURL != nil
                                 ? "将唤起 iOS 系统安装弹窗，点击“安装”后覆盖更新（需使用相同企业证书与 Bundle ID 签名）。"
                                 : "提示：将企业签名的 manifest.plist（HTTPS）上传到 Release 附件或在下方填入地址，即可直接在 App 内唤起系统安装弹窗。")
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
                            TextField("填入 OTA manifest.plist（https://）地址", text: $manifestURLText)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .font(.caption)
                            Button("保存并重新检查") {
                                let cleanedAPI = apiURLText.trimmingCharacters(in: .whitespacesAndNewlines)
                                if !cleanedAPI.isEmpty,
                                   (URL(string: cleanedAPI)?.scheme?.lowercased() != "https" || (URL(string: cleanedAPI)?.host ?? "").isEmpty) {
                                    state = .failed("更新接口必须为有效的 https:// 地址")
                                    return
                                }
                                let cleanedManifest = manifestURLText.trimmingCharacters(in: .whitespacesAndNewlines)
                                if !cleanedManifest.isEmpty,
                                   (URL(string: cleanedManifest)?.scheme?.lowercased() != "https" || (URL(string: cleanedManifest)?.host ?? "").isEmpty) {
                                    state = .failed("manifest.plist 地址必须为有效的 https:// 地址")
                                    return
                                }
                                UserDefaults.standard.set(cleanedAPI, forKey: "teaspace_release_api_url")
                                UserDefaults.standard.set(cleanedManifest, forKey: "teaspace_ota_manifest_url")
                                Task { await checkForUpdate() }
                            }
                            .font(.caption.weight(.semibold))
                        }
                        .padding(.top, 4)
                    }
                }
                .glassSheetRowBackground()
            }
            .insetGroupedSheetList()
            .navigationTitle("检查新版本")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { dismiss() } label: {
                        Image(systemName: "chevron.left")
                            .font(.body.weight(.semibold))
                    }
                    .accessibilityLabel("返回")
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
            var manifestURL: URL? = nil
            for asset in assets {
                let name = (asset["name"] as? String) ?? ""
                let lowerName = name.lowercased()
                if lowerName.hasSuffix(".ipa") {
                    if let dl = asset["browser_download_url"] as? String, let u = URL(string: dl) {
                        ipaURL = u
                    }
                    if let range = name.range(of: #"-b(\d+)-"#, options: .regularExpression) {
                        let digits = name[range].filter(\.isNumber)
                        if let n = Int(digits) {
                            latestBuild = max(latestBuild ?? 0, n)
                        }
                    }
                } else if lowerName.hasSuffix(".plist"),
                          let dl = asset["browser_download_url"] as? String,
                          let u = URL(string: dl),
                          u.scheme?.lowercased() == "https" {
                    if lowerName == "manifest.plist" || manifestURL == nil {
                        manifestURL = u
                    }
                }
            }

            if manifestURL == nil {
                let cleanedManifest = manifestURLText.trimmingCharacters(in: .whitespacesAndNewlines)
                if let customManifest = URL(string: cleanedManifest),
                   customManifest.scheme?.lowercased() == "https",
                   !(customManifest.host ?? "").isEmpty {
                    manifestURL = customManifest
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
                    ipaURL: ipaURL,
                    manifestURL: manifestURL
                )
            } else {
                state = .upToDate(remoteVersion: cleanRemote.isEmpty ? currentVersion : cleanRemote, build: latestBuild)
            }
        } catch {
            state = .failed("无法连接更新服务：\(error.localizedDescription)")
        }
    }
}


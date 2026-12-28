import SwiftUI
import UniformTypeIdentifiers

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

// MARK: - CloudBase V2 成员与账号安全 Sheet

struct CloudCreateMemberSheet: View {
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

struct CloudChangePasswordSheet: View {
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

struct CloudBindEmailSheet: View {
    @EnvironmentObject private var store: ShopStore
    @Environment(\.dismiss) private var dismiss

    @State private var email = ""
    @State private var code = ""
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
            && code.count == 6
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
                            .onChange(of: code) { _, newValue in
                                let filtered = String(newValue.filter(\.isNumber).prefix(6))
                                if filtered != newValue { code = filtered }
                            }
                        SendEmailCodeButton(email: email, purpose: "bind", errorMessage: $errorMsg)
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

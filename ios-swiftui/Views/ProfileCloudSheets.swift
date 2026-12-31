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
            List {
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
                                .softActionPill(tint: AppTheme.brand(for: scheme))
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
                                .softActionPill(tint: AppTheme.brand(for: scheme))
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
                                .softActionPill()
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
                                .softActionPill()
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
                                            .softActionPill(tint: AppTheme.brand(for: scheme))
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
                                            .softActionPill(tint: Color(.systemRed))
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
            .insetGroupedSheetList()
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
        .glassSheetStyle()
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

// MARK: - CloudBase V3 成员、多门店、总账号转移与账号注销 Sheet

struct CloudCreateMemberSheet: View {
    @EnvironmentObject private var store: ShopStore
    @Environment(\.dismiss) private var dismiss
    let onCreated: () -> Void

    @State private var username = ""
    @State private var displayName = ""
    @State private var password = ""
    @State private var role = "staff"
    @State private var selectedStoreId = ""
    @State private var errorMsg = ""
    @State private var isBusy = false

    private var targetStoreId: String {
        selectedStoreId.isEmpty ? store.currentCloudStoreId : selectedStoreId
    }

    var body: some View {
        NavigationStack {
            List {
                Section("所属门店") {
                    if store.isCloudBrandOwner && store.cloudStores.count > 1 {
                        Picker("门店", selection: $selectedStoreId) {
                            ForEach(store.cloudStores.filter { $0.isActive && !$0.isDeleted }) { s in
                                Text(s.name).tag(s.storeId)
                            }
                        }
                    } else {
                        LabeledContent("门店", value: store.currentCloudStoreName)
                    }
                }
                .glassSheetRowBackground()

                Section("成员账号信息") {
                    TextField("用户名（英文字母/数字）", text: $username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("显示昵称（如：吧台小李）", text: $displayName)
                    SecureField("初始密码（至少 8 位）", text: $password)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Picker("角色权限", selection: $role) {
                        Text("店员（盘点 / 效期 / 打印）").tag("staff")
                        Text("主管（仓库 / 盘点 / 效期 / 打印）").tag("manager")
                        Text("只读成员（仅查看 / 拉取）").tag("viewer")
                        Text("店长（门店设置 + 成员管理）").tag("owner")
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
            .insetGroupedSheetList()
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
                                role: role,
                                storeId: targetStoreId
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
                    .disabled(isBusy || targetStoreId.isEmpty || username.trimmingCharacters(in: .whitespaces).isEmpty || password.count < 8)
                }
            }
            .onAppear {
                if selectedStoreId.isEmpty {
                    selectedStoreId = store.currentCloudStoreId
                }
            }
        }
        .glassSheetStyle()
    }
}

struct CloudMemberPermissionsSheet: View {
    @EnvironmentObject private var store: ShopStore
    @Environment(\.dismiss) private var dismiss
    let member: CloudMember
    let onSaved: () -> Void

    @State private var selectedPerms: Set<String> = []
    @State private var isBusy = false
    @State private var errorMsg = ""

    private var defaultPerms: Set<String> {
        Set(ShopStore.roleDefaultPermissions[member.role] ?? [])
    }

    private var availablePerms: [(key: String, label: String, scope: String)] {
        // 品牌级权限只随总账号角色存在，不可覆盖授予单店成员
        if store.isCloudBrandOwner {
            return ShopStore.permissionMeta.filter { $0.scope == "store" }
        }
        return ShopStore.permissionMeta.filter { item in
            !ShopStore.brandScopedPermissions.contains(item.key) && store.hasCloudPermission(item.key)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        Text(member.displayName)
                            .font(.headline)
                        Spacer()
                        Text(member.roleLabel)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    Text("默认继承角色模板，下方开关仅保存与角色默认不同的个人覆盖项。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("生效门店：\(member.storeName ?? store.currentCloudStoreName)（权限按店生效）")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .glassSheetRowBackground()

                if store.isCloudBrandOwner {
                    Section {
                        Text("品牌级权限（总部配方/SOP、物料库、新建/停用门店、品牌管理）仅品牌总账号角色拥有，不可通过个人覆盖授予单店成员。如需移交品牌管理，请使用「转移品牌总账号」。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .glassSheetRowBackground()
                }

                let storeItems = availablePerms.filter { $0.scope == "store" }
                if !storeItems.isEmpty {
                    Section("门店级权限") {
                        ForEach(storeItems, id: \.key) { item in
                            Toggle(item.label, isOn: binding(for: item.key))
                        }
                    }
                    .glassSheetRowBackground()
                }

                if !errorMsg.isEmpty {
                    Section {
                        Text(errorMsg)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                    .glassSheetRowBackground()
                }
            }
            .insetGroupedSheetList()
            .navigationTitle("配置成员权限")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        save()
                    }
                    .disabled(isBusy)
                }
            }
            .onAppear {
                selectedPerms = ShopStore.effectivePermissionSet(role: member.role, overrides: member.permissionOverrides)
            }
        }
        .glassSheetStyle()
    }

    private func binding(for key: String) -> Binding<Bool> {
        Binding(
            get: { selectedPerms.contains(key) },
            set: { isOn in
                if isOn { selectedPerms.insert(key) } else { selectedPerms.remove(key) }
            }
        )
    }

    private func save() {
        var overrides: [String: Bool] = [:]
        for item in availablePerms {
            let defOn = defaultPerms.contains(item.key)
            let curOn = selectedPerms.contains(item.key)
            if curOn != defOn {
                overrides[item.key] = curOn
            }
        }
        isBusy = true
        errorMsg = ""
        Task {
            let r = await store.cloudUpdateMember(
                userId: member.userId,
                storeId: member.storeId ?? store.currentCloudStoreId,
                permissionOverrides: overrides
            )
            isBusy = false
            if r.ok {
                store.showToast("已更新「\(member.displayName)」权限")
                onSaved()
                dismiss()
            } else {
                errorMsg = r.message
            }
        }
    }
}

struct CloudCreateStoreSheet: View {
    @EnvironmentObject private var store: ShopStore
    @Environment(\.dismiss) private var dismiss
    let onCreated: () -> Void

    @State private var storeName = ""
    @State private var isBusy = false
    @State private var errorMsg = ""

    var body: some View {
        NavigationStack {
            List {
                Section {
                    TextField("新门店名称（如：静安寺店）", text: $storeName)
                } header: {
                    Text("新建门店")
                } footer: {
                    Text("新门店会自动共享当前品牌的配方、SOP 与分类设置，仓库库存、效期与打印机彼此独立。")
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
            .insetGroupedSheetList()
            .navigationTitle("新建门店")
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
                            let r = await store.cloudCreateStore(name: storeName)
                            isBusy = false
                            if r.ok {
                                onCreated()
                                dismiss()
                            } else {
                                errorMsg = r.message
                            }
                        }
                    }
                    .disabled(isBusy || storeName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .glassSheetStyle()
    }
}

struct CloudTransferBrandOwnerSheet: View {
    @EnvironmentObject private var store: ShopStore
    @Environment(\.dismiss) private var dismiss
    let onTransferred: () -> Void

    @State private var candidates: [CloudMember] = []
    @State private var selectedUserId = ""
    @State private var password = ""
    @State private var isLoading = false
    @State private var isBusy = false
    @State private var errorMsg = ""

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if isLoading {
                        HStack(spacing: 8) {
                            ProgressView()
                            Text("正在加载品牌成员…")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } else if candidates.isEmpty {
                        Text("暂无可接收总账号的启用成员，请先新增成员账号。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Picker("接收成员", selection: $selectedUserId) {
                            ForEach(candidates) { m in
                                Text("\(m.displayName)（\(m.username) · \(m.roleLabel)）")
                                    .tag(m.userId)
                            }
                        }
                    }
                    SecureField("请输入当前账号密码确认", text: $password)
                } header: {
                    Text("转移品牌总账号")
                } footer: {
                    Text("转移后，对方将成为新的总账号（brand_owner），你本人会降级为当前门店店长。")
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
            .insetGroupedSheetList()
            .navigationTitle("转移总账号")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("确认转移") {
                        isBusy = true
                        errorMsg = ""
                        Task {
                            let r = await store.cloudTransferBrandOwner(targetUserId: selectedUserId, password: password)
                            isBusy = false
                            if r.ok {
                                onTransferred()
                                dismiss()
                            } else {
                                errorMsg = r.message
                            }
                        }
                    }
                    .disabled(isBusy || selectedUserId.isEmpty || password.isEmpty)
                }
            }
            .task {
                isLoading = true
                let res = await store.cloudListBrandMembers()
                isLoading = false
                if res.ok {
                    let myId = store.cloudUser?.userId ?? ""
                    var seen = Set<String>()
                    candidates = res.members.filter { m in
                        guard m.userId != myId, m.active, !seen.contains(m.userId) else { return false }
                        seen.insert(m.userId)
                        return true
                    }
                    if selectedUserId.isEmpty, let first = candidates.first {
                        selectedUserId = first.userId
                    }
                } else {
                    errorMsg = res.message
                }
            }
        }
        .glassSheetStyle()
    }
}

struct CloudDeleteAccountSheet: View {
    @EnvironmentObject private var store: ShopStore
    @Environment(\.dismiss) private var dismiss
    let onDeleted: () -> Void

    @State private var mode = "self"
    @State private var password = ""
    @State private var confirmBrandName = ""
    @State private var isBusy = false
    @State private var errorMsg = ""

    private var brandName: String {
        store.cloudBrand?.name ?? store.cloudConfig.brandName ?? ""
    }

    private var canSubmit: Bool {
        if isBusy || password.isEmpty { return false }
        if mode == "dissolveBrand" {
            return !brandName.isEmpty && confirmBrandName.trimmingCharacters(in: .whitespacesAndNewlines) == brandName
        }
        return true
    }

    var body: some View {
        NavigationStack {
            List {
                if store.isCloudBrandOwner {
                    Section("注销方式") {
                        Picker("方式", selection: $mode) {
                            Text("仅注销个人账号").tag("self")
                            Text("解散品牌并彻底注销").tag("dissolveBrand")
                        }
                        .pickerStyle(.segmented)
                    }
                    .glassSheetRowBackground()
                }

                Section {
                    if mode == "dissolveBrand" {
                        Text("此操作将永久删除品牌「\(brandName)」下的全部门店、配方、库存、效期批次、成员与账号记录，且无法恢复。")
                            .font(.caption)
                            .foregroundStyle(.red)
                        TextField("请输入品牌名「\(brandName)」确认", text: $confirmBrandName)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    } else {
                        Text("仅删除你的个人账号与登录凭证，门店业务数据会完整保留。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    SecureField("请输入当前账号密码确认", text: $password)
                } header: {
                    Text("安全确认")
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
            .insetGroupedSheetList()
            .navigationTitle("注销账号")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("确认注销", role: .destructive) {
                        isBusy = true
                        errorMsg = ""
                        Task {
                            let r = await store.cloudDeleteAccount(
                                mode: mode,
                                password: password,
                                confirmBrandName: confirmBrandName
                            )
                            isBusy = false
                            if r.ok {
                                onDeleted()
                                dismiss()
                            } else {
                                errorMsg = r.message
                            }
                        }
                    }
                    .disabled(!canSubmit)
                }
            }
        }
        .glassSheetStyle()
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
            List {
                Section("修改当前账号密码") {
                    SecureField("原密码", text: $oldPassword)
                    SecureField("新密码（至少 8 位）", text: $newPassword)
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
            .insetGroupedSheetList()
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
                    .disabled(isBusy || oldPassword.isEmpty || newPassword.count < 8)
                }
            }
        }
        .glassSheetStyle()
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
            List {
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
            .insetGroupedSheetList()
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
        .glassSheetStyle()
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

// MARK: - 已有账号加店 / 已删除门店 / 审计日志（门店隔离定版）

struct CloudAddMembershipSheet: View {
    @EnvironmentObject private var store: ShopStore
    @Environment(\.dismiss) private var dismiss
    let onAdded: () -> Void

    @State private var username = ""
    @State private var role = "staff"
    @State private var selectedStoreId = ""
    @State private var errorMsg = ""
    @State private var isBusy = false

    private var targetStoreId: String {
        selectedStoreId.isEmpty ? store.currentCloudStoreId : selectedStoreId
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    TextField("已有账号用户名", text: $username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    if store.isCloudBrandOwner && store.cloudStores.count > 1 {
                        Picker("加入门店", selection: $selectedStoreId) {
                            ForEach(store.cloudStores.filter { $0.isActive && !$0.isDeleted }) { s in
                                Text(s.name).tag(s.storeId)
                            }
                        }
                    } else {
                        LabeledContent("加入门店", value: store.currentCloudStoreName)
                    }
                    Picker("在本店的角色", selection: $role) {
                        Text("店员").tag("staff")
                        Text("主管").tag("manager")
                        Text("只读成员").tag("viewer")
                        Text("店长").tag("owner")
                    }
                } header: {
                    Text("已有账号加店")
                } footer: {
                    Text("同一账号可在不同门店担任不同角色，权限按店生效，不影响其在其他门店的角色。")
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
            .insetGroupedSheetList()
            .navigationTitle("已有账号加店")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("加入") {
                        isBusy = true
                        errorMsg = ""
                        Task {
                            let r = await store.cloudAddMembership(
                                username: username,
                                storeId: targetStoreId,
                                role: role
                            )
                            isBusy = false
                            if r.ok {
                                store.showToast(r.message)
                                onAdded()
                                dismiss()
                            } else {
                                errorMsg = r.message
                            }
                        }
                    }
                    .disabled(isBusy || targetStoreId.isEmpty || username.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear {
                if selectedStoreId.isEmpty {
                    selectedStoreId = store.currentCloudStoreId
                }
            }
        }
        .glassSheetStyle()
    }
}

struct CloudDeletedStoresSheet: View {
    @EnvironmentObject private var store: ShopStore
    @Environment(\.dismiss) private var dismiss

    @State private var deletedStores: [CloudStoreInfo] = []
    @State private var isLoading = false
    @State private var errorMsg = ""

    var body: some View {
        NavigationStack {
            List {
                if isLoading {
                    Section {
                        HStack(spacing: 8) {
                            ProgressView()
                            Text("正在加载已删除门店…")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .glassSheetRowBackground()
                } else if deletedStores.isEmpty {
                    Section {
                        Text(errorMsg.isEmpty ? "暂无已删除门店。" : errorMsg)
                            .font(.subheadline)
                            .foregroundStyle(errorMsg.isEmpty ? Color.secondary : Color.red)
                    }
                    .glassSheetRowBackground()
                } else {
                    Section {
                        ForEach(deletedStores) { s in
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(s.name)
                                    if let deletedAt = s.deletedAt, !deletedAt.isEmpty {
                                        Text("删除于 \(deletedAt)")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                Button("恢复") {
                                    Task {
                                        let r = await store.cloudRestoreStore(storeId: s.storeId)
                                        if r.ok {
                                            await load()
                                        } else {
                                            errorMsg = r.message
                                        }
                                    }
                                }
                            }
                        }
                    } header: {
                        Text("已删除门店")
                    } footer: {
                        Text("软删除门店在保留期内可恢复，恢复后成员关系与门店数据按服务端状态还原。")
                    }
                    .glassSheetRowBackground()
                }
            }
            .insetGroupedSheetList()
            .navigationTitle("已删除门店")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        Task { await load() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .accessibilityLabel("刷新已删除门店")
                }
            }
            .task { await load() }
        }
        .glassSheetStyle()
    }

    private func load() async {
        isLoading = true
        let res = await store.cloudListDeletedStores()
        isLoading = false
        if res.ok {
            deletedStores = res.stores
            errorMsg = ""
        } else {
            errorMsg = res.message
        }
    }
}

struct CloudAuditLogsSheet: View {
    @EnvironmentObject private var store: ShopStore
    @Environment(\.dismiss) private var dismiss

    @State private var logs: [CloudAuditLog] = []
    @State private var isLoading = false
    @State private var hasMore = false
    @State private var errorMsg = ""
    private let pageSize = 50

    var body: some View {
        NavigationStack {
            List {
                if logs.isEmpty && !isLoading {
                    Section {
                        Text(errorMsg.isEmpty ? "暂无审计日志。" : errorMsg)
                            .font(.subheadline)
                            .foregroundStyle(errorMsg.isEmpty ? Color.secondary : Color.red)
                    }
                    .glassSheetRowBackground()
                } else {
                    Section("审计日志") {
                        ForEach(logs) { log in
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(log.actorName)
                                        .font(.subheadline.weight(.semibold))
                                    Text(log.action)
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    if let createdAt = log.createdAt, !createdAt.isEmpty {
                                        Text(createdAt)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                let meta = [log.target ?? "", log.storeName ?? log.storeId ?? ""]
                                    .filter { !$0.isEmpty }.joined(separator: " · ")
                                if !meta.isEmpty {
                                    Text(meta)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                if let detail = log.detail, !detail.isEmpty {
                                    Text(detail)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(3)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                        if hasMore {
                            Button(isLoading ? "加载中…" : "加载更多") {
                                Task { await loadMore() }
                            }
                            .disabled(isLoading)
                        }
                    }
                    .glassSheetRowBackground()
                }
                if isLoading && logs.isEmpty {
                    Section {
                        HStack(spacing: 8) {
                            ProgressView()
                            Text("正在加载审计日志…")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .glassSheetRowBackground()
                }
            }
            .insetGroupedSheetList()
            .navigationTitle("审计日志")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        Task { await reload() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .accessibilityLabel("刷新审计日志")
                }
            }
            .task { await reload() }
        }
        .glassSheetStyle()
    }

    private func reload() async {
        isLoading = true
        let res = await store.cloudListAuditLogs(limit: pageSize, offset: 0)
        isLoading = false
        if res.ok {
            logs = res.logs
            hasMore = res.hasMore
            errorMsg = ""
        } else {
            errorMsg = res.message
        }
    }

    private func loadMore() async {
        isLoading = true
        let res = await store.cloudListAuditLogs(limit: pageSize, offset: logs.count)
        isLoading = false
        if res.ok {
            logs.append(contentsOf: res.logs)
            hasMore = res.hasMore
        } else {
            errorMsg = res.message
        }
    }
}

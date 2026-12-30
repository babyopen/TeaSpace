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
    @State private var showCreateStoreSheet = false
    @State private var showTransferOwnerSheet = false
    @State private var showDeleteAccountSheet = false
    @State private var members: [CloudMember] = []
    @State private var permEditMember: CloudMember? = nil
    @State private var resetPwdMember: CloudMember? = nil
    @State private var resetPwdText = ""
    @State private var memberStatusMsg: (ok: Bool, text: String)? = nil
    @State private var showAddMembershipSheet = false
    @State private var showDeletedStoresSheet = false
    @State private var showAuditLogsSheet = false
    @State private var showRenameBrandAlert = false
    @State private var renameBrandText = ""
    @State private var renameStoreTarget: CloudStoreInfo? = nil
    @State private var renameStoreText = ""
    @State private var deleteStoreTarget: CloudStoreInfo? = nil
    @State private var deleteStoreConfirmText = ""
    @State private var removeMemberTarget: CloudMember? = nil
    @State private var disableAccountTarget: CloudMember? = nil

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
                        LabeledContent {
                            Text(store.cloudUser?.roleLabel ?? (account.role.isEmpty ? "店长" : account.role))
                                .foregroundStyle(.secondary)
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "briefcase.fill")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 28, height: 28)
                                    .background(
                                        Color.primary.opacity(scheme == .dark ? 0.14 : 0.07),
                                        in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    )
                                Text("职位/角色")
                                    .foregroundStyle(.primary)
                            }
                        }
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
                    Section {
                        if let brandName = store.cloudBrand?.name ?? store.cloudConfig.brandName, !brandName.isEmpty {
                            LabeledContent {
                                Text(brandName)
                                    .foregroundStyle(.secondary)
                            } label: {
                                Label("所属品牌", systemImage: "building.2")
                            }
                            if store.isCloudBrandOwner {
                                Button {
                                    renameBrandText = brandName
                                    showRenameBrandAlert = true
                                } label: {
                                    Label("修改品牌名称", systemImage: "pencil")
                                }
                            }
                        }
                        ForEach(store.cloudStores) { s in
                            let isCurrent = s.storeId == store.cloudStore?.storeId
                            HStack(spacing: 12) {
                                Button {
                                    guard !isCurrent, s.isActive, !s.isDeleted else { return }
                                    Task {
                                        let r = await store.cloudSwitchStore(storeId: s.storeId)
                                        if r.ok {
                                            account.storeName = store.cloudStore?.name ?? account.storeName
                                            await refreshMembers()
                                        }
                                    }
                                } label: {
                                    HStack(spacing: 12) {
                                        Image(systemName: "storefront")
                                            .font(.body)
                                            .foregroundStyle(isCurrent ? AppTheme.brand(for: scheme) : .secondary)
                                            .frame(width: 24)
                                        VStack(alignment: .leading, spacing: 2) {
                                            HStack(spacing: 6) {
                                                Text(s.name)
                                                    .foregroundStyle(s.isActive ? .primary : .secondary)
                                                if isCurrent {
                                                    Text("当前门店")
                                                        .font(.caption2.weight(.semibold))
                                                        .foregroundStyle(AppTheme.brand(for: scheme))
                                                }
                                            }
                                            if !s.isActive {
                                                Text(s.statusLabel)
                                                    .font(.caption2)
                                                    .foregroundStyle(.secondary)
                                            }
                                        }
                                        Spacer(minLength: 4)
                                        if isCurrent {
                                            Image(systemName: "checkmark")
                                                .font(.body.weight(.semibold))
                                                .foregroundStyle(AppTheme.brand(for: scheme))
                                        }
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)

                                if store.isCloudBrandOwner || (isCurrent && store.hasCloudPermission("storeManage")) {
                                    Menu {
                                        if store.isCloudBrandOwner || isCurrent {
                                            Button {
                                                renameStoreTarget = s
                                                renameStoreText = s.name
                                            } label: {
                                                Label("修改门店名称", systemImage: "pencil")
                                            }
                                        }
                                        if store.isCloudBrandOwner {
                                            Button(role: s.isActive ? .destructive : nil) {
                                                let nextStatus = s.isActive ? "archived" : "active"
                                                Task {
                                                    _ = await store.cloudUpdateStoreStatus(storeId: s.storeId, status: nextStatus)
                                                    account.storeName = store.cloudStore?.name ?? account.storeName
                                                    await refreshMembers()
                                                }
                                            } label: {
                                                Label(
                                                    s.isActive ? "停用门店" : "启用门店",
                                                    systemImage: s.isActive ? "pause.circle" : "checkmark.circle"
                                                )
                                            }
                                            Button(role: .destructive) {
                                                deleteStoreTarget = s
                                                deleteStoreConfirmText = ""
                                            } label: {
                                                Label("删除门店（可恢复）", systemImage: "trash")
                                            }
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
                                    .accessibilityLabel("\(s.name) 更多操作")
                                }
                            }
                        }
                        if store.hasCloudPermission("storeCreate") {
                            Button {
                                showCreateStoreSheet = true
                            } label: {
                                Label("新建门店", systemImage: "plus.circle")
                            }
                        }
                        if store.isCloudBrandOwner {
                            Button {
                                showDeletedStoresSheet = true
                            } label: {
                                Label("已删除门店（恢复）", systemImage: "arrow.uturn.backward.circle")
                            }
                            Button {
                                showAuditLogsSheet = true
                            } label: {
                                Label("审计日志", systemImage: "list.clipboard")
                            }
                        }
                    } header: {
                        Text("多门店管理")
                    } footer: {
                        Text("点击门店可切换当前门店；停用/删除当前门店后将自动落到其他可用门店。\(store.brandDataEditNotice)")
                    }
                    .glassSheetRowBackground()
                }

                if store.isCloudSignedIn, store.hasCloudPermission("memberManage"), let user = store.cloudUser {
                    Section {
                        if let memberStatusMsg {
                            Label(
                                memberStatusMsg.text,
                                systemImage: memberStatusMsg.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
                            )
                            .font(.subheadline)
                            .foregroundStyle(memberStatusMsg.ok ? .green : .red)
                        }

                        if members.isEmpty {
                            Text("暂无成员数据，可点击右上角刷新或新增成员。")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(members) { m in
                                let canManage = m.userId != user.userId && !m.isBrandOwner
                                HStack(spacing: 12) {
                                    VStack(alignment: .leading, spacing: 3) {
                                        HStack(spacing: 6) {
                                            Text(m.displayName)
                                                .font(.body)
                                                .foregroundStyle(m.active ? .primary : .secondary)
                                                .lineLimit(1)
                                            Text(m.isBrandOwner ? "总账号 · 全店" : m.roleLabel)
                                                .font(.caption2.weight(.semibold))
                                                .foregroundStyle(m.isOwner ? AppTheme.brand(for: scheme) : .secondary)
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 2)
                                                .background(
                                                    (m.isOwner ? AppTheme.brand(for: scheme) : Color.secondary).opacity(0.14),
                                                    in: Capsule()
                                                )
                                            if m.overrideCount > 0 {
                                                Text("自定义 \(m.overrideCount)")
                                                    .font(.caption2.weight(.semibold))
                                                    .foregroundStyle(AppTheme.brand(for: scheme))
                                                    .padding(.horizontal, 6)
                                                    .padding(.vertical, 2)
                                                    .background(AppTheme.brand(for: scheme).opacity(0.12), in: Capsule())
                                            }
                                            if m.accountActive == false {
                                                Text("账号已停用")
                                                    .font(.caption2.weight(.medium))
                                                    .foregroundStyle(.red)
                                            } else if !m.active {
                                                Text("本店已停用")
                                                    .font(.caption2.weight(.medium))
                                                    .foregroundStyle(.red)
                                            }
                                        }
                                        Text(m.username)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                    Spacer(minLength: 8)
                                    if canManage {
                                        Menu {
                                            Menu {
                                                ForEach(["owner", "manager", "staff", "viewer"], id: \.self) { roleKey in
                                                    Button {
                                                        Task {
                                                            let r = await store.cloudUpdateMember(
                                                                userId: m.userId,
                                                                role: roleKey,
                                                                storeId: m.storeId ?? store.currentCloudStoreId
                                                            )
                                                            memberStatusMsg = (r.ok, r.message)
                                                            if r.ok { await refreshMembers() }
                                                        }
                                                    } label: {
                                                        if m.role == roleKey {
                                                            Label(ShopStore.cloudRoleLabel(roleKey), systemImage: "checkmark")
                                                        } else {
                                                            Text(ShopStore.cloudRoleLabel(roleKey))
                                                        }
                                                    }
                                                }
                                            } label: {
                                                Label("调整本店角色", systemImage: "person.badge.key")
                                            }

                                            Button {
                                                permEditMember = m
                                            } label: {
                                                Label("本店权限设置", systemImage: "lock.shield")
                                            }

                                            Button {
                                                resetPwdMember = m
                                                resetPwdText = ""
                                            } label: {
                                                Label("重设密码", systemImage: "key")
                                            }

                                            if store.cloudStores.count > 1 {
                                                Menu {
                                                    ForEach(store.cloudStores.filter { $0.isActive && !$0.isDeleted && $0.storeId != store.currentCloudStoreId }) { target in
                                                        Button(target.name) {
                                                            Task {
                                                                let r = await store.cloudTransferMemberStore(
                                                                    userId: m.userId,
                                                                    fromStoreId: m.storeId ?? store.currentCloudStoreId,
                                                                    toStoreId: target.storeId,
                                                                    role: m.role
                                                                )
                                                                memberStatusMsg = (r.ok, r.message)
                                                                if r.ok { await refreshMembers() }
                                                            }
                                                        }
                                                    }
                                                } label: {
                                                    Label("调到其他门店", systemImage: "arrow.left.arrow.right")
                                                }
                                            }

                                            Divider()

                                            Button(role: m.active ? .destructive : nil) {
                                                Task {
                                                    let r = await store.cloudUpdateMember(
                                                        userId: m.userId,
                                                        active: !m.active,
                                                        storeId: m.storeId ?? store.currentCloudStoreId
                                                    )
                                                    memberStatusMsg = (r.ok, r.message)
                                                    if r.ok { await refreshMembers() }
                                                }
                                            } label: {
                                                Label(
                                                    m.active ? "在本店停用" : "在本店启用",
                                                    systemImage: m.active ? "person.slash" : "person.badge.shield.checkmark"
                                                )
                                            }

                                            Button(role: .destructive) {
                                                removeMemberTarget = m
                                            } label: {
                                                Label("移出本店", systemImage: "person.badge.minus")
                                            }

                                            if store.isCloudBrandOwner {
                                                Button(role: m.accountActive == false ? nil : .destructive) {
                                                    disableAccountTarget = m
                                                } label: {
                                                    Label(
                                                        m.accountActive == false ? "启用账号（全局）" : "停用账号（全局）",
                                                        systemImage: "person.crop.circle.badge.xmark"
                                                    )
                                                }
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
                                        .accessibilityLabel("\(m.displayName) 更多操作")
                                    }
                                }
                                .padding(.vertical, 2)
                            }
                        }
                    } header: {
                        HStack {
                            Text("成员与角色管理 · \(store.currentCloudStoreName)")
                            Spacer()
                            Button {
                                Task { await refreshMembers() }
                            } label: {
                                Image(systemName: "arrow.clockwise")
                                    .font(.caption.weight(.semibold))
                            }
                            .textCase(nil)
                            .accessibilityLabel("刷新成员列表")
                        }
                    } footer: {
                        Text("仅显示当前门店成员与总账号行；角色/权限按店生效。「在本店停用」只影响本店，「移出本店」解除本店关系，「停用账号」为全局停用。")
                    }
                    .glassSheetRowBackground()

                    Section {
                        Button {
                            showCreateMemberSheet = true
                        } label: {
                            Label("新增成员 / 角色账号", systemImage: "person.badge.plus")
                        }

                        Button {
                            showAddMembershipSheet = true
                        } label: {
                            Label("已有账号加店", systemImage: "person.badge.plus.fill")
                        }

                        if store.isCloudBrandOwner {
                            Button {
                                showTransferOwnerSheet = true
                            } label: {
                                Label("转移品牌总账号", systemImage: "arrow.left.arrow.right.circle")
                            }
                        }
                    }
                    .glassSheetRowBackground()
                }

                Section {
                    if store.isCloudSignedIn {
                        LabeledContent {
                            if let email = store.cloudUser?.email, !email.isEmpty, store.cloudUser?.emailVerified == true {
                                Text(email)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            } else {
                                Text("未绑定邮箱")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        } label: {
                            Label("绑定邮箱", systemImage: "envelope")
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
                        Button(role: .destructive) {
                            showDeleteAccountSheet = true
                        } label: {
                            Label("注销账号", systemImage: "person.crop.circle.badge.xmark")
                        }
                    }

                    Button(role: .destructive) {
                        showLogoutConfirm = true
                    } label: {
                        Text("切换门店 / 退出登录")
                            .font(.body.weight(.medium))
                            .frame(maxWidth: .infinity, alignment: .center)
                    }
                } header: {
                    if store.isCloudSignedIn {
                        Text("账号安全")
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
                        if store.isCloudSignedIn {
                            let nextName = account.userName.trimmingCharacters(in: .whitespacesAndNewlines)
                            let nextPhone = account.phone.trimmingCharacters(in: .whitespacesAndNewlines)
                            store.markUserSyncPending("profile")
                            Task {
                                _ = await store.cloudUpdateProfile(displayName: nextName, phone: nextPhone)
                            }
                        }
                        if store.isCloudSignedIn && store.hasCloudPermission("storeManage") && !nextStoreName.isEmpty && nextStoreName != oldCloudStoreName {
                            Task {
                                _ = await store.cloudUpdateStoreName(nextStoreName, storeId: store.currentCloudStoreId)
                            }
                        }
                        dismiss()
                    }
                }
            }
            .onAppear {
                if store.isCloudSignedIn {
                    Task { _ = await store.cloudListMyStores() }
                    if store.hasCloudPermission("memberManage") {
                        Task { await refreshMembers() }
                    }
                }
            }
            .onChange(of: store.cloudStore?.storeId) { _, _ in
                account.storeName = store.cloudStore?.name ?? account.storeName
                if store.isCloudSignedIn && store.hasCloudPermission("memberManage") {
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
            .sheet(item: $permEditMember) { member in
                CloudMemberPermissionsSheet(member: member) {
                    Task { await refreshMembers() }
                }
                .glassSheetStyle()
                .tint(AppTheme.brand(for: scheme))
            }
            .sheet(isPresented: $showCreateStoreSheet) {
                CloudCreateStoreSheet {
                    account.storeName = store.cloudStore?.name ?? account.storeName
                }
                .glassSheetStyle()
                .tint(AppTheme.brand(for: scheme))
            }
            .sheet(isPresented: $showTransferOwnerSheet) {
                CloudTransferBrandOwnerSheet {
                    Task { await refreshMembers() }
                }
                .glassSheetStyle()
                .tint(AppTheme.brand(for: scheme))
            }
            .sheet(isPresented: $showDeleteAccountSheet) {
                CloudDeleteAccountSheet {
                    dismiss()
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
            .sheet(isPresented: $showAddMembershipSheet) {
                CloudAddMembershipSheet {
                    Task { await refreshMembers() }
                }
                .glassSheetStyle()
                .tint(AppTheme.brand(for: scheme))
            }
            .sheet(isPresented: $showDeletedStoresSheet) {
                CloudDeletedStoresSheet()
                    .glassSheetStyle()
                    .tint(AppTheme.brand(for: scheme))
            }
            .sheet(isPresented: $showAuditLogsSheet) {
                CloudAuditLogsSheet()
                    .glassSheetStyle()
                    .tint(AppTheme.brand(for: scheme))
            }
            .alert("修改品牌名称", isPresented: $showRenameBrandAlert) {
                TextField("品牌名称", text: $renameBrandText)
                Button("取消", role: .cancel) {}
                Button("保存") {
                    let name = renameBrandText
                    Task { _ = await store.cloudRenameBrand(name: name) }
                }
            } message: {
                Text("品牌名称将对全店生效。")
            }
            .alert("修改门店名称", isPresented: Binding(
                get: { renameStoreTarget != nil },
                set: { if !$0 { renameStoreTarget = nil } }
            )) {
                TextField("门店名称", text: $renameStoreText)
                Button("取消", role: .cancel) { renameStoreTarget = nil }
                Button("保存") {
                    guard let target = renameStoreTarget else { return }
                    let name = renameStoreText
                    renameStoreTarget = nil
                    Task {
                        let r = await store.cloudUpdateStoreName(name, storeId: target.storeId)
                        if r.ok && target.storeId == store.currentCloudStoreId {
                            account.storeName = store.cloudStore?.name ?? name
                        }
                        memberStatusMsg = (r.ok, r.message)
                    }
                }
            } message: {
                Text("将修改「\(renameStoreTarget?.name ?? "")」的名称。")
            }
            .alert("删除门店", isPresented: Binding(
                get: { deleteStoreTarget != nil },
                set: { if !$0 { deleteStoreTarget = nil; deleteStoreConfirmText = "" } }
            )) {
                TextField("输入门店名称确认", text: $deleteStoreConfirmText)
                Button("取消", role: .cancel) {
                    deleteStoreTarget = nil
                    deleteStoreConfirmText = ""
                }
                Button("确认删除", role: .destructive) {
                    guard let target = deleteStoreTarget else { return }
                    let confirm = deleteStoreConfirmText
                    deleteStoreTarget = nil
                    deleteStoreConfirmText = ""
                    Task {
                        let r = await store.cloudDeleteStore(storeId: target.storeId, confirmName: confirm)
                        memberStatusMsg = (r.ok, r.message)
                        if r.ok {
                            account.storeName = store.cloudStore?.name ?? account.storeName
                            await refreshMembers()
                        }
                    }
                }
            } message: {
                Text("软删除「\(deleteStoreTarget?.name ?? "")」后可在「已删除门店」中恢复。请输入完整门店名称确认。")
            }
            .confirmationDialog(
                "移出本店？",
                isPresented: Binding(
                    get: { removeMemberTarget != nil },
                    set: { if !$0 { removeMemberTarget = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button("移出本店", role: .destructive) {
                    guard let target = removeMemberTarget else { return }
                    removeMemberTarget = nil
                    Task {
                        let r = await store.cloudRemoveMemberFromStore(
                            userId: target.userId,
                            storeId: target.storeId ?? store.currentCloudStoreId
                        )
                        memberStatusMsg = (r.ok, r.message)
                        if r.ok { await refreshMembers() }
                    }
                }
                Button("取消", role: .cancel) { removeMemberTarget = nil }
            } message: {
                Text("将「\(removeMemberTarget?.displayName ?? "")」移出「\(store.currentCloudStoreName)」，不影响其账号及其他门店关系。")
            }
            .confirmationDialog(
                disableAccountTarget?.accountActive == false ? "启用账号？" : "停用账号？",
                isPresented: Binding(
                    get: { disableAccountTarget != nil },
                    set: { if !$0 { disableAccountTarget = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button(disableAccountTarget?.accountActive == false ? "启用账号" : "停用账号", role: .destructive) {
                    guard let target = disableAccountTarget else { return }
                    let nextActive = target.accountActive == false
                    disableAccountTarget = nil
                    Task {
                        let r = await store.cloudDisableAccount(userId: target.userId, active: nextActive)
                        memberStatusMsg = (r.ok, r.message)
                        if r.ok { await refreshMembers() }
                    }
                }
                Button("取消", role: .cancel) { disableAccountTarget = nil }
            } message: {
                Text("这是全局操作：「\(disableAccountTarget?.displayName ?? "")」在所有门店都将\(disableAccountTarget?.accountActive == false ? "恢复登录" : "无法登录")。如只想限制本店，请用「在本店停用」或「移出本店」。")
            }
            .alert("重设成员密码", isPresented: Binding(
                get: { resetPwdMember != nil },
                set: { if !$0 { resetPwdMember = nil; resetPwdText = "" } }
            )) {
                SecureField("新密码（至少 8 位）", text: $resetPwdText)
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
                        let r = await store.cloudUpdateMember(userId: member.userId, password: pwd, storeId: member.storeId ?? store.currentCloudStoreId)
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
        let res = await store.cloudListMembers(storeId: store.currentCloudStoreId)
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


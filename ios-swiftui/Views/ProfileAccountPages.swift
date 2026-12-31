import SwiftUI
import PhotosUI

// MARK: - 个人与账号二级页（复用 ProfileSettingsPageForm 统一骨架）

struct AccountSettingsPage: View {
    @EnvironmentObject private var store: ShopStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @Binding var account: AccountInfo

    @State private var pickedAvatar: PhotosPickerItem?
    @State private var showLogoutConfirm = false
    @State private var showDeleteAccountSheet = false
    @State private var initialAccountSnapshot: AccountInfo?

    private var isDirty: Bool {
        guard let initial = initialAccountSnapshot else { return false }
        return account.storeName != initial.storeName
            || account.userName != initial.userName
            || account.role != initial.role
            || account.phone != initial.phone
    }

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

    private var boundEmailStatus: String {
        if store.cloudUser?.emailVerified == true,
           let email = store.cloudUser?.email,
           !email.isEmpty {
            return email
        }
        return "未绑定"
    }

    var body: some View {
        InsetSheetContainer(
            title: "个人与账号",
            detents: [.medium, .large],
            initialDetent: .large,
            isDirty: isDirty,
            onDiscard: {
                if let initial = initialAccountSnapshot {
                    account = initial
                }
            },
            destinationModifier: ProfileSubpageDestinationModifier(target: .loginSecurity),
            leadingToolbar: {
                Button("保存") {
                    saveProfile()
                }
            }
        ) {
            Section {
                VStack(spacing: 10) {
                    PhotosPicker(selection: $pickedAvatar, matching: .images) {
                        ZStack(alignment: .bottomTrailing) {
                            AccountAvatarView(
                                avatarRaw: account.avatar,
                                fallbackName: account.userName,
                                size: 88
                            )
                            Image(systemName: "camera.fill")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.primary)
                                .frame(width: 26, height: 26)
                                .background(Color(.systemBackground), in: Circle())
                                .overlay(
                                    Circle()
                                        .strokeBorder(Color.primary.opacity(scheme == .dark ? 0.22 : 0.14), lineWidth: 0.75)
                                )
                                .offset(x: 2, y: 2)
                        }
                        .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("更换头像图片")

                    VStack(spacing: 3) {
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
                        Button("移除头像", role: .destructive) {
                            store.clearAccountAvatar()
                        }
                        .font(.footnote.weight(.medium))
                        .padding(.top, 2)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 8, trailing: 16))
            }

            Section {
                accountFieldRow(
                    title: "门店名称",
                    placeholder: "输入门店名称",
                    text: $account.storeName
                )
                accountFieldRow(
                    title: "店员昵称",
                    placeholder: "输入昵称",
                    text: $account.userName
                )
                if store.isCloudSignedIn {
                    LabeledContent("职位/角色") {
                        Text(store.cloudUser?.roleLabel ?? (account.role.isEmpty ? "店长" : account.role))
                            .foregroundStyle(.secondary)
                    }
                } else {
                    accountFieldRow(
                        title: "职位/角色",
                        placeholder: "如：店长",
                        text: $account.role
                    )
                }
                accountFieldRow(
                    title: "联系电话",
                    placeholder: "电话或员工账号",
                    text: $account.phone,
                    keyboardType: .phonePad
                )
            }
            .insetGroupedRow()

            if store.isCloudSignedIn {
                Section {
                    ProfileSettingsLink(
                        page: .loginSecurity,
                        icon: "lock.shield",
                        color: .indigo,
                        title: "登录与安全"
                    ) {
                        Text(boundEmailStatus)
                            .font(.subheadline)
                            .lineLimit(1)
                    }
                }
                .insetGroupedRow()
            }

            Section {
                Button(role: .destructive) {
                    showLogoutConfirm = true
                } label: {
                    Text("退出登录")
                        .font(.body.weight(.medium))
                        .frame(maxWidth: .infinity, alignment: .center)
                }
                if store.isCloudSignedIn {
                    Button(role: .destructive) {
                        showDeleteAccountSheet = true
                    } label: {
                        Text("注销账号")
                            .font(.body)
                            .frame(maxWidth: .infinity, alignment: .center)
                    }
                }
            }
            .insetGroupedRow()
        }
        .onAppear {
            if initialAccountSnapshot == nil {
                initialAccountSnapshot = account
            }
        }
        .onChange(of: store.cloudStore?.storeId) { _, _ in
            account.storeName = store.cloudStore?.name ?? account.storeName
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
        .sheet(isPresented: $showDeleteAccountSheet) {
            CloudDeleteAccountSheet {
                dismiss()
            }
            .glassSheetStyle()
            .tint(AppTheme.brand(for: scheme))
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

    private func saveProfile() {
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

    private func accountFieldRow(
        title: String,
        placeholder: String,
        text: Binding<String>,
        keyboardType: UIKeyboardType = .default
    ) -> some View {
        LabeledContent(title) {
            TextField(placeholder, text: text)
                .multilineTextAlignment(.trailing)
                .foregroundStyle(.secondary)
                .keyboardType(keyboardType)
        }
    }
}

// MARK: - 登录与安全三级页

struct LoginSecuritySettingsPage: View {
    @EnvironmentObject private var store: ShopStore
    @Environment(\.colorScheme) private var scheme

    @State private var showBindEmailSheet = false
    @State private var showChangePwdSheet = false

    private var hasCustomBg: Bool {
        !store.state.settings.customBg.isEmpty
    }

    private var boundEmailText: String {
        if store.cloudUser?.emailVerified == true,
           let email = store.cloudUser?.email,
           !email.isEmpty {
            return email
        }
        return "未绑定"
    }

    var body: some View {
        ProfileSettingsPageForm(hasCustomBg: hasCustomBg, hidesTabBar: true) {
            Section {
                Button {
                    showBindEmailSheet = true
                } label: {
                    HStack {
                        Label("绑定邮箱", systemImage: "envelope")
                            .foregroundStyle(.primary)
                        Spacer()
                        Text(boundEmailText)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Button {
                    showChangePwdSheet = true
                } label: {
                    HStack {
                        Label("修改登录密码", systemImage: "key")
                            .foregroundStyle(.primary)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } footer: {
                Text("绑定邮箱可用于找回密码和接收账号安全通知。")
            }
            .insetGroupedRow()
        }
        .navigationTitle("登录与安全")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showBindEmailSheet) {
            CloudBindEmailSheet()
                .glassSheetStyle()
                .tint(AppTheme.brand(for: scheme))
        }
        .sheet(isPresented: $showChangePwdSheet) {
            CloudChangePasswordSheet()
                .glassSheetStyle()
                .tint(AppTheme.brand(for: scheme))
        }
    }
}

// MARK: - 品牌与门店二级页

private struct ProfileSubpageDestinationModifier: ViewModifier {
    @EnvironmentObject private var store: ShopStore
    let target: ProfileSettingsPage

    func body(content: Content) -> some View {
        content.navigationDestination(for: ProfileSettingsPage.self) { page in
            if page == target {
                switch page {
                case .loginSecurity:
                    LoginSecuritySettingsPage()
                        .environmentObject(store)
                case .members:
                    MembersSettingsPage()
                        .environmentObject(store)
                default:
                    EmptyView()
                }
            }
        }
    }
}

struct BrandAndStoresSettingsPage: View {
    @EnvironmentObject private var store: ShopStore
    @Environment(\.colorScheme) private var scheme

    @State private var showCreateStoreSheet = false
    @State private var showDeletedStoresSheet = false
    @State private var showAuditLogsSheet = false
    @State private var showRenameBrandAlert = false
    @State private var renameBrandText = ""
    @State private var renameStoreTarget: CloudStoreInfo? = nil
    @State private var renameStoreText = ""
    @State private var deleteStoreTarget: CloudStoreInfo? = nil
    @State private var deleteStoreConfirmText = ""
    @State private var statusMsg: (ok: Bool, text: String)? = nil

    private var brandName: String {
        store.cloudBrand?.name ?? store.cloudConfig.brandName ?? ""
    }

    var body: some View {
        InsetSheetContainer(
            title: "品牌与门店",
            detents: [.medium, .large],
            initialDetent: .large,
            destinationModifier: ProfileSubpageDestinationModifier(target: .members)
        ) {
            if let statusMsg {
                Section {
                    Label(
                        statusMsg.text,
                        systemImage: statusMsg.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
                    )
                    .font(.subheadline)
                    .foregroundStyle(statusMsg.ok ? .green : .red)
                }
                .insetGroupedRow()
            }

            if !brandName.isEmpty {
                Section {
                    if store.isCloudBrandOwner {
                        Button {
                            renameBrandText = brandName
                            showRenameBrandAlert = true
                        } label: {
                            HStack {
                                Text("所属品牌")
                                    .foregroundStyle(.primary)
                                Spacer()
                                Text(brandName)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                Image(systemName: "chevron.right")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("修改品牌名称，当前\(brandName)")
                    } else {
                        LabeledContent("所属品牌") {
                            Text(brandName)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .insetGroupedRow()
            }

            Section {
                ForEach(store.sortedCloudStores) { s in
                    let isCurrent = s.storeId == store.cloudStore?.storeId
                    let isPrimary = store.isPrimaryCloudStore(s.storeId)
                    HStack(spacing: 12) {
                        Button {
                            guard !isCurrent, s.isActive, !s.isDeleted else { return }
                            Task {
                                let r = await store.cloudSwitchStore(storeId: s.storeId)
                                if r.ok {
                                    store.state.account.storeName = store.cloudStore?.name ?? store.state.account.storeName
                                }
                                statusMsg = (r.ok, r.message)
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
                                        if isPrimary {
                                            Text("主")
                                                .font(.caption2.weight(.bold))
                                                .foregroundStyle(.orange)
                                                .padding(.horizontal, 5)
                                                .padding(.vertical, 1.5)
                                                .background(Color.orange.opacity(0.16), in: Capsule())
                                        }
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
                                if store.isCloudBrandOwner && !isPrimary {
                                    Button(role: s.isActive ? .destructive : nil) {
                                        let nextStatus = s.isActive ? "archived" : "active"
                                        Task {
                                            let r = await store.cloudUpdateStoreStatus(storeId: s.storeId, status: nextStatus)
                                            store.state.account.storeName = store.cloudStore?.name ?? store.state.account.storeName
                                            statusMsg = (r.ok, r.message)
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
                                    .contentShape(Circle())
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
            } footer: {
                Text("「主」门店为总账号默认门店（不可停用或删除），其余门店共享总部数据；点击门店可切换当前门店。\(store.brandDataEditNotice)")
            }
            .insetGroupedRow()

            if store.hasCloudPermission("memberManage") || store.isCloudBrandOwner {
                Section {
                    if store.hasCloudPermission("memberManage") {
                        ProfileSettingsLink(
                            page: .members,
                            icon: "person.2",
                            color: .orange,
                            title: "成员与角色"
                        ) {
                            Text(store.currentCloudStoreName)
                                .font(.subheadline)
                                .lineLimit(1)
                        }
                    }
                    if store.isCloudBrandOwner {
                        Button {
                            showDeletedStoresSheet = true
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "arrow.uturn.backward.circle")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(.teal)
                                    .frame(width: 28, height: 28)
                                    .background(Color.teal.opacity(0.14), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                Text("已删除门店（恢复）")
                                    .foregroundStyle(.primary)
                                Spacer()
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        Button {
                            showAuditLogsSheet = true
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "list.clipboard")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(.gray)
                                    .frame(width: 28, height: 28)
                                    .background(Color.gray.opacity(0.14), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                Text("审计日志")
                                    .foregroundStyle(.primary)
                                Spacer()
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .insetGroupedRow()
            }
        }
        .onAppear {
            if store.isCloudSignedIn {
                Task { _ = await store.cloudListMyStores() }
            }
        }
        .sheet(isPresented: $showCreateStoreSheet) {
            CloudCreateStoreSheet {
                store.state.account.storeName = store.cloudStore?.name ?? store.state.account.storeName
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
                Task {
                    let r = await store.cloudRenameBrand(name: name)
                    statusMsg = (r.ok, r.message)
                }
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
                        store.state.account.storeName = store.cloudStore?.name ?? name
                    }
                    statusMsg = (r.ok, r.message)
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
                    statusMsg = (r.ok, r.message)
                    if r.ok {
                        store.state.account.storeName = store.cloudStore?.name ?? store.state.account.storeName
                    }
                }
            }
        } message: {
            Text("软删除「\(deleteStoreTarget?.name ?? "")」后可在「已删除门店」中恢复。请输入完整门店名称确认。")
        }
    }
}

// MARK: - 成员与角色三级页（按当前门店作用域管理）

struct MembersSettingsPage: View {
    @EnvironmentObject private var store: ShopStore
    @Environment(\.colorScheme) private var scheme

    @State private var members: [CloudMember] = []
    @State private var memberStatusMsg: (ok: Bool, text: String)? = nil
    @State private var showCreateMemberSheet = false
    @State private var showAddMembershipSheet = false
    @State private var showTransferOwnerSheet = false
    @State private var permEditMember: CloudMember? = nil
    @State private var resetPwdMember: CloudMember? = nil
    @State private var resetPwdText = ""
    @State private var removeMemberTarget: CloudMember? = nil
    @State private var disableAccountTarget: CloudMember? = nil

    private var hasCustomBg: Bool {
        !store.state.settings.customBg.isEmpty
    }

    var body: some View {
        ProfileSettingsPageForm(hasCustomBg: hasCustomBg, hidesTabBar: true) {
            Section {
                if store.availableCloudStores.count > 1 {
                    Picker(selection: Binding(
                        get: { store.currentCloudStoreId },
                        set: { nextId in
                            guard nextId != store.currentCloudStoreId else { return }
                            Task {
                                let r = await store.cloudSwitchStore(storeId: nextId)
                                if r.ok {
                                    store.state.account.storeName = store.cloudStore?.name ?? store.state.account.storeName
                                    await refreshMembers()
                                } else {
                                    memberStatusMsg = (false, r.message)
                                }
                            }
                        }
                    )) {
                        ForEach(store.availableCloudStores) { s in
                            Text(s.name).tag(s.storeId)
                        }
                    } label: {
                        Label("当前门店", systemImage: "storefront")
                    }
                    .pickerStyle(.menu)
                } else {
                    LabeledContent("当前门店") {
                        Text(store.currentCloudStoreName)
                            .foregroundStyle(.secondary)
                    }
                }
            } footer: {
                Text("成员角色与权限按当前门店生效；总账号行对全品牌门店可见。")
            }
            .insetGroupedRow()

            if let memberStatusMsg {
                Section {
                    Label(
                        memberStatusMsg.text,
                        systemImage: memberStatusMsg.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
                    )
                    .font(.subheadline)
                    .foregroundStyle(memberStatusMsg.ok ? .green : .red)
                }
                .insetGroupedRow()
            }

            if let user = store.cloudUser {
                Section {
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
                                            .contentShape(Circle())
                                    }
                                    .buttonStyle(.borderless)
                                    .tint(.secondary)
                                    .accessibilityLabel("\(m.displayName) 更多操作")
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                } footer: {
                    Text("「在本店停用」只影响本店，「移出本店」解除本店关系，「停用账号」为全局停用。")
                }
                .insetGroupedRow()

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
                .insetGroupedRow()
            }
        }
        .navigationTitle("成员与角色")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    Task { await refreshMembers() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .frame(width: 28, height: 28)
                        .contentShape(Circle())
                }
                .accessibilityLabel("刷新成员列表")
            }
        }
        .onAppear {
            if store.isCloudSignedIn && store.hasCloudPermission("memberManage") {
                Task { await refreshMembers() }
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
        .sheet(isPresented: $showTransferOwnerSheet) {
            CloudTransferBrandOwnerSheet {
                Task { await refreshMembers() }
            }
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
}

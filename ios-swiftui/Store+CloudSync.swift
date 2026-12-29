import Foundation
import CryptoKit

// MARK: - CloudBase V2 门店云同步与多角色权限

struct CloudUserPrefs: Codable, Equatable {
    var themeMode: String?
    var accentColor: String?
    var customBgFileId: String?
    var customBgUrl: String?
}

struct CloudUser: Codable, Equatable, Identifiable {
    var id: String { userId }
    var userId: String
    var username: String
    var displayName: String
    var role: String // "owner" | "viewer"
    var active: Bool?
    var storeId: String?
    var email: String?
    var emailVerified: Bool?
    var phone: String?
    var avatar: String?
    var prefs: CloudUserPrefs?
    var aiConfig: AISettings?

    var isOwner: Bool { role == "owner" }
    var roleLabel: String { isOwner ? "店长" : "只读成员" }
}

struct CloudStoreInfo: Codable, Equatable {
    var storeId: String
    var name: String
    var dataVersion: Int
    var updatedAt: String?
    var updatedBy: String?
}

struct CloudMember: Codable, Equatable, Identifiable {
    var id: String { userId }
    var userId: String
    var username: String
    var displayName: String
    var role: String
    var active: Bool
    var createdAt: String?

    var isOwner: Bool { role == "owner" }
    var roleLabel: String { isOwner ? "店长" : "只读成员" }
}

struct CloudSyncConfig: Codable, Equatable {
    var apiUrl: String = "https://teaspace-prod-d0gb6l2x57ad15e75-1583681022.ap-shanghai.app.tcloudbase.com/api"
    var autoSync: Bool = true
    var lastSyncAt: String = ""
    var dataVersion: Int = 0
    var pendingPush: Bool? = nil
    var pendingAt: String? = nil
    var lastPushError: String? = nil
    var conflictVersion: Int? = nil
    var clientId: String? = nil
    var syncRev: Int? = nil
    var syncMode: String? = nil

    var hasPendingPush: Bool { pendingPush == true }
    var isIncrementalMode: Bool { syncMode == "incremental" }

    var trimmedApiUrl: String {
        var s = apiUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        while s.hasSuffix("/") { s.removeLast() }
        return s
    }
}

extension ShopStore {
    private static let cloudConfigKey = "teaspace_cloud_config_v1"
    private static let cloudTokenAccount = "cloud_session_token"
    static let lastCloudStoreIdKey = "teaspace_last_cloud_store_id_v1"
    private static let cloudUserCacheKey = "teaspace_cloud_user_cache_v1"
    private static let cloudStoreCacheKey = "teaspace_cloud_store_cache_v1"

    var isCloudSignedIn: Bool {
        guard let token = KeychainHelper.read(account: Self.cloudTokenAccount), !token.isEmpty else {
            return false
        }
        return cloudUser != nil
    }

    var isCloudOwner: Bool {
        cloudUser?.role == "owner"
    }

    var isCloudReadOnly: Bool {
        isCloudSignedIn && !isCloudOwner
    }

    func persistCloudSessionCache() {
        if let user = cloudUser, let data = try? JSONEncoder().encode(user) {
            defaults.set(data, forKey: Self.cloudUserCacheKey)
        } else {
            defaults.removeObject(forKey: Self.cloudUserCacheKey)
        }
        if let store = cloudStore, let data = try? JSONEncoder().encode(store) {
            defaults.set(data, forKey: Self.cloudStoreCacheKey)
        } else {
            defaults.removeObject(forKey: Self.cloudStoreCacheKey)
        }
    }

    func restoreCloudSessionCache() {
        if let data = defaults.data(forKey: Self.cloudUserCacheKey),
           let user = try? JSONDecoder().decode(CloudUser.self, from: data) {
            cloudUser = user
        }
        if let data = defaults.data(forKey: Self.cloudStoreCacheKey),
           let store = try? JSONDecoder().decode(CloudStoreInfo.self, from: data) {
            cloudStore = store
        }
    }

    private func persistCurrentCloudMeta() {
        let meta: [String: Any] = [
            "syncRev": cloudConfig.syncRev ?? 0,
            "dataVersion": cloudConfig.dataVersion,
            "lastSyncAt": cloudConfig.lastSyncAt,
            "pendingPush": cloudConfig.pendingPush ?? false,
            "pendingAt": cloudConfig.pendingAt ?? "",
            "lastPushError": cloudConfig.lastPushError ?? "",
            "conflictVersion": cloudConfig.conflictVersion ?? 0,
            "syncMode": cloudConfig.syncMode ?? ""
        ]
        if let data = try? JSONSerialization.data(withJSONObject: meta) {
            defaults.set(data, forKey: cloudSyncMetaKey())
        }
    }

    private func restoreCloudMeta(for sid: String) {
        var cfg = cloudConfig
        if let data = defaults.data(forKey: cloudSyncMetaKey(for: sid)),
           let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
            cfg.syncRev = (obj["syncRev"] as? Int) ?? 0
            cfg.dataVersion = (obj["dataVersion"] as? Int) ?? 0
            cfg.lastSyncAt = (obj["lastSyncAt"] as? String) ?? ""
            cfg.pendingPush = (obj["pendingPush"] as? Bool) ?? false
            cfg.pendingAt = (obj["pendingAt"] as? String) ?? ""
            cfg.lastPushError = (obj["lastPushError"] as? String) ?? ""
            cfg.conflictVersion = (obj["conflictVersion"] as? Int) ?? 0
            cfg.syncMode = (obj["syncMode"] as? String) ?? ""
        } else {
            cfg.syncRev = 0
            cfg.dataVersion = 0
            cfg.lastSyncAt = ""
            cfg.pendingPush = false
            cfg.pendingAt = ""
            cfg.lastPushError = ""
            cfg.conflictVersion = 0
            cfg.syncMode = ""
        }
        saveCloudConfig(cfg)
    }

    func switchToStoreSandbox(storeId: String, initializeEmpty: Bool) {
        let nextSid = Self.sanitizeStoreId(storeId)
        cloudAutoPushTask?.cancel()
        cloudAutoPushTask = nil
        userAiPushTask?.cancel()
        userAiPushTask = nil
        if activeStoreId != nextSid {
            persistCurrentCloudMeta()
            saveNow(triggerCloudPush: false)
        }
        activeStoreId = nextSid
        defaults.set(nextSid, forKey: Self.activeStoreIdKey)

        var nextState: ShopState
        if initializeEmpty {
            nextState = Self.emptyStoreState()
            Self.writeBgData(nil, storeId: nextSid)
            defaults.removeObject(forKey: aiChatStorageKey(for: nextSid))
            defaults.removeObject(forKey: cloudBaselineKey(for: nextSid))
            defaults.removeObject(forKey: cloudSyncMetaKey(for: nextSid))
        } else if var loaded = Self.loadStoredState(for: nextSid, allowLegacy: false) {
            if let secureKey = KeychainHelper.read(account: printerUKeyAccount(for: nextSid)), !secureKey.isEmpty {
                loaded.settings.printer.ukey = secureKey
            }
            if let aiKey = KeychainHelper.read(account: aiApiKeyAccount(for: nextSid)), !aiKey.isEmpty {
                loaded.settings.ai.apiKey = aiKey
            }
            if let fileData = Self.readBgData(storeId: nextSid), !fileData.isEmpty {
                loaded.settings.customBg = Self.bgFileSentinel
            } else {
                loaded.settings.customBg = ""
            }
            nextState = loaded
        } else {
            nextState = (nextSid == "guest") ? ShopState.defaultState : Self.emptyStoreState()
        }

        suppressCloudAutoPush = true
        isApplyingCloudPull = true
        lastSavedUKey = nextState.settings.printer.ukey
        lastSavedAIApiKey = nextState.settings.ai.apiKey
        lastSavedBg = nextState.settings.customBg
        AppTheme.customAccentHex = nextState.settings.accentColor
        state = nextState
        selectedSizes = [:]
        selectedPortions = [:]
        messages = loadAIMessages()
        aiLastRecipeId = nil
        refreshCustomBgImage(from: nextState.settings.customBg)
        restoreCloudMeta(for: nextSid)
        saveNow(triggerCloudPush: false)
        isApplyingCloudPull = false
        suppressCloudAutoPush = false
    }

    func enterOfflineGuestMode() {
        offlineGuestMode = true
        cloudOfflineBanner = "当前为离线查看模式（未登录云端）"
    }

    @discardableResult
    func guardCloudWritable(_ actionLabel: String = "修改门店数据") -> Bool {
        if isCloudReadOnly {
            showToast("当前为只读账号，仅店长可\(actionLabel)", isError: true)
            return false
        }
        return true
    }

    func loadCloudConfig() -> CloudSyncConfig {
        let defaultApiUrl = CloudSyncConfig().apiUrl
        guard let data = UserDefaults.standard.data(forKey: Self.cloudConfigKey),
              var decoded = try? JSONDecoder().decode(CloudSyncConfig.self, from: data) else {
            return CloudSyncConfig()
        }
        let trimmed = decoded.apiUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        decoded.apiUrl = trimmed.isEmpty ? defaultApiUrl : trimmed
        return decoded
    }

    func saveCloudConfig(_ cfg: CloudSyncConfig) {
        var clean = cfg
        let trimmed = cfg.trimmedApiUrl
        clean.apiUrl = trimmed.isEmpty ? CloudSyncConfig().trimmedApiUrl : trimmed
        cloudConfig = clean
        if let data = try? JSONEncoder().encode(clean) {
            UserDefaults.standard.set(data, forKey: Self.cloudConfigKey)
        }
    }

    private func cloudToken() -> String {
        KeychainHelper.read(account: Self.cloudTokenAccount) ?? ""
    }

    private func setCloudToken(_ token: String) {
        _ = KeychainHelper.save(token, account: Self.cloudTokenAccount)
    }

    func bootstrapCloudSession() {
        let cfg = loadCloudConfig()
        cloudConfig = cfg
        let token = cloudToken()
        guard !cfg.trimmedApiUrl.isEmpty, !token.isEmpty else { return }
        restoreCloudSessionCache()
        Task { @MainActor [weak self] in
            guard let self else { return }
            await self.flushPendingUserSyncFields()
            let meRes = await self.cloudRefreshSession()
            if meRes.ok {
                let hasConflict = (self.cloudConfig.conflictVersion ?? 0) > 0
                let hasBaseline = (self.cloudConfig.syncRev ?? 0) > 0
                if self.isCloudOwner && self.cloudConfig.hasPendingPush && !hasConflict && hasBaseline {
                    _ = await self.cloudIncrementalPush(silent: true)
                } else {
                    _ = await self.cloudIncrementalPull(silent: true)
                }
            }
        }
    }

    func handleAppDidBecomeActive() {
        guard isCloudSignedIn else { return }
        Task { @MainActor [weak self] in
            guard let self else { return }
            await self.flushPendingUserSyncFields()
            let hasConflict = (self.cloudConfig.conflictVersion ?? 0) > 0
            let hasBaseline = (self.cloudConfig.syncRev ?? 0) > 0
            if self.isCloudOwner && self.cloudConfig.hasPendingPush && !hasConflict && hasBaseline {
                let res = await self.cloudIncrementalPush(silent: true)
                if res.conflictCount > 0 {
                    self.showToast("检测到 \(res.conflictCount) 条云端并发冲突，请在「我的 → 门店云同步」处理", isError: true)
                }
            }
        }
    }

    func cloudPost(
        action: String,
        body: [String: Any] = [:],
        apiUrlOverride: String? = nil,
        requiresAuth: Bool = true
    ) async -> (ok: Bool, statusCode: Int, json: [String: Any], error: String) {
        let rawBase = (apiUrlOverride ?? cloudConfig.trimmedApiUrl).trimmingCharacters(in: .whitespacesAndNewlines)
        var base = rawBase
        while base.hasSuffix("/") { base.removeLast() }
        guard !base.isEmpty,
              let url = URL(string: base),
              let scheme = url.scheme?.lowercased(),
              scheme == "https" || (scheme == "http" && Self.isPrivateOrLocalHost(url.host ?? "")) else {
            return (false, 0, [:], "请先填写有效的 https:// 云函数 API 地址")
        }

        var payload = body
        payload["action"] = action
        let authToken = requiresAuth ? cloudToken() : ""
        if requiresAuth && !authToken.isEmpty && payload["token"] == nil {
            // 同时写入 JSON body，避免云网关剥离 Authorization 请求头导致返回「请先登录」
            payload["token"] = authToken
        }
        guard let httpBody = try? JSONSerialization.data(withJSONObject: payload) else {
            return (false, 0, [:], "请求参数序列化失败")
        }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 20
        req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        if requiresAuth && !authToken.isEmpty {
            req.setValue("Bearer \(authToken)", forHTTPHeaderField: "Authorization")
        }
        req.httpBody = httpBody

        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            let obj = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
            let ok = (obj["ok"] as? Bool) ?? (200...299).contains(code)
            if ok && (200...299).contains(code) {
                return (true, code, obj, "")
            }
            let errMsg = (obj["error"] as? String) ?? (obj["message"] as? String) ?? "请求失败（HTTP \(code)）"
            return (false, code, obj, errMsg)
        } catch {
            return (false, 0, [:], "网络请求失败：\(error.localizedDescription)")
        }
    }

    private func parseCloudUser(_ dict: [String: Any]?) -> CloudUser? {
        guard let dict,
              let userId = dict["userId"] as? String,
              let username = dict["username"] as? String,
              let role = dict["role"] as? String else { return nil }
        let displayName = (dict["displayName"] as? String) ?? username
        let active = dict["active"] as? Bool
        let storeId = dict["storeId"] as? String
        let email = dict["email"] as? String
        let emailVerified = dict["emailVerified"] as? Bool
        let phone = dict["phone"] as? String
        let avatar = dict["avatar"] as? String
        var prefs: CloudUserPrefs? = nil
        if let pDict = dict["prefs"] as? [String: Any] {
            prefs = CloudUserPrefs(
                themeMode: pDict["themeMode"] as? String,
                accentColor: pDict["accentColor"] as? String,
                customBgFileId: pDict["customBgFileId"] as? String,
                customBgUrl: pDict["customBgUrl"] as? String
            )
        }
        var aiConfig: AISettings? = nil
        if let aDict = dict["aiConfig"] as? [String: Any] {
            var cfg = AISettings()
            if let enabled = aDict["enabled"] as? Bool { cfg.enabled = enabled }
            if let provider = aDict["provider"] as? String, !provider.isEmpty { cfg.provider = provider }
            if let apiUrl = aDict["apiUrl"] as? String { cfg.apiUrl = apiUrl }
            if let apiKey = aDict["apiKey"] as? String { cfg.apiKey = apiKey }
            if let model = aDict["model"] as? String { cfg.model = model }
            aiConfig = cfg
        }
        return CloudUser(
            userId: userId,
            username: username,
            displayName: displayName,
            role: role,
            active: active,
            storeId: storeId,
            email: email,
            emailVerified: emailVerified,
            phone: phone,
            avatar: avatar,
            prefs: prefs,
            aiConfig: aiConfig
        )
    }

    private func parseCloudStore(_ dict: [String: Any]?) -> CloudStoreInfo? {
        guard let dict,
              let storeId = dict["storeId"] as? String,
              let name = dict["name"] as? String else { return nil }
        let dataVersion = (dict["dataVersion"] as? Int) ?? 0
        return CloudStoreInfo(
            storeId: storeId,
            name: name,
            dataVersion: dataVersion,
            updatedAt: dict["updatedAt"] as? String,
            updatedBy: dict["updatedBy"] as? String
        )
    }

    func cloudRegisterOwner(apiUrl: String, storeName: String, username: String, password: String, displayName: String) async -> (ok: Bool, message: String) {
        let cleanUrl = apiUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        let body: [String: Any] = [
            "storeName": storeName.trimmingCharacters(in: .whitespacesAndNewlines),
            "username": username.trimmingCharacters(in: .whitespacesAndNewlines),
            "password": password,
            "displayName": displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        ]
        cloudSyncBusy = true
        defer { cloudSyncBusy = false }
        let res = await cloudPost(action: "registerOwner", body: body, apiUrlOverride: cleanUrl, requiresAuth: false)
        guard res.ok else { return (false, res.error) }
        let nextUser = parseCloudUser(res.json["user"] as? [String: Any])
        let nextStore = parseCloudStore(res.json["store"] as? [String: Any])
        let targetSid = nextStore?.storeId ?? "guest"
        // 新门店使用全新空沙盒，且注册时不触发云端自动推送，保持云端 v0
        switchToStoreSandbox(storeId: targetSid, initializeEmpty: true)
        offlineGuestMode = false
        cloudOfflineBanner = nil
        if let token = res.json["token"] as? String, !token.isEmpty {
            setCloudToken(token)
        }
        cloudUser = nextUser
        cloudStore = nextStore
        persistCloudSessionCache()
        if let sid = nextStore?.storeId, !sid.isEmpty {
            defaults.set(sid, forKey: Self.lastCloudStoreIdKey)
        }
        var cfg = cloudConfig
        cfg.apiUrl = cleanUrl
        cfg.dataVersion = nextStore?.dataVersion ?? 0
        cfg.syncRev = 0
        cfg.pendingPush = false
        saveCloudConfig(cfg)
        if let store = nextStore {
            suppressCloudAutoPush = true
            state.account.storeName = store.name
            state.account.loggedIn = true
            state.account.userName = nextUser?.displayName ?? username
            state.account.role = nextUser?.roleLabel ?? "店长"
            saveNow(triggerCloudPush: false)
            suppressCloudAutoPush = false
        }
        showToast("已创建门店并登录店长账号")
        return (true, "创建成功")
    }

    private func applyCloudAuthSession(res: (ok: Bool, statusCode: Int, json: [String: Any], error: String), cleanUrl: String) async -> (ok: Bool, message: String) {
        let nextUser = parseCloudUser(res.json["user"] as? [String: Any])
        let nextStore = parseCloudStore(res.json["store"] as? [String: Any])
        if let nextId = nextStore?.storeId, !nextId.isEmpty, nextId != activeStoreId {
            switchToStoreSandbox(storeId: nextId, initializeEmpty: false)
        }
        offlineGuestMode = false
        cloudOfflineBanner = nil
        if let token = res.json["token"] as? String, !token.isEmpty {
            setCloudToken(token)
        }
        cloudUser = nextUser
        cloudStore = nextStore
        persistCloudSessionCache()
        if let sid = nextStore?.storeId, !sid.isEmpty {
            defaults.set(sid, forKey: Self.lastCloudStoreIdKey)
        }
        var cfg = cloudConfig
        cfg.apiUrl = cleanUrl
        cfg.dataVersion = nextStore?.dataVersion ?? 0
        saveCloudConfig(cfg)
        if let user = nextUser {
            suppressCloudAutoPush = true
            state.account.loggedIn = true
            state.account.userName = user.displayName
            state.account.role = user.roleLabel
            if let s = nextStore { state.account.storeName = s.name }
            saveNow(triggerCloudPush: false)
            suppressCloudAutoPush = false
            applySelfUserPayload(user)
        }
        let pullRes = await cloudIncrementalPull(silent: true)
        Task { [weak self] in
            _ = await self?.cloudPullUserAiMessages(silent: true)
        }
        if !pullRes.ok {
            showToast("登录成功（云端暂无数据或拉取跳过）")
        } else {
            showToast("登录成功并已同步门店数据")
        }
        return (true, "登录成功")
    }

    func cloudLogin(apiUrl: String, username: String, password: String) async -> (ok: Bool, message: String) {
        let cleanUrl = apiUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        let body: [String: Any] = [
            "username": username.trimmingCharacters(in: .whitespacesAndNewlines),
            "password": password
        ]
        cloudSyncBusy = true
        defer { cloudSyncBusy = false }
        let res = await cloudPost(action: "login", body: body, apiUrlOverride: cleanUrl, requiresAuth: false)
        guard res.ok else { return (false, res.error) }
        return await applyCloudAuthSession(res: res, cleanUrl: cleanUrl)
    }

    func cloudRefreshSession() async -> (ok: Bool, message: String) {
        let res = await cloudPost(action: "me")
        guard res.ok else {
            if res.statusCode == 401 || res.statusCode == 403 {
                setCloudToken("")
                cloudUser = nil
                cloudStore = nil
                persistCloudSessionCache()
                cloudOfflineBanner = nil
            } else {
                cloudOfflineBanner = "云端暂不可用，当前为离线缓存模式"
            }
            return (false, res.error)
        }
        cloudOfflineBanner = nil
        let refreshedUser = parseCloudUser(res.json["user"] as? [String: Any])
        cloudUser = refreshedUser
        cloudStore = parseCloudStore(res.json["store"] as? [String: Any])
        persistCloudSessionCache()
        if let sid = cloudStore?.storeId, !sid.isEmpty {
            defaults.set(sid, forKey: Self.lastCloudStoreIdKey)
        }
        if let ver = cloudStore?.dataVersion {
            var cfg = cloudConfig
            cfg.dataVersion = ver
            saveCloudConfig(cfg)
        }
        applySelfUserPayload(refreshedUser)
        Task { [weak self] in
            _ = await self?.cloudPullUserAiMessages(silent: true)
        }
        return (true, "ok")
    }

    func cloudLogout() async {
        _ = await cloudPost(action: "logout")
        setCloudToken("")
        cloudUser = nil
        cloudStore = nil
        persistCloudSessionCache()
        offlineGuestMode = false
        cloudOfflineBanner = nil
        cloudAutoPushTask?.cancel()
        cloudAutoPushTask = nil
        userAiPushTask?.cancel()
        userAiPushTask = nil
        switchToStoreSandbox(storeId: "guest", initializeEmpty: false)
        state.account.loggedIn = false
        saveNow()
        showToast("已退出登录")
    }

    func cloudChangePassword(oldPassword: String, newPassword: String) async -> (ok: Bool, message: String) {
        cloudSyncBusy = true
        defer { cloudSyncBusy = false }
        let res = await cloudPost(action: "changePassword", body: [
            "oldPassword": oldPassword,
            "newPassword": newPassword
        ])
        return (res.ok, res.ok ? "密码已修改" : res.error)
    }

    func cloudSendEmailCode(email: String, purpose: String, apiUrlOverride: String? = nil) async -> (ok: Bool, message: String) {
        let trimmedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        let body: [String: Any] = [
            "email": trimmedEmail,
            "purpose": purpose
        ]
        let cleanOverride = apiUrlOverride?.trimmingCharacters(in: .whitespacesAndNewlines)
        let res = await cloudPost(
            action: "sendEmailCode",
            body: body,
            apiUrlOverride: (cleanOverride?.isEmpty == false) ? cleanOverride : nil,
            requiresAuth: purpose == "bind"
        )
        let msg = (res.json["message"] as? String) ?? (res.ok ? "验证码已发送，请注意查收" : res.error)
        return (res.ok, msg)
    }

    func cloudBindEmail(email: String, code: String) async -> (ok: Bool, message: String) {
        cloudSyncBusy = true
        defer { cloudSyncBusy = false }
        let res = await cloudPost(action: "bindEmail", body: [
            "email": email.trimmingCharacters(in: .whitespacesAndNewlines),
            "code": code.trimmingCharacters(in: .whitespacesAndNewlines)
        ])
        guard res.ok else { return (false, res.error) }
        if let updated = parseCloudUser(res.json["user"] as? [String: Any]) {
            cloudUser = updated
            persistCloudSessionCache()
        }
        return (true, "邮箱已绑定")
    }

    func cloudResetPasswordByEmail(email: String, code: String, newPassword: String, apiUrlOverride: String? = nil) async -> (ok: Bool, message: String) {
        let body: [String: Any] = [
            "email": email.trimmingCharacters(in: .whitespacesAndNewlines),
            "code": code.trimmingCharacters(in: .whitespacesAndNewlines),
            "newPassword": newPassword
        ]
        let cleanOverride = apiUrlOverride?.trimmingCharacters(in: .whitespacesAndNewlines)
        let res = await cloudPost(
            action: "resetPasswordByEmail",
            body: body,
            apiUrlOverride: (cleanOverride?.isEmpty == false) ? cleanOverride : nil,
            requiresAuth: false
        )
        let msg = (res.json["message"] as? String) ?? (res.ok ? "密码已重置，请使用新密码登录" : res.error)
        return (res.ok, msg)
    }

    func cloudLoginByEmailCode(apiUrl: String, email: String, code: String) async -> (ok: Bool, message: String) {
        let cleanUrl = apiUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        let body: [String: Any] = [
            "email": email.trimmingCharacters(in: .whitespacesAndNewlines),
            "code": code.trimmingCharacters(in: .whitespacesAndNewlines)
        ]
        cloudSyncBusy = true
        defer { cloudSyncBusy = false }
        let res = await cloudPost(action: "loginByEmailCode", body: body, apiUrlOverride: cleanUrl, requiresAuth: false)
        guard res.ok else { return (false, res.error) }
        return await applyCloudAuthSession(res: res, cleanUrl: cleanUrl)
    }

    func cloudUpdateStoreName(_ name: String) async -> (ok: Bool, message: String) {
        guard isCloudOwner else { return (false, "仅店长可修改门店名称") }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let res = await cloudPost(action: "updateStoreName", body: ["name": trimmed])
        guard res.ok else { return (false, res.error) }
        if var s = cloudStore {
            s.name = trimmed
            cloudStore = s
        }
        state.account.storeName = trimmed
        saveNow()
        return (true, "门店名称已更新")
    }

    func cloudListMembers() async -> (ok: Bool, message: String, members: [CloudMember]) {
        guard isCloudOwner else { return (false, "仅店长可查看成员", []) }
        let res = await cloudPost(action: "listMembers")
        guard res.ok else { return (false, res.error, []) }
        let raw = (res.json["members"] as? [[String: Any]]) ?? []
        let members: [CloudMember] = raw.compactMap { item in
            guard let userId = item["userId"] as? String,
                  let username = item["username"] as? String else { return nil }
            return CloudMember(
                userId: userId,
                username: username,
                displayName: (item["displayName"] as? String) ?? username,
                role: (item["role"] as? String) ?? "viewer",
                active: (item["active"] as? Bool) ?? true,
                createdAt: item["createdAt"] as? String
            )
        }
        return (true, "ok", members)
    }

    func cloudCreateMember(username: String, password: String, displayName: String, role: String) async -> (ok: Bool, message: String) {
        guard isCloudOwner else { return (false, "仅店长可新增成员") }
        let res = await cloudPost(action: "createMember", body: [
            "username": username.trimmingCharacters(in: .whitespacesAndNewlines),
            "password": password,
            "displayName": displayName.trimmingCharacters(in: .whitespacesAndNewlines),
            "role": role
        ])
        return (res.ok, res.ok ? "已创建成员账号" : res.error)
    }

    func cloudUpdateMember(userId: String, displayName: String? = nil, role: String? = nil, active: Bool? = nil, password: String? = nil) async -> (ok: Bool, message: String) {
        guard isCloudOwner else { return (false, "仅店长可修改成员") }
        var body: [String: Any] = ["userId": userId]
        if let displayName { body["displayName"] = displayName }
        if let role { body["role"] = role }
        if let active { body["active"] = active }
        if let password, !password.isEmpty { body["password"] = password }
        let res = await cloudPost(action: "updateMember", body: body)
        return (res.ok, res.ok ? "已更新成员" : res.error)
    }

    private static let userScopedSettingKeys: Set<String> = ["themeMode", "accentColor", "customBg", "ai", "ambientAnim"]
    private static let syncedSettingKeys: Set<String> = [
        "expiryWarningMinutes", "expiryWarningDays",
        "recipeCategories", "inventoryCategories", "prepCategories",
        "ingredientSnippets", "stepSnippets", "printer"
    ]

    private func buildCloudPayload() -> [String: Any]? {
        guard let data = try? JSONEncoder().encode(state),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        let rawSettings = (obj["settings"] as? [String: Any]) ?? [:]
        let rawPrinter = (rawSettings["printer"] as? [String: Any]) ?? [:]
        // 与 Web buildCloudSyncPayload() 保持完全一致的字段白名单，避免跨端 canonicalJSON 差异触发假冲突
        let safePrinter = sanitizeSyncedPrinter(rawPrinter)
        var syncedSettings: [String: Any] = ["printer": safePrinter]
        for key in Self.syncedSettingKeys where key != "printer" {
            if let val = rawSettings[key] {
                syncedSettings[key] = val
            }
        }
        return [
            "recipes": (obj["recipes"] as? [[String: Any]]) ?? [],
            "inventory": (obj["inventory"] as? [[String: Any]]) ?? [],
            "batches": (obj["batches"] as? [[String: Any]]) ?? [],
            "sopDocs": (obj["sopDocs"] as? [[String: Any]]) ?? [],
            "stocktakeLogs": (obj["stocktakeLogs"] as? [[String: Any]]) ?? [],
            "settings": syncedSettings
        ]
    }

    @discardableResult
    private func applyCloudPayload(_ payload: [String: Any], storeName: String?, version: Int) -> Bool {
        guard JSONSerialization.isValidJSONObject(payload),
              let localData = try? JSONEncoder().encode(state),
              var mergedObj = try? JSONSerialization.jsonObject(with: localData) as? [String: Any] else {
            return false
        }
        for map in Self.cloudEntityMap {
            if let arr = payload[map.key] {
                mergedObj[map.key] = arr
            }
        }
        if let remoteSettings = payload["settings"] as? [String: Any] {
            var mergedSettings = (mergedObj["settings"] as? [String: Any]) ?? [:]
            for (k, v) in remoteSettings where Self.syncedSettingKeys.contains(k) && k != "printer" {
                mergedSettings[k] = v
            }
            if let remotePrinter = remoteSettings["printer"] as? [String: Any] {
                var mergedPrinter = (mergedSettings["printer"] as? [String: Any]) ?? [:]
                for pk in ["enabled", "region", "sn", "paperWidth", "paperHeight", "direction", "copies"] {
                    if let pv = remotePrinter[pk] {
                        mergedPrinter[pk] = pv
                    }
                }
                mergedSettings["printer"] = mergedPrinter
            }
            mergedObj["settings"] = mergedSettings
        }
        guard JSONSerialization.isValidJSONObject(mergedObj),
              let data = try? JSONSerialization.data(withJSONObject: mergedObj),
              var decoded = try? JSONDecoder().decode(ShopState.self, from: data) else {
            return false
        }
        // 保留本机私有敏感凭证与账号级个人偏好
        decoded.settings.printer.ukey = state.settings.printer.ukey
        decoded.settings.printer.user = state.settings.printer.user
        decoded.settings.printer.apiUrl = state.settings.printer.apiUrl
        decoded.settings.ai = state.settings.ai
        decoded.settings.themeMode = state.settings.themeMode
        decoded.settings.accentColor = state.settings.accentColor
        decoded.settings.customBg = state.settings.customBg
        decoded.settings.ambientAnim = state.settings.ambientAnim
        if let storeName, !storeName.isEmpty {
            decoded.account.storeName = storeName
        }
        isApplyingCloudPull = true
        state = decoded
        saveNow(triggerCloudPush: false)
        isApplyingCloudPull = false
        var cfg = cloudConfig
        cfg.dataVersion = version
        cfg.lastSyncAt = DateHelper.formatDateTime(Date())
        saveCloudConfig(cfg)
        return true
    }

    @discardableResult
    func cloudPullData(silent: Bool = false) async -> (ok: Bool, message: String) {
        guard isCloudSignedIn else { return (false, "请先登录门店云账号") }
        if !silent { cloudSyncBusy = true }
        defer { if !silent { cloudSyncBusy = false } }
        let res = await cloudPost(action: "pullData")
        guard res.ok else {
            if !silent { showToast("拉取失败：\(res.error)", isError: true) }
            return (false, res.error)
        }
        let ver = (res.json["dataVersion"] as? Int) ?? 0
        let sName = res.json["storeName"] as? String
        if let payload = res.json["payload"] as? [String: Any] {
            let applied = applyCloudPayload(payload, storeName: sName, version: ver)
            guard applied else {
                // 解码失败：不推进版本和同步标记，避免 UI 误报"已同步"
                if !silent { showToast("云端数据格式异常，未完成同步", isError: true) }
                return (false, "云端数据格式异常")
            }
            var cleanCfg = cloudConfig
            cleanCfg.pendingPush = false
            cleanCfg.pendingAt = ""
            cleanCfg.lastPushError = ""
            cleanCfg.conflictVersion = 0
            saveCloudConfig(cleanCfg)
            cloudOfflineBanner = nil
            if !silent { showToast("已同步云端数据（v\(ver)）") }
            return (true, "已同步云端数据（v\(ver)）")
        }
        var cfg = cloudConfig
        cfg.dataVersion = ver
        cfg.lastSyncAt = DateHelper.formatDateTime(Date())
        saveCloudConfig(cfg)
        if !silent { showToast("云端暂无快照数据，请由店长先推送") }
        return (false, "云端暂无快照数据")
    }

    @discardableResult
    func cloudPushData(force: Bool = false) async -> (ok: Bool, conflict: Bool, currentVersion: Int?, message: String) {
        guard isCloudSignedIn else { return (false, false, nil, "请先登录门店云账号") }
        guard isCloudOwner else { return (false, false, nil, "当前为只读账号，仅店长可推送数据") }
        guard let payload = buildCloudPayload() else {
            return (false, false, nil, "序列化门店数据失败")
        }
        cloudSyncBusy = true
        defer { cloudSyncBusy = false }
        var body: [String: Any] = ["payload": payload]
        if !force {
            body["expectedVersion"] = cloudConfig.dataVersion
        }
        let res = await cloudPost(action: "pushData", body: body)
        if !res.ok {
            let code = (res.json["code"] as? String) ?? ""
            if res.statusCode == 409 || code == "VERSION_CONFLICT" {
                let curVer = res.json["currentVersion"] as? Int
                var cfg = cloudConfig
                cfg.pendingPush = true
                cfg.pendingAt = cfg.pendingAt?.isEmpty == false ? cfg.pendingAt : DateHelper.formatDateTime(Date())
                cfg.lastPushError = res.error
                cfg.conflictVersion = curVer ?? 0
                saveCloudConfig(cfg)
                return (false, true, curVer, res.error)
            }
            if res.statusCode != 401 && res.statusCode != 403 {
                var cfg = cloudConfig
                cfg.pendingPush = true
                cfg.pendingAt = cfg.pendingAt?.isEmpty == false ? cfg.pendingAt : DateHelper.formatDateTime(Date())
                cfg.lastPushError = res.error
                saveCloudConfig(cfg)
                cloudOfflineBanner = "云端暂不可用，本地改动已暂存待同步"
            }
            showToast("推送失败：\(res.error)", isError: true)
            return (false, false, nil, res.error)
        }
        let nextVer = (res.json["dataVersion"] as? Int) ?? (cloudConfig.dataVersion + 1)
        var cfg = cloudConfig
        cfg.dataVersion = nextVer
        cfg.lastSyncAt = DateHelper.formatDateTime(Date())
        cfg.pendingPush = false
        cfg.pendingAt = ""
        cfg.lastPushError = ""
        cfg.conflictVersion = 0
        saveCloudConfig(cfg)
        cloudOfflineBanner = nil
        if var s = cloudStore {
            s.dataVersion = nextVer
            cloudStore = s
        }
        showToast("已推送到云端（v\(nextVer)）")
        return (true, false, nextVer, "已推送到云端（v\(nextVer)）")
    }

    // MARK: - 第三阶段：按条目增量同步（自动兼容旧版快照云函数）

    private static let cloudEntityMap: [(key: String, entityType: String)] = [
        ("recipes", "recipe"),
        ("inventory", "inventory"),
        ("batches", "batch"),
        ("sopDocs", "sopDoc"),
        ("stocktakeLogs", "stocktakeLog")
    ]

    private func getCloudClientId() -> String {
        if let existing = cloudConfig.clientId, !existing.isEmpty {
            return existing
        }
        let generated = "ios_\(UUID().uuidString.prefix(12).lowercased())"
        var cfg = cloudConfig
        cfg.clientId = generated
        saveCloudConfig(cfg)
        return generated
    }

    private func loadCloudBaseline() -> (payload: [String: Any]?, itemRevs: [String: Int]) {
        guard let data = defaults.data(forKey: cloudBaselineKey()),
              let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return (nil, [:])
        }
        let payload = obj["payload"] as? [String: Any]
        let revs = (obj["itemRevs"] as? [String: Int]) ?? [:]
        return (payload, revs)
    }

    private func saveCloudBaseline(payload: [String: Any], itemRevs: [String: Int]) {
        let wrapped: [String: Any] = ["payload": payload, "itemRevs": itemRevs]
        guard JSONSerialization.isValidJSONObject(wrapped),
              let data = try? JSONSerialization.data(withJSONObject: wrapped) else { return }
        defaults.set(data, forKey: cloudBaselineKey())
    }

    private func canonicalJSON(_ obj: Any?) -> String {
        guard let obj, JSONSerialization.isValidJSONObject(obj),
              let data = try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys]),
              let str = String(data: data, encoding: .utf8) else {
            return ""
        }
        return str
    }

    private func isUnknownActionError(_ error: String) -> Bool {
        error.contains("未知的 action")
    }

    private func computeIncrementalChanges(baseline: [String: Any]?, current: [String: Any], itemRevs: [String: Int]) -> [[String: Any]] {
        var changes: [[String: Any]] = []
        let base = baseline ?? [:]

        for map in Self.cloudEntityMap {
            let prevArr = (base[map.key] as? [[String: Any]]) ?? []
            let curArr = (current[map.key] as? [[String: Any]]) ?? []
            var prevById: [String: [String: Any]] = [:]
            var curById: [String: [String: Any]] = [:]
            for item in prevArr {
                if let id = item["id"] as? String, !id.isEmpty { prevById[id] = item }
            }
            for item in curArr {
                if let id = item["id"] as? String, !id.isEmpty { curById[id] = item }
            }

            for (itemId, item) in curById {
                let prevItem = prevById[itemId]
                if prevItem == nil || canonicalJSON(prevItem) != canonicalJSON(item) {
                    var ch: [String: Any] = [
                        "entityType": map.entityType,
                        "itemId": itemId,
                        "data": item,
                        "deleted": false
                    ]
                    if let baseRev = itemRevs["\(map.entityType):\(itemId)"] {
                        ch["baseRev"] = baseRev
                    }
                    changes.append(ch)
                }
            }

            for itemId in prevById.keys where curById[itemId] == nil {
                var ch: [String: Any] = [
                    "entityType": map.entityType,
                    "itemId": itemId,
                    "deleted": true
                ]
                if let baseRev = itemRevs["\(map.entityType):\(itemId)"] {
                    ch["baseRev"] = baseRev
                }
                changes.append(ch)
            }
        }

        if let curSettings = current["settings"] as? [String: Any] {
            let prevSettings = base["settings"] as? [String: Any]
            if prevSettings == nil || canonicalJSON(prevSettings) != canonicalJSON(curSettings) {
                var ch: [String: Any] = [
                    "entityType": "settings",
                    "itemId": "store_settings",
                    "data": curSettings,
                    "deleted": false
                ]
                if let baseRev = itemRevs["settings:store_settings"] {
                    ch["baseRev"] = baseRev
                }
                changes.append(ch)
            }
        }
        return changes
    }

    private static let syncPushBatchSize = 500

    private func intValue(_ value: Any?, default defaultValue: Int) -> Int {
        if let i = value as? Int { return i }
        if let d = value as? Double { return Int(d) }
        return defaultValue
    }

    private func sanitizeSyncedPrinter(_ rawPrinter: [String: Any]) -> [String: Any] {
        let enabled: Bool = (rawPrinter["enabled"] as? Bool) ?? false
        let regionRaw: String = (rawPrinter["region"] as? String) ?? "cn"
        let region: String = (regionRaw == "intl") ? "intl" : "cn"
        let snRaw: String = (rawPrinter["sn"] as? String) ?? ""
        let sn: String = snRaw.trimmingCharacters(in: .whitespacesAndNewlines)
        let paperWidth: Int = intValue(rawPrinter["paperWidth"], default: 40)
        let paperHeight: Int = intValue(rawPrinter["paperHeight"], default: 30)
        let direction: Int = (intValue(rawPrinter["direction"], default: 1) == 0) ? 0 : 1
        let copies: Int = intValue(rawPrinter["copies"], default: 1)
        return [
            "enabled": enabled,
            "region": region,
            "sn": sn,
            "paperWidth": paperWidth,
            "paperHeight": paperHeight,
            "direction": direction,
            "copies": copies
        ]
    }

    private func sanitizeSyncedSettings(_ raw: [String: Any]) -> [String: Any] {
        var clean: [String: Any] = [:]
        for (k, v) in raw where Self.syncedSettingKeys.contains(k) {
            if k == "printer", let rawPrinter = v as? [String: Any] {
                clean["printer"] = sanitizeSyncedPrinter(rawPrinter)
            } else {
                clean[k] = v
            }
        }
        return clean
    }

    private func applyItemToBaselinePayload(
        _ baselinePayload: inout [String: Any],
        entityType: String,
        itemId: String,
        deleted: Bool,
        data: [String: Any]?
    ) {
        if entityType == "settings" {
            if !deleted, let data {
                var mergedSettings = (baselinePayload["settings"] as? [String: Any]) ?? [:]
                let clean = sanitizeSyncedSettings(data)
                for (k, v) in clean {
                    mergedSettings[k] = v
                }
                baselinePayload["settings"] = mergedSettings
            }
            return
        }
        guard let map = Self.cloudEntityMap.first(where: { $0.entityType == entityType }) else { return }
        var arr = (baselinePayload[map.key] as? [[String: Any]]) ?? []
        let idx = arr.firstIndex { ($0["id"] as? String) == itemId }
        if deleted {
            if let idx { arr.remove(at: idx) }
        } else if let data {
            if let idx { arr[idx] = data } else { arr.insert(data, at: 0) }
        }
        baselinePayload[map.key] = arr
    }

    private func emptyBaselinePayload() -> [String: Any] {
        var empty: [String: Any] = [:]
        for map in Self.cloudEntityMap { empty[map.key] = [[String: Any]]() }
        empty["settings"] = [String: Any]()
        return empty
    }

    private func applyIncrementalItems(
        _ items: [[String: Any]],
        itemRevs: [String: Int],
        baselinePayload: [String: Any],
        dirtyKeys: Set<String>
    ) -> (changed: Bool, itemRevs: [String: Int], baselinePayload: [String: Any], skippedDirtyCount: Int) {
        guard !items.isEmpty else { return (false, itemRevs, baselinePayload, 0) }
        var nextRevs = itemRevs
        var nextBaseline = baselinePayload
        var changed = false
        var skippedDirtyCount = 0
        guard var draft = buildCloudPayload() else { return (false, itemRevs, baselinePayload, 0) }
        var typeToKey: [String: String] = [:]
        for map in Self.cloudEntityMap { typeToKey[map.entityType] = map.key }

        for row in items {
            guard let entityType = row["entityType"] as? String,
                  let itemId = row["itemId"] as? String,
                  !entityType.isEmpty, !itemId.isEmpty else { continue }
            let revKey = "\(entityType):\(itemId)"
            if dirtyKeys.contains(revKey) {
                skippedDirtyCount += 1
                continue
            }
            let deleted = (row["deleted"] as? Bool) ?? false
            let rev = (row["rev"] as? Int) ?? 0
            nextRevs[revKey] = rev
            let data = row["data"] as? [String: Any]
            applyItemToBaselinePayload(&nextBaseline, entityType: entityType, itemId: itemId, deleted: deleted, data: data)

            if entityType == "settings", !deleted, let data {
                var mergedSettings = (draft["settings"] as? [String: Any]) ?? [:]
                let clean = sanitizeSyncedSettings(data)
                for (k, v) in clean {
                    mergedSettings[k] = v
                }
                draft["settings"] = mergedSettings
                changed = true
                continue
            }
            guard let key = typeToKey[entityType] else { continue }
            var arr = (draft[key] as? [[String: Any]]) ?? []
            let idx = arr.firstIndex { ($0["id"] as? String) == itemId }
            if deleted {
                if let idx { arr.remove(at: idx); changed = true }
            } else if let data {
                if let idx { arr[idx] = data } else { arr.insert(data, at: 0) }
                changed = true
            }
            draft[key] = arr
        }

        if changed {
            applyCloudPayload(draft, storeName: cloudStore?.name, version: cloudConfig.dataVersion)
        }
        return (changed, nextRevs, nextBaseline, skippedDirtyCount)
    }

    @discardableResult
    func cloudIncrementalPull(silent: Bool = false, preferRemote: Bool = false) async -> (ok: Bool, mode: String, message: String) {
        guard isCloudSignedIn else { return (false, "snapshot", "请先登录门店云账号") }
        if !silent { cloudSyncBusy = true }
        defer { if !silent { cloudSyncBusy = false } }

        var sinceRev = preferRemote ? 0 : (cloudConfig.syncRev ?? 0)
        var sinceEntityType = ""
        var sinceItemId = ""
        var currentRev = sinceRev
        var hasMore = true
        var guardPages = 0
        let baseline = loadCloudBaseline()
        var itemRevs = preferRemote ? [:] : baseline.itemRevs
        var nextBaseline = preferRemote ? emptyBaselinePayload() : (baseline.payload ?? emptyBaselinePayload())
        var dirtyKeys = Set<String>()
        if !preferRemote && isCloudOwner && cloudConfig.hasPendingPush, let currentPayload = buildCloudPayload() {
            let localChanges = computeIncrementalChanges(baseline: baseline.payload, current: currentPayload, itemRevs: baseline.itemRevs)
            for ch in localChanges {
                if let et = ch["entityType"] as? String, let id = ch["itemId"] as? String {
                    dirtyKeys.insert("\(et):\(id)")
                }
            }
        }
        var totalItems = 0
        var totalSkippedDirty = 0

        while hasMore && guardPages < 20 {
            guardPages += 1
            var body: [String: Any] = ["sinceRev": sinceRev, "limit": Self.syncPushBatchSize]
            if !sinceItemId.isEmpty {
                body["sinceEntityType"] = sinceEntityType
                body["sinceItemId"] = sinceItemId
            }
            let res = await cloudPost(action: "syncPull", body: body)
            guard res.ok else {
                if isUnknownActionError(res.error) {
                    var cfg = cloudConfig
                    cfg.syncMode = "snapshot"
                    saveCloudConfig(cfg)
                    let fallback = await cloudPullData(silent: silent)
                    return (fallback.ok, "snapshot", fallback.message)
                }
                if !silent { showToast("增量拉取失败：\(res.error)", isError: true) }
                return (false, "incremental", res.error)
            }
            let items = (res.json["items"] as? [[String: Any]]) ?? []
            totalItems += items.count
            if !items.isEmpty {
                let applied = applyIncrementalItems(
                    items,
                    itemRevs: itemRevs,
                    baselinePayload: nextBaseline,
                    dirtyKeys: dirtyKeys
                )
                itemRevs = applied.itemRevs
                nextBaseline = applied.baselinePayload
                totalSkippedDirty += applied.skippedDirtyCount
            }
            currentRev = max(currentRev, (res.json["currentRev"] as? Int) ?? 0)
            let nextSince = (res.json["nextSinceRev"] as? Int) ?? sinceRev
            let nextEntityType = (res.json["nextSinceEntityType"] as? String) ?? sinceEntityType
            let nextItemId = (res.json["nextSinceItemId"] as? String) ?? sinceItemId
            let cursorAdvanced = nextSince > sinceRev || (nextSince == sinceRev && (!nextItemId.isEmpty && (nextItemId != sinceItemId || nextEntityType != sinceEntityType)))
            hasMore = ((res.json["hasMore"] as? Bool) ?? false) && cursorAdvanced
            sinceRev = nextSince
            sinceEntityType = nextEntityType
            sinceItemId = nextItemId
        }

        if hasMore {
            if !silent {
                showToast("云端数据量较大，本次拉取未完成（已同步至 v\(currentRev)），请再次拉取", isError: true)
            }
            return (false, "incremental", "拉取未完成，请重试")
        }
        if preferRemote {
            applyCloudPayload(nextBaseline, storeName: cloudStore?.name, version: currentRev)
        }
        saveCloudBaseline(payload: nextBaseline, itemRevs: itemRevs)
        let keepPending = !dirtyKeys.isEmpty
        var cfg = cloudConfig
        cfg.syncMode = "incremental"
        cfg.syncRev = currentRev
        cfg.dataVersion = currentRev
        cfg.lastSyncAt = DateHelper.formatDateTime(Date())
        cfg.pendingPush = keepPending
        if !keepPending {
            cfg.pendingAt = ""
            cfg.lastPushError = ""
            cfg.conflictVersion = 0
        }
        saveCloudConfig(cfg)
        cloudOfflineBanner = nil
        if !silent {
            if preferRemote {
                showToast("已采用云端数据（v\(currentRev)）")
            } else if totalSkippedDirty > 0 {
                showToast("已拉取云端更新，保留 \(totalSkippedDirty) 条本地待推送修改")
            } else {
                showToast(totalItems > 0 ? "已增量同步 \(totalItems) 条数据（v\(currentRev)）" : "已是最新状态（v\(currentRev)）")
            }
        }
        return (true, "incremental", "已增量同步（v\(currentRev)）")
    }

    @discardableResult
    func cloudIncrementalPush(silent: Bool = false, force: Bool = false) async -> (ok: Bool, mode: String, appliedCount: Int, conflictCount: Int, message: String) {
        guard isCloudSignedIn else { return (false, "snapshot", 0, 0, "请先登录门店云账号") }
        guard isCloudOwner else { return (false, "snapshot", 0, 0, "当前为只读账号，仅店长可推送数据") }
        guard let currentPayload = buildCloudPayload() else {
            return (false, "incremental", 0, 0, "序列化门店数据失败")
        }

        let baseline = loadCloudBaseline()
        var changes = computeIncrementalChanges(baseline: baseline.payload, current: currentPayload, itemRevs: baseline.itemRevs)
        if force {
            changes = changes.map { ch in
                var copy = ch
                copy.removeValue(forKey: "baseRev")
                copy["force"] = true
                return copy
            }
        }
        if changes.isEmpty {
            var cfg = cloudConfig
            cfg.pendingPush = false
            cfg.pendingAt = ""
            cfg.lastPushError = ""
            cfg.conflictVersion = 0
            saveCloudConfig(cfg)
            cloudOfflineBanner = nil
            return (true, "incremental", 0, 0, "无本地变更")
        }

        if !silent { cloudSyncBusy = true }
        defer { if !silent { cloudSyncBusy = false } }

        var nextRevs = baseline.itemRevs
        var nextBaseline = baseline.payload ?? emptyBaselinePayload()
        var currentRev = cloudConfig.syncRev ?? 0
        var totalApplied = 0
        var totalConflicts = 0
        let clientId = getCloudClientId()

        var offset = 0
        while offset < changes.count {
            let end = min(offset + Self.syncPushBatchSize, changes.count)
            let batch = Array(changes[offset..<end])
            var batchByKey: [String: [String: Any]] = [:]
            for ch in batch {
                if let et = ch["entityType"] as? String, let id = ch["itemId"] as? String {
                    batchByKey["\(et):\(id)"] = ch
                }
            }

            let res = await cloudPost(action: "syncPush", body: [
                "clientId": clientId,
                "changes": batch
            ])
            guard res.ok else {
                if offset == 0 && isUnknownActionError(res.error) {
                    var cfg = cloudConfig
                    cfg.syncMode = "snapshot"
                    saveCloudConfig(cfg)
                    let fallback = await cloudPushData(force: false)
                    return (fallback.ok, "snapshot", fallback.ok ? changes.count : 0, fallback.conflict ? 1 : 0, fallback.message)
                }
                if totalApplied > 0 {
                    saveCloudBaseline(payload: nextBaseline, itemRevs: nextRevs)
                }
                if res.statusCode != 401 && res.statusCode != 403 {
                    var cfg = cloudConfig
                    cfg.syncMode = "incremental"
                    cfg.syncRev = currentRev
                    cfg.dataVersion = currentRev
                    cfg.pendingPush = true
                    cfg.pendingAt = cfg.pendingAt?.isEmpty == false ? cfg.pendingAt : DateHelper.formatDateTime(Date())
                    cfg.lastPushError = res.error
                    saveCloudConfig(cfg)
                    cloudOfflineBanner = "云端暂不可用，本地改动已暂存待同步"
                }
                if !silent { showToast("增量推送失败：\(res.error)", isError: true) }
                return (false, "incremental", totalApplied, totalConflicts, res.error)
            }

            let appliedList = (res.json["applied"] as? [[String: Any]]) ?? []
            for a in appliedList {
                guard let et = a["entityType"] as? String,
                      let id = a["itemId"] as? String else { continue }
                let revKey = "\(et):\(id)"
                if let rev = a["rev"] as? Int {
                    nextRevs[revKey] = rev
                }
                let deleted = (a["deleted"] as? Bool) ?? false
                let sentData = batchByKey[revKey]?["data"] as? [String: Any]
                applyItemToBaselinePayload(&nextBaseline, entityType: et, itemId: id, deleted: deleted, data: sentData)
            }
            let conflicts = (res.json["conflicts"] as? [[String: Any]]) ?? []
            totalApplied += appliedList.count
            totalConflicts += conflicts.count
            currentRev = max(currentRev, (res.json["currentRev"] as? Int) ?? 0)
            saveCloudBaseline(payload: nextBaseline, itemRevs: nextRevs)
            offset = end
        }

        var cfg = cloudConfig
        cfg.syncMode = "incremental"
        cfg.syncRev = currentRev
        cfg.dataVersion = currentRev
        cfg.lastSyncAt = DateHelper.formatDateTime(Date())
        cfg.pendingPush = totalConflicts > 0
        cfg.pendingAt = totalConflicts == 0 ? "" : (cfg.pendingAt ?? DateHelper.formatDateTime(Date()))
        cfg.lastPushError = totalConflicts == 0 ? "" : "\(totalConflicts) 条记录存在并发冲突"
        cfg.conflictVersion = totalConflicts == 0 ? 0 : currentRev
        saveCloudConfig(cfg)
        if totalConflicts == 0 { cloudOfflineBanner = nil }
        if !silent {
            if totalConflicts > 0 {
                showToast("已推送 \(totalApplied) 条，\(totalConflicts) 条存在并发冲突", isError: true)
            } else {
                showToast("已增量推送 \(totalApplied) 条变更（v\(currentRev)）")
            }
        }
        return (true, "incremental", totalApplied, totalConflicts, "已增量推送（v\(currentRev)）")
    }

    func scheduleCloudAutoPush() {
        guard !isBootstrapping, !isApplyingCloudPull, !suppressCloudAutoPush, isCloudSignedIn, isCloudOwner else {
            return
        }
        // 店长本地改动立即标记待同步，避免离线修改后冷启动被云端覆盖
        var cfg = cloudConfig
        cfg.pendingPush = true
        cfg.pendingAt = DateHelper.formatDateTime(Date())
        saveCloudConfig(cfg)
        guard cloudConfig.autoSync else { return }
        cloudAutoPushTask?.cancel()
        cloudAutoPushTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard let self, !Task.isCancelled else { return }
            _ = await self.cloudIncrementalPush(silent: true)
        }
    }

    // MARK: - 账号级云同步（个人资料、头像、背景图、外观偏好、AI 配置与聊天记录）

    private func pendingUserSyncKey(for userId: String) -> String {
        "teaspace_pending_user_sync_\(Self.sanitizeStoreId(userId))"
    }

    func pendingUserSyncFields(for userId: String? = nil) -> Set<String> {
        guard let uid = userId ?? cloudUser?.userId, !uid.isEmpty else { return [] }
        let list = defaults.stringArray(forKey: pendingUserSyncKey(for: uid)) ?? []
        return Set(list)
    }

    func markUserSyncPending(_ field: String, userId: String? = nil) {
        guard let uid = userId ?? cloudUser?.userId, !uid.isEmpty else { return }
        userSyncSeq[field] = (userSyncSeq[field] ?? 0) + 1
        var set = pendingUserSyncFields(for: uid)
        set.insert(field)
        defaults.set(Array(set), forKey: pendingUserSyncKey(for: uid))
    }

    func clearUserSyncPending(_ field: String, userId: String? = nil, reqSeq: Int? = nil) {
        if let reqSeq, reqSeq != (userSyncSeq[field] ?? 0) { return }
        guard let uid = userId ?? cloudUser?.userId, !uid.isEmpty else { return }
        var set = pendingUserSyncFields(for: uid)
        if set.remove(field) != nil {
            if set.isEmpty {
                defaults.removeObject(forKey: pendingUserSyncKey(for: uid))
            } else {
                defaults.set(Array(set), forKey: pendingUserSyncKey(for: uid))
            }
        }
    }

    func isUserSyncPending(_ field: String, userId: String? = nil) -> Bool {
        pendingUserSyncFields(for: userId).contains(field)
    }

    /// Push-before-Pull：先补发本地尚未同步成功的账号级变更，避免被云端旧值覆盖
    func flushPendingUserSyncFields() async {
        guard isCloudSignedIn else { return }
        let pending = pendingUserSyncFields()
        guard !pending.isEmpty else { return }
        if pending.contains("customBg") {
            if state.settings.customBg.isEmpty {
                _ = await cloudUploadUserBg(dataUrl: "", clear: true)
            } else if let data = Self.readBgData(storeId: activeStoreId), !data.isEmpty {
                let dataUrl = "data:image/jpeg;base64,\(data.base64EncodedString())"
                _ = await cloudUploadUserBg(dataUrl: dataUrl, clear: false)
            }
        }
        if pending.contains("profile") || pending.contains("avatar") {
            _ = await cloudUpdateProfile(
                displayName: pending.contains("profile") ? state.account.userName : nil,
                phone: pending.contains("profile") ? state.account.phone : nil,
                avatar: pending.contains("avatar") ? state.account.avatar : nil
            )
        }
        if pending.contains("themeMode") || pending.contains("accentColor") || pending.contains("aiConfig") {
            _ = await cloudUpdateUserPrefs(
                themeMode: pending.contains("themeMode") ? state.settings.themeMode : nil,
                accentColor: pending.contains("accentColor") ? state.settings.accentColor : nil,
                aiConfig: pending.contains("aiConfig") ? state.settings.ai : nil
            )
        }
        if pending.contains("aiMessages") {
            _ = await cloudPushUserAiMessages(silent: true)
        }
    }

    private func userBgFileIdKey(for userId: String) -> String {
        "teaspace_user_bg_fid_\(Self.sanitizeStoreId(userId))"
    }

    private func activeBgOwnerKey(for storeId: String) -> String {
        "teaspace_active_bg_owner_\(Self.sanitizeStoreId(storeId))"
    }

    private func getCachedUserBgFileId(userId: String) -> String {
        defaults.string(forKey: userBgFileIdKey(for: userId)) ?? ""
    }

    private func setCachedUserBgFileId(_ fileId: String, userId: String) {
        if fileId.isEmpty {
            defaults.removeObject(forKey: userBgFileIdKey(for: userId))
        } else {
            defaults.set(fileId, forKey: userBgFileIdKey(for: userId))
        }
    }

    private func downloadRemoteUserBg(urlString: String, fileId: String, userId: String) async {
        guard let url = URL(string: urlString),
              url.scheme?.lowercased() == "https" else { return }
        let startSeq = userSyncSeq["customBg"] ?? 0
        do {
            let (data, resp) = try await URLSession.shared.data(from: url)
            guard (userSyncSeq["customBg"] ?? 0) == startSeq,
                  !isUserSyncPending("customBg", userId: userId) else { return }
            let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
            guard (200...299).contains(status), !data.isEmpty else { return }
            let sid = activeStoreId
            Self.writeBgData(data, storeId: sid)
            setCachedUserBgFileId(fileId, userId: userId)
            defaults.set(userId, forKey: activeBgOwnerKey(for: sid))
            let prevSuppress = suppressCloudAutoPush
            let prevApplying = isApplyingCloudPull
            suppressCloudAutoPush = true
            isApplyingCloudPull = true
            state.settings.customBg = Self.bgFileSentinel
            refreshCustomBgImage(from: Self.bgFileSentinel)
            saveNow(triggerCloudPush: false)
            isApplyingCloudPull = prevApplying
            suppressCloudAutoPush = prevSuppress
        } catch {
            // 下载失败时保留本地已有缓存
        }
    }

    func applySelfUserPayload(_ user: CloudUser?) {
        guard let user else { return }
        let prevSuppress = suppressCloudAutoPush
        let prevApplying = isApplyingCloudPull
        suppressCloudAutoPush = true
        isApplyingCloudPull = true

        var changed = false
        let pending = pendingUserSyncFields(for: user.userId)
        if !pending.contains("profile") {
            if !user.displayName.isEmpty && state.account.userName != user.displayName {
                state.account.userName = user.displayName
                changed = true
            }
            if let phone = user.phone, state.account.phone != phone {
                state.account.phone = phone
                changed = true
            }
        }
        if !pending.contains("avatar"), let avatar = user.avatar, state.account.avatar != avatar {
            state.account.avatar = avatar
            changed = true
        }
        if let prefs = user.prefs {
            if !pending.contains("themeMode"), let mode = prefs.themeMode, !mode.isEmpty, state.settings.themeMode != mode {
                state.settings.themeMode = mode
                changed = true
            }
            if !pending.contains("accentColor"), let accent = prefs.accentColor, state.settings.accentColor != accent {
                state.settings.accentColor = accent
                AppTheme.customAccentHex = accent
                changed = true
            }
            if !pending.contains("customBg") {
                let remoteFid = (prefs.customBgFileId ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let remoteUrl = (prefs.customBgUrl ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let cachedFid = getCachedUserBgFileId(userId: user.userId)
                if !remoteFid.isEmpty {
                    let hasLocal = (Self.readBgData(storeId: activeStoreId)?.isEmpty == false)
                    let activeOwner = defaults.string(forKey: activeBgOwnerKey(for: activeStoreId)) ?? ""
                    if cachedFid != remoteFid || !hasLocal || activeOwner != user.userId {
                        if !remoteUrl.isEmpty {
                            Task { [weak self] in
                                await self?.downloadRemoteUserBg(urlString: remoteUrl, fileId: remoteFid, userId: user.userId)
                            }
                        }
                    } else if state.settings.customBg != Self.bgFileSentinel {
                        state.settings.customBg = Self.bgFileSentinel
                        refreshCustomBgImage(from: Self.bgFileSentinel)
                        changed = true
                    }
                } else if prefs.customBgFileId != nil && !cachedFid.isEmpty {
                    Self.writeBgData(nil, storeId: activeStoreId)
                    setCachedUserBgFileId("", userId: user.userId)
                    defaults.removeObject(forKey: activeBgOwnerKey(for: activeStoreId))
                    state.settings.customBg = ""
                    refreshCustomBgImage(from: "")
                    changed = true
                }
            }
        }
        if !pending.contains("aiConfig"), let aiCfg = user.aiConfig, state.settings.ai != aiCfg {
            state.settings.ai = aiCfg
            changed = true
        }

        if changed {
            saveNow(triggerCloudPush: false)
        }
        isApplyingCloudPull = prevApplying
        suppressCloudAutoPush = prevSuppress
    }

    @discardableResult
    func cloudUpdateProfile(displayName: String? = nil, phone: String? = nil, avatar: String? = nil) async -> (ok: Bool, message: String) {
        guard isCloudSignedIn else { return (false, "请先登录") }
        let profileSeq = userSyncSeq["profile"] ?? 0
        let avatarSeq = userSyncSeq["avatar"] ?? 0
        var body: [String: Any] = [:]
        if let displayName { body["displayName"] = displayName }
        if let phone { body["phone"] = phone }
        if let avatar { body["avatar"] = avatar }
        let res = await cloudPost(action: "updateProfile", body: body)
        guard res.ok else { return (false, res.error) }
        if displayName != nil || phone != nil {
            clearUserSyncPending("profile", reqSeq: profileSeq)
        }
        if avatar != nil {
            clearUserSyncPending("avatar", reqSeq: avatarSeq)
        }
        if let updated = parseCloudUser(res.json["user"] as? [String: Any]) {
            cloudUser = updated
            persistCloudSessionCache()
        }
        return (true, "资料已同步")
    }

    @discardableResult
    func cloudUploadUserBg(dataUrl: String, clear: Bool = false) async -> (ok: Bool, message: String) {
        guard isCloudSignedIn, let uid = cloudUser?.userId else { return (false, "请先登录") }
        let bgSeq = userSyncSeq["customBg"] ?? 0
        let body: [String: Any] = clear ? ["clear": true] : ["dataUrl": dataUrl]
        let res = await cloudPost(action: "uploadUserBg", body: body)
        guard res.ok else { return (false, res.error) }
        clearUserSyncPending("customBg", userId: uid, reqSeq: bgSeq)
        let nextFid = (res.json["customBgFileId"] as? String) ?? ""
        let nextUrl = (res.json["customBgUrl"] as? String) ?? ""
        setCachedUserBgFileId(nextFid, userId: uid)
        if clear || nextFid.isEmpty {
            defaults.removeObject(forKey: activeBgOwnerKey(for: activeStoreId))
        } else {
            defaults.set(uid, forKey: activeBgOwnerKey(for: activeStoreId))
        }
        if var u = cloudUser {
            var p = u.prefs ?? CloudUserPrefs()
            p.customBgFileId = nextFid
            p.customBgUrl = nextUrl
            u.prefs = p
            cloudUser = u
            persistCloudSessionCache()
        }
        return (true, clear ? "背景已恢复默认" : "背景已同步到云端")
    }

    @discardableResult
    func cloudUpdateUserPrefs(themeMode: String? = nil, accentColor: String? = nil, customBgFileId: String? = nil, aiConfig: AISettings? = nil) async -> (ok: Bool, message: String) {
        guard isCloudSignedIn else { return (false, "请先登录") }
        let themeSeq = userSyncSeq["themeMode"] ?? 0
        let accentSeq = userSyncSeq["accentColor"] ?? 0
        let aiSeq = userSyncSeq["aiConfig"] ?? 0
        var body: [String: Any] = [:]
        if let themeMode { body["themeMode"] = themeMode }
        if let accentColor { body["accentColor"] = accentColor }
        if let customBgFileId { body["customBgFileId"] = customBgFileId }
        if let aiConfig {
            body["aiConfig"] = [
                "enabled": aiConfig.enabled,
                "provider": aiConfig.provider,
                "apiUrl": aiConfig.apiUrl,
                "apiKey": aiConfig.apiKey,
                "model": aiConfig.model
            ]
        }
        let res = await cloudPost(action: "updateUserPrefs", body: body)
        guard res.ok else { return (false, res.error) }
        if themeMode != nil { clearUserSyncPending("themeMode", reqSeq: themeSeq) }
        if accentColor != nil { clearUserSyncPending("accentColor", reqSeq: accentSeq) }
        if aiConfig != nil { clearUserSyncPending("aiConfig", reqSeq: aiSeq) }
        if let updated = parseCloudUser(res.json["user"] as? [String: Any]) {
            cloudUser = updated
            persistCloudSessionCache()
        }
        return (true, "偏好已同步")
    }

    private func encodeAiMessagesForCloud() -> [[String: Any]] {
        let iso = ISO8601DateFormatter()
        let encoder = JSONEncoder()
        return messages.suffix(100).compactMap { msg in
            var obj: [String: Any] = [
                "id": msg.id.uuidString,
                "role": msg.isUser ? "user" : "assistant",
                "isUser": msg.isUser,
                "text": msg.text,
                "source": msg.source,
                "time": iso.string(from: msg.time)
            ]
            if !msg.cards.isEmpty,
               let cardData = try? encoder.encode(msg.cards),
               let cardArr = (try? JSONSerialization.jsonObject(with: cardData)) as? [[String: Any]] {
                obj["cards"] = cardArr
            }
            return obj
        }
    }

    private func decodeAiMessagesFromCloud(_ raw: [[String: Any]]) -> [ChatMessage] {
        let iso = ISO8601DateFormatter()
        let decoder = JSONDecoder()
        return raw.suffix(100).compactMap { item in
            guard let text = item["text"] as? String else { return nil }
            let idStr = (item["id"] as? String) ?? ""
            let uuid = UUID(uuidString: idStr) ?? UUID()
            let roleStr = (item["role"] as? String) ?? ""
            let isUser = (item["isUser"] as? Bool) ?? (roleStr == "user")
            let source = (item["source"] as? String) ?? (isUser ? "user" : "local")
            let timeStr = (item["time"] as? String) ?? ""
            let time = iso.date(from: timeStr) ?? Date()
            var cards: [AIChatCard] = []
            if let rawCards = item["cards"] as? [[String: Any]],
               JSONSerialization.isValidJSONObject(rawCards),
               let data = try? JSONSerialization.data(withJSONObject: rawCards),
               let decodedCards = try? decoder.decode([AIChatCard].self, from: data) {
                cards = decodedCards
            }
            return ChatMessage(id: uuid, isUser: isUser, text: text, cards: cards, source: source, pending: false, time: time)
        }
    }

    @discardableResult
    func cloudPullUserAiMessages(silent: Bool = true) async -> (ok: Bool, message: String) {
        guard isCloudSignedIn else { return (false, "请先登录") }
        if isUserSyncPending("aiMessages") {
            return (true, "skipped_pending_push")
        }
        let res = await cloudPost(action: "syncUserAiMessages", body: ["mode": "pull"])
        guard res.ok else { return (false, res.error) }
        if isUserSyncPending("aiMessages") {
            return (true, "skipped_pending_push")
        }
        if let raw = res.json["messages"] as? [[String: Any]] {
            let decoded = decodeAiMessagesFromCloud(raw)
            let prevSkip = skipAiMessagesCloudPush
            skipAiMessagesCloudPush = true
            messages = decoded
            saveAIMessages()
            skipAiMessagesCloudPush = prevSkip
        }
        return (true, "ok")
    }

    @discardableResult
    func cloudPushUserAiMessages(silent: Bool = true) async -> (ok: Bool, message: String) {
        guard isCloudSignedIn else { return (false, "请先登录") }
        let aiMsgSeq = userSyncSeq["aiMessages"] ?? 0
        let payload = encodeAiMessagesForCloud()
        let res = await cloudPost(action: "syncUserAiMessages", body: ["mode": "push", "messages": payload])
        if res.ok {
            clearUserSyncPending("aiMessages", reqSeq: aiMsgSeq)
        }
        return (res.ok, res.ok ? "ok" : res.error)
    }

    func scheduleUserAiMessagesPush() {
        guard !isBootstrapping, !skipAiMessagesCloudPush, isCloudSignedIn else { return }
        markUserSyncPending("aiMessages")
        userAiPushTask?.cancel()
        userAiPushTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard let self, !Task.isCancelled else { return }
            _ = await self.cloudPushUserAiMessages(silent: true)
        }
    }
}

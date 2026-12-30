import Foundation
import CryptoKit

// MARK: - CloudBase V3 多门店（B1 品牌/门店双游标增量同步 + 五角色 RBAC + 账号注销）

struct CloudUserPrefs: Codable, Equatable {
    var themeMode: String?
    var accentColor: String?
    var customBgFileId: String?
    var customBgUrl: String?
}

struct CloudBrandInfo: Codable, Equatable {
    var brandId: String
    var name: String
    var ownerUserId: String?
    var status: String?
}

struct CloudUser: Codable, Equatable, Identifiable {
    var id: String { userId }
    var userId: String
    var username: String
    var displayName: String
    var role: String // "brand_owner" | "owner" | "manager" | "staff" | "viewer"
    var active: Bool?
    var brandId: String?
    var storeId: String?
    var email: String?
    var emailVerified: Bool?
    var phone: String?
    var avatar: String?
    var prefs: CloudUserPrefs?
    var aiConfig: AISettings?
    var permissions: [String]?
    var lastStoreId: String?

    var isBrandOwner: Bool { role == "brand_owner" }
    var isOwner: Bool { role == "brand_owner" || role == "owner" }
    var roleLabel: String { ShopStore.cloudRoleLabel(role) }
}

struct CloudStoreInfo: Codable, Equatable, Identifiable {
    var id: String { storeId }
    var storeId: String
    var brandId: String?
    var name: String
    var status: String?
    var role: String?
    var dataVersion: Int
    var updatedAt: String?
    var updatedBy: String?
    var deletedAt: String?

    var isActive: Bool { (status ?? "active") == "active" }
    var isDeleted: Bool { status == "deleted" || !(deletedAt ?? "").isEmpty }
    var statusLabel: String { isDeleted ? "已删除" : (isActive ? "营业中" : "已停用") }
    var roleLabel: String { ShopStore.cloudRoleLabel(role ?? "") }
}

struct CloudMember: Codable, Equatable, Identifiable {
    // 同一账号可在多店有不同角色，列表 id 必须带门店防撞
    var id: String { "\(userId)|\(storeId ?? scopeId ?? "")" }
    var userId: String
    var username: String
    var displayName: String
    var role: String
    /// 本店关系是否启用（按店停用）；总账号行为 true
    var active: Bool
    var scopeType: String?
    var scopeId: String?
    var storeId: String?
    var storeName: String?
    var permissionOverrides: [String: Bool]?
    /// 服务端 permissions 若为数组（生效权限列表）时存这里，字典时存 permissionOverrides
    var permissionList: [String]?
    /// 账号全局是否启用（disableAccount）；nil 表示服务端未返回
    var accountActive: Bool?
    var createdAt: String?

    var isBrandOwner: Bool { role == "brand_owner" }
    var isOwner: Bool { role == "brand_owner" || role == "owner" }
    var roleLabel: String { ShopStore.cloudRoleLabel(role) }
    var overrideCount: Int { permissionOverrides?.count ?? 0 }
}

struct CloudAuditLog: Codable, Equatable, Identifiable {
    var id: String
    var actorName: String
    var action: String
    var target: String?
    var storeId: String?
    var storeName: String?
    var detail: String?
    var createdAt: String?
}

/// 登录前 guest 沙盒有离线数据时，登录后提示导入（不自动合并）
struct GuestImportPrompt: Equatable {
    var storeId: String
    var storeName: String
    var summary: String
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
    var brandRev: Int? = nil
    var storeRev: Int? = nil
    var syncMode: String? = nil
    var role: String? = nil
    var permissions: [String]? = nil
    var brandId: String? = nil
    var brandName: String? = nil

    var hasPendingPush: Bool { pendingPush == true }
    var isIncrementalMode: Bool { (syncMode ?? "incremental") == "incremental" }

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
    static let lastCloudUsernameKey = "teaspace_last_cloud_username_v1"
    static let lastCloudEmailKey = "teaspace_last_cloud_email_v1"

    var lastCloudUsername: String {
        defaults.string(forKey: Self.lastCloudUsernameKey) ?? ""
    }

    var lastCloudEmail: String {
        defaults.string(forKey: Self.lastCloudEmailKey) ?? ""
    }

    private func persistLastCloudAccount(username: String?, email: String?) {
        let u = (username ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !u.isEmpty {
            defaults.set(u, forKey: Self.lastCloudUsernameKey)
        }
        let e = (email ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !e.isEmpty {
            defaults.set(e, forKey: Self.lastCloudEmailKey)
        }
    }
    private static let cloudUserCacheKey = "teaspace_cloud_user_cache_v1"
    private static let cloudStoreCacheKey = "teaspace_cloud_store_cache_v1"
    private static let cloudBrandCacheKey = "teaspace_cloud_brand_cache_v1"
    private static let cloudStoresCacheKey = "teaspace_cloud_stores_cache_v1"

    nonisolated static let cloudRoleLabels: [String: String] = [
        "brand_owner": "总账号",
        "owner": "店长",
        "manager": "主管",
        "staff": "店员",
        "viewer": "只读成员"
    ]

    nonisolated static func cloudRoleLabel(_ role: String) -> String {
        let key = role.trimmingCharacters(in: .whitespacesAndNewlines)
        return cloudRoleLabels[key] ?? (key.isEmpty ? "成员" : key)
    }

    static let brandSettingKeys: Set<String> = [
        "recipeCategories", "inventoryCategories", "prepCategories",
        "ingredientSnippets", "stepSnippets"
    ]
    static let storeSettingKeys: Set<String> = [
        "expiryWarningMinutes", "expiryWarningDays",
        "hiddenBrandRecipeIds", "hiddenBrandSopIds",
        "printer"
    ]
    private static let userScopedSettingKeys: Set<String> = [
        "themeMode", "accentColor", "customBg", "ai", "ambientAnim"
    ]
    private static let syncedSettingKeys: Set<String> = brandSettingKeys.union(storeSettingKeys)

    private static let cloudEntityMap: [(key: String, entityType: String, originFilter: String?)] = [
        ("recipes", "recipe", "brand"),
        ("recipes", "storeRecipe", "store"),
        ("sopDocs", "sopDoc", "brand"),
        ("sopDocs", "storeSopDoc", "store"),
        ("materialCatalog", "materialCatalog", nil),
        ("inventory", "inventory", nil),
        ("batches", "batch", nil),
        ("stocktakeLogs", "stocktakeLog", nil)
    ]

    private static let cloudEntityScopeMap: [String: String] = [
        "recipe": "brand",
        "sopDoc": "brand",
        "materialCatalog": "brand",
        "brand_settings": "brand",
        "storeRecipe": "store",
        "storeSopDoc": "store",
        "inventory": "store",
        "batch": "store",
        "stocktakeLog": "store",
        "store_settings": "store"
    ]

    private static let cloudEntityPermMap: [String: String] = [
        "recipe": "recipeWrite",
        "sopDoc": "sopWrite",
        "materialCatalog": "brandSettingsWrite",
        "brand_settings": "brandSettingsWrite",
        "storeRecipe": "storeRecipeWrite",
        "storeSopDoc": "storeSopWrite",
        "inventory": "inventoryWrite",
        "batch": "batchWrite",
        "stocktakeLog": "stocktakeSubmit",
        "store_settings": "storeSettingsManage"
    ]

    private static let writablePermissionKeys: [String] = [
        "recipeWrite", "sopWrite", "brandSettingsWrite",
        "storeRecipeWrite", "storeSopWrite",
        "inventoryWrite", "batchWrite", "stocktakeSubmit", "storeSettingsManage"
    ]

    nonisolated static let brandScopedPermissions: Set<String> = [
        "brandManage", "storeCreate", "recipeWrite", "sopWrite", "brandSettingsWrite"
    ]

    nonisolated static let roleDefaultPermissions: [String: [String]] = [
        "brand_owner": [
            "brandManage", "storeCreate", "storeManage", "memberManage",
            "recipeWrite", "sopWrite", "brandSettingsWrite",
            "storeRecipeWrite", "storeSopWrite",
            "inventoryWrite", "batchWrite", "stocktakeSubmit",
            "printerBind", "labelPrint", "storeSettingsManage"
        ],
        "owner": [
            "storeManage", "memberManage",
            "storeRecipeWrite", "storeSopWrite",
            "inventoryWrite", "batchWrite", "stocktakeSubmit",
            "printerBind", "labelPrint", "storeSettingsManage"
        ],
        "manager": [
            "inventoryWrite", "batchWrite", "stocktakeSubmit", "labelPrint"
        ],
        "staff": [
            "batchWrite", "stocktakeSubmit", "labelPrint"
        ],
        "viewer": []
    ]

    nonisolated static let permissionMeta: [(key: String, label: String, scope: String)] = [
        ("recipeWrite", "编辑总部配方", "brand"),
        ("sopWrite", "编辑总部备料 / SOP", "brand"),
        ("brandSettingsWrite", "总部设置与物料库", "brand"),
        ("storeCreate", "创建新门店", "brand"),
        ("brandManage", "品牌全局管理", "brand"),
        ("storeRecipeWrite", "本店自建配方", "store"),
        ("storeSopWrite", "本店自建备料 / SOP", "store"),
        ("inventoryWrite", "编辑本店仓库", "store"),
        ("batchWrite", "编辑本店效期", "store"),
        ("stocktakeSubmit", "提交盘点记录", "store"),
        ("printerBind", "绑定本店打印机", "store"),
        ("labelPrint", "使用标签打印", "store"),
        ("storeSettingsManage", "门店设置（含隐藏总部配方）", "store"),
        ("storeManage", "修改门店信息", "store"),
        ("memberManage", "管理本店成员", "store")
    ]

    nonisolated static func effectivePermissionSet(role: String, overrides: [String: Bool]?) -> Set<String> {
        var set = Set(roleDefaultPermissions[role] ?? [])
        if let overrides {
            for (k, v) in overrides {
                // 存量品牌级覆盖对非总账号不生效（与服务端一致）
                if v && role != "brand_owner" && brandScopedPermissions.contains(k) { continue }
                if v { set.insert(k) } else { set.remove(k) }
            }
        }
        return set
    }

    func isBrandItemHidden(type: String, id: String) -> Bool {
        let list = (type == "sop" ? state.settings.hiddenBrandSopIds : state.settings.hiddenBrandRecipeIds) ?? []
        return list.contains(id)
    }

    func setBrandItemHidden(type: String, id: String, hidden: Bool) {
        guard guardCloudWritable(hidden ? "隐藏总部条目" : "恢复总部条目", permKey: "storeSettingsManage") else { return }
        var list = (type == "sop" ? state.settings.hiddenBrandSopIds : state.settings.hiddenBrandRecipeIds) ?? []
        if hidden {
            if !list.contains(id) { list.append(id) }
        } else {
            list.removeAll { $0 == id }
        }
        if type == "sop" {
            state.settings.hiddenBrandSopIds = list
        } else {
            state.settings.hiddenBrandRecipeIds = list
        }
        saveNow()
    }

    var isCloudSignedIn: Bool {
        guard let token = KeychainHelper.read(account: Self.cloudTokenAccount), !token.isEmpty else {
            return false
        }
        return cloudUser != nil
    }

    func hasCloudPermission(_ permKey: String) -> Bool {
        if !isCloudSignedIn { return true }
        let role = cloudConfig.role ?? cloudUser?.role ?? ""
        if role == "brand_owner" { return true }
        if !cloudPermissions.isEmpty {
            return cloudPermissions.contains(permKey)
        }
        if let cfgPerms = cloudConfig.permissions, !cfgPerms.isEmpty {
            return cfgPerms.contains(permKey)
        }
        if let userPerms = cloudUser?.permissions, !userPerms.isEmpty {
            return userPerms.contains(permKey)
        }
        return false
    }

    var isCloudBrandOwner: Bool {
        (cloudConfig.role ?? cloudUser?.role) == "brand_owner"
    }

    var isCloudOwner: Bool {
        hasCloudPermission("storeManage") || isCloudBrandOwner
    }

    var isCloudReadOnly: Bool {
        guard isCloudSignedIn else { return false }
        return !Self.writablePermissionKeys.contains { hasCloudPermission($0) }
    }

    /// 当前门店 id（同步/成员接口必带）；guest/未登录为空
    var currentCloudStoreId: String {
        if let sid = cloudStore?.storeId, !sid.isEmpty { return sid }
        return activeStoreId == "guest" ? "" : activeStoreId
    }

    var currentCloudStoreName: String {
        cloudStore?.name ?? state.account.storeName
    }

    var availableCloudStores: [CloudStoreInfo] {
        cloudStores.filter { $0.isActive && !$0.isDeleted }
    }

    /// 总部（品牌级）数据编辑提示：配方/SOP/物料库/分类改动全店生效
    var brandDataEditNotice: String {
        "总部数据修改将对全店生效，所有门店同步更新；本店自建数据仅影响当前门店。"
    }

    private func resolveStoreId(_ explicit: String?) -> String {
        let trimmed = (explicit ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? currentCloudStoreId : trimmed
    }

    /// STORE_MISMATCH 响应里服务端当前门店 id
    private func storeMismatchServerId(_ res: (ok: Bool, statusCode: Int, json: [String: Any], error: String)) -> String? {
        guard (res.json["code"] as? String) == "STORE_MISMATCH" else { return nil }
        let sid = ((res.json["serverStoreId"] as? String) ?? (res.json["storeId"] as? String) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return sid.isEmpty ? nil : sid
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
        if let brand = cloudBrand, let data = try? JSONEncoder().encode(brand) {
            defaults.set(data, forKey: Self.cloudBrandCacheKey)
        } else {
            defaults.removeObject(forKey: Self.cloudBrandCacheKey)
        }
        if !cloudStores.isEmpty, let data = try? JSONEncoder().encode(cloudStores) {
            defaults.set(data, forKey: Self.cloudStoresCacheKey)
        } else {
            defaults.removeObject(forKey: Self.cloudStoresCacheKey)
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
        if let data = defaults.data(forKey: Self.cloudBrandCacheKey),
           let brand = try? JSONDecoder().decode(CloudBrandInfo.self, from: data) {
            cloudBrand = brand
        }
        if let data = defaults.data(forKey: Self.cloudStoresCacheKey),
           let stores = try? JSONDecoder().decode([CloudStoreInfo].self, from: data) {
            cloudStores = stores
        }
        cloudPermissions = cloudConfig.permissions ?? cloudUser?.permissions ?? []
    }

    private func persistCurrentCloudMeta() {
        let meta: [String: Any] = [
            "syncRev": cloudConfig.syncRev ?? 0,
            "brandRev": cloudConfig.brandRev ?? 0,
            "storeRev": cloudConfig.storeRev ?? 0,
            "dataVersion": cloudConfig.dataVersion,
            "lastSyncAt": cloudConfig.lastSyncAt,
            "pendingPush": cloudConfig.pendingPush ?? false,
            "pendingAt": cloudConfig.pendingAt ?? "",
            "lastPushError": cloudConfig.lastPushError ?? "",
            "conflictVersion": cloudConfig.conflictVersion ?? 0,
            "syncMode": cloudConfig.syncMode ?? "incremental"
        ]
        if let data = try? JSONSerialization.data(withJSONObject: meta) {
            defaults.set(data, forKey: cloudSyncMetaKey())
        }
    }

    private func restoreCloudMeta(for sid: String) {
        var cfg = cloudConfig
        if let data = defaults.data(forKey: cloudSyncMetaKey(for: sid)),
           let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
            cfg.syncRev = intValue(obj["syncRev"], default: 0)
            cfg.brandRev = intValue(obj["brandRev"], default: 0)
            cfg.storeRev = intValue(obj["storeRev"], default: 0)
            cfg.dataVersion = intValue(obj["dataVersion"], default: 0)
            cfg.lastSyncAt = (obj["lastSyncAt"] as? String) ?? ""
            cfg.pendingPush = (obj["pendingPush"] as? Bool) ?? false
            cfg.pendingAt = (obj["pendingAt"] as? String) ?? ""
            cfg.lastPushError = (obj["lastPushError"] as? String) ?? ""
            cfg.conflictVersion = intValue(obj["conflictVersion"], default: 0)
            cfg.syncMode = (obj["syncMode"] as? String) ?? "incremental"
        } else {
            cfg.syncRev = 0
            cfg.brandRev = 0
            cfg.storeRev = 0
            cfg.dataVersion = 0
            cfg.lastSyncAt = ""
            cfg.pendingPush = false
            cfg.pendingAt = ""
            cfg.lastPushError = ""
            cfg.conflictVersion = 0
            cfg.syncMode = "incremental"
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
    func guardCloudWritable(_ actionLabel: String = "修改门店数据", permKey: String? = nil) -> Bool {
        if let permKey, !hasCloudPermission(permKey) {
            showToast("当前账号权限不足，无法\(actionLabel)", isError: true)
            return false
        }
        if isCloudReadOnly {
            showToast("当前为只读账号，无法\(actionLabel)", isError: true)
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
        if decoded.syncMode == nil || decoded.syncMode?.isEmpty == true {
            decoded.syncMode = "incremental"
        }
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
        refreshCloudConflictSummary()
        let token = cloudToken()
        guard !cfg.trimmedApiUrl.isEmpty, !token.isEmpty else { return }
        restoreCloudSessionCache()
        Task { @MainActor [weak self] in
            guard let self else { return }
            await self.flushPendingUserSyncFields()
            let meRes = await self.cloudRefreshSession()
            if meRes.ok {
                let hasConflict = (self.cloudConfig.conflictVersion ?? 0) > 0
                let hasBaseline = (self.cloudConfig.brandRev ?? 0) > 0 || (self.cloudConfig.storeRev ?? 0) > 0 || (self.cloudConfig.syncRev ?? 0) > 0
                if !self.isCloudReadOnly && self.cloudConfig.hasPendingPush && !hasConflict && hasBaseline {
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
            let hasBaseline = (self.cloudConfig.brandRev ?? 0) > 0 || (self.cloudConfig.storeRev ?? 0) > 0 || (self.cloudConfig.syncRev ?? 0) > 0
            if !self.isCloudReadOnly && self.cloudConfig.hasPendingPush && !hasConflict && hasBaseline {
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

    private func parseCloudBrand(_ dict: [String: Any]?) -> CloudBrandInfo? {
        guard let dict,
              let brandId = dict["brandId"] as? String,
              let name = dict["name"] as? String else { return nil }
        return CloudBrandInfo(
            brandId: brandId,
            name: name,
            ownerUserId: dict["ownerUserId"] as? String,
            status: dict["status"] as? String
        )
    }

    private func parseCloudUser(_ dict: [String: Any]?) -> CloudUser? {
        guard let dict,
              let userId = dict["userId"] as? String,
              let username = dict["username"] as? String else { return nil }
        let role = (dict["role"] as? String) ?? "viewer"
        let displayName = (dict["displayName"] as? String) ?? username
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
            active: dict["active"] as? Bool,
            brandId: dict["brandId"] as? String,
            storeId: dict["storeId"] as? String,
            email: dict["email"] as? String,
            emailVerified: dict["emailVerified"] as? Bool,
            phone: dict["phone"] as? String,
            avatar: dict["avatar"] as? String,
            prefs: prefs,
            aiConfig: aiConfig,
            permissions: dict["permissions"] as? [String],
            lastStoreId: dict["lastStoreId"] as? String
        )
    }

    private func parseCloudStore(_ dict: [String: Any]?) -> CloudStoreInfo? {
        guard let dict,
              let storeId = dict["storeId"] as? String,
              let name = dict["name"] as? String else { return nil }
        let dataVersion = intValue(dict["dataVersion"], default: 0)
        return CloudStoreInfo(
            storeId: storeId,
            brandId: dict["brandId"] as? String,
            name: name,
            status: dict["status"] as? String,
            role: dict["role"] as? String,
            dataVersion: dataVersion,
            updatedAt: dict["updatedAt"] as? String,
            updatedBy: dict["updatedBy"] as? String,
            deletedAt: dict["deletedAt"] as? String
        )
    }

    private func applySessionEnvelope(json: [String: Any], apiUrlOverride: String? = nil) {
        let nextBrand = parseCloudBrand(json["brand"] as? [String: Any])
        let nextStore = parseCloudStore(json["store"] as? [String: Any])
        let rawStores = (json["stores"] as? [[String: Any]]) ?? []
        let nextStores = rawStores.compactMap { parseCloudStore($0) }
        let nextRole = (json["role"] as? String) ?? cloudUser?.role ?? cloudConfig.role ?? ""
        let nextPerms = (json["permissions"] as? [String]) ?? cloudUser?.permissions ?? cloudConfig.permissions ?? []

        if let nextBrand { cloudBrand = nextBrand }
        if let nextStore { cloudStore = nextStore }
        if !rawStores.isEmpty || json["stores"] != nil { cloudStores = nextStores }
        cloudPermissions = nextPerms
        if var u = cloudUser {
            if !nextRole.isEmpty { u.role = nextRole }
            u.permissions = nextPerms
            if let bId = nextBrand?.brandId { u.brandId = bId }
            if let sId = nextStore?.storeId { u.storeId = sId }
            cloudUser = u
        }

        var cfg = cloudConfig
        if let apiUrlOverride, !apiUrlOverride.isEmpty {
            cfg.apiUrl = apiUrlOverride
        }
        if let ver = nextStore?.dataVersion {
            cfg.dataVersion = ver
        }
        if !nextRole.isEmpty { cfg.role = nextRole }
        cfg.permissions = nextPerms
        if let b = nextBrand {
            cfg.brandId = b.brandId
            cfg.brandName = b.name
        }
        cfg.syncMode = "incremental"
        saveCloudConfig(cfg)
        // 登录记住上次门店：以服务端 lastStoreId 为准落本地（顶层或 user 内）
        let serverLast = ((json["lastStoreId"] as? String) ?? cloudUser?.lastStoreId ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !serverLast.isEmpty {
            defaults.set(serverLast, forKey: Self.lastCloudStoreIdKey)
        } else if let sid = nextStore?.storeId, !sid.isEmpty {
            defaults.set(sid, forKey: Self.lastCloudStoreIdKey)
        }
        persistCloudSessionCache()
    }

    func cloudRegisterOwner(
        apiUrl: String,
        storeName: String,
        username: String,
        password: String,
        displayName: String,
        brandName: String = ""
    ) async -> (ok: Bool, message: String) {
        let cleanUrl = apiUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanStoreName = storeName.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanBrandName = brandName.trimmingCharacters(in: .whitespacesAndNewlines)
        var body: [String: Any] = [
            "storeName": cleanStoreName,
            "username": username.trimmingCharacters(in: .whitespacesAndNewlines),
            "password": password,
            "displayName": displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        ]
        if !cleanBrandName.isEmpty {
            body["brandName"] = cleanBrandName
        }
        cloudSyncBusy = true
        defer { cloudSyncBusy = false }
        let res = await cloudPost(action: "registerOwner", body: body, apiUrlOverride: cleanUrl, requiresAuth: false)
        guard res.ok else { return (false, res.error) }
        let nextUser = parseCloudUser(res.json["user"] as? [String: Any])
        let nextStore = parseCloudStore(res.json["store"] as? [String: Any])
        let targetSid = nextStore?.storeId ?? "guest"
        if activeStoreId == "guest" { saveNow(triggerCloudPush: false) }
        let pendingGuestSummary = (activeStoreId == "guest") ? guestDataSummary() : nil
        // 新门店使用全新空沙盒，注册时不触发云端自动推送，保持云端 v0
        switchToStoreSandbox(storeId: targetSid, initializeEmpty: true)
        if let pendingGuestSummary, let nextStore {
            guestImportPrompt = GuestImportPrompt(
                storeId: nextStore.storeId,
                storeName: nextStore.name,
                summary: pendingGuestSummary
            )
        }
        offlineGuestMode = false
        cloudOfflineBanner = nil
        if let token = res.json["token"] as? String, !token.isEmpty {
            setCloudToken(token)
        }
        cloudUser = nextUser
        applySessionEnvelope(json: res.json, apiUrlOverride: cleanUrl)
        if let sid = nextStore?.storeId, !sid.isEmpty {
            defaults.set(sid, forKey: Self.lastCloudStoreIdKey)
        }
        persistLastCloudAccount(username: nextUser?.username ?? username, email: nextUser?.email)
        var cfg = cloudConfig
        cfg.brandRev = 0
        cfg.storeRev = 0
        cfg.syncRev = 0
        cfg.pendingPush = false
        saveCloudConfig(cfg)
        if let store = nextStore {
            suppressCloudAutoPush = true
            state.account.storeName = store.name
            state.account.loggedIn = true
            state.account.userName = nextUser?.displayName ?? username
            state.account.role = Self.cloudRoleLabel(cloudConfig.role ?? nextUser?.role ?? "brand_owner")
            saveNow(triggerCloudPush: false)
            suppressCloudAutoPush = false
        }
        showToast("已创建品牌门店并登录总账号")
        return (true, "创建成功")
    }

    /// guest 沙盒离线数据摘要（无数据返回 nil）
    private func guestDataSummary() -> String? {
        guard let guest = Self.loadStoredState(for: "guest", allowLegacy: false) else { return nil }
        let counts: [(String, Int)] = [
            ("配方", guest.recipes.count),
            ("原料", guest.inventory.count),
            ("效期批次", guest.batches.count),
            ("备料SOP", guest.sopDocs.count),
            ("物料", guest.materialCatalog?.count ?? 0),
            ("盘点记录", guest.stocktakeLogs?.count ?? 0)
        ]
        let parts = counts.filter { $0.1 > 0 }.map { "\($0.0) \($0.1) 项" }
        return parts.isEmpty ? nil : parts.joined(separator: "、")
    }

    /// 用户确认后把 guest 离线数据合并导入当前门店（按 id 去重，配方/SOP 按本店自建），不自动合并
    func cloudImportGuestDataToCurrentStore() async -> (ok: Bool, message: String) {
        guard isCloudSignedIn, activeStoreId != "guest" else { return (false, "请先登录并切换到目标门店") }
        guard let guest = Self.loadStoredState(for: "guest", allowLegacy: false) else {
            guestImportPrompt = nil
            return (false, "未找到离线访客数据")
        }
        var added = 0
        let recipeIds = Set(state.recipes.map(\.id))
        for var r in guest.recipes where !recipeIds.contains(r.id) {
            r.origin = "store"
            state.recipes.append(r); added += 1
        }
        let invIds = Set(state.inventory.map(\.id))
        for item in guest.inventory where !invIds.contains(item.id) {
            state.inventory.append(item); added += 1
        }
        let batchIds = Set(state.batches.map(\.id))
        for b in guest.batches where !batchIds.contains(b.id) {
            state.batches.append(b); added += 1
        }
        let sopIds = Set(state.sopDocs.map(\.id))
        for var doc in guest.sopDocs where !sopIds.contains(doc.id) {
            doc.origin = "store"
            state.sopDocs.append(doc); added += 1
        }
        var catalog = state.materialCatalog ?? []
        let catalogIds = Set(catalog.map(\.id))
        for m in guest.materialCatalog ?? [] where !catalogIds.contains(m.id) {
            catalog.append(m); added += 1
        }
        state.materialCatalog = catalog
        var logs = state.stocktakeLogs ?? []
        let logIds = Set(logs.map(\.id))
        for log in guest.stocktakeLogs ?? [] where !logIds.contains(log.id) {
            logs.append(log); added += 1
        }
        state.stocktakeLogs = logs
        guestImportPrompt = nil
        saveNow(triggerCloudPush: false)
        if added > 0 && !isCloudReadOnly {
            _ = await cloudIncrementalPush(silent: true)
        }
        let msg = added > 0 ? "已导入 \(added) 项离线数据到「\(currentCloudStoreName)」" : "离线数据与当前门店重复，未新增"
        showToast(msg)
        return (true, msg)
    }

    func dismissGuestImportPrompt() {
        guestImportPrompt = nil
    }

    private func applyCloudAuthSession(res: (ok: Bool, statusCode: Int, json: [String: Any], error: String), cleanUrl: String) async -> (ok: Bool, message: String) {
        let nextUser = parseCloudUser(res.json["user"] as? [String: Any])
        let nextStore = parseCloudStore(res.json["store"] as? [String: Any])
        // guest 离线数据不自动合并：先落盘再记摘要，登录后提示导入到当前店
        if activeStoreId == "guest" { saveNow(triggerCloudPush: false) }
        let pendingGuestSummary = (activeStoreId == "guest") ? guestDataSummary() : nil
        if let nextId = nextStore?.storeId, !nextId.isEmpty, nextId != activeStoreId {
            switchToStoreSandbox(storeId: nextId, initializeEmpty: false)
        }
        if let pendingGuestSummary, let nextStore {
            guestImportPrompt = GuestImportPrompt(
                storeId: nextStore.storeId,
                storeName: nextStore.name,
                summary: pendingGuestSummary
            )
        }
        offlineGuestMode = false
        cloudOfflineBanner = nil
        if let token = res.json["token"] as? String, !token.isEmpty {
            setCloudToken(token)
        }
        cloudUser = nextUser
        applySessionEnvelope(json: res.json, apiUrlOverride: cleanUrl)
        if let sid = nextStore?.storeId, !sid.isEmpty {
            defaults.set(sid, forKey: Self.lastCloudStoreIdKey)
        }
        persistLastCloudAccount(username: nextUser?.username, email: nextUser?.email)
        if let user = cloudUser {
            suppressCloudAutoPush = true
            state.account.loggedIn = true
            state.account.userName = user.displayName
            state.account.role = Self.cloudRoleLabel(cloudConfig.role ?? user.role)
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
            let reason = pullRes.message.trimmingCharacters(in: .whitespacesAndNewlines)
            showToast(reason.isEmpty ? "登录成功，但拉取云端数据失败，请稍后手动同步" : "登录成功，拉取失败：\(reason)", isError: true)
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
                clearLocalCloudSessionState()
                cloudOfflineBanner = nil
            } else {
                cloudOfflineBanner = "云端暂不可用，当前为离线缓存模式"
            }
            return (false, res.error)
        }
        cloudOfflineBanner = nil
        let refreshedUser = parseCloudUser(res.json["user"] as? [String: Any])
        cloudUser = refreshedUser
        applySessionEnvelope(json: res.json)
        if let sid = cloudStore?.storeId, !sid.isEmpty {
            defaults.set(sid, forKey: Self.lastCloudStoreIdKey)
        }
        // 服务端当前店与本地沙盒不一致（如原店停用/删除自动落其他店、他端切店）：
        // 走完整切店（换沙盒 + 拉取），禁止把新店数据合并进旧沙盒
        let serverStoreId = cloudStore?.storeId ?? ""
        let storeMismatch = !serverStoreId.isEmpty && serverStoreId != activeStoreId
        if storeMismatch {
            switchToStoreSandbox(storeId: serverStoreId, initializeEmpty: false)
        }
        if let user = cloudUser {
            suppressCloudAutoPush = true
            state.account.loggedIn = true
            state.account.role = Self.cloudRoleLabel(cloudConfig.role ?? user.role)
            if let s = cloudStore { state.account.storeName = s.name }
            saveNow(triggerCloudPush: false)
            suppressCloudAutoPush = false
            applySelfUserPayload(user)
        }
        if storeMismatch {
            _ = await cloudIncrementalPull(silent: true)
            showToast("已切换至「\(cloudStore?.name ?? serverStoreId)」")
        }
        Task { [weak self] in
            _ = await self?.cloudPullUserAiMessages(silent: true)
        }
        return (true, "ok")
    }

    private func clearLocalCloudSessionState() {
        setCloudToken("")
        cloudBrand = nil
        cloudUser = nil
        cloudStore = nil
        cloudStores = []
        cloudPermissions = []
        var cfg = cloudConfig
        cfg.role = nil
        cfg.permissions = nil
        cfg.brandId = nil
        cfg.brandName = nil
        saveCloudConfig(cfg)
        persistCloudSessionCache()
    }

    func cloudLogout() async {
        guestImportPrompt = nil
        persistLastCloudAccount(username: cloudUser?.username, email: cloudUser?.email)
        _ = await cloudPost(action: "logout")
        clearLocalCloudSessionState()
        offlineGuestMode = false
        cloudOfflineBanner = nil
        cloudAutoPushTask?.cancel()
        cloudAutoPushTask = nil
        userAiPushTask?.cancel()
        userAiPushTask = nil
        switchToStoreSandbox(storeId: "guest", initializeEmpty: false)
        state.account.loggedIn = false
        saveNow(triggerCloudPush: false)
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

    // MARK: - 多门店与品牌管理（V3）

    func cloudListMyStores() async -> (ok: Bool, message: String, stores: [CloudStoreInfo]) {
        guard isCloudSignedIn else { return (false, "请先登录", []) }
        let res = await cloudPost(action: "listMyStores")
        guard res.ok else { return (false, res.error, []) }
        let raw = (res.json["stores"] as? [[String: Any]]) ?? []
        let list = raw.compactMap { parseCloudStore($0) }
        cloudStores = list
        persistCloudSessionCache()
        return (true, "ok", list)
    }

    func cloudCreateStore(name: String) async -> (ok: Bool, message: String, store: CloudStoreInfo?) {
        guard isCloudBrandOwner else {
            return (false, "仅总账号可创建新门店", nil)
        }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return (false, "请填写门店名称", nil) }
        cloudSyncBusy = true
        defer { cloudSyncBusy = false }
        let res = await cloudPost(action: "createStore", body: ["name": trimmed])
        guard res.ok else { return (false, res.error, nil) }
        let created = parseCloudStore(res.json["store"] as? [String: Any])
        _ = await cloudListMyStores()
        showToast("已创建门店「\(trimmed)」")
        return (true, "创建成功", created)
    }

    func cloudUpdateStoreStatus(storeId: String, status: String) async -> (ok: Bool, message: String) {
        guard isCloudBrandOwner else {
            return (false, "仅总账号可停用或启用门店")
        }
        let res = await cloudPost(action: "updateStoreStatus", body: [
            "storeId": storeId,
            "status": status
        ])
        guard res.ok else { return (false, res.error) }
        _ = await cloudListMyStores()
        // 停用的若是服务端当前店，刷新会话让服务端落到其他可用店并完整切店
        if storeId == currentCloudStoreId || storeId == activeStoreId {
            _ = await cloudRefreshSession()
        }
        let msg = (status == "archived" || status == "disabled") ? "门店已停用" : "门店已启用"
        showToast(msg)
        return (true, msg)
    }

    func cloudSwitchStore(storeId: String, skipPendingPush: Bool = false) async -> (ok: Bool, message: String) {
        guard isCloudSignedIn else { return (false, "请先登录") }
        let targetId = storeId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !targetId.isEmpty else { return (false, "请选择要切换的门店") }
        if targetId == cloudStore?.storeId && targetId == activeStoreId {
            return (true, "已在当前门店")
        }
        if !skipPendingPush && !isCloudReadOnly && cloudConfig.hasPendingPush {
            let pushRes = await cloudIncrementalPush(silent: true)
            if !pushRes.ok || pushRes.conflictCount > 0 {
                let msg = pushRes.conflictCount > 0
                    ? "当前门店存在 \(pushRes.conflictCount) 项同步冲突，已取消切店，请先处理冲突"
                    : "当前门店仍有未同步数据且推送失败，已取消切店：\(pushRes.message)"
                showToast(msg, isError: true)
                return (false, msg)
            }
        }
        cloudSyncBusy = true
        defer { cloudSyncBusy = false }
        let res = await cloudPost(action: "switchStore", body: ["storeId": targetId])
        guard res.ok else { return (false, res.error) }
        // 以服务端返回的当前店为准（目标店停用/删除时服务端可能落其他可用店）
        let serverStore = parseCloudStore(res.json["store"] as? [String: Any])
        let landedId = serverStore?.storeId ?? targetId
        switchToStoreSandbox(storeId: landedId, initializeEmpty: false)
        applySessionEnvelope(json: res.json)
        if let sid = cloudStore?.storeId, !sid.isEmpty {
            defaults.set(sid, forKey: Self.lastCloudStoreIdKey)
        }
        suppressCloudAutoPush = true
        if let s = cloudStore { state.account.storeName = s.name }
        state.account.role = Self.cloudRoleLabel(cloudConfig.role ?? cloudUser?.role ?? "")
        saveNow(triggerCloudPush: false)
        suppressCloudAutoPush = false
        _ = await cloudIncrementalPull(silent: true)
        showToast("已切换至「\(cloudStore?.name ?? landedId)」")
        return (true, "切换成功")
    }

    /// 门店改名：总账号可改任意店，店长仅本店（服务端校验）；storeId 必带
    func cloudUpdateStoreName(_ name: String, storeId: String? = nil) async -> (ok: Bool, message: String) {
        guard isCloudBrandOwner || hasCloudPermission("storeManage") else { return (false, "无权修改门店名称") }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return (false, "门店名称不能为空") }
        let targetStoreId = resolveStoreId(storeId)
        guard !targetStoreId.isEmpty else { return (false, "缺少门店（STORE_REQUIRED）") }
        let res = await cloudPost(action: "updateStoreName", body: [
            "storeId": targetStoreId,
            "name": trimmed
        ])
        guard res.ok else { return (false, res.error) }
        if cloudStore?.storeId == targetStoreId, var s = cloudStore {
            s.name = trimmed
            cloudStore = s
        }
        if let idx = cloudStores.firstIndex(where: { $0.storeId == targetStoreId }) {
            cloudStores[idx].name = trimmed
        }
        persistCloudSessionCache()
        if targetStoreId == activeStoreId {
            suppressCloudAutoPush = true
            state.account.storeName = trimmed
            saveNow(triggerCloudPush: false)
            suppressCloudAutoPush = false
        }
        return (true, "门店名称已更新")
    }

    /// 品牌改名（仅总账号）
    func cloudRenameBrand(name: String) async -> (ok: Bool, message: String) {
        guard isCloudBrandOwner else { return (false, "仅总账号可修改品牌名称") }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return (false, "品牌名称不能为空") }
        let res = await cloudPost(action: "renameBrand", body: ["name": trimmed])
        guard res.ok else { return (false, res.error) }
        if var brand = cloudBrand {
            brand.name = trimmed
            cloudBrand = brand
        }
        var cfg = cloudConfig
        cfg.brandName = trimmed
        saveCloudConfig(cfg)
        persistCloudSessionCache()
        showToast("品牌名称已更新")
        return (true, "品牌名称已更新")
    }

    /// 软删除门店（仅总账号，需输入店名确认；30 天内可恢复，服务端校验）
    func cloudDeleteStore(storeId: String, confirmName: String) async -> (ok: Bool, message: String) {
        guard isCloudBrandOwner else { return (false, "仅总账号可删除门店") }
        let res = await cloudPost(action: "deleteStore", body: [
            "storeId": storeId,
            "confirmName": confirmName.trimmingCharacters(in: .whitespacesAndNewlines)
        ])
        guard res.ok else { return (false, res.error) }
        cloudStores.removeAll { $0.storeId == storeId }
        persistCloudSessionCache()
        _ = await cloudListMyStores()
        if storeId == activeStoreId || storeId == currentCloudStoreId {
            _ = await cloudRefreshSession()
        }
        showToast("门店已删除，可在「已删除门店」中恢复")
        return (true, "门店已删除")
    }

    func cloudListDeletedStores() async -> (ok: Bool, message: String, stores: [CloudStoreInfo]) {
        guard isCloudBrandOwner else { return (false, "仅总账号可查看已删除门店", []) }
        let res = await cloudPost(action: "listDeletedStores")
        guard res.ok else { return (false, res.error, []) }
        let raw = (res.json["stores"] as? [[String: Any]])
            ?? (res.json["deletedStores"] as? [[String: Any]]) ?? []
        return (true, "ok", raw.compactMap { parseCloudStore($0) })
    }

    func cloudRestoreStore(storeId: String) async -> (ok: Bool, message: String) {
        guard isCloudBrandOwner else { return (false, "仅总账号可恢复门店") }
        let res = await cloudPost(action: "restoreStore", body: ["storeId": storeId])
        guard res.ok else { return (false, res.error) }
        _ = await cloudListMyStores()
        showToast("门店已恢复")
        return (true, "门店已恢复")
    }

    /// 审计日志（仅总账号，分页）
    func cloudListAuditLogs(limit: Int = 50, offset: Int = 0) async -> (ok: Bool, message: String, logs: [CloudAuditLog], hasMore: Bool) {
        guard isCloudBrandOwner else { return (false, "仅总账号可查看审计日志", [], false) }
        let res = await cloudPost(action: "listAuditLogs", body: [
            "limit": limit,
            "offset": offset
        ])
        guard res.ok else { return (false, res.error, [], false) }
        let raw = (res.json["logs"] as? [[String: Any]])
            ?? (res.json["auditLogs"] as? [[String: Any]])
            ?? (res.json["items"] as? [[String: Any]]) ?? []
        let logs: [CloudAuditLog] = raw.enumerated().compactMap { idx, item in
            let detailText: String?
            if let d = item["detail"] as? String {
                detailText = d
            } else if let d = item["detail"] as? [String: Any],
                      JSONSerialization.isValidJSONObject(d),
                      let data = try? JSONSerialization.data(withJSONObject: d) {
                detailText = String(data: data, encoding: .utf8)
            } else {
                detailText = nil
            }
            return CloudAuditLog(
                id: (item["id"] as? String) ?? (item["_id"] as? String) ?? "audit_\(offset + idx)",
                actorName: (item["actorName"] as? String) ?? "未知操作人",
                action: (item["action"] as? String) ?? "",
                target: item["target"] as? String,
                storeId: item["storeId"] as? String,
                storeName: item["storeName"] as? String,
                detail: detailText,
                createdAt: item["createdAt"] as? String
            )
        }
        let hasMore = (res.json["hasMore"] as? Bool) ?? (logs.count >= limit)
        return (true, "ok", logs, hasMore)
    }

    /// 成员列表跟随指定店（默认当前店）：只含该店成员 + 总账号行
    func cloudListMembers(storeId: String? = nil) async -> (ok: Bool, message: String, members: [CloudMember]) {
        guard hasCloudPermission("memberManage") else { return (false, "无权查看成员列表", []) }
        let targetStoreId = resolveStoreId(storeId)
        guard !targetStoreId.isEmpty else { return (false, "缺少门店（STORE_REQUIRED）", []) }
        let res = await cloudPost(action: "listMembers", body: ["storeId": targetStoreId])
        guard res.ok else { return (false, res.error, []) }
        return (true, "ok", parseCloudMembers(res.json["members"] as? [[String: Any]], fallbackStoreId: targetStoreId))
    }

    func cloudListBrandMembers() async -> (ok: Bool, message: String, members: [CloudMember]) {
        guard isCloudBrandOwner else { return (false, "仅总账号可查看品牌全部成员", []) }
        let res = await cloudPost(action: "listBrandMembers")
        if res.ok {
            return (true, "ok", parseCloudMembers(res.json["members"] as? [[String: Any]]))
        }
        // 服务端若已下线 listBrandMembers，回退当前店成员（转移总账号候选）
        let fallback = await cloudListMembers()
        return fallback.ok ? fallback : (false, res.error, [])
    }

    private func parseCloudMembers(_ raw: [[String: Any]]?, fallbackStoreId: String? = nil) -> [CloudMember] {
        guard let raw else { return [] }
        let normalizedFallback = fallbackStoreId?.trimmingCharacters(in: .whitespacesAndNewlines)
        return raw.compactMap { item in
            guard let userId = item["userId"] as? String,
                  let username = item["username"] as? String else { return nil }
            var overrides: [String: Bool]? = nil
            var permList: [String]? = nil
            if let rawOv = item["permissions"] as? [String: Any], !rawOv.isEmpty {
                var parsed: [String: Bool] = [:]
                for (k, v) in rawOv {
                    if let b = v as? Bool {
                        parsed[k] = b
                    }
                }
                if !parsed.isEmpty { overrides = parsed }
            } else if let rawList = item["permissions"] as? [String], !rawList.isEmpty {
                permList = rawList
            }
            let rawStoreId = (item["storeId"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let resolvedStoreId: String? = {
                if let s = rawStoreId, !s.isEmpty { return s }
                if let fb = normalizedFallback, !fb.isEmpty { return fb }
                return nil
            }()
            return CloudMember(
                userId: userId,
                username: username,
                displayName: (item["displayName"] as? String) ?? username,
                role: (item["role"] as? String) ?? "viewer",
                active: (item["active"] as? Bool) ?? true,
                scopeType: item["scopeType"] as? String,
                scopeId: item["scopeId"] as? String,
                storeId: resolvedStoreId,
                storeName: item["storeName"] as? String,
                permissionOverrides: overrides,
                permissionList: permList,
                accountActive: item["accountActive"] as? Bool,
                createdAt: item["createdAt"] as? String
            )
        }
    }

    func cloudCreateMember(
        username: String,
        password: String,
        displayName: String,
        role: String,
        storeId: String? = nil
    ) async -> (ok: Bool, message: String) {
        guard hasCloudPermission("memberManage") else { return (false, "无权新增成员") }
        let targetStoreId = resolveStoreId(storeId)
        guard !targetStoreId.isEmpty else { return (false, "请选择成员所属门店（STORE_REQUIRED）") }
        let body: [String: Any] = [
            "username": username.trimmingCharacters(in: .whitespacesAndNewlines),
            "password": password,
            "displayName": displayName.trimmingCharacters(in: .whitespacesAndNewlines),
            "role": role,
            "storeId": targetStoreId
        ]
        let res = await cloudPost(action: "createMember", body: body)
        return (res.ok, res.ok ? "已创建成员账号" : res.error)
    }

    /// 已有账号加店
    func cloudAddMembership(
        username: String,
        storeId: String? = nil,
        role: String,
        permissionOverrides: [String: Bool]? = nil
    ) async -> (ok: Bool, message: String) {
        guard hasCloudPermission("memberManage") else { return (false, "无权添加成员到门店") }
        let targetStoreId = resolveStoreId(storeId)
        guard !targetStoreId.isEmpty else { return (false, "请选择门店（STORE_REQUIRED）") }
        var body: [String: Any] = [
            "username": username.trimmingCharacters(in: .whitespacesAndNewlines),
            "storeId": targetStoreId,
            "role": role
        ]
        if let permissionOverrides, !permissionOverrides.isEmpty {
            body["permissions"] = permissionOverrides
        }
        let res = await cloudPost(action: "addMembership", body: body)
        return (res.ok, res.ok ? "已将账号加入门店" : res.error)
    }

    /// 改角色/权限/按店停用/改密：targetUserId + storeId 必带
    func cloudUpdateMember(
        userId: String,
        displayName: String? = nil,
        role: String? = nil,
        active: Bool? = nil,
        password: String? = nil,
        storeId: String? = nil,
        permissionOverrides: [String: Bool]? = nil
    ) async -> (ok: Bool, message: String) {
        guard hasCloudPermission("memberManage") else { return (false, "无权修改成员") }
        let targetStoreId = resolveStoreId(storeId)
        guard !targetStoreId.isEmpty else { return (false, "缺少门店（STORE_REQUIRED）") }
        var body: [String: Any] = [
            "targetUserId": userId,
            "userId": userId,
            "storeId": targetStoreId
        ]
        if let displayName { body["displayName"] = displayName }
        if let role { body["role"] = role }
        if let active { body["active"] = active }
        if let password, !password.isEmpty { body["password"] = password }
        if let permissionOverrides { body["permissions"] = permissionOverrides }
        let res = await cloudPost(action: "updateMember", body: body)
        return (res.ok, res.ok ? "已更新成员" : res.error)
    }

    /// 移出本店（只解除本店关系，不停用账号）
    func cloudRemoveMemberFromStore(userId: String, storeId: String? = nil) async -> (ok: Bool, message: String) {
        guard hasCloudPermission("memberManage") else { return (false, "无权移出成员") }
        let targetStoreId = resolveStoreId(storeId)
        guard !targetStoreId.isEmpty else { return (false, "缺少门店（STORE_REQUIRED）") }
        let res = await cloudPost(action: "removeMemberFromStore", body: [
            "userId": userId,
            "storeId": targetStoreId
        ])
        return (res.ok, res.ok ? "已移出本店" : res.error)
    }

    /// 调店：从 fromStoreId 移到 toStoreId（role 不传则服务端沿用/默认）
    func cloudTransferMemberStore(
        userId: String,
        fromStoreId: String? = nil,
        toStoreId: String,
        role: String? = nil
    ) async -> (ok: Bool, message: String) {
        guard hasCloudPermission("memberManage") else { return (false, "无权调动成员") }
        let fromId = resolveStoreId(fromStoreId)
        guard !fromId.isEmpty, !toStoreId.isEmpty else { return (false, "缺少门店（STORE_REQUIRED）") }
        var body: [String: Any] = [
            "userId": userId,
            "fromStoreId": fromId,
            "toStoreId": toStoreId
        ]
        if let role, !role.isEmpty { body["role"] = role }
        let res = await cloudPost(action: "transferMemberStore", body: body)
        return (res.ok, res.ok ? "已调店" : res.error)
    }

    /// 全局停用/启用账号（与按店停用、移出本店分开）
    func cloudDisableAccount(userId: String, active: Bool) async -> (ok: Bool, message: String) {
        guard isCloudBrandOwner else { return (false, "仅总账号可停用或启用账号") }
        let res = await cloudPost(action: "disableAccount", body: [
            "userId": userId,
            "active": active
        ])
        return (res.ok, res.ok ? (active ? "账号已启用" : "账号已停用") : res.error)
    }

    func cloudTransferBrandOwner(targetUserId: String, password: String) async -> (ok: Bool, message: String) {
        guard isCloudBrandOwner else { return (false, "仅总账号可转移品牌所有权") }
        let target = targetUserId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !target.isEmpty else { return (false, "请选择接收总账号的成员") }
        guard !password.isEmpty else { return (false, "请输入当前账号密码确认身份") }
        cloudSyncBusy = true
        defer { cloudSyncBusy = false }
        // 服务端读 toUserId（旧字段 targetUserId 服务端不认，已核对）
        let res = await cloudPost(action: "transferBrandOwner", body: [
            "toUserId": target,
            "password": password
        ])
        guard res.ok else { return (false, res.error) }
        _ = await cloudRefreshSession()
        showToast("已完成总账号转移")
        return (true, "转移成功")
    }

    func cloudDeleteAccount(mode: String, password: String, confirmBrandName: String = "") async -> (ok: Bool, message: String) {
        guard isCloudSignedIn else { return (false, "请先登录") }
        guard !password.isEmpty else { return (false, "请输入账号密码以确认注销") }
        var body: [String: Any] = [
            "mode": mode,
            "password": password
        ]
        if mode == "dissolveBrand" {
            body["confirmBrandName"] = confirmBrandName.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        cloudSyncBusy = true
        defer { cloudSyncBusy = false }
        let res = await cloudPost(action: "deleteAccount", body: body)
        guard res.ok else { return (false, res.error) }
        let prevStoreId = activeStoreId
        clearLocalCloudSessionState()
        offlineGuestMode = false
        cloudOfflineBanner = nil
        cloudAutoPushTask?.cancel()
        cloudAutoPushTask = nil
        userAiPushTask?.cancel()
        userAiPushTask = nil
        if mode == "dissolveBrand" && prevStoreId != "guest" {
            defaults.removeObject(forKey: cloudBaselineKey(for: prevStoreId))
            defaults.removeObject(forKey: cloudSyncMetaKey(for: prevStoreId))
            defaults.removeObject(forKey: aiChatStorageKey(for: prevStoreId))
            Self.writeBgData(nil, storeId: prevStoreId)
        }
        switchToStoreSandbox(storeId: "guest", initializeEmpty: false)
        state.account.loggedIn = false
        saveNow(triggerCloudPush: false)
        let msg = mode == "dissolveBrand" ? "品牌及账号已注销" : "个人账号已注销"
        showToast(msg)
        return (true, msg)
    }

    // MARK: - 字段白名单与 B1 作用域工具（保持独立辅助函数避免 Swift 类型检查超时）

    private static let syncPullBatchSize = 100
    private static let syncPushBatchSize = 25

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

    private func sanitizeScopedSettings(_ raw: [String: Any], scope: String) -> [String: Any] {
        let allowed = (scope == "brand") ? Self.brandSettingKeys : Self.storeSettingKeys
        var clean: [String: Any] = [:]
        for (k, v) in raw where allowed.contains(k) {
            if k == "printer", let rawPrinter = v as? [String: Any] {
                clean["printer"] = sanitizeSyncedPrinter(rawPrinter)
            } else {
                clean[k] = v
            }
        }
        return clean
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

    private func buildCloudPayload() -> [String: Any]? {
        guard let data = try? JSONEncoder().encode(state),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        let rawSettings = (obj["settings"] as? [String: Any]) ?? [:]
        let syncedSettings = sanitizeSyncedSettings(rawSettings)
        // origin 统一盖章：模型 origin 为 nil 时编码省略该键，基线却带章，
        // 表示不对称会恒判 dirty。payload 阶段统一补齐（store 保留，其余 brand）。
        let stampOrigin: ([[String: Any]]) -> [[String: Any]] = { arr in
            arr.map { item in
                var copy = item
                copy["origin"] = ((item["origin"] as? String) == "store") ? "store" : "brand"
                return copy
            }
        }
        return [
            "recipes": stampOrigin((obj["recipes"] as? [[String: Any]]) ?? []),
            "inventory": (obj["inventory"] as? [[String: Any]]) ?? [],
            "batches": (obj["batches"] as? [[String: Any]]) ?? [],
            "sopDocs": stampOrigin((obj["sopDocs"] as? [[String: Any]]) ?? []),
            "materialCatalog": (obj["materialCatalog"] as? [[String: Any]]) ?? [],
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
        for key in ["recipes", "inventory", "batches", "sopDocs", "materialCatalog", "stocktakeLogs"] {
            if let arr = payload[key] {
                mergedObj[key] = arr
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
        let res = await cloudIncrementalPull(silent: silent)
        return (res.ok, res.message)
    }

    @discardableResult
    func cloudPushData(force: Bool = false) async -> (ok: Bool, conflict: Bool, currentVersion: Int?, message: String) {
        let res = await cloudIncrementalPush(silent: false, force: force)
        let ver = max(cloudConfig.brandRev ?? 0, cloudConfig.storeRev ?? 0)
        return (res.ok, res.conflictCount > 0, ver, res.message)
    }

    // MARK: - B1 双游标增量同步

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


    // MARK: - 同步串行门与冲突明细

    /// push/pull 共用串行门：同一时刻只允许一个增量同步在跑，
    /// 后到触发排队等待（自动推送防抖只保留最新一次，天然合并）。
    /// ShopStore 为 @MainActor，轮询等待不会真正并发改状态。
    private func acquireCloudSyncGate() async {
        while cloudSyncGateBusy {
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        cloudSyncGateBusy = true
        cloudSyncBusy = true
    }

    private func releaseCloudSyncGate() {
        cloudSyncGateBusy = false
        cloudSyncBusy = false
    }

    private func cloudConflictKey() -> String {
        "teaspace_store_\(Self.sanitizeStoreId(activeStoreId))_cloud_conflicts_v1"
    }

    func loadCloudConflictDetails() -> [[String: Any]] {
        guard let data = defaults.data(forKey: cloudConflictKey()),
              let arr = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] else {
            return []
        }
        return arr
    }

    private func persistCloudConflictDetails(_ details: [[String: Any]]) {
        if details.isEmpty {
            defaults.removeObject(forKey: cloudConflictKey())
        } else if JSONSerialization.isValidJSONObject(details),
                  let data = try? JSONSerialization.data(withJSONObject: details) {
            defaults.set(data, forKey: cloudConflictKey())
        }
        cloudConflictSummary = Self.cloudConflictSummaryText(details)
    }

    /// 合并保存冲突明细（按 entityType:itemId 去重，新明细覆盖旧明细）
    func saveCloudConflictDetails(_ incoming: [[String: Any]]) {
        guard !incoming.isEmpty else { return }
        var byKey: [String: [String: Any]] = [:]
        for d in loadCloudConflictDetails() {
            if let et = d["entityType"] as? String, let id = d["itemId"] as? String {
                byKey["\(et):\(id)"] = d
            }
        }
        for d in incoming {
            if let et = d["entityType"] as? String, let id = d["itemId"] as? String {
                byKey["\(et):\(id)"] = d
            }
        }
        persistCloudConflictDetails(Array(byKey.values))
    }

    func clearCloudConflictDetails(keys: Set<String>? = nil) {
        guard let keys else {
            persistCloudConflictDetails([])
            return
        }
        guard !keys.isEmpty else { return }
        let kept = loadCloudConflictDetails().filter { d in
            guard let et = d["entityType"] as? String, let id = d["itemId"] as? String else { return false }
            return !keys.contains("\(et):\(id)")
        }
        persistCloudConflictDetails(kept)
    }

    func refreshCloudConflictSummary() {
        cloudConflictSummary = Self.cloudConflictSummaryText(loadCloudConflictDetails())
    }

    private static func cloudEntityLabel(_ entityType: String) -> String {
        switch entityType {
        case "recipe": return "品牌配方"
        case "storeRecipe": return "门店配方"
        case "sopDoc": return "品牌SOP"
        case "storeSopDoc": return "门店SOP"
        case "materialCatalog": return "物料目录"
        case "inventory": return "原料"
        case "batch": return "效期批次"
        case "stocktakeLog": return "盘点记录"
        case "brand_settings": return "品牌设置"
        case "store_settings": return "门店设置"
        default: return entityType
        }
    }

    private static func cloudConflictSummaryText(_ details: [[String: Any]]) -> String {
        guard !details.isEmpty else { return "" }
        let lines = details.prefix(12).map { d -> String in
            let entityType = (d["entityType"] as? String) ?? ""
            let itemId = (d["itemId"] as? String) ?? ""
            let serverItem = d["serverItem"] as? [String: Any]
            let serverData = serverItem?["data"] as? [String: Any]
            let localData = d["localData"] as? [String: Any]
            let name = ((localData?["name"] as? String) ?? (serverData?["name"] as? String)
                ?? (localData?["title"] as? String) ?? (serverData?["title"] as? String) ?? itemId)
            let baseRevText = (d["baseRev"] as? NSNumber).map { "本地基于 r\($0.intValue)" } ?? "本地无基线记录"
            let serverRev = (serverItem?["rev"] as? NSNumber)?.intValue ?? 0
            let deletedNote = ((serverItem?["deleted"] as? Bool) ?? false) ? "，云端已删除" : ""
            var diffNote = ""
            if let localData, let serverData, !((serverItem?["deleted"] as? Bool) ?? false) {
                diffNote = "\n  " + cloudConflictFieldDiffText(localData: localData, serverData: serverData)
            }
            return "· \(cloudEntityLabel(entityType))「\(name)」\(baseRevText)，云端 r\(serverRev)\(deletedNote)\(diffNote)"
        }
        var text = "共 \(details.count) 条：\n" + lines.joined(separator: "\n")
        if details.count > 12 {
            text += "\n· 其余 \(details.count - 12) 条略"
        }
        return text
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

    /// 基线写回只增不减：与磁盘现有基线合并，itemRevs 逐键取 max，
    /// payload 中 rev 更高一侧的数据优先，防止旧快照覆盖新基线导致 baseRev 回退。
    /// preferRemote 全量重建时传 mergeWithDisk: false。
    private func saveCloudBaseline(payload: [String: Any], itemRevs: [String: Int], mergeWithDisk: Bool = true) {
        var finalPayload = payload
        var finalRevs = itemRevs
        if mergeWithDisk {
            let disk = loadCloudBaseline()
            for (key, rev) in disk.itemRevs {
                finalRevs[key] = max(finalRevs[key] ?? 0, rev)
            }
            if let diskPayload = disk.payload {
                finalPayload = mergedBaselinePayload(
                    disk: diskPayload,
                    incoming: payload,
                    diskRevs: disk.itemRevs,
                    incomingRevs: itemRevs
                )
            }
        }
        let wrapped: [String: Any] = ["payload": finalPayload, "itemRevs": finalRevs]
        guard JSONSerialization.isValidJSONObject(wrapped),
              let data = try? JSONSerialization.data(withJSONObject: wrapped) else { return }
        defaults.set(data, forKey: cloudBaselineKey())
    }

    private func mergedBaselinePayload(
        disk: [String: Any],
        incoming: [String: Any],
        diskRevs: [String: Int],
        incomingRevs: [String: Int]
    ) -> [String: Any] {
        var merged = incoming
        for map in Self.cloudEntityMap {
            var arr = (merged[map.key] as? [[String: Any]]) ?? []
            let diskArr = filterItemsByOrigin((disk[map.key] as? [[String: Any]]) ?? [], originFilter: map.originFilter)
            for item in diskArr {
                guard let itemId = item["id"] as? String, !itemId.isEmpty else { continue }
                let revKey = "\(map.entityType):\(itemId)"
                // 磁盘 rev 更高才用磁盘数据；incoming rev 更高（含已删除）保持 incoming
                guard (diskRevs[revKey] ?? 0) > (incomingRevs[revKey] ?? 0) else { continue }
                let idx = arr.firstIndex { existing in
                    guard (existing["id"] as? String) == itemId else { return false }
                    if let originFilter = map.originFilter {
                        let itemOrigin = ((existing["origin"] as? String) == "store") ? "store" : "brand"
                        return itemOrigin == originFilter
                    }
                    return true
                }
                if let idx { arr[idx] = item } else { arr.append(item) }
            }
            merged[map.key] = arr
        }
        // settings：brand/store 两作用域分别按 rev 取高侧
        let diskSettings = (disk["settings"] as? [String: Any]) ?? [:]
        var mergedSettings = (merged["settings"] as? [String: Any]) ?? [:]
        for (entityType, scope) in [("brand_settings", "brand"), ("store_settings", "store")] {
            let revKey = "\(entityType):\(entityType)"
            if (diskRevs[revKey] ?? 0) > (incomingRevs[revKey] ?? 0) {
                for (k, v) in sanitizeScopedSettings(diskSettings, scope: scope) {
                    mergedSettings[k] = v
                }
            }
        }
        merged["settings"] = mergedSettings
        return merged
    }

    /// 跨端语义归一（与 Web normalizeForCloudCompare 同规则）：origin/updatedAt
    /// 不参与比对；缺失/null/空字符串/空数组/空对象等价；字符串 trim；
    /// favorite/isNew 的 false 与缺失等价；variants 仅一条且与顶层等价时
    /// 视为无 variants。返回 nil 表示该值归一后为空（应省略）。
    private static func normalizeForCloudCompare(_ value: Any?, key: String? = nil) -> Any? {
        if key == "origin" || key == "updatedAt" { return nil }
        guard let value, !(value is NSNull) else { return nil }
        if let s = value as? String {
            let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
            return t.isEmpty ? nil : t
        }
        if let num = value as? NSNumber {
            // JSONSerialization 中 Bool 与数字同为 NSNumber，靠 objCType 区分
            if String(cString: num.objCType) == "c" {
                if (key == "favorite" || key == "isNew") && !num.boolValue { return nil }
                return num.boolValue
            }
            return num
        }
        if let arr = value as? [Any] {
            let mapped = arr.compactMap { normalizeForCloudCompare($0) }
            return mapped.isEmpty ? nil : mapped
        }
        if let dict = value as? [String: Any] {
            var out: [String: Any] = [:]
            for (k, v) in dict {
                if let nv = normalizeForCloudCompare(v, key: k) {
                    out[k] = nv
                }
            }
            if let variants = out["variants"] as? [[String: Any]], variants.count == 1,
               let v = variants.first,
               (v["size"] as? String) == (out["size"] as? String),
               (v["ingredients"] as? String) == (out["ingredients"] as? String),
               (v["steps"] as? String) == (out["steps"] as? String) {
                out.removeValue(forKey: "variants")
            }
            return out.isEmpty ? nil : out
        }
        return value
    }

    private func canonicalJSON(_ obj: Any?) -> String {
        let normalized = Self.normalizeForCloudCompare(obj) ?? NSNull()
        guard JSONSerialization.isValidJSONObject(normalized),
              let data = try? JSONSerialization.data(withJSONObject: normalized, options: [.sortedKeys]),
              let str = String(data: data, encoding: .utf8) else {
            return ""
        }
        return str
    }

    /// 冲突字段级 diff（最多 3 个字段），帮用户区分假差异与真编辑。
    private static func cloudConflictFieldDiffText(localData: [String: Any], serverData: [String: Any]) -> String {
        let local = (normalizeForCloudCompare(localData) as? [String: Any]) ?? [:]
        let server = (normalizeForCloudCompare(serverData) as? [String: Any]) ?? [:]
        let keys = Set(local.keys).union(server.keys).sorted()
        func fmt(_ v: Any?) -> String {
            guard let v else { return "（空）" }
            let s: String
            if let str = v as? String {
                s = str
            } else if JSONSerialization.isValidJSONObject(v),
                      let data = try? JSONSerialization.data(withJSONObject: v, options: [.sortedKeys]),
                      let str = String(data: data, encoding: .utf8) {
                s = str
            } else {
                s = "\(v)"
            }
            return s.count > 24 ? String(s.prefix(24)) + "…" : s
        }
        func encode(_ v: Any?) -> String {
            guard let v else { return "null" }
            if let s = v as? String { return "\"" + s + "\"" }
            if JSONSerialization.isValidJSONObject(v),
               let data = try? JSONSerialization.data(withJSONObject: v, options: [.sortedKeys]),
               let str = String(data: data, encoding: .utf8) {
                return str
            }
            return "\(v)"
        }
        var diffs: [String] = []
        for k in keys where encode(local[k]) != encode(server[k]) {
            diffs.append("\(k)：本地「\(fmt(local[k]))」/ 云端「\(fmt(server[k]))」")
        }
        if diffs.isEmpty { return "差异字段：无（语义等价，疑似表示差异）" }
        var text = "差异字段：" + diffs.prefix(3).joined(separator: "；")
        if diffs.count > 3 { text += " 等 \(diffs.count) 个" }
        return text
    }

    private func filterItemsByOrigin(_ arr: [[String: Any]], originFilter: String?) -> [[String: Any]] {
        guard let originFilter else { return arr }
        return arr.filter { item in
            let itemOrigin = ((item["origin"] as? String) == "store") ? "store" : "brand"
            return itemOrigin == originFilter
        }
    }

    private func computeIncrementalChanges(
        baseline: [String: Any]?,
        current: [String: Any],
        itemRevs: [String: Int],
        onlyPermitted: Bool = true
    ) -> [[String: Any]] {
        var changes: [[String: Any]] = []
        let base = baseline ?? [:]

        for map in Self.cloudEntityMap {
            if onlyPermitted, let perm = Self.cloudEntityPermMap[map.entityType], !hasCloudPermission(perm) {
                continue
            }
            let prevArr = filterItemsByOrigin((base[map.key] as? [[String: Any]]) ?? [], originFilter: map.originFilter)
            let curArr = filterItemsByOrigin((current[map.key] as? [[String: Any]]) ?? [], originFilter: map.originFilter)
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
                        "data": stampedOriginData(item, originFilter: map.originFilter),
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
            let prevSettings = (base["settings"] as? [String: Any]) ?? [:]
            let curBrandSettings = sanitizeScopedSettings(curSettings, scope: "brand")
            let prevBrandSettings = sanitizeScopedSettings(prevSettings, scope: "brand")
            if (!onlyPermitted || hasCloudPermission("brandSettingsWrite")) &&
                canonicalJSON(prevBrandSettings) != canonicalJSON(curBrandSettings) {
                var ch: [String: Any] = [
                    "entityType": "brand_settings",
                    "itemId": "brand_settings",
                    "data": curBrandSettings,
                    "deleted": false
                ]
                if let baseRev = itemRevs["brand_settings:brand_settings"] {
                    ch["baseRev"] = baseRev
                }
                changes.append(ch)
            }

            let curStoreSettings = sanitizeScopedSettings(curSettings, scope: "store")
            let prevStoreSettings = sanitizeScopedSettings(prevSettings, scope: "store")
            if (!onlyPermitted || hasCloudPermission("storeSettingsManage")) &&
                canonicalJSON(prevStoreSettings) != canonicalJSON(curStoreSettings) {
                var ch: [String: Any] = [
                    "entityType": "store_settings",
                    "itemId": "store_settings",
                    "data": curStoreSettings,
                    "deleted": false
                ]
                if let baseRev = itemRevs["store_settings:store_settings"] {
                    ch["baseRev"] = baseRev
                }
                changes.append(ch)
            }
        }
        return changes
    }

    private func stampedOriginData(_ data: [String: Any], originFilter: String?) -> [String: Any] {
        guard let originFilter else { return data }
        var copy = data
        copy["origin"] = originFilter
        return copy
    }

    private func applyItemToBaselinePayload(
        _ baselinePayload: inout [String: Any],
        entityType: String,
        itemId: String,
        deleted: Bool,
        data: [String: Any]?
    ) {
        if entityType == "brand_settings" || entityType == "store_settings" || entityType == "settings" {
            if !deleted, let data {
                var mergedSettings = (baselinePayload["settings"] as? [String: Any]) ?? [:]
                let clean: [String: Any]
                if entityType == "brand_settings" {
                    clean = sanitizeScopedSettings(data, scope: "brand")
                } else if entityType == "store_settings" {
                    clean = sanitizeScopedSettings(data, scope: "store")
                } else {
                    clean = sanitizeSyncedSettings(data)
                }
                for (k, v) in clean {
                    mergedSettings[k] = v
                }
                baselinePayload["settings"] = mergedSettings
            }
            return
        }
        guard let map = Self.cloudEntityMap.first(where: { $0.entityType == entityType }) else { return }
        var arr = (baselinePayload[map.key] as? [[String: Any]]) ?? []
        let idx = arr.firstIndex { item in
            guard (item["id"] as? String) == itemId else { return false }
            if let originFilter = map.originFilter {
                let itemOrigin = ((item["origin"] as? String) == "store") ? "store" : "brand"
                return itemOrigin == originFilter
            }
            return true
        }
        if deleted {
            if let idx { arr.remove(at: idx) }
        } else if let data {
            let stamped = stampedOriginData(data, originFilter: map.originFilter)
            if let idx { arr[idx] = stamped } else { arr.insert(stamped, at: 0) }
        }
        baselinePayload[map.key] = arr
    }

    private func emptyBaselinePayload() -> [String: Any] {
        var empty: [String: Any] = [:]
        for key in ["recipes", "inventory", "batches", "sopDocs", "materialCatalog", "stocktakeLogs"] {
            empty[key] = [[String: Any]]()
        }
        empty["settings"] = [String: Any]()
        return empty
    }

    /// settings 基线自愈：brand/store_settings 是整包覆盖实体。若基线 itemRevs 缺键
    /// （存量数据：基线 payload 有 settings 但从未记录 rev），推送必因 baseRev 缺失冲突，
    /// 拉取又因 dirty 跳过永远补不上 rev、游标越过后死循环。此时用服务端 serverItem
    /// 补记 rev 并把基线 settings 对齐为服务端版本，本地当前设置保留，下一次推送
    /// 带着正确 baseRev 正常应用（settings 按 last-write-wins）。仅限缺键场景：
    /// baseRev 已存在但落后于服务端的是真并发，仍走冲突弹窗，不自动覆盖。
    @discardableResult
    private func healSettingsBaseline(
        entityType: String,
        serverItem: [String: Any]?,
        baselinePayload: inout [String: Any],
        itemRevs: inout [String: Int]
    ) -> Bool {
        guard entityType == "brand_settings" || entityType == "store_settings",
              let serverItem,
              !((serverItem["deleted"] as? Bool) ?? false),
              let data = serverItem["data"] as? [String: Any] else { return false }
        let serverRev = intValue(serverItem["rev"], default: 0)
        guard serverRev > 0 else { return false }
        let scope = (entityType == "brand_settings") ? "brand" : "store"
        let keys = (entityType == "brand_settings") ? Self.brandSettingKeys : Self.storeSettingKeys
        var mergedSettings = (baselinePayload["settings"] as? [String: Any]) ?? [:]
        // 基线该作用域键先清后填，与服务端版本严格一致，避免残留旧键造成假差异
        for k in keys { mergedSettings.removeValue(forKey: k) }
        for (k, v) in sanitizeScopedSettings(data, scope: scope) {
            mergedSettings[k] = v
        }
        baselinePayload["settings"] = mergedSettings
        let revKey = "\(entityType):\(entityType)"
        itemRevs[revKey] = max(itemRevs[revKey] ?? 0, serverRev)
        return true
    }


    /// 存量冲突明细自愈：上一版已记录的 settings 缺基线冲突（明细 baseRev 缺失/0、
    /// serverItem 带服务端 rev），游标已越过该条、拉取补不到，推送自愈也可能因
    /// 重试失败没清掉。手动同步（pull/push）开始时先用明细里的 serverItem 补记
    /// 基线并清除明细，随后推送带正确 baseRev 应用，不再弹窗。
    /// 明细 baseRev > 0 的是真并发，不动，仍走冲突弹窗。
    @discardableResult
    private func healStoredSettingsConflicts() -> Int {
        let details = loadCloudConflictDetails()
        guard !details.isEmpty else { return 0 }
        let baseline = loadCloudBaseline()
        var nextBaseline = baseline.payload ?? emptyBaselinePayload()
        var nextRevs = baseline.itemRevs
        var healedKeys = Set<String>()
        for d in details {
            guard let et = d["entityType"] as? String,
                  et == "brand_settings" || et == "store_settings",
                  let id = d["itemId"] as? String else { continue }
            let storedBaseRev = (d["baseRev"] as? NSNumber)?.intValue ?? 0
            guard storedBaseRev == 0 else { continue }
            if healSettingsBaseline(entityType: et, serverItem: d["serverItem"] as? [String: Any], baselinePayload: &nextBaseline, itemRevs: &nextRevs) {
                healedKeys.insert("\(et):\(id)")
            }
        }
        guard !healedKeys.isEmpty else { return 0 }
        saveCloudBaseline(payload: nextBaseline, itemRevs: nextRevs)
        clearCloudConflictDetails(keys: healedKeys)
        if loadCloudConflictDetails().isEmpty && (cloudConfig.conflictVersion ?? 0) > 0 {
            var cfg = cloudConfig
            cfg.conflictVersion = 0
            cfg.lastPushError = ""
            saveCloudConfig(cfg)
        }
        return healedKeys.count
    }

    /// 手动同步：先拉后推。存量 settings 缺基线冲突在 pull/push 开始时自愈清除，
    /// 返回剩余冲突条数（>0 时 UI 才弹冲突窗）。
    @discardableResult
    func cloudManualSync() async -> Int {
        let pullRes = await cloudIncrementalPull()
        guard pullRes.ok, !isCloudReadOnly else {
            return (cloudConfig.conflictVersion ?? 0) > 0 ? 1 : 0
        }
        let pushRes = await cloudIncrementalPush()
        return pushRes.conflictCount
    }

    private func applyIncrementalItems(
        _ items: [[String: Any]],
        itemRevs: [String: Int],
        baselinePayload: [String: Any],
        dirtyKeys: Set<String>
    ) -> (changed: Bool, itemRevs: [String: Int], baselinePayload: [String: Any], skippedDirtyCount: Int, skippedDirtyDetails: [[String: Any]], appliedKeys: Set<String>) {
        guard !items.isEmpty else { return (false, itemRevs, baselinePayload, 0, [], []) }
        var nextRevs = itemRevs
        var nextBaseline = baselinePayload
        var changed = false
        var skippedDirtyCount = 0
        var skippedDirtyDetails: [[String: Any]] = []
        var appliedKeys = Set<String>()
        guard var draft = buildCloudPayload() else { return (false, itemRevs, baselinePayload, 0, [], []) }

        for row in items {
            guard let entityType = row["entityType"] as? String,
                  let itemId = row["itemId"] as? String,
                  !entityType.isEmpty, !itemId.isEmpty else { continue }
            let revKey = "\(entityType):\(itemId)"
            if dirtyKeys.contains(revKey) {
                // settings 缺基线 rev 时自愈补记（见 healSettingsBaseline），
                // 不应用云端设置到本地、不记冲突，本地设置下次推送带正确 baseRev 应用
                if itemRevs[revKey] == nil,
                   healSettingsBaseline(entityType: entityType, serverItem: row, baselinePayload: &nextBaseline, itemRevs: &nextRevs) {
                    appliedKeys.insert(revKey)
                    continue
                }
                // 本地 dirty 条目不应用云端数据，但记录服务端 rev 与 serverItem 到冲突存储，
                // 避免游标越过后基线永远停在旧 rev、重试死循环且无明细可查
                skippedDirtyCount += 1
                var detail: [String: Any] = [
                    "entityType": entityType,
                    "itemId": itemId,
                    "baseRev": itemRevs[revKey] ?? 0,
                    "serverItem": row
                ]
                if entityType == "brand_settings" || entityType == "store_settings" {
                    let scope = (entityType == "brand_settings") ? "brand" : "store"
                    detail["localData"] = sanitizeScopedSettings((draft["settings"] as? [String: Any]) ?? [:], scope: scope)
                } else if let map = Self.cloudEntityMap.first(where: { $0.entityType == entityType }),
                          let arr = draft[map.key] as? [[String: Any]],
                          let localItem = arr.first(where: { item in
                              guard (item["id"] as? String) == itemId else { return false }
                              if let originFilter = map.originFilter {
                                  return (((item["origin"] as? String) == "store") ? "store" : "brand") == originFilter
                              }
                              return true
                          }) {
                    detail["localData"] = localItem
                }
                skippedDirtyDetails.append(detail)
                continue
            }
            appliedKeys.insert(revKey)
            let deleted = (row["deleted"] as? Bool) ?? false
            let rev = intValue(row["rev"], default: 0)
            nextRevs[revKey] = rev
            let data = row["data"] as? [String: Any]
            applyItemToBaselinePayload(&nextBaseline, entityType: entityType, itemId: itemId, deleted: deleted, data: data)

            if entityType == "brand_settings" || entityType == "store_settings" || entityType == "settings" {
                if !deleted, let data {
                    var mergedSettings = (draft["settings"] as? [String: Any]) ?? [:]
                    let clean: [String: Any]
                    if entityType == "brand_settings" {
                        clean = sanitizeScopedSettings(data, scope: "brand")
                    } else if entityType == "store_settings" {
                        clean = sanitizeScopedSettings(data, scope: "store")
                    } else {
                        clean = sanitizeSyncedSettings(data)
                    }
                    for (k, v) in clean {
                        mergedSettings[k] = v
                    }
                    draft["settings"] = mergedSettings
                    changed = true
                }
                continue
            }
            guard let map = Self.cloudEntityMap.first(where: { $0.entityType == entityType }) else { continue }
            var arr = (draft[map.key] as? [[String: Any]]) ?? []
            let idx = arr.firstIndex { item in
                guard (item["id"] as? String) == itemId else { return false }
                if let originFilter = map.originFilter {
                    let itemOrigin = ((item["origin"] as? String) == "store") ? "store" : "brand"
                    return itemOrigin == originFilter
                }
                return true
            }
            if deleted {
                if let idx { arr.remove(at: idx); changed = true }
            } else if let data {
                let stamped = stampedOriginData(data, originFilter: map.originFilter)
                if let idx { arr[idx] = stamped } else { arr.insert(stamped, at: 0) }
                changed = true
            }
            draft[map.key] = arr
        }

        if changed {
            applyCloudPayload(draft, storeName: cloudStore?.name, version: max(cloudConfig.brandRev ?? 0, cloudConfig.storeRev ?? 0))
        }
        return (changed, nextRevs, nextBaseline, skippedDirtyCount, skippedDirtyDetails, appliedKeys)
    }

    @discardableResult
    func cloudIncrementalPull(silent: Bool = false, preferRemote: Bool = false, isStoreMismatchRetry: Bool = false) async -> (ok: Bool, mode: String, message: String) {
        guard isCloudSignedIn else { return (false, "incremental", "请先登录门店云账号") }
        await acquireCloudSyncGate()
        var gateReleased = false
        defer { if !gateReleased { releaseCloudSyncGate() } }
        let syncStoreId = currentCloudStoreId
        if !preferRemote { healStoredSettingsConflicts() }

        var brandSinceRev = preferRemote ? 0 : (cloudConfig.brandRev ?? 0)
        var brandSinceEntityType = ""
        var brandSinceItemId = ""
        var storeSinceRev = preferRemote ? 0 : (cloudConfig.storeRev ?? 0)
        var storeSinceEntityType = ""
        var storeSinceItemId = ""
        var brandRev = brandSinceRev
        var storeRev = storeSinceRev
        var hasMoreBrand = true
        var hasMoreStore = true
        var guardPages = 0

        let baseline = loadCloudBaseline()
        var itemRevs = preferRemote ? [:] : baseline.itemRevs
        var nextBaseline = preferRemote ? emptyBaselinePayload() : (baseline.payload ?? emptyBaselinePayload())
        var dirtyKeys = Set<String>()
        if !preferRemote && !isCloudReadOnly && cloudConfig.hasPendingPush, let currentPayload = buildCloudPayload() {
            let localChanges = computeIncrementalChanges(
                baseline: baseline.payload,
                current: currentPayload,
                itemRevs: baseline.itemRevs,
                onlyPermitted: true
            )
            for ch in localChanges {
                if let et = ch["entityType"] as? String, let id = ch["itemId"] as? String {
                    dirtyKeys.insert("\(et):\(id)")
                }
            }
        }
        var totalItems = 0
        var totalSkippedDirty = 0
        var allSkippedDirtyDetails: [[String: Any]] = []
        var allAppliedKeys = Set<String>()

        while (hasMoreBrand || hasMoreStore) && guardPages < 50 {
            guardPages += 1
            var body: [String: Any] = [
                "storeId": syncStoreId,
                "brandSinceRev": brandSinceRev,
                "storeSinceRev": storeSinceRev,
                "limit": Self.syncPullBatchSize
            ]
            if !brandSinceItemId.isEmpty {
                body["brandSinceEntityType"] = brandSinceEntityType
                body["brandSinceItemId"] = brandSinceItemId
            }
            if !storeSinceItemId.isEmpty {
                body["storeSinceEntityType"] = storeSinceEntityType
                body["storeSinceItemId"] = storeSinceItemId
            }

            let res = await cloudPost(action: "syncPull", body: body)
            guard res.ok else {
                // STORE_MISMATCH：自动 switchStore 对齐服务端当前店后重试一次
                if !isStoreMismatchRetry, let serverId = storeMismatchServerId(res), serverId != activeStoreId {
                    gateReleased = true
                    releaseCloudSyncGate()
                    let switched = await cloudSwitchStore(storeId: serverId, skipPendingPush: true)
                    if switched.ok {
                        return await cloudIncrementalPull(silent: silent, preferRemote: preferRemote, isStoreMismatchRetry: true)
                    }
                    return (false, "incremental", switched.message)
                }
                if !silent { showToast("增量拉取失败：\(res.error)", isError: true) }
                return (false, "incremental", res.error)
            }
            // 拉取响应 storeId 与本地沙盒不一致：拒绝合并，禁止串店
            if let respStoreId = res.json["storeId"] as? String, !respStoreId.isEmpty, respStoreId != activeStoreId {
                if !isStoreMismatchRetry {
                    gateReleased = true
                    releaseCloudSyncGate()
                    let switched = await cloudSwitchStore(storeId: respStoreId, skipPendingPush: true)
                    if switched.ok {
                        return await cloudIncrementalPull(silent: silent, preferRemote: preferRemote, isStoreMismatchRetry: true)
                    }
                    return (false, "incremental", switched.message)
                }
                return (false, "incremental", "拉取门店与本地不一致，已拒绝合并")
            }

            if let role = res.json["role"] as? String, !role.isEmpty {
                var cfg = cloudConfig
                cfg.role = role
                if let perms = res.json["permissions"] as? [String] {
                    cfg.permissions = perms
                    cloudPermissions = perms
                }
                if let bId = res.json["brandId"] as? String { cfg.brandId = bId }
                if let bName = res.json["brandName"] as? String { cfg.brandName = bName }
                saveCloudConfig(cfg)
            }

            let brandItems = (res.json["brandItems"] as? [[String: Any]]) ?? []
            let storeItems = (res.json["storeItems"] as? [[String: Any]]) ?? []
            let combined = brandItems + storeItems
            totalItems += combined.count
            if !combined.isEmpty {
                let applied = applyIncrementalItems(
                    combined,
                    itemRevs: itemRevs,
                    baselinePayload: nextBaseline,
                    dirtyKeys: dirtyKeys
                )
                itemRevs = applied.itemRevs
                nextBaseline = applied.baselinePayload
                totalSkippedDirty += applied.skippedDirtyCount
                allSkippedDirtyDetails.append(contentsOf: applied.skippedDirtyDetails)
                allAppliedKeys.formUnion(applied.appliedKeys)
            }

            brandRev = max(brandRev, intValue(res.json["brandRev"], default: brandRev))
            storeRev = max(storeRev, intValue(res.json["storeRev"], default: storeRev))

            let nextBrandCursor = (res.json["nextBrandCursor"] as? [String: Any]) ?? [:]
            let nextBRev = intValue(nextBrandCursor["sinceRev"], default: brandSinceRev)
            let nextBET = (nextBrandCursor["sinceEntityType"] as? String) ?? brandSinceEntityType
            let nextBID = (nextBrandCursor["sinceItemId"] as? String) ?? brandSinceItemId
            let brandAdvanced = nextBRev > brandSinceRev || (nextBRev == brandSinceRev && !nextBID.isEmpty && (nextBID != brandSinceItemId || nextBET != brandSinceEntityType))
            hasMoreBrand = ((res.json["hasMoreBrand"] as? Bool) ?? false) && brandAdvanced
            brandSinceRev = nextBRev
            brandSinceEntityType = nextBET
            brandSinceItemId = nextBID

            let nextStoreCursor = (res.json["nextStoreCursor"] as? [String: Any]) ?? [:]
            let nextSRev = intValue(nextStoreCursor["sinceRev"], default: storeSinceRev)
            let nextSET = (nextStoreCursor["sinceEntityType"] as? String) ?? storeSinceEntityType
            let nextSID = (nextStoreCursor["sinceItemId"] as? String) ?? storeSinceItemId
            let storeAdvanced = nextSRev > storeSinceRev || (nextSRev == storeSinceRev && !nextSID.isEmpty && (nextSID != storeSinceItemId || nextSET != storeSinceEntityType))
            hasMoreStore = ((res.json["hasMoreStore"] as? Bool) ?? false) && storeAdvanced
            storeSinceRev = nextSRev
            storeSinceEntityType = nextSET
            storeSinceItemId = nextSID
        }

        if hasMoreBrand || hasMoreStore {
            if !silent {
                showToast("云端数据量较大，本次拉取未完成（品牌 v\(brandRev) / 门店 v\(storeRev)），请再次拉取", isError: true)
            }
            return (false, "incremental", "拉取未完成，请重试")
        }
        if preferRemote && totalItems == 0 {
            // 空云端保护（P2）：云端无数据时不清空本地，避免错登账号/新品牌误清
            let localPayload = buildCloudPayload() ?? [:]
            let localCount = ["recipes", "inventory", "batches", "sopDocs", "materialCatalog", "stocktakeLogs"]
                .reduce(0) { $0 + ((localPayload[$1] as? [[String: Any]])?.count ?? 0) }
            if localCount > 0 {
                if !silent {
                    showToast("云端暂无数据，已保留本地数据，未执行「采用云端数据」", isError: true)
                }
                return (false, "incremental", "云端暂无数据，已保留本地数据")
            }
        }
        if preferRemote {
            applyCloudPayload(nextBaseline, storeName: cloudStore?.name, version: max(brandRev, storeRev))
            clearCloudConflictDetails()
        } else {
            if !allSkippedDirtyDetails.isEmpty {
                saveCloudConflictDetails(allSkippedDirtyDetails)
            }
            clearCloudConflictDetails(keys: allAppliedKeys)
        }
        saveCloudBaseline(payload: nextBaseline, itemRevs: itemRevs, mergeWithDisk: !preferRemote)
        let keepPending = !dirtyKeys.isEmpty
        var cfg = cloudConfig
        cfg.syncMode = "incremental"
        cfg.brandRev = brandRev
        cfg.storeRev = storeRev
        cfg.syncRev = storeRev
        cfg.dataVersion = max(brandRev, storeRev)
        cfg.lastSyncAt = DateHelper.formatDateTime(Date())
        cfg.pendingPush = keepPending
        if totalSkippedDirty > 0 {
            cfg.conflictVersion = max(brandRev, storeRev)
            cfg.lastPushError = "\(totalSkippedDirty) 条记录存在并发冲突"
        } else if !keepPending {
            cfg.pendingAt = ""
            cfg.lastPushError = ""
            cfg.conflictVersion = 0
            clearCloudConflictDetails()
        }
        saveCloudConfig(cfg)
        cloudOfflineBanner = nil
        if !silent {
            if preferRemote {
                showToast("已采用云端数据（品牌 v\(brandRev) / 门店 v\(storeRev)）")
            } else if totalSkippedDirty > 0 {
                showToast("已拉取云端更新，保留 \(totalSkippedDirty) 条本地待推送修改")
            } else {
                showToast(totalItems > 0 ? "已增量同步 \(totalItems) 条数据（品牌 v\(brandRev) / 门店 v\(storeRev)）" : "已是最新状态（品牌 v\(brandRev) / 门店 v\(storeRev)）")
            }
        }
        return (true, "incremental", "已增量同步（品牌 v\(brandRev) / 门店 v\(storeRev)）")
    }

    @discardableResult
    func cloudIncrementalPush(silent: Bool = false, force: Bool = false, isStoreMismatchRetry: Bool = false) async -> (ok: Bool, mode: String, appliedCount: Int, conflictCount: Int, message: String) {
        guard isCloudSignedIn else { return (false, "incremental", 0, 0, "请先登录门店云账号") }
        guard !isCloudReadOnly else { return (false, "incremental", 0, 0, "当前为只读账号，无法推送数据") }
        await acquireCloudSyncGate()
        var gateReleased = false
        defer { if !gateReleased { releaseCloudSyncGate() } }
        let syncStoreId = currentCloudStoreId
        if !force { healStoredSettingsConflicts() }
        guard let currentPayload = buildCloudPayload() else {
            return (false, "incremental", 0, 0, "序列化门店数据失败")
        }

        let baseline = loadCloudBaseline()
        var changes = computeIncrementalChanges(
            baseline: baseline.payload,
            current: currentPayload,
            itemRevs: baseline.itemRevs,
            onlyPermitted: true
        )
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
            clearCloudConflictDetails()
            cloudOfflineBanner = nil
            return (true, "incremental", 0, 0, "无本地变更")
        }

        var nextRevs = baseline.itemRevs
        var nextBaseline = baseline.payload ?? emptyBaselinePayload()
        var brandRev = cloudConfig.brandRev ?? 0
        var storeRev = cloudConfig.storeRev ?? 0
        var totalApplied = 0
        var totalConflicts = 0
        var totalRejected = 0
        var allConflictDetails: [[String: Any]] = []
        var allAppliedKeys = Set<String>()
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

            var res = await cloudPost(action: "syncPush", body: [
                "storeId": syncStoreId,
                "clientId": clientId,
                "changes": batch
            ])
            // SYNC_BUSY 退避重试：0.7 / 1.5 / 3 秒（silent 失败不弹红条，见下方 toast 条件）
            for delayMs in [700, 1500, 3000] {
                guard !res.ok && (res.json["code"] as? String) == "SYNC_BUSY" else { break }
                try? await Task.sleep(nanoseconds: UInt64(delayMs) * 1_000_000)
                res = await cloudPost(action: "syncPush", body: [
                    "storeId": syncStoreId,
                    "clientId": clientId,
                    "changes": batch
                ])
            }
            guard res.ok else {
                // STORE_MISMATCH 且尚未应用任何批次：对齐服务端当前店后整批重试一次
                // （已应用过批次时不自动切店，避免本地沙盒与已推送数据错位）
                if !isStoreMismatchRetry, totalApplied == 0,
                   let serverId = storeMismatchServerId(res), serverId != activeStoreId {
                    gateReleased = true
                    releaseCloudSyncGate()
                    let switched = await cloudSwitchStore(storeId: serverId, skipPendingPush: true)
                    if switched.ok {
                        return await cloudIncrementalPush(silent: silent, force: force, isStoreMismatchRetry: true)
                    }
                    return (false, "incremental", 0, 0, switched.message)
                }
                if totalApplied > 0 {
                    saveCloudBaseline(payload: nextBaseline, itemRevs: nextRevs)
                }
                if res.statusCode != 401 && res.statusCode != 403 {
                    var cfg = cloudConfig
                    cfg.syncMode = "incremental"
                    cfg.brandRev = brandRev
                    cfg.storeRev = storeRev
                    cfg.syncRev = storeRev
                    cfg.dataVersion = max(brandRev, storeRev)
                    cfg.pendingPush = true
                    cfg.pendingAt = cfg.pendingAt?.isEmpty == false ? cfg.pendingAt : DateHelper.formatDateTime(Date())
                    cfg.lastPushError = res.error
                    saveCloudConfig(cfg)
                    cloudOfflineBanner = "云端暂不可用，本地改动已暂存待同步"
                }
                if !silent { showToast("增量推送失败：\(res.error)", isError: true) }
                return (false, "incremental", totalApplied, totalConflicts, res.error)
            }

            // 推送响应 storeId 与本地沙盒不一致：不更新基线，保留待推送并报错（防串店基线污染）
            if let respStoreId = res.json["storeId"] as? String, !respStoreId.isEmpty, respStoreId != activeStoreId {
                var cfg = cloudConfig
                cfg.pendingPush = true
                cfg.lastPushError = "推送门店与本地不一致，已保留待推送"
                saveCloudConfig(cfg)
                if !silent { showToast("推送门店与本地不一致，已保留待推送，请切换门店后重试", isError: true) }
                return (false, "incremental", totalApplied, totalConflicts, "推送门店与本地不一致")
            }
            let appliedList = (res.json["applied"] as? [[String: Any]]) ?? []
            for a in appliedList {
                guard let et = a["entityType"] as? String,
                      let id = a["itemId"] as? String else { continue }
                let revKey = "\(et):\(id)"
                let rev = intValue(a["rev"], default: 0)
                if rev > 0 {
                    nextRevs[revKey] = rev
                }
                let deleted = (a["deleted"] as? Bool) ?? false
                let sentData = batchByKey[revKey]?["data"] as? [String: Any]
                applyItemToBaselinePayload(&nextBaseline, entityType: et, itemId: id, deleted: deleted, data: sentData)
            }
            var conflicts = (res.json["conflicts"] as? [[String: Any]]) ?? []
            let rejected = (res.json["rejected"] as? [[String: Any]]) ?? []
            for a in appliedList {
                if let et = a["entityType"] as? String, let id = a["itemId"] as? String {
                    allAppliedKeys.insert("\(et):\(id)")
                }
            }
            // settings 缺基线 rev 的冲突自愈：补记服务端 rev/基线后带正确 baseRev 重试一次，
            // 避免存量用户必须手动强制覆盖。游标已越过该条时拉取补不到，只能在推送侧补。
            if !force && !conflicts.isEmpty {
                var healable: [[String: Any]] = []
                var remaining: [[String: Any]] = []
                for c in conflicts {
                    let key = "\((c["entityType"] as? String) ?? ""):\((c["itemId"] as? String) ?? "")"
                    if let et = c["entityType"] as? String,
                       let sent = batchByKey[key], sent["baseRev"] == nil,
                       healSettingsBaseline(entityType: et, serverItem: c["serverItem"] as? [String: Any], baselinePayload: &nextBaseline, itemRevs: &nextRevs) {
                        var retry = sent
                        retry["baseRev"] = intValue((c["serverItem"] as? [String: Any])?["rev"], default: 0)
                        healable.append(retry)
                    } else {
                        remaining.append(c)
                    }
                }
                if !healable.isEmpty {
                    var retryRes = await cloudPost(action: "syncPush", body: [
                        "storeId": syncStoreId,
                        "clientId": clientId,
                        "changes": healable
                    ])
                    // 自愈重试同样走 SYNC_BUSY 退避，避免繁忙一次就把冲突留给弹窗
                    for delayMs in [700, 1500, 3000] {
                        guard !retryRes.ok && (retryRes.json["code"] as? String) == "SYNC_BUSY" else { break }
                        try? await Task.sleep(nanoseconds: UInt64(delayMs) * 1_000_000)
                        retryRes = await cloudPost(action: "syncPush", body: [
                            "storeId": syncStoreId,
                            "clientId": clientId,
                            "changes": healable
                        ])
                    }
                    if retryRes.ok {
                        let retryApplied = (retryRes.json["applied"] as? [[String: Any]]) ?? []
                        for a in retryApplied {
                            guard let et = a["entityType"] as? String,
                                  let id = a["itemId"] as? String else { continue }
                            let revKey = "\(et):\(id)"
                            let rev = intValue(a["rev"], default: 0)
                            if rev > 0 { nextRevs[revKey] = rev }
                            allAppliedKeys.insert(revKey)
                            let deleted = (a["deleted"] as? Bool) ?? false
                            let sentData = batchByKey[revKey]?["data"] as? [String: Any]
                            applyItemToBaselinePayload(&nextBaseline, entityType: et, itemId: id, deleted: deleted, data: sentData)
                        }
                        totalApplied += retryApplied.count
                        brandRev = max(brandRev, intValue(retryRes.json["brandRev"], default: brandRev))
                        storeRev = max(storeRev, intValue(retryRes.json["storeRev"], default: storeRev))
                        conflicts = remaining + ((retryRes.json["conflicts"] as? [[String: Any]]) ?? [])
                    }
                    // 重试失败（网络等）：基线已补记，下次推送自然带正确 baseRev；
                    // 本次保留原冲突明细与待推送状态（conflicts 不变）
                }
            }
            for c in conflicts {
                var detail = c
                if let et = c["entityType"] as? String, let id = c["itemId"] as? String,
                   let localData = batchByKey["\(et):\(id)"]?["data"] as? [String: Any] {
                    detail["localData"] = localData
                }
                allConflictDetails.append(detail)
            }
            totalApplied += appliedList.count
            totalConflicts += conflicts.count
            totalRejected += rejected.count
            brandRev = max(brandRev, intValue(res.json["brandRev"], default: brandRev))
            storeRev = max(storeRev, intValue(res.json["storeRev"], default: storeRev))
            saveCloudBaseline(payload: nextBaseline, itemRevs: nextRevs)
            offset = end
        }

        var cfg = cloudConfig
        cfg.syncMode = "incremental"
        cfg.brandRev = brandRev
        cfg.storeRev = storeRev
        cfg.syncRev = storeRev
        cfg.dataVersion = max(brandRev, storeRev)
        cfg.lastSyncAt = DateHelper.formatDateTime(Date())
        cfg.pendingPush = totalConflicts > 0 || totalRejected > 0 // 与 Web 对齐：被拒绝的变更也保留待推送
        cfg.pendingAt = (totalConflicts == 0 && totalRejected == 0) ? "" : (cfg.pendingAt ?? DateHelper.formatDateTime(Date()))
        if totalConflicts > 0 {
            cfg.lastPushError = "\(totalConflicts) 条记录存在并发冲突"
        } else if totalRejected > 0 {
            cfg.lastPushError = "\(totalRejected) 条记录因权限不足未同步"
        } else {
            cfg.lastPushError = ""
        }
        cfg.conflictVersion = totalConflicts == 0 ? 0 : max(brandRev, storeRev)
        saveCloudConfig(cfg)
        if totalConflicts > 0 {
            saveCloudConflictDetails(allConflictDetails)
            clearCloudConflictDetails(keys: allAppliedKeys)
        } else {
            clearCloudConflictDetails()
        }
        if totalConflicts == 0 { cloudOfflineBanner = nil }
        if !silent {
            if totalConflicts > 0 {
                showToast("已推送 \(totalApplied) 条，\(totalConflicts) 条存在并发冲突", isError: true)
            } else if totalRejected > 0 {
                showToast("已推送 \(totalApplied) 条，\(totalRejected) 条因权限不足跳过", isError: true)
            } else {
                showToast("已增量推送 \(totalApplied) 条变更（品牌 v\(brandRev) / 门店 v\(storeRev)）")
            }
        }
        return (true, "incremental", totalApplied, totalConflicts, "已增量推送（品牌 v\(brandRev) / 门店 v\(storeRev)）")
    }

    func scheduleCloudAutoPush() {
        guard !isBootstrapping, !isApplyingCloudPull, !suppressCloudAutoPush, isCloudSignedIn, !isCloudReadOnly else {
            return
        }
        var cfg = cloudConfig
        cfg.pendingPush = true
        cfg.pendingAt = DateHelper.formatDateTime(Date())
        saveCloudConfig(cfg)
        guard cloudConfig.autoSync else { return }
        // 已有冲突未处理时不盲推同一批条目（只标 pendingPush，等用户在冲突弹窗处理；
        // 手动同步/强制覆盖不受此限）
        guard (cloudConfig.conflictVersion ?? 0) == 0 else { return }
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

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
    var primaryStoreId: String?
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

    nonisolated static let brandSettingKeys: Set<String> = [
        "recipeCategories", "inventoryCategories", "prepCategories",
        "ingredientSnippets", "stepSnippets"
    ]
    nonisolated static let storeSettingKeys: Set<String> = [
        "expiryWarningMinutes", "expiryWarningDays",
        "hiddenBrandRecipeIds", "hiddenBrandSopIds", "hiddenInventoryIds",
        "printer"
    ]
    private static let userScopedSettingKeys: Set<String> = [
        "themeMode", "accentColor", "customBg", "ai", "ambientAnim"
    ]
    nonisolated static let syncedSettingKeys: Set<String> = brandSettingKeys.union(storeSettingKeys)

    nonisolated static let cloudEntityMap: [(key: String, entityType: String, originFilter: String?)] = [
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

    nonisolated static let cloudEntityPermMap: [String: String] = [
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

    var primaryCloudStoreId: String {
        let explicit = (cloudBrand?.primaryStoreId ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !explicit.isEmpty, cloudStores.contains(where: { $0.storeId == explicit && !$0.isDeleted }) {
            return explicit
        }
        return cloudStores.first(where: { !$0.isDeleted })?.storeId ?? ""
    }

    func isPrimaryCloudStore(_ storeId: String) -> Bool {
        !storeId.isEmpty && storeId == primaryCloudStoreId
    }

    var sortedCloudStores: [CloudStoreInfo] {
        let primaryId = primaryCloudStoreId
        guard !primaryId.isEmpty else { return cloudStores }
        return cloudStores.filter { $0.storeId == primaryId } + cloudStores.filter { $0.storeId != primaryId }
    }

    /// 总部（品牌级）数据编辑提示：配方/SOP/物料库/分类改动全店生效
    var brandDataEditNotice: String {
        "总部数据修改将对全店生效，所有门店同步更新；本店自建数据仅影响当前门店。"
    }

    func resolveStoreId(_ explicit: String?) -> String {
        let trimmed = (explicit ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? currentCloudStoreId : trimmed
    }

    /// STORE_MISMATCH 响应里服务端当前门店 id
    func storeMismatchServerId(_ res: (ok: Bool, statusCode: Int, json: [String: Any], error: String)) -> String? {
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
        setCloudPermissionsIfChanged(cloudConfig.permissions ?? cloudUser?.permissions ?? [])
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
        cloudSessionGeneration &+= 1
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
        setCloudOfflineBannerIfChanged("当前为离线查看模式（未登录云端）")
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
        guard cloudConfig != clean else { return }
        cloudConfig = clean
        if let data = try? JSONEncoder().encode(clean) {
            UserDefaults.standard.set(data, forKey: Self.cloudConfigKey)
        }
    }

    func setCloudPermissionsIfChanged(_ next: [String]) {
        if cloudPermissions != next { cloudPermissions = next }
    }

    func setCloudOfflineBannerIfChanged(_ next: String?) {
        if cloudOfflineBanner != next { cloudOfflineBanner = next }
    }

    func setCloudSyncBusyIfChanged(_ next: Bool) {
        if cloudSyncBusy != next { cloudSyncBusy = next }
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
                if self.isCloudBaselineCommitPending {
                    _ = await self.cloudIncrementalPull(silent: true)
                    return
                }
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
            if self.isCloudBaselineCommitPending {
                _ = await self.cloudIncrementalPull(silent: true)
                return
            }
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
        let rawPrimary = (dict["primaryStoreId"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let primaryStoreId = (rawPrimary?.isEmpty == false) ? rawPrimary : nil
        return CloudBrandInfo(
            brandId: brandId,
            name: name,
            ownerUserId: dict["ownerUserId"] as? String,
            primaryStoreId: primaryStoreId,
            status: dict["status"] as? String
        )
    }

    func parseCloudUser(_ dict: [String: Any]?) -> CloudUser? {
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

    func parseCloudStore(_ dict: [String: Any]?) -> CloudStoreInfo? {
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

    func applySessionEnvelope(json: [String: Any], apiUrlOverride: String? = nil) {
        let nextBrand = parseCloudBrand(json["brand"] as? [String: Any])
        let nextStore = parseCloudStore(json["store"] as? [String: Any])
        let rawStores = (json["stores"] as? [[String: Any]]) ?? []
        let nextStores = rawStores.compactMap { parseCloudStore($0) }
        let nextRole = (json["role"] as? String) ?? cloudUser?.role ?? cloudConfig.role ?? ""
        let nextPerms = (json["permissions"] as? [String]) ?? cloudUser?.permissions ?? cloudConfig.permissions ?? []

        if let nextBrand { cloudBrand = nextBrand }
        if let nextStore { cloudStore = nextStore }
        if !rawStores.isEmpty || json["stores"] != nil { cloudStores = nextStores }
        setCloudPermissionsIfChanged(nextPerms)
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
        setCloudSyncBusyIfChanged(true)
        defer { setCloudSyncBusyIfChanged(false) }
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
        setCloudOfflineBannerIfChanged(nil)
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
        setCloudOfflineBannerIfChanged(nil)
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
        setCloudSyncBusyIfChanged(true)
        defer { setCloudSyncBusyIfChanged(false) }
        let res = await cloudPost(action: "login", body: body, apiUrlOverride: cleanUrl, requiresAuth: false)
        guard res.ok else { return (false, res.error) }
        return await applyCloudAuthSession(res: res, cleanUrl: cleanUrl)
    }

    func cloudRefreshSession() async -> (ok: Bool, message: String) {
        let res = await cloudPost(action: "me")
        guard res.ok else {
            if res.statusCode == 401 || res.statusCode == 403 {
                clearLocalCloudSessionState()
                setCloudOfflineBannerIfChanged(nil)
            } else {
                setCloudOfflineBannerIfChanged("云端暂不可用，当前为离线缓存模式")
            }
            return (false, res.error)
        }
        setCloudOfflineBannerIfChanged(nil)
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

    func clearLocalCloudSessionState() {
        cloudSessionGeneration &+= 1
        setCloudToken("")
        cloudBrand = nil
        cloudUser = nil
        cloudStore = nil
        cloudStores = []
        setCloudPermissionsIfChanged([])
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
        setCloudOfflineBannerIfChanged(nil)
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
        setCloudSyncBusyIfChanged(true)
        defer { setCloudSyncBusyIfChanged(false) }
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
        setCloudSyncBusyIfChanged(true)
        defer { setCloudSyncBusyIfChanged(false) }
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
        setCloudSyncBusyIfChanged(true)
        defer { setCloudSyncBusyIfChanged(false) }
        let res = await cloudPost(action: "loginByEmailCode", body: body, apiUrlOverride: cleanUrl, requiresAuth: false)
        guard res.ok else { return (false, res.error) }
        return await applyCloudAuthSession(res: res, cleanUrl: cleanUrl)
    }

}

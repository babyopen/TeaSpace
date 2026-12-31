import Foundation
import CryptoKit
import Security
import SwiftUI
import UIKit

struct AIChatCard: Identifiable, Codable, Equatable {
    var id: UUID
    var type: String // "recipe" | "recipeList" | "expiry" | "stock" | "expiryDraft" | "stockDraft"
    var title: String?
    var recipeId: String?
    var size: String?
    var recipeIds: [String]?
    var expiredIds: [String]?
    var soonIds: [String]?
    var itemIds: [String]?
    // expiryDraft
    var name: String?
    var storage: String?
    var expiryMode: String?
    var shelfLifeValue: Int?
    var shelfLifeUnit: String?
    var expiryDate: String?
    var displayExpiry: String?
    // stockDraft
    var itemId: String?
    var unit: String?
    var prevQty: Double?
    var nextQty: Double?
    var opLabel: String?
    // recipeDraft
    var category: String?
    var categoryNeedsPick: Bool?
    var variants: [CupVariant]?
    var done: Bool

    init(
        id: UUID = UUID(),
        type: String,
        title: String? = nil,
        recipeId: String? = nil,
        size: String? = nil,
        recipeIds: [String]? = nil,
        expiredIds: [String]? = nil,
        soonIds: [String]? = nil,
        itemIds: [String]? = nil,
        name: String? = nil,
        storage: String? = nil,
        expiryMode: String? = nil,
        shelfLifeValue: Int? = nil,
        shelfLifeUnit: String? = nil,
        expiryDate: String? = nil,
        displayExpiry: String? = nil,
        itemId: String? = nil,
        unit: String? = nil,
        prevQty: Double? = nil,
        nextQty: Double? = nil,
        opLabel: String? = nil,
        category: String? = nil,
        categoryNeedsPick: Bool? = nil,
        variants: [CupVariant]? = nil,
        done: Bool = false
    ) {
        self.id = id
        self.type = type
        self.title = title
        self.recipeId = recipeId
        self.size = size
        self.recipeIds = recipeIds
        self.expiredIds = expiredIds
        self.soonIds = soonIds
        self.itemIds = itemIds
        self.name = name
        self.storage = storage
        self.expiryMode = expiryMode
        self.shelfLifeValue = shelfLifeValue
        self.shelfLifeUnit = shelfLifeUnit
        self.expiryDate = expiryDate
        self.displayExpiry = displayExpiry
        self.itemId = itemId
        self.unit = unit
        self.prevQty = prevQty
        self.nextQty = nextQty
        self.opLabel = opLabel
        self.category = category
        self.categoryNeedsPick = categoryNeedsPick
        self.variants = variants
        self.done = done
    }
}

struct AIAttachment: Identifiable, Equatable {
    let id = UUID()
    let name: String
    let mimeType: String
    let isImage: Bool
    let isPdf: Bool
    let base64: String?
    let textContent: String?
    let previewImage: UIImage?

    static func == (lhs: AIAttachment, rhs: AIAttachment) -> Bool {
        lhs.id == rhs.id
    }
}

struct ChatMessage: Identifiable, Codable, Equatable {
    var id: UUID
    var isUser: Bool
    var text: String
    var cards: [AIChatCard]
    var source: String // "local" | "cloud"
    var pending: Bool
    var time: Date

    init(
        id: UUID = UUID(),
        isUser: Bool,
        text: String,
        cards: [AIChatCard] = [],
        source: String = "local",
        pending: Bool = false,
        time: Date = Date()
    ) {
        self.id = id
        self.isUser = isUser
        self.text = text
        self.cards = cards
        self.source = source
        self.pending = pending
        self.time = time
    }
}

struct ToastMessage: Identifiable, Equatable {
    let id = UUID()
    let text: String
    let isError: Bool
}

// MARK: - Keychain 安全存储（仅用于飞鹅云 UKEY 等敏感凭证）

enum KeychainHelper {
    private static let service = "com.teaspace.app.secrets"

    @discardableResult
    static func save(_ value: String, account: String) -> Bool {
        let data = Data(value.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let deleteStatus = SecItemDelete(query as CFDictionary)
        if value.isEmpty {
            return deleteStatus == errSecSuccess || deleteStatus == errSecItemNotFound
        }
        var addQuery = query
        addQuery[kSecValueData as String] = data
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        return SecItemAdd(addQuery as CFDictionary, nil) == errSecSuccess
    }

    static func read(account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data,
              let string = String(data: data, encoding: .utf8) else {
            return nil
        }
        return string
    }
}

@MainActor
final class ShopStore: ObservableObject {
    @Published var state: ShopState {
        didSet {
            if !isApplyingCloudPull {
                localStateRevision &+= 1
            }
            if oldValue.settings.accentColor != state.settings.accentColor {
                AppTheme.customAccentHex = state.settings.accentColor
            }
            if oldValue.inventory != state.inventory
                || oldValue.batches != state.batches
                || oldValue.settings.expiryWarningMinutes != state.settings.expiryWarningMinutes {
                recomputeBadgeCounts()
            }
            scheduleSave()
        }
    }
    @Published var toast: ToastMessage?
    @Published var messages: [ChatMessage] = []

    @Published var customBgImage: UIImage?
    @Published var customBgIsBright: Bool = false
    @Published var customBgTopIsBright: Bool = false

    let defaults = UserDefaults.standard
    static let activeStoreIdKey = "teaspace_active_store_id_v1"
    static let legacyMigrationDoneKey = "teaspace_legacy_migration_done_v1"
    nonisolated static let bgFileSentinel = "__store_bg__"
    private let bgStorageKey = ShopState.bgStorageKey
    let legacyAIChatStorageKey = "teaspace_ai_chat_v1"
    private let legacyPrinterUKeyAccount = "feieyun_ukey"
    private let legacyAIApiKeyAccount = "ai_api_key"
    var activeStoreId: String = "guest"
    var lastSavedUKey: String = ""
    var lastSavedAIApiKey: String = ""
    var lastSavedBg: String = ""
    var aiLastRecipeId: String? = nil
    private var bgDecodeGeneration: Int = 0
    var isBootstrapping = true
    var suppressCloudAutoPush = false
    private let persistenceQueue = DispatchQueue(label: "com.teaspace.app.persistence", qos: .utility)
    private var saveTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?

    nonisolated static func sanitizeStoreId(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "guest" }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "_-"))
        let cleaned = trimmed.unicodeScalars.map { allowed.contains($0) ? String($0) : "_" }.joined()
        return cleaned.isEmpty ? "guest" : cleaned
    }

    private static func stateStorageKey(for sid: String) -> String {
        "teaspace_store_\(sanitizeStoreId(sid))_state_v1"
    }

    func aiChatStorageKey(for sid: String? = nil) -> String {
        "teaspace_store_\(Self.sanitizeStoreId(sid ?? activeStoreId))_ai_chat_v1"
    }

    func printerUKeyAccount(for sid: String? = nil) -> String {
        "feieyun_ukey_\(Self.sanitizeStoreId(sid ?? activeStoreId))"
    }

    func aiApiKeyAccount(for sid: String? = nil) -> String {
        "ai_api_key_\(Self.sanitizeStoreId(sid ?? activeStoreId))"
    }

    func cloudBaselineKey(for sid: String? = nil) -> String {
        "teaspace_store_\(Self.sanitizeStoreId(sid ?? activeStoreId))_cloud_baseline_v1"
    }

    func cloudBaselinePendingKey(for sid: String? = nil, accountKey: String? = nil) -> String {
        let storePart = Self.sanitizeStoreId(sid ?? activeStoreId)
        let rawAccount = accountKey ?? cloudUser?.userId ?? cloudUser?.username ?? cloudUser?.email ?? "default"
        let trimmed = rawAccount.trimmingCharacters(in: .whitespacesAndNewlines)
        let accountPart = Self.sanitizeStoreId(trimmed.isEmpty ? "default" : trimmed)
        return "teaspace_account_\(accountPart)_store_\(storePart)_cloud_baseline_pending_v1"
    }

    var isCloudBaselineCommitPending: Bool {
        defaults.bool(forKey: cloudBaselinePendingKey())
    }

    func setCloudBaselineCommitPending(_ pending: Bool, key: String? = nil) {
        let targetKey = key ?? cloudBaselinePendingKey()
        if pending {
            defaults.set(true, forKey: targetKey)
        } else {
            defaults.removeObject(forKey: targetKey)
        }
    }

    func cloudSyncMetaKey(for sid: String? = nil) -> String {
        "teaspace_store_\(Self.sanitizeStoreId(sid ?? activeStoreId))_cloud_meta_v1"
    }

    private nonisolated static func storeBgFileURL(storeId: String) -> URL {
        let fm = FileManager.default
        let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fm.temporaryDirectory
        let dir = appSupport
            .appendingPathComponent("TeaSpace", isDirectory: true)
            .appendingPathComponent("stores", isDirectory: true)
            .appendingPathComponent(sanitizeStoreId(storeId), isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("bg.jpg")
    }

    nonisolated static func readBgData(storeId: String) -> Data? {
        let url = storeBgFileURL(storeId: storeId)
        return try? Data(contentsOf: url)
    }

    nonisolated static func writeBgData(_ data: Data?, storeId: String) {
        let url = storeBgFileURL(storeId: storeId)
        if let data, !data.isEmpty {
            try? data.write(to: url, options: .atomic)
        } else {
            try? FileManager.default.removeItem(at: url)
        }
    }

    static func emptyStoreState() -> ShopState {
        var next = ShopState.defaultState
        next.recipes = []
        next.inventory = []
        next.batches = []
        next.sopDocs = []
        next.stocktakeLogs = []
        next.account = AccountInfo(loggedIn: false, storeName: "", userName: "", role: "", phone: "", avatar: "")
        next.settings.themeMode = "auto"
        next.settings.accentColor = ""
        next.settings.customBg = ""
        next.settings.printer = PrinterSettings()
        next.settings.ai = AISettings()
        return next
    }

    /// 配方杯型选择 { [recipeId]: size }，供列表与 AI 助手共享
    @Published var selectedSizes: [String: String] = [:]
    /// 备料份量选择 { [docId]: size }，供列表与 AI 助手共享
    @Published var selectedPortions: [String: String] = [:]

    // MARK: - CloudBase V3 多门店云同步状态
    @Published var cloudConfig: CloudSyncConfig = CloudSyncConfig()
    @Published var cloudBrand: CloudBrandInfo? = nil
    @Published var cloudUser: CloudUser? = nil
    @Published var cloudStore: CloudStoreInfo? = nil
    @Published var cloudStores: [CloudStoreInfo] = []
    @Published var cloudPermissions: [String] = []
    @Published var cloudSyncBusy: Bool = false
    @Published var cloudConflictSummary: String = ""
    var cloudSyncGateBusy: Bool = false
    var localStateRevision: Int = 0
    var cloudSessionGeneration: Int = 0
    @Published var offlineGuestMode: Bool = false
    @Published var cloudOfflineBanner: String? = nil
    /// guest 离线数据登录后导入提示（不自动合并，用户确认才导入当前店）
    @Published var guestImportPrompt: GuestImportPrompt? = nil
    var cloudAutoPushTask: Task<Void, Never>? = nil
    var isApplyingCloudPull: Bool = false
    var skipAiMessagesCloudPush: Bool = false
    var userAiPushTask: Task<Void, Never>? = nil
    var llmRequestTask: Task<Void, Never>? = nil
    var userSyncSeq: [String: Int] = [:]

    init() {
        let initialSid: String
        if let storedSid = defaults.string(forKey: Self.activeStoreIdKey), !storedSid.isEmpty {
            initialSid = Self.sanitizeStoreId(storedSid)
        } else if let lastSid = defaults.string(forKey: Self.lastCloudStoreIdKey), !lastSid.isEmpty {
            initialSid = Self.sanitizeStoreId(lastSid)
        } else {
            initialSid = "guest"
        }
        self.activeStoreId = initialSid
        defaults.set(initialSid, forKey: Self.activeStoreIdKey)

        let needsLegacyMigration = !defaults.bool(forKey: Self.legacyMigrationDoneKey)
        let allowLegacyFallback = needsLegacyMigration && initialSid == "guest"
        let loadedData = Self.loadStoredState(for: initialSid, allowLegacy: allowLegacyFallback)
        if var decoded = loadedData {
            let pAcc = "feieyun_ukey_\(initialSid)"
            let aAcc = "ai_api_key_\(initialSid)"
            if let secureKey = KeychainHelper.read(account: pAcc), !secureKey.isEmpty {
                decoded.settings.printer.ukey = secureKey
            } else if needsLegacyMigration, let legacyKey = KeychainHelper.read(account: legacyPrinterUKeyAccount), !legacyKey.isEmpty {
                decoded.settings.printer.ukey = legacyKey
                KeychainHelper.save(legacyKey, account: pAcc)
            } else if !decoded.settings.printer.ukey.isEmpty {
                KeychainHelper.save(decoded.settings.printer.ukey, account: pAcc)
            }
            if let aiKey = KeychainHelper.read(account: aAcc), !aiKey.isEmpty {
                decoded.settings.ai.apiKey = aiKey
            } else if needsLegacyMigration, let legacyAI = KeychainHelper.read(account: legacyAIApiKeyAccount), !legacyAI.isEmpty {
                decoded.settings.ai.apiKey = legacyAI
                KeychainHelper.save(legacyAI, account: aAcc)
            } else if !decoded.settings.ai.apiKey.isEmpty {
                KeychainHelper.save(decoded.settings.ai.apiKey, account: aAcc)
            }
            // 读取沙盒独立的 bg.jpg 文件；仅在一次性迁移阶段读取旧版 UserDefaults 背景图，迁移后清理旧键
            if let fileData = Self.readBgData(storeId: initialSid), !fileData.isEmpty {
                decoded.settings.customBg = Self.bgFileSentinel
            } else if needsLegacyMigration, let dedicatedBg = defaults.string(forKey: bgStorageKey), !dedicatedBg.isEmpty {
                if let img = Base64ImageHelper.decode(dedicatedBg), let jpg = img.jpegData(compressionQuality: 0.80) {
                    Self.writeBgData(jpg, storeId: initialSid)
                    decoded.settings.customBg = Self.bgFileSentinel
                }
            } else if needsLegacyMigration, let legacyBg = Self.legacyBgValue(), !legacyBg.isEmpty {
                if let img = Base64ImageHelper.decode(legacyBg), let jpg = img.jpegData(compressionQuality: 0.80) {
                    Self.writeBgData(jpg, storeId: initialSid)
                    decoded.settings.customBg = Self.bgFileSentinel
                }
            } else if !decoded.settings.customBg.isEmpty && decoded.settings.customBg != Self.bgFileSentinel {
                if let img = Base64ImageHelper.decode(decoded.settings.customBg), let jpg = img.jpegData(compressionQuality: 0.80) {
                    Self.writeBgData(jpg, storeId: initialSid)
                    decoded.settings.customBg = Self.bgFileSentinel
                }
            } else {
                decoded.settings.customBg = ""
            }
            if needsLegacyMigration {
                Self.clearLegacyBgKeys(defaults: defaults)
                KeychainHelper.save("", account: legacyPrinterUKeyAccount)
                KeychainHelper.save("", account: legacyAIApiKeyAccount)
                defaults.set(true, forKey: Self.legacyMigrationDoneKey)
            }
            self.lastSavedUKey = decoded.settings.printer.ukey
            self.lastSavedAIApiKey = decoded.settings.ai.apiKey
            self.lastSavedBg = decoded.settings.customBg
            AppTheme.customAccentHex = decoded.settings.accentColor
            self.state = decoded
        } else {
            AppTheme.customAccentHex = ""
            self.state = ShopState.defaultState
        }
        self.isBootstrapping = false
        self.messages = loadAIMessages()
        recomputeBadgeCounts()
        refreshCustomBgImage(from: self.state.settings.customBg)
        bootstrapCloudSession()
    }

    /// 读取指定门店沙盒状态：优先沙盒键，可选非破坏式迁移旧版全局键
    static func loadStoredState(for storeId: String, allowLegacy: Bool) -> ShopState? {
        let key = stateStorageKey(for: storeId)
        if let data = UserDefaults.standard.data(forKey: key),
           let decoded = try? JSONDecoder().decode(ShopState.self, from: data) {
            return decoded
        }
        guard allowLegacy else { return nil }
        if let data = UserDefaults.standard.data(forKey: ShopState.storageKey),
           let decoded = try? JSONDecoder().decode(ShopState.self, from: data) {
            if let migrated = try? JSONEncoder().encode(decoded) {
                UserDefaults.standard.set(migrated, forKey: key)
            }
            return decoded
        }
        for legacyKey in ShopState.legacyStorageKeys where legacyKey != ShopState.storageKey {
            if let data = UserDefaults.standard.data(forKey: legacyKey),
               let decoded = try? JSONDecoder().decode(ShopState.self, from: data) {
                if let migrated = try? JSONEncoder().encode(decoded) {
                    UserDefaults.standard.set(migrated, forKey: key)
                }
                return decoded
            }
        }
        return nil
    }

    /// 旧版背景图存储键兜底读取
    private static func legacyBgValue() -> String? {
        for legacyKey in ShopState.legacyBgStorageKeys where legacyKey != ShopState.bgStorageKey {
            if let value = UserDefaults.standard.string(forKey: legacyKey), !value.isEmpty {
                return value
            }
        }
        return nil
    }

    /// 清理所有旧版背景图 UserDefaults 键，防止重启时重新复活
    static func clearLegacyBgKeys(defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: ShopState.bgStorageKey)
        for legacyKey in ShopState.legacyBgStorageKeys {
            defaults.removeObject(forKey: legacyKey)
        }
    }

    // MARK: - 持久化（防抖保存 + Keychain 与背景图按需写入，消除主线程卡顿）

    private func scheduleSave() {
        guard !isBootstrapping, !isApplyingCloudPull else { return }
        // 在状态实际变更的当下捕获是否允许触发云端自动推送，
        // 避免 220ms 异步延迟后 isApplyingCloudPull/suppressCloudAutoPush 已被重置导致误标 pendingPush
        let shouldTriggerCloudPush = !isApplyingCloudPull && !suppressCloudAutoPush
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 220_000_000)
            guard let self, !Task.isCancelled else { return }
            self.saveNow(triggerCloudPush: shouldTriggerCloudPush)
        }
    }

    func saveNow(triggerCloudPush: Bool = true) {
        saveTask?.cancel()
        saveTask = nil

        let pAcc = printerUKeyAccount()
        let currentUKey = state.settings.printer.ukey
        if currentUKey != lastSavedUKey {
            if KeychainHelper.save(currentUKey, account: pAcc) {
                lastSavedUKey = currentUKey
            } else {
                showToast("打印机密钥保存到 Keychain 失败，请重试", isError: true)
            }
        }

        let aAcc = aiApiKeyAccount()
        let currentAIApiKey = state.settings.ai.apiKey
        if currentAIApiKey != lastSavedAIApiKey {
            if KeychainHelper.save(currentAIApiKey, account: aAcc) {
                lastSavedAIApiKey = currentAIApiKey
            } else {
                showToast("AI API Key 保存到 Keychain 失败，请重试", isError: true)
            }
        }

        let currentBg = state.settings.customBg
        if currentBg != lastSavedBg {
            if currentBg.isEmpty {
                Self.writeBgData(nil, storeId: activeStoreId)
            }
            lastSavedBg = currentBg
        }

        var sanitized = state
        sanitized.settings.printer.ukey = ""
        sanitized.settings.ai.apiKey = ""
        // 仅写入轻量标记，避免大图塞满 UserDefaults
        sanitized.settings.customBg = currentBg.isEmpty ? "" : Self.bgFileSentinel
        let payload = sanitized
        let storageKey = Self.stateStorageKey(for: activeStoreId)
        persistenceQueue.async { [weak self] in
            do {
                let data = try JSONEncoder().encode(payload)
                UserDefaults.standard.set(data, forKey: storageKey)
            } catch {
                Task { @MainActor [weak self] in
                    self?.showToast("本地保存失败，请检查数据后重试", isError: true)
                }
            }
        }
        if triggerCloudPush {
            scheduleCloudAutoPush()
        }
    }

    func refreshCustomBgImage(from raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let sid = activeStoreId
        bgDecodeGeneration += 1
        let generation = bgDecodeGeneration
        guard !trimmed.isEmpty else {
            customBgImage = nil
            customBgIsBright = false
            customBgTopIsBright = false
            return
        }
        Task.detached(priority: .userInitiated) { [weak self] in
            let decoded: UIImage?
            if trimmed == Self.bgFileSentinel {
                if let fileData = Self.readBgData(storeId: sid) {
                    decoded = UIImage(data: fileData)
                } else {
                    decoded = nil
                }
            } else {
                decoded = Base64ImageHelper.decode(trimmed)
            }
            let isBright = decoded.map { Base64ImageHelper.averageLuminance($0) > 0.56 } ?? false
            let topIsBright = decoded.map { Base64ImageHelper.topRegionLuminance($0) > 0.56 } ?? false
            await MainActor.run { [weak self] in
                guard let self, self.bgDecodeGeneration == generation else { return }
                self.customBgImage = decoded
                self.customBgIsBright = isBright
                self.customBgTopIsBright = topIsBright
            }
        }
    }

    func setCustomBackground(_ imageData: Data) {
        let sid = activeStoreId
        Task.detached(priority: .userInitiated) { [weak self] in
            let dataUrl = Base64ImageHelper.compressToDataURL(imageData, maxSide: 1280, quality: 0.76)
            var savedOk = false
            if let dataUrl, let img = Base64ImageHelper.decode(dataUrl), let jpg = img.jpegData(compressionQuality: 0.80) {
                Self.writeBgData(jpg, storeId: sid)
                savedOk = true
            }
            await self?.applyCustomBackground(savedOk ? Self.bgFileSentinel : nil, uploadDataUrl: dataUrl)
        }
    }

    private func applyCustomBackground(_ marker: String?, uploadDataUrl: String? = nil) {
        if let marker {
            // 账号级操作：抑制门店自动推送，避免误触发增量推送撞上积累差异
            let prevSuppress = suppressCloudAutoPush
            suppressCloudAutoPush = true
            state.settings.customBg = marker
            refreshCustomBgImage(from: marker)
            saveNow(triggerCloudPush: false)
            suppressCloudAutoPush = prevSuppress
            showToast("已更换自定义背景")
            if isCloudSignedIn, let uploadDataUrl, !uploadDataUrl.isEmpty {
                markUserSyncPending("customBg")
                Task { [weak self] in
                    guard let self else { return }
                    let res = await self.cloudUploadUserBg(dataUrl: uploadDataUrl, clear: false)
                    if !res.ok {
                        self.showToast("背景已本地更换，云端同步稍后重试", isError: true)
                    }
                }
            }
        } else {
            showToast("背景图片读取失败", isError: true)
        }
    }

    func clearCustomBackground() {
        Self.writeBgData(nil, storeId: activeStoreId)
        Self.clearLegacyBgKeys(defaults: defaults)
        let prevSuppress = suppressCloudAutoPush
        suppressCloudAutoPush = true
        state.settings.customBg = ""
        refreshCustomBgImage(from: "")
        saveNow(triggerCloudPush: false)
        suppressCloudAutoPush = prevSuppress
        showToast("已恢复默认氛围背景")
        if isCloudSignedIn {
            markUserSyncPending("customBg")
            Task { [weak self] in
                guard let self else { return }
                let res = await self.cloudUploadUserBg(dataUrl: "", clear: true)
                if !res.ok {
                    self.showToast("背景已本地恢复，云端同步稍后重试", isError: true)
                }
            }
        }
    }

    func setAccountAvatar(_ imageData: Data) {
        Task.detached(priority: .userInitiated) { [weak self] in
            let dataUrl = Base64ImageHelper.compressToDataURL(imageData, maxSide: 256, quality: 0.82)
            await self?.applyAccountAvatar(dataUrl)
        }
    }

    private func applyAccountAvatar(_ dataUrl: String?) {
        if let dataUrl {
            let prevSuppress = suppressCloudAutoPush
            suppressCloudAutoPush = true
            state.account.avatar = dataUrl
            saveNow(triggerCloudPush: false)
            suppressCloudAutoPush = prevSuppress
            showToast("已更新头像")
            if isCloudSignedIn {
                markUserSyncPending("avatar")
                Task { [weak self] in
                    guard let self else { return }
                    let res = await self.cloudUpdateProfile(avatar: dataUrl)
                    if !res.ok {
                        self.showToast("头像已本地更新，云端同步稍后重试", isError: true)
                    }
                }
            }
        } else {
            showToast("头像图片读取失败", isError: true)
        }
    }

    func clearAccountAvatar() {
        let prevSuppress = suppressCloudAutoPush
        suppressCloudAutoPush = true
        state.account.avatar = ""
        saveNow(triggerCloudPush: false)
        suppressCloudAutoPush = prevSuppress
        showToast("已恢复默认文字头像")
        if isCloudSignedIn {
            markUserSyncPending("avatar")
            Task { [weak self] in
                guard let self else { return }
                let res = await self.cloudUpdateProfile(avatar: "")
                if !res.ok {
                    self.showToast("头像已本地恢复，云端同步稍后重试", isError: true)
                }
            }
        }
    }

    func showToast(_ text: String, isError: Bool = false) {
        toastTask?.cancel()
        toast = ToastMessage(text: text, isError: isError)
        toastTask = Task {
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            if !Task.isCancelled {
                toast = nil
            }
        }
    }

    // MARK: - 徽标统计（缓存计算结果，避免视图重绘时反复解析日期）

    private(set) var cachedLowStockCount: Int = 0
    private(set) var cachedExpiryAlertCounts: (expired: Int, soon: Int) = (0, 0)

    func recomputeBadgeCounts() {
        cachedLowStockCount = state.inventory.filter(\.isLowStock).count
        let warn = warnMinutes
        var expired = 0
        var soon = 0
        for batch in state.batches {
            switch DateHelper.expiryInfo(for: batch, warnMinutes: warn).status {
            case .expired: expired += 1
            case .soon: soon += 1
            case .ok, .invalid: break
            }
        }
        cachedExpiryAlertCounts = (expired, soon)
    }

    var lowStockCount: Int { cachedLowStockCount }

    var expiryAlertCounts: (expired: Int, soon: Int) { cachedExpiryAlertCounts }

    var expiredCount: Int { cachedExpiryAlertCounts.expired }

    var soonCount: Int { cachedExpiryAlertCounts.soon }

    var expiryAlertCount: Int { cachedExpiryAlertCounts.expired + cachedExpiryAlertCounts.soon }

    // MARK: - 全局去重与内容比对辅助

    func normalizeEntityName(_ raw: String) -> String {
        DataMergeService.normalizeEntityName(raw)
    }

    func findRecipeByName(_ rawName: String, excludingId: String? = nil) -> Recipe? {
        DataMergeService.findRecipeByName(rawName, in: state.recipes, excludingId: excludingId)
    }

    func findSopByTitle(_ rawTitle: String, excludingId: String? = nil) -> SopDoc? {
        DataMergeService.findSopByTitle(rawTitle, in: state.sopDocs, excludingId: excludingId)
    }

    func isSameRecipeContent(_ a: Recipe, _ b: Recipe) -> Bool {
        DataMergeService.isSameRecipeContent(a, b)
    }

    func isSameSopContent(_ a: SopDoc, _ b: SopDoc) -> Bool {
        DataMergeService.isSameSopContent(a, b)
    }

    func mergeIncomingRecipes(_ inRecipes: [Recipe]) -> (added: Int, updated: Int, skipped: Int, olderCount: Int) {
        let res = DataMergeService.mergeRecipes(
            existing: state.recipes,
            incoming: inRecipes,
            nowStr: DateHelper.formatDateTime(Date()),
            maxRevisions: Self.maxRevisions
        )
        if res.added > 0 || res.updated > 0 {
            state.recipes = res.items
        }
        return (res.added, res.updated, res.skipped, res.olderCount)
    }

    func mergeIncomingSops(_ inSops: [SopDoc]) -> (added: Int, updated: Int, skipped: Int, olderCount: Int) {
        let res = DataMergeService.mergeSops(
            existing: state.sopDocs,
            incoming: inSops,
            nowStr: DateHelper.formatDateTime(Date()),
            todayStr: DateHelper.offsetDate(0),
            maxRevisions: Self.maxRevisions
        )
        if res.added > 0 || res.updated > 0 {
            state.sopDocs = res.items
        }
        return (res.added, res.updated, res.skipped, res.olderCount)
    }

    func mergeIncomingInventory(_ inInv: [InventoryItem]) -> Int {
        let res = DataMergeService.mergeInventory(existing: state.inventory, incoming: inInv)
        if res.added > 0 { state.inventory = res.items }
        return res.added
    }

    func mergeIncomingBatches(_ inBatches: [ExpiryBatch]) -> Int {
        let res = DataMergeService.mergeBatches(existing: state.batches, incoming: inBatches)
        if res.added > 0 { state.batches = res.items }
        return res.added
    }

    // MARK: - 配方 CRUD

    static let maxRevisions = 20

    func upsertRecipe(_ recipe: Recipe) {
        if let idx = state.recipes.firstIndex(where: { $0.id == recipe.id }) {
            let allowed = state.recipes[idx].isStoreOrigin ? canWriteStoreRecipes : canWriteBrandRecipes
            guard allowed else {
                showToast("权限不足，无法修改该配方", isError: true)
                return
            }
            var copy = recipe
            if copy.version == nil { copy.version = state.recipes[idx].version }
            if copy.revisions == nil { copy.revisions = state.recipes[idx].revisions }
            state.recipes[idx] = copy
            showToast("已更新配方「\(copy.name)」")
        } else {
            let allowed = recipe.isStoreOrigin ? canWriteStoreRecipes : canWriteBrandRecipes
            guard allowed else {
                showToast("权限不足，无法新增该配方", isError: true)
                return
            }
            state.recipes.insert(recipe, at: 0)
            showToast("已添加配方「\(recipe.name)」")
        }
    }

    func saveRecipeNewVersion(_ updated: Recipe, note: String, source: String = "manual") {
        guard let idx = state.recipes.firstIndex(where: { $0.id == updated.id }) else {
            var fresh = updated
            fresh.version = 1
            upsertRecipe(fresh)
            return
        }
        let current = state.recipes[idx]
        guard current.isStoreOrigin ? canWriteStoreRecipes : canWriteBrandRecipes else {
            showToast("权限不足，无法修改该配方", isError: true)
            return
        }
        let curVer = current.currentVersion
        let trimmedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let snap = RecipeRevision(
            version: curVer,
            savedAt: DateHelper.formatDateTime(Date()),
            note: trimmedNote.isEmpty ? "保存 v\(curVer + 1) 前快照" : trimmedNote,
            source: source,
            name: current.name,
            category: current.category,
            size: current.size,
            ingredients: current.ingredients,
            steps: current.steps,
            variants: current.variants
        )
        var history = current.revisions ?? []
        history.insert(snap, at: 0)
        if history.count > Self.maxRevisions {
            history = Array(history.prefix(Self.maxRevisions))
        }
        var next = updated
        next.version = curVer + 1
        next.revisions = history
        state.recipes[idx] = next
        showToast("已保存新版本 v\(curVer + 1)")
    }

    func restoreRecipeRevision(recipeId: String, revisionId: String) {
        guard let idx = state.recipes.firstIndex(where: { $0.id == recipeId }) else { return }
        let current = state.recipes[idx]
        guard current.isStoreOrigin ? canWriteStoreRecipes : canWriteBrandRecipes else {
            showToast("权限不足，无法回滚该配方", isError: true)
            return
        }
        guard let rev = (current.revisions ?? []).first(where: { $0.id == revisionId }) else { return }
        let curVer = current.currentVersion
        let backup = RecipeRevision(
            version: curVer,
            savedAt: DateHelper.formatDateTime(Date()),
            note: "回滚至 v\(rev.version) 前备份",
            source: "restore",
            name: current.name,
            category: current.category,
            size: current.size,
            ingredients: current.ingredients,
            steps: current.steps,
            variants: current.variants
        )
        var history = current.revisions ?? []
        history.insert(backup, at: 0)
        if history.count > Self.maxRevisions {
            history = Array(history.prefix(Self.maxRevisions))
        }
        var next = current
        next.name = rev.name
        next.category = rev.category
        next.size = rev.size
        next.ingredients = rev.ingredients
        next.steps = rev.steps
        next.variants = rev.variants
        next.version = curVer + 1
        next.revisions = history
        state.recipes[idx] = next
        showToast("已回滚至 v\(rev.version)（当前 v\(curVer + 1)）")
    }

    func deleteRecipe(_ id: String) {
        guard let target = state.recipes.first(where: { $0.id == id }) else { return }
        guard target.isStoreOrigin ? canWriteStoreRecipes : canWriteBrandRecipes else {
            showToast("权限不足，无法删除该配方", isError: true)
            return
        }
        state.recipes.removeAll { $0.id == id }
        showToast("已删除配方")
    }

    func toggleFavorite(_ id: String) {
        guard let idx = state.recipes.firstIndex(where: { $0.id == id }) else { return }
        state.recipes[idx].favorite.toggle()
        showToast(state.recipes[idx].favorite ? "已收藏配方" : "已取消收藏")
    }

    // MARK: - 总部/本店与本店隐藏（与 Web hiddenBrand*Ids 同字段同步）

    var canWriteBrandRecipes: Bool { !isCloudSignedIn || hasCloudPermission("recipeWrite") }
    var canWriteStoreRecipes: Bool { !isCloudSignedIn || hasCloudPermission("storeRecipeWrite") }
    var canWriteBrandSop: Bool { !isCloudSignedIn || hasCloudPermission("sopWrite") }
    var canWriteStoreSop: Bool { !isCloudSignedIn || hasCloudPermission("storeSopWrite") }
    var canWriteBrandSettings: Bool { !isCloudSignedIn || hasCloudPermission("brandSettingsWrite") }
    var canWriteStoreSettings: Bool { !isCloudSignedIn || hasCloudPermission("storeSettingsManage") }
    var canWriteInventory: Bool { !isCloudSignedIn || hasCloudPermission("inventoryWrite") }
    var canWriteBatches: Bool { !isCloudSignedIn || hasCloudPermission("batchWrite") }
    var canSubmitStocktake: Bool { !isCloudSignedIn || hasCloudPermission("stocktakeSubmit") }
    var canHideBrandRecipes: Bool {
        !isCloudSignedIn || hasCloudPermission("storeSettingsManage") || isCloudBrandOwner
    }
    var canHideBrandSop: Bool {
        !isCloudSignedIn || hasCloudPermission("storeSettingsManage") || isCloudBrandOwner
    }
    var canHideInventory: Bool {
        !isCloudSignedIn || hasCloudPermission("storeSettingsManage") || isCloudBrandOwner
    }

    func isBrandRecipeHidden(_ id: String) -> Bool {
        (state.settings.hiddenBrandRecipeIds ?? []).contains(id)
    }

    func isBrandSopHidden(_ id: String) -> Bool {
        (state.settings.hiddenBrandSopIds ?? []).contains(id)
    }

    func isInventoryHidden(_ id: String) -> Bool {
        (state.settings.hiddenInventoryIds ?? []).contains(id)
    }

    var hiddenBrandRecipes: [Recipe] {
        state.recipes.filter { !$0.isStoreOrigin && isBrandRecipeHidden($0.id) }
    }

    var hiddenBrandSopDocs: [SopDoc] {
        state.sopDocs.filter { !$0.isStoreOrigin && isBrandSopHidden($0.id) }
    }

    var hiddenInventoryItems: [InventoryItem] {
        state.inventory.filter { isInventoryHidden($0.id) }
    }

    func setBrandRecipeHidden(_ id: String, hidden: Bool) {
        guard canWriteStoreSettings else {
            showToast("权限不足，无法调整本店隐藏设置", isError: true)
            return
        }
        var ids = state.settings.hiddenBrandRecipeIds ?? []
        if hidden {
            if !ids.contains(id) { ids.append(id) }
        } else {
            ids.removeAll { $0 == id }
        }
        state.settings.hiddenBrandRecipeIds = ids
        showToast(hidden ? "已在本店隐藏该总部配方" : "已恢复显示该总部配方")
    }

    func setBrandSopHidden(_ id: String, hidden: Bool) {
        guard canWriteStoreSettings else {
            showToast("权限不足，无法调整本店隐藏设置", isError: true)
            return
        }
        var ids = state.settings.hiddenBrandSopIds ?? []
        if hidden {
            if !ids.contains(id) { ids.append(id) }
        } else {
            ids.removeAll { $0 == id }
        }
        state.settings.hiddenBrandSopIds = ids
        showToast(hidden ? "已在本店隐藏该总部备料" : "已恢复显示该总部备料")
    }

    func setInventoryHidden(_ id: String, hidden: Bool) {
        guard canWriteStoreSettings else {
            showToast("权限不足，无法调整本店隐藏设置", isError: true)
            return
        }
        var ids = state.settings.hiddenInventoryIds ?? []
        if hidden {
            if !ids.contains(id) { ids.append(id) }
        } else {
            ids.removeAll { $0 == id }
        }
        state.settings.hiddenInventoryIds = ids
        showToast(hidden ? "已在本店隐藏该原料" : "已恢复显示该原料")
    }

    func restoreAllHiddenBrandItems() {
        guard canWriteStoreSettings else {
            showToast("权限不足，无法调整本店隐藏设置", isError: true)
            return
        }
        state.settings.hiddenBrandRecipeIds = []
        state.settings.hiddenBrandSopIds = []
        state.settings.hiddenInventoryIds = []
        showToast("已恢复显示全部隐藏条目")
    }

    /// 总部物料导入计划（与 Web fetch-material-catalog 同口径：按规范化名称去重、初始库存 0）
    func materialCatalogImportPlan() -> (total: Int, toAdd: [InventoryItem], skipped: Int) {
        let catalog = state.materialCatalog ?? []
        var existingNames = Set(state.inventory.map { normalizeEntityName($0.name) }.filter { !$0.isEmpty })
        var toAdd: [InventoryItem] = []
        var skipped = 0
        for mat in catalog {
            let name = mat.name.trimmingCharacters(in: .whitespacesAndNewlines)
            if name.isEmpty { skipped += 1; continue }
            let key = normalizeEntityName(name)
            if existingNames.contains(key) {
                skipped += 1
                continue
            }
            existingNames.insert(key)
            let category = mat.category.trimmingCharacters(in: .whitespacesAndNewlines)
            let unit = mat.unit.trimmingCharacters(in: .whitespacesAndNewlines)
            toAdd.append(InventoryItem(
                name: name,
                category: category.isEmpty ? (state.settings.inventoryCategories.first ?? "小料") : category,
                qty: 0,
                unit: unit.isEmpty ? "个" : unit,
                minQty: max(0, mat.minQty)
            ))
        }
        return (catalog.count, toAdd, skipped)
    }

    /// 获取完成后的概要：总数 / 可新增 / 已存在跳过
    func materialCatalogImportSummary() -> (total: Int, newCount: Int, skipped: Int) {
        let plan = materialCatalogImportPlan()
        return (plan.total, plan.toAdd.count, plan.skipped)
    }

    /// 批量导入总部物料（获取弹窗点「导入」后调用）
    @discardableResult
    func batchImportMaterialCatalog() -> (added: Int, skipped: Int) {
        guard canWriteInventory else {
            showToast("权限不足，无法导入物料", isError: true)
            return (0, 0)
        }
        let plan = materialCatalogImportPlan()
        guard plan.total > 0 else {
            showToast("云端总部物料库暂无可导入数据", isError: true)
            return (0, 0)
        }
        if plan.toAdd.isEmpty {
            showToast("总部物料均已在本店仓库中（跳过 \(plan.skipped) 项）")
            return (0, plan.skipped)
        }
        state.inventory = plan.toAdd + state.inventory
        showToast(plan.skipped > 0
            ? "已导入 \(plan.toAdd.count) 项总部物料（初始库存 0，跳过重复 \(plan.skipped) 项）"
            : "已导入 \(plan.toAdd.count) 项总部物料（初始库存 0）")
        return (plan.toAdd.count, plan.skipped)
    }

    /// AI 回复模式三档（与 Web ai.replyMode 同字段，经 aiConfig 用户偏好同步）
    func setAIReplyMode(_ mode: String) {
        let next = (mode == "local" || mode == "cloud") ? mode : "auto"
        guard state.settings.ai.replyMode != next else { return }
        state.settings.ai.replyMode = next
        saveNow()
        if isCloudSignedIn {
            let snap = state.settings.ai
            markUserSyncPending("aiConfig")
            Task { [weak self] in
                guard let self else { return }
                _ = await self.cloudUpdateUserPrefs(aiConfig: snap)
            }
        }
    }

    // MARK: - 配方快捷标签管理

    func addSnippet(_ raw: String, isIngredient: Bool) {
        guard canWriteBrandSettings else {
            showToast("权限不足，无法修改快捷标签", isError: true)
            return
        }
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if !trimmed.hasSuffix("：") && !trimmed.hasSuffix(":") {
            trimmed += "："
        }
        if isIngredient {
            guard !state.settings.ingredientSnippets.contains(trimmed) else {
                showToast("标签「\(trimmed)」已存在", isError: true)
                return
            }
            state.settings.ingredientSnippets.append(trimmed)
        } else {
            guard !state.settings.stepSnippets.contains(trimmed) else {
                showToast("标签「\(trimmed)」已存在", isError: true)
                return
            }
            state.settings.stepSnippets.append(trimmed)
        }
        showToast("已添加标签「\(trimmed)」")
    }

    func removeSnippet(_ tag: String, isIngredient: Bool) {
        guard canWriteBrandSettings else {
            showToast("权限不足，无法修改快捷标签", isError: true)
            return
        }
        if isIngredient {
            state.settings.ingredientSnippets.removeAll { $0 == tag }
        } else {
            state.settings.stepSnippets.removeAll { $0 == tag }
        }
        showToast("已删除标签「\(tag)」")
    }

    func renameSnippet(from oldTag: String, to rawNew: String, isIngredient: Bool) {
        guard canWriteBrandSettings else {
            showToast("权限不足，无法修改快捷标签", isError: true)
            return
        }
        var trimmed = rawNew.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            showToast("标签名称不能为空", isError: true)
            return
        }
        if !trimmed.hasSuffix("：") && !trimmed.hasSuffix(":") {
            trimmed += "："
        }
        if trimmed == oldTag { return }
        if isIngredient {
            guard !state.settings.ingredientSnippets.contains(trimmed) else {
                showToast("标签「\(trimmed)」已存在", isError: true)
                return
            }
            if let idx = state.settings.ingredientSnippets.firstIndex(of: oldTag) {
                state.settings.ingredientSnippets[idx] = trimmed
                showToast("已将「\(oldTag)」修改为「\(trimmed)」")
            }
        } else {
            guard !state.settings.stepSnippets.contains(trimmed) else {
                showToast("标签「\(trimmed)」已存在", isError: true)
                return
            }
            if let idx = state.settings.stepSnippets.firstIndex(of: oldTag) {
                state.settings.stepSnippets[idx] = trimmed
                showToast("已将「\(oldTag)」修改为「\(trimmed)」")
            }
        }
    }

    // MARK: - 仓库 CRUD

    func upsertInventory(_ item: InventoryItem) {
        guard canWriteInventory else {
            showToast("权限不足，无法修改库存", isError: true)
            return
        }
        if let idx = state.inventory.firstIndex(where: { $0.id == item.id }) {
            state.inventory[idx] = item
            showToast("已更新原料「\(item.name)」")
        } else {
            state.inventory.insert(item, at: 0)
            showToast("已添加原料「\(item.name)」")
        }
    }

    func adjustStock(id: String, delta: Double) {
        guard canWriteInventory else {
            showToast("权限不足，无法修改库存", isError: true)
            return
        }
        guard let idx = state.inventory.firstIndex(where: { $0.id == id }) else { return }
        let next = max(0, ((state.inventory[idx].qty + delta) * 100).rounded() / 100)
        state.inventory[idx].qty = next
    }

    func setStock(id: String, qty: Double) {
        guard canWriteInventory else {
            showToast("权限不足，无法修改库存", isError: true)
            return
        }
        guard let idx = state.inventory.firstIndex(where: { $0.id == id }) else { return }
        let next = max(0, (qty * 100).rounded() / 100)
        state.inventory[idx].qty = next
        showToast("已更新库存为 \(InventoryItem.formatNumber(next)) \(state.inventory[idx].unit)")
    }

    func deleteInventory(_ id: String) {
        guard canWriteInventory else {
            showToast("权限不足，无法删除原料", isError: true)
            return
        }
        state.inventory.removeAll { $0.id == id }
        showToast("已删除原料")
    }

    // MARK: - 仓库盘点记录（上限 30 条）

    static let maxStocktakeLogs = 30

    var stocktakeLogs: [StocktakeRecord] {
        state.stocktakeLogs ?? []
    }

    func addStocktakeLog(_ record: StocktakeRecord) {
        guard canSubmitStocktake else {
            showToast("权限不足，无法提交盘点记录", isError: true)
            return
        }
        var logs = state.stocktakeLogs ?? []
        logs.insert(record, at: 0)
        if logs.count > Self.maxStocktakeLogs {
            logs = Array(logs.prefix(Self.maxStocktakeLogs))
        }
        state.stocktakeLogs = logs
    }

    func deleteStocktakeLog(_ id: String) {
        guard canSubmitStocktake else {
            showToast("权限不足，无法删除盘点记录", isError: true)
            return
        }
        guard var logs = state.stocktakeLogs else { return }
        logs.removeAll { $0.id == id }
        state.stocktakeLogs = logs
        showToast("已删除盘点记录")
    }

    // MARK: - 效期批次 CRUD

    func upsertBatch(_ batch: ExpiryBatch) {
        guard canWriteBatches else {
            showToast("权限不足，无法修改效期批次", isError: true)
            return
        }
        if let idx = state.batches.firstIndex(where: { $0.id == batch.id }) {
            state.batches[idx] = batch
            showToast("已更新效期记录")
        } else {
            state.batches.insert(batch, at: 0)
            showToast("已记录效期批次")
        }
    }

    func deleteBatch(_ id: String) {
        guard canWriteBatches else {
            showToast("权限不足，无法核销/移除批次", isError: true)
            return
        }
        state.batches.removeAll { $0.id == id }
        showToast("已核销/移除批次")
    }

    // MARK: - 备料 / SOP CRUD

    func upsertSop(_ doc: SopDoc) {
        var copy = doc
        copy.updatedAt = DateHelper.offsetDate(0)
        if let idx = state.sopDocs.firstIndex(where: { $0.id == copy.id }) {
            let allowed = state.sopDocs[idx].isStoreOrigin ? canWriteStoreSop : canWriteBrandSop
            guard allowed else {
                showToast("权限不足，无法修改该备料", isError: true)
                return
            }
            if copy.version == nil { copy.version = state.sopDocs[idx].version }
            if copy.revisions == nil { copy.revisions = state.sopDocs[idx].revisions }
            state.sopDocs[idx] = copy
            showToast("已更新备料「\(copy.title)」")
        } else {
            let allowed = copy.isStoreOrigin ? canWriteStoreSop : canWriteBrandSop
            guard allowed else {
                showToast("权限不足，无法新增该备料", isError: true)
                return
            }
            state.sopDocs.insert(copy, at: 0)
            showToast("已新增备料「\(copy.title)」")
        }
    }

    func saveSopNewVersion(_ updated: SopDoc, note: String, source: String = "manual") {
        guard let idx = state.sopDocs.firstIndex(where: { $0.id == updated.id }) else {
            var fresh = updated
            fresh.version = 1
            upsertSop(fresh)
            return
        }
        let current = state.sopDocs[idx]
        guard current.isStoreOrigin ? canWriteStoreSop : canWriteBrandSop else {
            showToast("权限不足，无法修改该备料", isError: true)
            return
        }
        let curVer = current.currentVersion
        let trimmedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let snap = SopRevision(
            version: curVer,
            savedAt: DateHelper.formatDateTime(Date()),
            note: trimmedNote.isEmpty ? "保存 v\(curVer + 1) 前快照" : trimmedNote,
            source: source,
            title: current.title,
            category: current.category,
            storage: current.storage,
            shelfLife: current.shelfLife,
            vessel: current.vessel,
            utensils: current.utensils,
            summary: current.summary,
            content: current.content,
            tips: current.tips,
            yieldInfo: current.yieldInfo,
            variants: current.variants
        )
        var history = current.revisions ?? []
        history.insert(snap, at: 0)
        if history.count > Self.maxRevisions {
            history = Array(history.prefix(Self.maxRevisions))
        }
        var next = updated
        next.updatedAt = DateHelper.offsetDate(0)
        next.version = curVer + 1
        next.revisions = history
        state.sopDocs[idx] = next
        showToast("已保存备料新版本 v\(curVer + 1)")
    }

    func restoreSopRevision(docId: String, revisionId: String) {
        guard let idx = state.sopDocs.firstIndex(where: { $0.id == docId }) else { return }
        let current = state.sopDocs[idx]
        guard current.isStoreOrigin ? canWriteStoreSop : canWriteBrandSop else {
            showToast("权限不足，无法回滚该备料", isError: true)
            return
        }
        guard let rev = (current.revisions ?? []).first(where: { $0.id == revisionId }) else { return }
        let curVer = current.currentVersion
        let backup = SopRevision(
            version: curVer,
            savedAt: DateHelper.formatDateTime(Date()),
            note: "回滚至 v\(rev.version) 前备份",
            source: "restore",
            title: current.title,
            category: current.category,
            storage: current.storage,
            shelfLife: current.shelfLife,
            vessel: current.vessel,
            utensils: current.utensils,
            summary: current.summary,
            content: current.content,
            tips: current.tips,
            yieldInfo: current.yieldInfo,
            variants: current.variants
        )
        var history = current.revisions ?? []
        history.insert(backup, at: 0)
        if history.count > Self.maxRevisions {
            history = Array(history.prefix(Self.maxRevisions))
        }
        var next = current
        next.title = rev.title
        next.category = rev.category
        next.storage = rev.storage
        next.shelfLife = rev.shelfLife
        next.vessel = rev.vessel
        next.utensils = rev.utensils
        next.summary = rev.summary
        next.content = rev.content
        next.tips = rev.tips
        next.yieldInfo = rev.yieldInfo
        next.variants = rev.variants
        next.updatedAt = DateHelper.offsetDate(0)
        next.version = curVer + 1
        next.revisions = history
        state.sopDocs[idx] = next
        showToast("已回滚至 v\(rev.version)（当前 v\(curVer + 1)）")
    }

    func deleteSop(_ id: String) {
        guard let target = state.sopDocs.first(where: { $0.id == id }) else { return }
        guard target.isStoreOrigin ? canWriteStoreSop : canWriteBrandSop else {
            showToast("权限不足，无法删除该备料", isError: true)
            return
        }
        state.sopDocs.removeAll { $0.id == id }
        showToast("已删除备料项")
    }

}

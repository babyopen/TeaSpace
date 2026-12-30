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
    @Published var offlineGuestMode: Bool = false
    @Published var cloudOfflineBanner: String? = nil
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
        guard !isBootstrapping else { return }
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
        persistenceQueue.async {
            if let data = try? JSONEncoder().encode(payload) {
                UserDefaults.standard.set(data, forKey: storageKey)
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
        let nfkc = raw.precomposedStringWithCompatibilityMapping
        let stripped = nfkc.replacingOccurrences(
            of: "[\u{200B}-\u{200D}\u{FEFF}]",
            with: "",
            options: .regularExpression
        )
        let collapsed = stripped.replacingOccurrences(
            of: "\\s+",
            with: " ",
            options: .regularExpression
        )
        return collapsed.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private func normalizeMultiline(_ raw: String) -> String {
        raw.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func isIncomingLikelyOlder(existingVersion: Int, incomingVersion: Int, existingUpdatedAt: String? = nil, incomingUpdatedAt: String? = nil) -> Bool {
        if incomingVersion < existingVersion { return true }
        if let eDate = existingUpdatedAt?.trimmingCharacters(in: .whitespacesAndNewlines),
           let iDate = incomingUpdatedAt?.trimmingCharacters(in: .whitespacesAndNewlines),
           !eDate.isEmpty, !iDate.isEmpty, iDate < eDate {
            return true
        }
        return false
    }

    func findRecipeByName(_ rawName: String, excludingId: String? = nil) -> Recipe? {
        let key = normalizeEntityName(rawName)
        guard !key.isEmpty else { return nil }
        return state.recipes.first { r in
            if let excludingId, r.id == excludingId { return false }
            return normalizeEntityName(r.name) == key
        }
    }

    func findSopByTitle(_ rawTitle: String, excludingId: String? = nil) -> SopDoc? {
        let key = normalizeEntityName(rawTitle)
        guard !key.isEmpty else { return nil }
        return state.sopDocs.first { d in
            if let excludingId, d.id == excludingId { return false }
            return normalizeEntityName(d.title) == key
        }
    }

    func isSameRecipeContent(_ a: Recipe, _ b: Recipe) -> Bool {
        if a.category.trimmingCharacters(in: .whitespacesAndNewlines) != b.category.trimmingCharacters(in: .whitespacesAndNewlines) {
            return false
        }
        func normVars(_ r: Recipe) -> [(String, String, String)] {
            let list = r.variants.isEmpty
                ? [CupVariant(size: r.size, ingredients: r.ingredients, steps: r.steps)]
                : r.variants
            return list.map {
                (
                    normalizeEntityName($0.size),
                    normalizeMultiline($0.ingredients),
                    normalizeMultiline($0.steps)
                )
            }
            .sorted {
                if $0.0 != $1.0 { return $0.0 < $1.0 }
                if $0.1 != $1.1 { return $0.1 < $1.1 }
                return $0.2 < $1.2
            }
        }
        let va = normVars(a)
        let vb = normVars(b)
        guard va.count == vb.count else { return false }
        return zip(va, vb).allSatisfy { $0.0 == $1.0 && $0.1 == $1.1 && $0.2 == $1.2 }
    }

    func isSameSopContent(_ a: SopDoc, _ b: SopDoc) -> Bool {
        func t(_ s: String) -> String { normalizeMultiline(s) }
        guard t(a.category) == t(b.category),
              t(a.storage) == t(b.storage),
              t(a.shelfLife) == t(b.shelfLife),
              t(a.vessel) == t(b.vessel),
              t(a.utensils) == t(b.utensils),
              t(a.summary) == t(b.summary),
              t(a.content) == t(b.content),
              t(a.tips) == t(b.tips),
              t(a.yieldInfo) == t(b.yieldInfo),
              a.variants.count == b.variants.count else {
            return false
        }
        func normSopVars(_ d: SopDoc) -> [(String, String, String)] {
            d.variants.map { (normalizeEntityName($0.size), t($0.ingredients), t($0.yieldInfo)) }
                .sorted {
                    if $0.0 != $1.0 { return $0.0 < $1.0 }
                    if $0.1 != $1.1 { return $0.1 < $1.1 }
                    return $0.2 < $1.2
                }
        }
        return zip(normSopVars(a), normSopVars(b)).allSatisfy {
            $0.0 == $1.0 && $0.1 == $1.1 && $0.2 == $1.2
        }
    }

    private func mergeIncomingRecipes(_ inRecipes: [Recipe]) -> (added: Int, updated: Int, skipped: Int, olderCount: Int) {
        var recipesCopy = state.recipes
        var indexByKey: [String: Int] = [:]
        for (idx, r) in recipesCopy.enumerated() {
            let key = normalizeEntityName(r.name)
            if !key.isEmpty && indexByKey[key] == nil {
                indexByKey[key] = idx
            }
        }
        var added = 0
        var updated = 0
        var skipped = 0
        var olderCount = 0
        let nowStr = DateHelper.formatDateTime(Date())

        for item in inRecipes {
            let key = normalizeEntityName(item.name)
            guard !key.isEmpty else { continue }
            if let existingIdx = indexByKey[key] {
                let existing = recipesCopy[existingIdx]
                if isSameRecipeContent(existing, item) {
                    skipped += 1
                    continue
                }
                if isIncomingLikelyOlder(existingVersion: existing.currentVersion, incomingVersion: item.currentVersion) {
                    olderCount += 1
                }
                let curVer = existing.currentVersion
                let snap = RecipeRevision(
                    version: curVer,
                    savedAt: nowStr,
                    note: "增量导入同名更新前自动备份",
                    source: "import",
                    name: existing.name,
                    category: existing.category,
                    size: existing.size,
                    ingredients: existing.ingredients,
                    steps: existing.steps,
                    variants: existing.variants
                )
                var history = existing.revisions ?? []
                history.insert(snap, at: 0)
                if history.count > Self.maxRevisions {
                    history = Array(history.prefix(Self.maxRevisions))
                }
                var next = item
                next.id = existing.id
                next.name = existing.name
                next.favorite = existing.favorite || item.favorite
                next.version = curVer + 1
                next.revisions = history
                recipesCopy[existingIdx] = next
                updated += 1
            } else {
                indexByKey[key] = recipesCopy.count
                recipesCopy.append(item)
                added += 1
            }
        }
        if added > 0 || updated > 0 {
            state.recipes = recipesCopy
        }
        return (added, updated, skipped, olderCount)
    }

    private func mergeIncomingSops(_ inSops: [SopDoc]) -> (added: Int, updated: Int, skipped: Int, olderCount: Int) {
        var sopsCopy = state.sopDocs
        var indexByKey: [String: Int] = [:]
        for (idx, d) in sopsCopy.enumerated() {
            let key = normalizeEntityName(d.title)
            if !key.isEmpty && indexByKey[key] == nil {
                indexByKey[key] = idx
            }
        }
        var added = 0
        var updated = 0
        var skipped = 0
        var olderCount = 0
        let nowStr = DateHelper.formatDateTime(Date())
        let todayStr = DateHelper.offsetDate(0)

        for item in inSops {
            let key = normalizeEntityName(item.title)
            guard !key.isEmpty else { continue }
            if let existingIdx = indexByKey[key] {
                let existing = sopsCopy[existingIdx]
                if isSameSopContent(existing, item) {
                    skipped += 1
                    continue
                }
                if isIncomingLikelyOlder(
                    existingVersion: existing.currentVersion,
                    incomingVersion: item.currentVersion,
                    existingUpdatedAt: existing.updatedAt,
                    incomingUpdatedAt: item.updatedAt
                ) {
                    olderCount += 1
                }
                let curVer = existing.currentVersion
                let snap = SopRevision(
                    version: curVer,
                    savedAt: nowStr,
                    note: "增量导入同名更新前自动备份",
                    source: "import",
                    title: existing.title,
                    category: existing.category,
                    storage: existing.storage,
                    shelfLife: existing.shelfLife,
                    vessel: existing.vessel,
                    utensils: existing.utensils,
                    summary: existing.summary,
                    content: existing.content,
                    tips: existing.tips,
                    yieldInfo: existing.yieldInfo,
                    variants: existing.variants
                )
                var history = existing.revisions ?? []
                history.insert(snap, at: 0)
                if history.count > Self.maxRevisions {
                    history = Array(history.prefix(Self.maxRevisions))
                }
                var next = item
                next.id = existing.id
                next.title = existing.title
                next.updatedAt = todayStr
                next.version = curVer + 1
                next.revisions = history
                sopsCopy[existingIdx] = next
                updated += 1
            } else {
                indexByKey[key] = sopsCopy.count
                sopsCopy.append(item)
                added += 1
            }
        }
        if added > 0 || updated > 0 {
            state.sopDocs = sopsCopy
        }
        return (added, updated, skipped, olderCount)
    }

    private func mergeIncomingInventory(_ inInv: [InventoryItem]) -> Int {
        var existingIds = Set(state.inventory.map(\.id))
        var existingNames = Set(state.inventory.map { normalizeEntityName($0.name) }.filter { !$0.isEmpty })
        var added = 0
        for item in inInv {
            let key = normalizeEntityName(item.name)
            if existingIds.contains(item.id) || (!key.isEmpty && existingNames.contains(key)) { continue }
            state.inventory.append(item)
            existingIds.insert(item.id)
            if !key.isEmpty { existingNames.insert(key) }
            added += 1
        }
        return added
    }

    private func mergeIncomingBatches(_ inBatches: [ExpiryBatch]) -> Int {
        var existingIds = Set(state.batches.map(\.id))
        var existingKeys = Set(state.batches.map { "\(normalizeEntityName($0.name))|\($0.expiryDate)" })
        var added = 0
        for batch in inBatches {
            let key = "\(normalizeEntityName(batch.name))|\(batch.expiryDate)"
            if existingIds.contains(batch.id) || existingKeys.contains(key) { continue }
            state.batches.append(batch)
            existingIds.insert(batch.id)
            existingKeys.insert(key)
            added += 1
        }
        return added
    }

    // MARK: - 配方 CRUD

    static let maxRevisions = 20

    func upsertRecipe(_ recipe: Recipe) {
        if let idx = state.recipes.firstIndex(where: { $0.id == recipe.id }) {
            var copy = recipe
            if copy.version == nil { copy.version = state.recipes[idx].version }
            if copy.revisions == nil { copy.revisions = state.recipes[idx].revisions }
            state.recipes[idx] = copy
            showToast("已更新配方「\(copy.name)」")
        } else {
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
    var canHideBrandRecipes: Bool {
        isCloudSignedIn && !canWriteBrandRecipes && hasCloudPermission("storeSettingsManage")
    }
    var canHideBrandSop: Bool {
        isCloudSignedIn && !canWriteBrandSop && hasCloudPermission("storeSettingsManage")
    }

    func isBrandRecipeHidden(_ id: String) -> Bool {
        (state.settings.hiddenBrandRecipeIds ?? []).contains(id)
    }

    func isBrandSopHidden(_ id: String) -> Bool {
        (state.settings.hiddenBrandSopIds ?? []).contains(id)
    }

    var hiddenBrandRecipes: [Recipe] {
        state.recipes.filter { !$0.isStoreOrigin && isBrandRecipeHidden($0.id) }
    }

    var hiddenBrandSopDocs: [SopDoc] {
        state.sopDocs.filter { !$0.isStoreOrigin && isBrandSopHidden($0.id) }
    }

    func setBrandRecipeHidden(_ id: String, hidden: Bool) {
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
        var ids = state.settings.hiddenBrandSopIds ?? []
        if hidden {
            if !ids.contains(id) { ids.append(id) }
        } else {
            ids.removeAll { $0 == id }
        }
        state.settings.hiddenBrandSopIds = ids
        showToast(hidden ? "已在本店隐藏该总部备料" : "已恢复显示该总部备料")
    }

    func restoreAllHiddenBrandItems() {
        state.settings.hiddenBrandRecipeIds = []
        state.settings.hiddenBrandSopIds = []
        showToast("已恢复显示全部总部条目")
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
        if isIngredient {
            state.settings.ingredientSnippets.removeAll { $0 == tag }
        } else {
            state.settings.stepSnippets.removeAll { $0 == tag }
        }
        showToast("已删除标签「\(tag)」")
    }

    func renameSnippet(from oldTag: String, to rawNew: String, isIngredient: Bool) {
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
        if let idx = state.inventory.firstIndex(where: { $0.id == item.id }) {
            state.inventory[idx] = item
            showToast("已更新原料「\(item.name)」")
        } else {
            state.inventory.insert(item, at: 0)
            showToast("已添加原料「\(item.name)」")
        }
    }

    func adjustStock(id: String, delta: Double) {
        guard let idx = state.inventory.firstIndex(where: { $0.id == id }) else { return }
        let next = max(0, ((state.inventory[idx].qty + delta) * 100).rounded() / 100)
        state.inventory[idx].qty = next
    }

    func setStock(id: String, qty: Double) {
        guard let idx = state.inventory.firstIndex(where: { $0.id == id }) else { return }
        let next = max(0, (qty * 100).rounded() / 100)
        state.inventory[idx].qty = next
        showToast("已更新库存为 \(InventoryItem.formatNumber(next)) \(state.inventory[idx].unit)")
    }

    func deleteInventory(_ id: String) {
        state.inventory.removeAll { $0.id == id }
        showToast("已删除原料")
    }

    // MARK: - 仓库盘点记录（上限 30 条）

    static let maxStocktakeLogs = 30

    var stocktakeLogs: [StocktakeRecord] {
        state.stocktakeLogs ?? []
    }

    func addStocktakeLog(_ record: StocktakeRecord) {
        var logs = state.stocktakeLogs ?? []
        logs.insert(record, at: 0)
        if logs.count > Self.maxStocktakeLogs {
            logs = Array(logs.prefix(Self.maxStocktakeLogs))
        }
        state.stocktakeLogs = logs
    }

    func deleteStocktakeLog(_ id: String) {
        guard var logs = state.stocktakeLogs else { return }
        logs.removeAll { $0.id == id }
        state.stocktakeLogs = logs
        showToast("已删除盘点记录")
    }

    // MARK: - 效期批次 CRUD

    func upsertBatch(_ batch: ExpiryBatch) {
        if let idx = state.batches.firstIndex(where: { $0.id == batch.id }) {
            state.batches[idx] = batch
            showToast("已更新效期记录")
        } else {
            state.batches.insert(batch, at: 0)
            showToast("已记录效期批次")
        }
    }

    func deleteBatch(_ id: String) {
        state.batches.removeAll { $0.id == id }
        showToast("已核销/移除批次")
    }

    // MARK: - 备料 / SOP CRUD

    func upsertSop(_ doc: SopDoc) {
        var copy = doc
        copy.updatedAt = DateHelper.offsetDate(0)
        if let idx = state.sopDocs.firstIndex(where: { $0.id == copy.id }) {
            if copy.version == nil { copy.version = state.sopDocs[idx].version }
            if copy.revisions == nil { copy.revisions = state.sopDocs[idx].revisions }
            state.sopDocs[idx] = copy
            showToast("已更新备料「\(copy.title)」")
        } else {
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
        state.sopDocs.removeAll { $0.id == id }
        showToast("已删除备料项")
    }

    // MARK: - 批量操作（单次写入，触发一次防抖保存与云同步）

    func batchMoveRecipes(ids: Set<String>, to rawCategory: String) {
        let cat = rawCategory.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !ids.isEmpty, !cat.isEmpty else { return }
        if !state.settings.recipeCategories.contains(cat) {
            state.settings.recipeCategories.append(cat)
        }
        var copy = state.recipes
        var moved = 0
        for i in copy.indices where ids.contains(copy[i].id) {
            if copy[i].category != cat {
                copy[i].category = cat
                moved += 1
            }
        }
        if moved > 0 { state.recipes = copy }
        showToast(moved > 0 ? "已将 \(moved) 个配方移至「\(cat)」" : "所选项已在「\(cat)」中")
    }

    func batchDeleteRecipes(ids: Set<String>) {
        guard !ids.isEmpty else { return }
        let before = state.recipes.count
        var copy = state.recipes
        copy.removeAll { ids.contains($0.id) }
        let removed = before - copy.count
        if removed > 0 { state.recipes = copy }
        showToast("已删除 \(removed) 个配方")
    }

    func batchSetRecipesNew(ids: Set<String>, isNew: Bool) {
        guard !ids.isEmpty else { return }
        let until = isNew ? DateHelper.offsetDate(30) : nil
        var copy = state.recipes
        var changed = 0
        for i in copy.indices where ids.contains(copy[i].id) {
            copy[i].isNew = isNew
            copy[i].newUntil = until
            changed += 1
        }
        if changed > 0 { state.recipes = copy }
        showToast(isNew ? "已将 \(changed) 个配方标为上新（30天）" : "已取消 \(changed) 个配方的上新标记")
    }

    func batchSetRecipesFavorite(ids: Set<String>, favorite: Bool) {
        guard !ids.isEmpty else { return }
        var copy = state.recipes
        var changed = 0
        for i in copy.indices where ids.contains(copy[i].id) {
            copy[i].favorite = favorite
            changed += 1
        }
        if changed > 0 { state.recipes = copy }
        showToast(favorite ? "已收藏 \(changed) 个配方" : "已取消收藏 \(changed) 个配方")
    }

    func batchMoveInventory(ids: Set<String>, to rawCategory: String) {
        let cat = rawCategory.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !ids.isEmpty, !cat.isEmpty else { return }
        if !state.settings.inventoryCategories.contains(cat) {
            state.settings.inventoryCategories.append(cat)
        }
        var copy = state.inventory
        var moved = 0
        for i in copy.indices where ids.contains(copy[i].id) {
            if copy[i].category != cat {
                copy[i].category = cat
                moved += 1
            }
        }
        if moved > 0 { state.inventory = copy }
        showToast(moved > 0 ? "已将 \(moved) 项原料移至「\(cat)」" : "所选项已在「\(cat)」中")
    }

    func batchDeleteInventory(ids: Set<String>) {
        guard !ids.isEmpty else { return }
        let before = state.inventory.count
        var copy = state.inventory
        copy.removeAll { ids.contains($0.id) }
        let removed = before - copy.count
        if removed > 0 { state.inventory = copy }
        showToast("已删除 \(removed) 项原料")
    }

    func batchMoveSop(ids: Set<String>, to rawCategory: String) {
        let cat = rawCategory.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !ids.isEmpty, !cat.isEmpty else { return }
        if !state.settings.prepCategories.contains(cat) {
            state.settings.prepCategories.append(cat)
        }
        var copy = state.sopDocs
        var moved = 0
        let today = DateHelper.offsetDate(0)
        for i in copy.indices where ids.contains(copy[i].id) {
            if copy[i].category != cat {
                copy[i].category = cat
                copy[i].updatedAt = today
                moved += 1
            }
        }
        if moved > 0 { state.sopDocs = copy }
        showToast(moved > 0 ? "已将 \(moved) 项备料移至「\(cat)」" : "所选项已在「\(cat)」中")
    }

    func batchDeleteSop(ids: Set<String>) {
        guard !ids.isEmpty else { return }
        let before = state.sopDocs.count
        var copy = state.sopDocs
        copy.removeAll { ids.contains($0.id) }
        let removed = before - copy.count
        if removed > 0 { state.sopDocs = copy }
        showToast("已删除 \(removed) 项备料")
    }

    func batchDeleteBatches(ids: Set<String>) {
        guard !ids.isEmpty else { return }
        let before = state.batches.count
        var copy = state.batches
        copy.removeAll { ids.contains($0.id) }
        let removed = before - copy.count
        if removed > 0 { state.batches = copy }
        showToast("已核销/移除 \(removed) 个批次")
    }

    // MARK: - 分类管理（增删改、重排、同步引用项）

    enum CategoryDomain {
        case recipe, inventory, prep
    }

    func categories(for domain: CategoryDomain) -> [String] {
        let configured: [String]
        let used: [String]
        switch domain {
        case .recipe:
            configured = state.settings.recipeCategories
            used = state.recipes.map(\.category)
        case .inventory:
            configured = state.settings.inventoryCategories
            used = state.inventory.map(\.category)
        case .prep:
            configured = state.settings.prepCategories
            used = state.sopDocs.map(\.category)
        }
        return CategoryService.mergeCategories(configured: configured, used: used)
    }

    func addCategory(_ name: String, domain: CategoryDomain) {
        switch CategoryService.add(name, to: categories(for: domain)) {
        case .empty:
            return
        case .duplicate(let dup):
            showToast("分类「\(dup)」已存在", isError: true)
        case .added(let updated, let addedName):
            setCategories(updated, domain: domain)
            showToast("已新增分类「\(addedName)」")
        }
    }

    func renameCategory(from oldName: String, to newName: String, domain: CategoryDomain) {
        switch CategoryService.rename(from: oldName, to: newName, in: categories(for: domain)) {
        case .unchanged, .notFound:
            return
        case .duplicate(let dup):
            showToast("分类「\(dup)」已存在", isError: true)
        case .renamed(let updated, let oldTrimmed, let trimmed):
            setCategories(updated, domain: domain)
            switch domain {
            case .recipe:
                for i in state.recipes.indices where state.recipes[i].category.trimmingCharacters(in: .whitespacesAndNewlines) == oldTrimmed {
                    state.recipes[i].category = trimmed
                }
            case .inventory:
                for i in state.inventory.indices where state.inventory[i].category.trimmingCharacters(in: .whitespacesAndNewlines) == oldTrimmed {
                    state.inventory[i].category = trimmed
                }
            case .prep:
                for i in state.sopDocs.indices where state.sopDocs[i].category.trimmingCharacters(in: .whitespacesAndNewlines) == oldTrimmed {
                    state.sopDocs[i].category = trimmed
                }
            }
            showToast("已重命名为「\(trimmed)」")
        }
    }

    func deleteCategory(_ name: String, domain: CategoryDomain) {
        switch CategoryService.delete(name, from: categories(for: domain)) {
        case .lastCategory:
            showToast("至少保留一个分类", isError: true)
        case .deleted(let updated, let target, let fallback):
            setCategories(updated, domain: domain)
            switch domain {
            case .recipe:
                for i in state.recipes.indices where state.recipes[i].category.trimmingCharacters(in: .whitespacesAndNewlines) == target {
                    state.recipes[i].category = fallback
                }
            case .inventory:
                for i in state.inventory.indices where state.inventory[i].category.trimmingCharacters(in: .whitespacesAndNewlines) == target {
                    state.inventory[i].category = fallback
                }
            case .prep:
                for i in state.sopDocs.indices where state.sopDocs[i].category.trimmingCharacters(in: .whitespacesAndNewlines) == target {
                    state.sopDocs[i].category = fallback
                }
            }
            showToast("已删除分类，原数据已迁至「\(fallback)」")
        }
    }

    func moveCategories(from source: IndexSet, to destination: Int, domain: CategoryDomain) {
        let updated = CategoryService.move(from: source, to: destination, in: categories(for: domain))
        setCategories(updated, domain: domain)
    }

    private func setCategories(_ list: [String], domain: CategoryDomain) {
        switch domain {
        case .recipe: state.settings.recipeCategories = list
        case .inventory: state.settings.inventoryCategories = list
        case .prep: state.settings.prepCategories = list
        }
    }

    // MARK: - 备份导出 / 导入 / 合并 / 重置

    func exportJSONString(includePrinterSecret: Bool = false, includeCustomBg: Bool = true) -> String? {
        let bgData = (includeCustomBg && state.settings.customBg == Self.bgFileSentinel)
            ? Self.readBgData(storeId: activeStoreId)
            : nil
        return BackupCodec.encode(
            state: state,
            includePrinterSecret: includePrinterSecret,
            includeCustomBg: includeCustomBg,
            bgFileSentinel: Self.bgFileSentinel,
            bgData: bgData
        )
    }

    func importJSON(_ data: Data, merge: Bool) -> Bool {
        let parsed: BackupCodec.ParsedPayload
        switch BackupCodec.parse(data) {
        case .failure(.tooLarge):
            showToast("备份文件过大（超过 15MB），请检查后重试", isError: true)
            return false
        case .failure(.invalidFormat):
            showToast("备份文件格式无效", isError: true)
            return false
        case .success(let payload):
            parsed = payload
        }

        let decoder = JSONDecoder()
        func decodeValue<T: Decodable>(_ obj: Any?, as type: T.Type) -> T? {
            BackupCodec.decodeValue(obj, as: type, decoder: decoder)
        }

        // 分模块备份（兼容 iOS 全键与 Web 省略未选键两种格式）
        if case let .partial(partialSet, rootDict, inSettings) = parsed {
            var restoredLabels: [String] = []
            var addedRecipes = 0
            var updatedRecipes = 0
            var skippedRecipes = 0
            var olderRecipes = 0
            var addedInventory = 0
            var addedBatches = 0
            var addedSops = 0
            var updatedSops = 0
            var skippedSops = 0
            var olderSops = 0

            if partialSet.contains("recipes") {
                if let inRecipes = decodeValue(rootDict["recipes"], as: [Recipe].self) {
                    if merge {
                        let res = mergeIncomingRecipes(inRecipes)
                        addedRecipes = res.added
                        updatedRecipes = res.updated
                        skippedRecipes = res.skipped
                        olderRecipes = res.olderCount
                    } else {
                        state.recipes = inRecipes
                    }
                }
                if let inCats = inSettings["recipeCategories"] as? [String] {
                    if merge {
                        for cat in inCats where !state.settings.recipeCategories.contains(cat) {
                            state.settings.recipeCategories.append(cat)
                        }
                    } else {
                        state.settings.recipeCategories = inCats
                    }
                }
                let inIngSnips = (inSettings["ingredientSnippets"] as? [String]) ?? (inSettings["recipeSnippets"] as? [String])
                if let inIngSnips {
                    if merge {
                        for tag in inIngSnips where !state.settings.ingredientSnippets.contains(tag) {
                            state.settings.ingredientSnippets.append(tag)
                        }
                    } else {
                        state.settings.ingredientSnippets = inIngSnips
                    }
                }
                let inStepSnips = (inSettings["stepSnippets"] as? [String]) ?? (inSettings["recipeStepSnippets"] as? [String])
                if let inStepSnips {
                    if merge {
                        for tag in inStepSnips where !state.settings.stepSnippets.contains(tag) {
                            state.settings.stepSnippets.append(tag)
                        }
                    } else {
                        state.settings.stepSnippets = inStepSnips
                    }
                }
                restoredLabels.append("配方")
            }

            if partialSet.contains("inventory") {
                if let inInv = decodeValue(rootDict["inventory"], as: [InventoryItem].self) {
                    if merge {
                        addedInventory = mergeIncomingInventory(inInv)
                    } else {
                        state.inventory = inInv
                    }
                }
                if let inCats = inSettings["inventoryCategories"] as? [String] {
                    if merge {
                        for cat in inCats where !state.settings.inventoryCategories.contains(cat) {
                            state.settings.inventoryCategories.append(cat)
                        }
                    } else {
                        state.settings.inventoryCategories = inCats
                    }
                }
                if let inLogs = decodeValue(rootDict["stocktakeLogs"], as: [StocktakeRecord].self) {
                    if merge {
                        let existingLogIds = Set((state.stocktakeLogs ?? []).map(\.id))
                        var merged = state.stocktakeLogs ?? []
                        merged.append(contentsOf: inLogs.filter { !existingLogIds.contains($0.id) })
                        state.stocktakeLogs = Array(merged.prefix(Self.maxStocktakeLogs))
                    } else {
                        state.stocktakeLogs = Array(inLogs.prefix(Self.maxStocktakeLogs))
                    }
                }
                restoredLabels.append("仓库")
            }

            if partialSet.contains("batches") {
                if let inBatches = decodeValue(rootDict["batches"], as: [ExpiryBatch].self) {
                    if merge {
                        addedBatches = mergeIncomingBatches(inBatches)
                    } else {
                        state.batches = inBatches
                    }
                }
                restoredLabels.append("效期")
            }

            if partialSet.contains("sopDocs") {
                if let inSops = decodeValue(rootDict["sopDocs"], as: [SopDoc].self) {
                    if merge {
                        let res = mergeIncomingSops(inSops)
                        addedSops = res.added
                        updatedSops = res.updated
                        skippedSops = res.skipped
                        olderSops = res.olderCount
                    } else {
                        state.sopDocs = inSops
                    }
                }
                if let inCats = inSettings["prepCategories"] as? [String] {
                    if merge {
                        for cat in inCats where !state.settings.prepCategories.contains(cat) {
                            state.settings.prepCategories.append(cat)
                        }
                    } else {
                        state.settings.prepCategories = inCats
                    }
                }
                restoredLabels.append("备料")
            }

            if partialSet.contains("account"), let inAccount = decodeValue(rootDict["account"], as: AccountInfo.self) {
                state.account = inAccount
                restoredLabels.append("账号")
            }

            if partialSet.contains("customBg") {
                let rawBg = (inSettings["customBg"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                if !rawBg.isEmpty && rawBg.hasPrefix("data:image/"),
                   let img = Base64ImageHelper.decode(rawBg),
                   let jpg = img.jpegData(compressionQuality: 0.80) {
                    Self.writeBgData(jpg, storeId: activeStoreId)
                    state.settings.customBg = Self.bgFileSentinel
                    refreshCustomBgImage(from: Self.bgFileSentinel)
                    if isCloudSignedIn {
                        markUserSyncPending("customBg")
                        let uploadUrl = "data:image/jpeg;base64,\(jpg.base64EncodedString())"
                        Task { [weak self] in
                            _ = await self?.cloudUploadUserBg(dataUrl: uploadUrl, clear: false)
                        }
                    }
                } else {
                    Self.writeBgData(nil, storeId: activeStoreId)
                    state.settings.customBg = ""
                    refreshCustomBgImage(from: "")
                    if isCloudSignedIn {
                        markUserSyncPending("customBg")
                        Task { [weak self] in
                            _ = await self?.cloudUploadUserBg(dataUrl: "", clear: true)
                        }
                    }
                }
                restoredLabels.append("背景图")
            }

            if partialSet.contains("aiConfig"), var inAI = decodeValue(inSettings["ai"], as: AISettings.self) {
                if inAI.apiKey.isEmpty {
                    inAI.apiKey = state.settings.ai.apiKey
                }
                state.settings.ai = inAI
                restoredLabels.append("AI 模型账号")
            }

            if partialSet.contains("printerConfig"), var inPrinter = decodeValue(inSettings["printer"], as: PrinterSettings.self) {
                inPrinter.apiUrl = BackupCodec.sanitizePrinterApiUrl(inPrinter.apiUrl)
                if inPrinter.ukey.isEmpty {
                    inPrinter.ukey = state.settings.printer.ukey
                }
                state.settings.printer = inPrinter
                restoredLabels.append("打印机账号")
            }

            if partialSet.contains("webdavConfig"), let wdDict = rootDict["webdavAccount"] as? [String: Any] {
                let current = loadWebDAVConfig()
                var nextWd = current.config
                if let s = wdDict["serverUrl"] as? String { nextWd.serverUrl = s }
                if let d = wdDict["remoteDir"] as? String { nextWd.remoteDir = d }
                if let u = wdDict["username"] as? String { nextWd.username = u }
                let nextPwd = (wdDict["password"] as? String) ?? current.password
                saveWebDAVConfig(nextWd, password: nextPwd)
                restoredLabels.append("WebDAV 账号")
            }

            saveNow()
            let suffix = restoredLabels.isEmpty ? "" : "：\(restoredLabels.joined(separator: "、"))"
            if merge {
                var detail: [String] = []
                let addedTotal = addedRecipes + addedInventory + addedBatches + addedSops
                let updatedTotal = updatedRecipes + updatedSops
                let skippedTotal = skippedRecipes + skippedSops
                let olderTotal = olderRecipes + olderSops
                if addedTotal > 0 { detail.append("新增 \(addedTotal) 项") }
                if updatedTotal > 0 { detail.append("更新版本 \(updatedTotal) 项（旧版入历史）") }
                if skippedTotal > 0 { detail.append("跳过相同 \(skippedTotal) 项") }
                if olderTotal > 0 { detail.append("疑似旧版本 \(olderTotal) 项") }
                let detailText = detail.isEmpty ? "" : "（\(detail.joined(separator: "，"))）"
                showToast("已按模块合并恢复\(suffix)\(detailText)")
            } else {
                showToast("已按模块覆盖恢复\(suffix)")
            }
            return true
        }

        // 旧版全量备份（无 _backupModules）保持原有逻辑不变
        guard case .full(var incoming) = parsed else {
            showToast("备份文件格式无效", isError: true)
            return false
        }

        // 安全清洗：仅允许 HTTPS 打印机接口与合法 data:image 背景图
        incoming.settings.printer.apiUrl = BackupCodec.sanitizePrinterApiUrl(incoming.settings.printer.apiUrl)
        let trimmedBg = BackupCodec.sanitizeCustomBg(incoming.settings.customBg)
        incoming.settings.customBg = trimmedBg
        if incoming.settings.printer.ukey.isEmpty {
            incoming.settings.printer.ukey = state.settings.printer.ukey
        }
        if incoming.settings.ai.apiKey.isEmpty {
            incoming.settings.ai.apiKey = state.settings.ai.apiKey
        }

        if !merge {
            let bgToApply: String
            var uploadedBgDataUrl: String? = nil
            if !trimmedBg.isEmpty && trimmedBg.hasPrefix("data:image/"),
               let img = Base64ImageHelper.decode(trimmedBg),
               let jpg = img.jpegData(compressionQuality: 0.80) {
                Self.writeBgData(jpg, storeId: activeStoreId)
                bgToApply = Self.bgFileSentinel
                uploadedBgDataUrl = "data:image/jpeg;base64,\(jpg.base64EncodedString())"
            } else {
                bgToApply = state.settings.customBg
            }
            incoming.settings.customBg = bgToApply
            state = incoming
            refreshCustomBgImage(from: bgToApply)
            saveNow()
            if isCloudSignedIn, let uploadUrl = uploadedBgDataUrl {
                markUserSyncPending("customBg")
                Task { [weak self] in
                    _ = await self?.cloudUploadUserBg(dataUrl: uploadUrl, clear: false)
                }
            }
            showToast("已覆盖恢复备份数据")
            return true
        }

        let recipeRes = mergeIncomingRecipes(incoming.recipes)
        for cat in incoming.settings.recipeCategories where !state.settings.recipeCategories.contains(cat) {
            state.settings.recipeCategories.append(cat)
        }
        for tag in incoming.settings.ingredientSnippets where !state.settings.ingredientSnippets.contains(tag) {
            state.settings.ingredientSnippets.append(tag)
        }
        for tag in incoming.settings.stepSnippets where !state.settings.stepSnippets.contains(tag) {
            state.settings.stepSnippets.append(tag)
        }

        let addedInv = mergeIncomingInventory(incoming.inventory)
        for cat in incoming.settings.inventoryCategories where !state.settings.inventoryCategories.contains(cat) {
            state.settings.inventoryCategories.append(cat)
        }
        if let incLogs = incoming.stocktakeLogs, !incLogs.isEmpty {
            let existingLogIds = Set((state.stocktakeLogs ?? []).map(\.id))
            var merged = state.stocktakeLogs ?? []
            merged.append(contentsOf: incLogs.filter { !existingLogIds.contains($0.id) })
            state.stocktakeLogs = Array(merged.prefix(Self.maxStocktakeLogs))
        }

        _ = mergeIncomingBatches(incoming.batches)

        let sopRes = mergeIncomingSops(incoming.sopDocs)
        for cat in incoming.settings.prepCategories where !state.settings.prepCategories.contains(cat) {
            state.settings.prepCategories.append(cat)
        }

        saveNow()
        let updatedTotal = recipeRes.updated + sopRes.updated
        let skippedTotal = recipeRes.skipped + sopRes.skipped
        let olderTotal = recipeRes.olderCount + sopRes.olderCount
        var parts: [String] = ["新增 \(recipeRes.added) 配方 / \(addedInv) 原料"]
        if updatedTotal > 0 { parts.append("更新版本 \(updatedTotal) 项（旧版入历史）") }
        if skippedTotal > 0 { parts.append("跳过相同 \(skippedTotal) 项") }
        if olderTotal > 0 { parts.append("疑似旧版本 \(olderTotal) 项") }
        showToast("已合并导入：\(parts.joined(separator: "，"))")
        return true
    }

    func clearAllData() {
        Self.writeBgData(nil, storeId: activeStoreId)
        Self.clearLegacyBgKeys(defaults: defaults)
        var next = ShopState.defaultState
        next.settings.printer = state.settings.printer
        state = next
        refreshCustomBgImage(from: next.settings.customBg)
        saveNow()
        if isCloudSignedIn {
            markUserSyncPending("customBg")
            Task { [weak self] in
                _ = await self?.cloudUploadUserBg(dataUrl: "", clear: true)
            }
        }
        showToast("已清空所有数据（保留打印机配置）")
    }

    // MARK: - 飞鹅云标签打印（SHA-1 签名 + 严格表单编码）

    func bindFeiePrinter(sn: String, key: String, region: String) async -> (ok: Bool, message: String, alreadyBound: Bool) {
        guard isCloudSignedIn else {
            return (false, "请先登录门店账号后再绑定打印机", false)
        }
        guard hasCloudPermission("printerBind") else {
            return (false, "无绑定或修改打印机权限", false)
        }
        let cleanSn = sn.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanRegion = (region == "intl") ? "intl" : "cn"
        guard !cleanSn.isEmpty else {
            return (false, "请填写打印机编号（SN）", false)
        }
        guard !cleanKey.isEmpty else {
            return (false, "请填写打印机识别码（KEY）", false)
        }
        let res = await cloudPost(action: "bindPrinter", body: [
            "sn": cleanSn,
            "key": cleanKey,
            "region": cleanRegion
        ])
        guard res.ok else {
            return (false, res.error, false)
        }
        let alreadyBound = (res.json["alreadyBound"] as? Bool) ?? false
        state.settings.printer.sn = cleanSn
        state.settings.printer.region = cleanRegion
        state.settings.printer.enabled = true
        saveNow()
        let msg = (res.json["message"] as? String) ?? (alreadyBound ? "打印机已绑定" : "打印机绑定成功")
        return (true, msg, alreadyBound)
    }

    func queryPrinterStatus() async -> (ok: Bool, message: String) {
        let p = trimmedPrinter(state.settings.printer)
        guard p.canPrint(cloudSignedIn: isCloudSignedIn) else {
            return (false, p.isConfigured ? "请先登录门店账号后通过云端使用打印机" : "请先填写打印机编号（SN）")
        }
        return await sendFeieyun(apiname: "Open_queryPrinterStatus", sn: p.sn, content: nil, times: nil, printer: p)
    }

    @discardableResult
    func printLabel(_ payload: LabelPrintPayload, copies: Int? = nil, showToast shouldShowToast: Bool = true) async -> (ok: Bool, message: String) {
        let printer = trimmedPrinter(state.settings.printer)
        guard printer.canPrint(cloudSignedIn: isCloudSignedIn) else {
            let msg = printer.isConfigured
                ? "请先登录门店账号后通过云端使用打印机"
                : "请先在「我的 → 飞鹅云标签打印」绑定打印机 SN"
            if shouldShowToast { showToast(msg, isError: true) }
            return (false, msg)
        }
        let safeTitle = xmlEscape(payload.title)
        let safeStorage = xmlEscape(payload.storage)
        let safeExpiry = xmlEscape(payload.expiryText)
        let safeOpened = xmlEscape(payload.openedText)
        let safeFooter = xmlEscape(String(payload.footerText.prefix(18)))

        let lines = [
            "<DIRECTION>\(printer.direction)</DIRECTION>",
            "<TEXT x=\"16\" y=\"16\" font=\"12\" w=\"1\" h=\"1\" r=\"0\">\(safeTitle)</TEXT>",
            "<TEXT x=\"16\" y=\"56\" font=\"12\" w=\"1\" h=\"1\" r=\"0\">保存：\(safeStorage)</TEXT>",
            "<TEXT x=\"16\" y=\"92\" font=\"12\" w=\"1\" h=\"1\" r=\"0\">到期：\(safeExpiry)</TEXT>",
            "<TEXT x=\"16\" y=\"128\" font=\"12\" w=\"1\" h=\"1\" r=\"0\">开封：\(safeOpened)</TEXT>",
            "<TEXT x=\"16\" y=\"164\" font=\"12\" w=\"1\" h=\"1\" r=\"0\">\(safeFooter)</TEXT>"
        ]
        let times = max(1, copies ?? payload.defaultCopies)
        let result = await sendFeieyun(
            apiname: "Open_printLabelMsg",
            sn: printer.sn,
            content: lines.joined(separator: "\n"),
            times: times,
            printer: printer
        )
        if shouldShowToast {
            showToast(result.ok ? "已发送打印任务（\(times) 份）" : result.message, isError: !result.ok)
        }
        return result
    }

    @discardableResult
    func printBatchLabel(_ batch: ExpiryBatch, copiesOverride: Int? = nil, showToast shouldShowToast: Bool = true) async -> (ok: Bool, message: String) {
        let payload = LabelPrintPayload.from(
            batch: batch,
            warnMinutes: state.settings.expiryWarningMinutes,
            storeName: state.account.storeName,
            copies: copiesOverride ?? state.settings.printer.copies
        )
        return await printLabel(payload, copies: copiesOverride, showToast: shouldShowToast)
    }

    @discardableResult
    func printTestLabel() async -> (ok: Bool, message: String) {
        let printer = trimmedPrinter(state.settings.printer)
        guard printer.canPrint(cloudSignedIn: isCloudSignedIn) else {
            let msg = printer.isConfigured ? "请先登录门店账号后通过云端使用打印机" : "请先填写打印机编号（SN）"
            showToast(msg, isError: true)
            return (false, msg)
        }
        let now = DateHelper.formatDateTime(Date())
        let lines = [
            "<SIZE>\(printer.paperWidth),\(printer.paperHeight)</SIZE>",
            "<DIRECTION>\(printer.direction)</DIRECTION>",
            "<TEXT x=\"16\" y=\"16\" font=\"12\" w=\"1\" h=\"1\" r=\"0\">Tea Space 测试贴</TEXT>",
            "<TEXT x=\"16\" y=\"56\" font=\"12\" w=\"1\" h=\"1\" r=\"0\">门店：\(xmlEscape(state.account.storeName))</TEXT>",
            "<TEXT x=\"16\" y=\"92\" font=\"12\" w=\"1\" h=\"1\" r=\"0\">时间：\(now)</TEXT>",
            "<TEXT x=\"16\" y=\"128\" font=\"12\" w=\"1\" h=\"1\" r=\"0\">规格：\(printer.paperWidth)x\(printer.paperHeight)mm</TEXT>"
        ]
        let result = await sendFeieyun(
            apiname: "Open_printLabelMsg",
            sn: printer.sn,
            content: lines.joined(separator: "\n"),
            times: 1,
            printer: printer
        )
        showToast(result.message, isError: !result.ok)
        return result
    }

    private func trimmedPrinter(_ p: PrinterSettings) -> PrinterSettings {
        var copy = p
        copy.apiUrl = p.apiUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        copy.user = p.user.trimmingCharacters(in: .whitespacesAndNewlines)
        copy.ukey = p.ukey.trimmingCharacters(in: .whitespacesAndNewlines)
        copy.sn = p.sn.trimmingCharacters(in: .whitespacesAndNewlines)
        return copy
    }

    private func sendFeieyun(
        apiname: String,
        sn: String,
        content: String?,
        times: Int?,
        printer: PrinterSettings
    ) async -> (ok: Bool, message: String) {
        let hasDirectCreds = !printer.user.isEmpty && !printer.ukey.isEmpty
        if isCloudSignedIn {
            var body: [String: Any] = [
                "region": printer.regionValue,
                "apiname": apiname,
                "sn": sn
            ]
            if let content { body["content"] = content }
            if let times { body["times"] = times }
            let res = await cloudPost(action: "feieProxy", body: body)
            if res.ok {
                let dataObj = (res.json["data"] as? [String: Any]) ?? res.json
                let ret = (dataObj["ret"] as? Int) ?? 0
                let msg = (dataObj["msg"] as? String) ?? ""
                let respData = (dataObj["data"] as? String) ?? ""
                if ret == 0 {
                    if apiname == "Open_queryPrinterStatus" {
                        return (true, respData.isEmpty ? "连接正常（返回 ok）" : "连接正常：\(respData)")
                    }
                    return (true, "已发送打印任务到飞鹅云")
                }
                return (false, "飞鹅云返回错误（ret=\(ret)）：\(msg.isEmpty ? "请检查 SN 与节点设置" : msg)")
            }
            if !hasDirectCreds {
                return (false, res.error)
            }
        }
        guard hasDirectCreds else {
            return (false, "请先登录门店账号后通过云端使用打印机")
        }
        let defaultNodeUrl = printer.regionValue == "cn"
            ? "https://api.feieyun.cn/Api/Open/"
            : "https://api.de.feieyun.com:443/Api/Open/"
        let rawApiUrl = printer.apiUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        let targetUrlStr = rawApiUrl.isEmpty ? defaultNodeUrl : rawApiUrl
        guard let url = URL(string: targetUrlStr),
              url.scheme?.lowercased() == "https",
              !(url.host ?? "").isEmpty else {
            return (false, "打印机 API 地址必须为有效的 https:// 地址")
        }
        let stime = String(Int(Date().timeIntervalSince1970))
        let rawSig = printer.user + printer.ukey + stime
        let sig = Insecure.SHA1.hash(data: Data(rawSig.utf8)).map { String(format: "%02x", $0) }.joined()

        var pairs: [(String, String)] = [
            ("user", printer.user),
            ("stime", stime),
            ("sig", sig),
            ("apiname", apiname),
            ("sn", sn)
        ]
        if let content { pairs.append(("content", content)) }
        if let times { pairs.append(("times", String(times))) }

        let formBody = pairs
            .map { "\(formEncode($0.0))=\(formEncode($0.1))" }
            .joined(separator: "&")

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 12
        req.setValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")
        req.httpBody = formBody.data(using: .utf8)

        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            let httpStatus = (response as? HTTPURLResponse)?.statusCode ?? 0
            if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let ret = obj["ret"] as? Int {
                let msg = (obj["msg"] as? String) ?? ""
                let respData = (obj["data"] as? String) ?? ""
                if ret == 0 {
                    if apiname == "Open_queryPrinterStatus" {
                        return (true, respData.isEmpty ? "连接正常（返回 ok）" : "连接正常：\(respData)")
                    }
                    return (true, "已发送打印任务到飞鹅云")
                } else {
                    return (false, "飞鹅云返回错误（ret=\(ret)）：\(msg.isEmpty ? "请检查 USER/UKEY/SN 与 API 节点" : msg)")
                }
            } else {
                let rawText = String(data: data, encoding: .utf8) ?? ""
                return (false, "接口响应异常（HTTP \(httpStatus)）：\(String(rawText.prefix(80)))")
            }
        } catch {
            return (false, "网络请求失败：\(error.localizedDescription)")
        }
    }

    private func formEncode(_ s: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._*")
        return (s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s)
            .replacingOccurrences(of: "%20", with: "+")
    }

    private func xmlEscape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }
}

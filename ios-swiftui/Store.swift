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

private enum KeychainHelper {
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

    private let defaults = UserDefaults.standard
    private static let activeStoreIdKey = "teaspace_active_store_id_v1"
    private nonisolated static let bgFileSentinel = "__store_bg__"
    private let bgStorageKey = ShopState.bgStorageKey
    private let legacyAIChatStorageKey = "teaspace_ai_chat_v1"
    private let legacyPrinterUKeyAccount = "feieyun_ukey"
    private let legacyAIApiKeyAccount = "ai_api_key"
    private(set) var activeStoreId: String = "guest"
    private var lastSavedUKey: String = ""
    private var lastSavedAIApiKey: String = ""
    private var lastSavedBg: String = ""
    private var aiLastRecipeId: String? = nil
    private var bgDecodeGeneration: Int = 0
    private var isBootstrapping = true
    private var suppressCloudAutoPush = false
    private let persistenceQueue = DispatchQueue(label: "com.teaspace.app.persistence", qos: .utility)
    private var saveTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?

    private nonisolated static func sanitizeStoreId(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "guest" }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "_-"))
        let cleaned = trimmed.unicodeScalars.map { allowed.contains($0) ? String($0) : "_" }.joined()
        return cleaned.isEmpty ? "guest" : cleaned
    }

    private static func stateStorageKey(for sid: String) -> String {
        "teaspace_store_\(sanitizeStoreId(sid))_state_v1"
    }

    private func aiChatStorageKey(for sid: String? = nil) -> String {
        "teaspace_store_\(Self.sanitizeStoreId(sid ?? activeStoreId))_ai_chat_v1"
    }

    private func printerUKeyAccount(for sid: String? = nil) -> String {
        "feieyun_ukey_\(Self.sanitizeStoreId(sid ?? activeStoreId))"
    }

    private func aiApiKeyAccount(for sid: String? = nil) -> String {
        "ai_api_key_\(Self.sanitizeStoreId(sid ?? activeStoreId))"
    }

    private func cloudBaselineKey(for sid: String? = nil) -> String {
        "teaspace_store_\(Self.sanitizeStoreId(sid ?? activeStoreId))_cloud_baseline_v1"
    }

    private func cloudSyncMetaKey(for sid: String? = nil) -> String {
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

    private nonisolated static func readBgData(storeId: String) -> Data? {
        let url = storeBgFileURL(storeId: storeId)
        return try? Data(contentsOf: url)
    }

    private nonisolated static func writeBgData(_ data: Data?, storeId: String) {
        let url = storeBgFileURL(storeId: storeId)
        if let data, !data.isEmpty {
            try? data.write(to: url, options: .atomic)
        } else {
            try? FileManager.default.removeItem(at: url)
        }
    }

    private static func emptyStoreState() -> ShopState {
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

    // MARK: - CloudBase V2 云同步状态
    @Published var cloudConfig: CloudSyncConfig = CloudSyncConfig()
    @Published var cloudUser: CloudUser? = nil
    @Published var cloudStore: CloudStoreInfo? = nil
    @Published var cloudSyncBusy: Bool = false
    @Published var offlineGuestMode: Bool = false
    @Published var cloudOfflineBanner: String? = nil
    var cloudAutoPushTask: Task<Void, Never>? = nil
    var isApplyingCloudPull: Bool = false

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

        let allowLegacyFallback = true
        let loadedData = Self.loadStoredState(for: initialSid, allowLegacy: allowLegacyFallback)
        if var decoded = loadedData {
            let pAcc = "feieyun_ukey_\(initialSid)"
            let aAcc = "ai_api_key_\(initialSid)"
            if let secureKey = KeychainHelper.read(account: pAcc), !secureKey.isEmpty {
                decoded.settings.printer.ukey = secureKey
            } else if let legacyKey = KeychainHelper.read(account: legacyPrinterUKeyAccount), !legacyKey.isEmpty {
                decoded.settings.printer.ukey = legacyKey
                KeychainHelper.save(legacyKey, account: pAcc)
            } else if !decoded.settings.printer.ukey.isEmpty {
                KeychainHelper.save(decoded.settings.printer.ukey, account: pAcc)
            }
            if let aiKey = KeychainHelper.read(account: aAcc), !aiKey.isEmpty {
                decoded.settings.ai.apiKey = aiKey
            } else if let legacyAI = KeychainHelper.read(account: legacyAIApiKeyAccount), !legacyAI.isEmpty {
                decoded.settings.ai.apiKey = legacyAI
                KeychainHelper.save(legacyAI, account: aAcc)
            } else if !decoded.settings.ai.apiKey.isEmpty {
                KeychainHelper.save(decoded.settings.ai.apiKey, account: aAcc)
            }
            // 读取沙盒独立的 bg.jpg 文件；首次迁移旧版 UserDefaults 背景图（非破坏式）
            if let fileData = Self.readBgData(storeId: initialSid), !fileData.isEmpty {
                decoded.settings.customBg = Self.bgFileSentinel
            } else if let dedicatedBg = defaults.string(forKey: bgStorageKey), !dedicatedBg.isEmpty {
                if let img = Base64ImageHelper.decode(dedicatedBg), let jpg = img.jpegData(compressionQuality: 0.80) {
                    Self.writeBgData(jpg, storeId: initialSid)
                    decoded.settings.customBg = Self.bgFileSentinel
                }
            } else if let legacyBg = Self.legacyBgValue(), !legacyBg.isEmpty {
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
    private static func loadStoredState(for storeId: String, allowLegacy: Bool) -> ShopState? {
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

    // MARK: - 持久化（防抖保存 + Keychain 与背景图按需写入，消除主线程卡顿）

    private func scheduleSave() {
        guard !isBootstrapping else { return }
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 220_000_000)
            guard let self, !Task.isCancelled else { return }
            self.saveNow()
        }
    }

    func saveNow() {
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
        scheduleCloudAutoPush()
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
            await self?.applyCustomBackground(savedOk ? Self.bgFileSentinel : nil)
        }
    }

    private func applyCustomBackground(_ marker: String?) {
        if let marker {
            state.settings.customBg = marker
            refreshCustomBgImage(from: marker)
            saveNow()
            showToast("已更换自定义背景")
        } else {
            showToast("背景图片读取失败", isError: true)
        }
    }

    func clearCustomBackground() {
        Self.writeBgData(nil, storeId: activeStoreId)
        state.settings.customBg = ""
        refreshCustomBgImage(from: "")
        saveNow()
        showToast("已恢复默认氛围背景")
    }

    func setAccountAvatar(_ imageData: Data) {
        Task.detached(priority: .userInitiated) { [weak self] in
            let dataUrl = Base64ImageHelper.compressToDataURL(imageData, maxSide: 256, quality: 0.82)
            await self?.applyAccountAvatar(dataUrl)
        }
    }

    private func applyAccountAvatar(_ dataUrl: String?) {
        if let dataUrl {
            state.account.avatar = dataUrl
            saveNow()
            showToast("已更新头像")
        } else {
            showToast("头像图片读取失败", isError: true)
        }
    }

    func clearAccountAvatar() {
        state.account.avatar = ""
        saveNow()
        showToast("已恢复默认文字头像")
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

    func saveRecipeNewVersion(_ updated: Recipe, note: String) {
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
            source: "manual",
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

    func saveSopNewVersion(_ updated: SopDoc, note: String) {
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
            source: "manual",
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

    // MARK: - 分类管理（增删改、重排、同步引用项）

    enum CategoryDomain {
        case recipe, inventory, prep
    }

    func categories(for domain: CategoryDomain) -> [String] {
        switch domain {
        case .recipe: return state.settings.recipeCategories
        case .inventory: return state.settings.inventoryCategories
        case .prep: return state.settings.prepCategories
        }
    }

    func addCategory(_ name: String, domain: CategoryDomain) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var list = categories(for: domain)
        guard !list.contains(trimmed) else {
            showToast("分类「\(trimmed)」已存在", isError: true)
            return
        }
        list.append(trimmed)
        setCategories(list, domain: domain)
        showToast("已新增分类「\(trimmed)」")
    }

    func renameCategory(from oldName: String, to newName: String, domain: CategoryDomain) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != oldName else { return }
        var list = categories(for: domain)
        guard !list.contains(trimmed) else {
            showToast("分类「\(trimmed)」已存在", isError: true)
            return
        }
        guard let idx = list.firstIndex(of: oldName) else { return }
        list[idx] = trimmed
        setCategories(list, domain: domain)
        switch domain {
        case .recipe:
            for i in state.recipes.indices where state.recipes[i].category == oldName {
                state.recipes[i].category = trimmed
            }
        case .inventory:
            for i in state.inventory.indices where state.inventory[i].category == oldName {
                state.inventory[i].category = trimmed
            }
        case .prep:
            for i in state.sopDocs.indices where state.sopDocs[i].category == oldName {
                state.sopDocs[i].category = trimmed
            }
        }
        showToast("已重命名为「\(trimmed)」")
    }

    func deleteCategory(_ name: String, domain: CategoryDomain) {
        var list = categories(for: domain)
        guard list.count > 1 else {
            showToast("至少保留一个分类", isError: true)
            return
        }
        list.removeAll { $0 == name }
        let fallback = list[0]
        setCategories(list, domain: domain)
        switch domain {
        case .recipe:
            for i in state.recipes.indices where state.recipes[i].category == name {
                state.recipes[i].category = fallback
            }
        case .inventory:
            for i in state.inventory.indices where state.inventory[i].category == name {
                state.inventory[i].category = fallback
            }
        case .prep:
            for i in state.sopDocs.indices where state.sopDocs[i].category == name {
                state.sopDocs[i].category = fallback
            }
        }
        showToast("已删除分类，原数据已迁至「\(fallback)」")
    }

    func moveCategories(from source: IndexSet, to destination: Int, domain: CategoryDomain) {
        var list = categories(for: domain)
        list.move(fromOffsets: source, toOffset: destination)
        setCategories(list, domain: domain)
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
        var exportState = state
        if !includePrinterSecret {
            exportState.settings.printer.ukey = ""
        }
        exportState.settings.ai.apiKey = ""
        if !includeCustomBg {
            exportState.settings.customBg = ""
        } else if exportState.settings.customBg == Self.bgFileSentinel,
                  let fileData = Self.readBgData(storeId: activeStoreId) {
            exportState.settings.customBg = "data:image/jpeg;base64,\(fileData.base64EncodedString())"
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(exportState) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    func importJSON(_ data: Data, merge: Bool) -> Bool {
        let maxImportBytes = 15 * 1024 * 1024
        guard data.count <= maxImportBytes else {
            showToast("备份文件过大（超过 15MB），请检查后重试", isError: true)
            return false
        }
        guard let rootDict = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            showToast("备份文件格式无效", isError: true)
            return false
        }

        let decoder = JSONDecoder()
        func decodeValue<T: Decodable>(_ obj: Any?, as type: T.Type) -> T? {
            guard let obj, !(obj is NSNull),
                  JSONSerialization.isValidJSONObject(obj) else { return nil }
            guard let sub = try? JSONSerialization.data(withJSONObject: obj) else { return nil }
            return try? decoder.decode(T.self, from: sub)
        }

        let rawModules = (rootDict["_backupModules"] as? [String])?
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let partialSet: Set<String>? = rawModules.flatMap { $0.isEmpty ? nil : Set($0) }

        // 分模块备份（兼容 iOS 全键与 Web 省略未选键两种格式）
        if let partialSet {
            let inSettings = (rootDict["settings"] as? [String: Any]) ?? [:]
            var restoredLabels: [String] = []

            if partialSet.contains("recipes") {
                if let inRecipes = decodeValue(rootDict["recipes"], as: [Recipe].self) {
                    if merge {
                        let existingIds = Set(state.recipes.map(\.id))
                        state.recipes.append(contentsOf: inRecipes.filter { !existingIds.contains($0.id) })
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
                        let existingIds = Set(state.inventory.map(\.id))
                        state.inventory.append(contentsOf: inInv.filter { !existingIds.contains($0.id) })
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
                        let existingIds = Set(state.batches.map(\.id))
                        state.batches.append(contentsOf: inBatches.filter { !existingIds.contains($0.id) })
                    } else {
                        state.batches = inBatches
                    }
                }
                restoredLabels.append("效期")
            }

            if partialSet.contains("sopDocs") {
                if let inSops = decodeValue(rootDict["sopDocs"], as: [SopDoc].self) {
                    if merge {
                        let existingIds = Set(state.sopDocs.map(\.id))
                        state.sopDocs.append(contentsOf: inSops.filter { !existingIds.contains($0.id) })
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
                let cleanBg = (!rawBg.isEmpty && rawBg.hasPrefix("data:image/")) ? rawBg : ""
                state.settings.customBg = cleanBg
                refreshCustomBgImage(from: cleanBg)
                restoredLabels.append("背景图")
            }

            if partialSet.contains("aiConfig"), let inAI = decodeValue(inSettings["ai"], as: AISettings.self) {
                state.settings.ai = inAI
                restoredLabels.append("AI 模型账号")
            }

            if partialSet.contains("printerConfig"), var inPrinter = decodeValue(inSettings["printer"], as: PrinterSettings.self) {
                let trimmedApiUrl = inPrinter.apiUrl.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmedApiUrl.isEmpty,
                   let parsedUrl = URL(string: trimmedApiUrl),
                   parsedUrl.scheme?.lowercased() != "https" || (parsedUrl.host ?? "").isEmpty {
                    inPrinter.apiUrl = "https://api.de.feieyun.com:443/Api/Open/"
                }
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
            showToast("已按模块\(merge ? "合并" : "覆盖")恢复\(suffix)")
            return true
        }

        // 旧版全量备份（无 _backupModules）保持原有逻辑不变
        guard var incoming = try? decoder.decode(ShopState.self, from: data) else {
            showToast("备份文件格式无效", isError: true)
            return false
        }

        // 安全清洗：仅允许 HTTPS 打印机接口与合法 data:image 背景图
        let trimmedApiUrl = incoming.settings.printer.apiUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedApiUrl.isEmpty,
           let parsedUrl = URL(string: trimmedApiUrl),
           parsedUrl.scheme?.lowercased() != "https" || (parsedUrl.host ?? "").isEmpty {
            incoming.settings.printer.apiUrl = "https://api.de.feieyun.com:443/Api/Open/"
        }
        let trimmedBg = incoming.settings.customBg.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedBg.isEmpty && !trimmedBg.hasPrefix("data:image/") {
            incoming.settings.customBg = ""
        }
        if incoming.settings.printer.ukey.isEmpty {
            incoming.settings.printer.ukey = state.settings.printer.ukey
        }

        if !merge {
            state = incoming
            refreshCustomBgImage(from: incoming.settings.customBg)
            saveNow()
            showToast("已覆盖恢复备份数据")
            return true
        }

        let existingRecipeIds = Set(state.recipes.map(\.id))
        state.recipes.append(contentsOf: incoming.recipes.filter { !existingRecipeIds.contains($0.id) })
        for cat in incoming.settings.recipeCategories where !state.settings.recipeCategories.contains(cat) {
            state.settings.recipeCategories.append(cat)
        }
        for tag in incoming.settings.ingredientSnippets where !state.settings.ingredientSnippets.contains(tag) {
            state.settings.ingredientSnippets.append(tag)
        }
        for tag in incoming.settings.stepSnippets where !state.settings.stepSnippets.contains(tag) {
            state.settings.stepSnippets.append(tag)
        }

        let existingInvIds = Set(state.inventory.map(\.id))
        state.inventory.append(contentsOf: incoming.inventory.filter { !existingInvIds.contains($0.id) })
        for cat in incoming.settings.inventoryCategories where !state.settings.inventoryCategories.contains(cat) {
            state.settings.inventoryCategories.append(cat)
        }
        if let incLogs = incoming.stocktakeLogs, !incLogs.isEmpty {
            let existingLogIds = Set((state.stocktakeLogs ?? []).map(\.id))
            var merged = state.stocktakeLogs ?? []
            merged.append(contentsOf: incLogs.filter { !existingLogIds.contains($0.id) })
            state.stocktakeLogs = Array(merged.prefix(Self.maxStocktakeLogs))
        }

        let existingBatchIds = Set(state.batches.map(\.id))
        state.batches.append(contentsOf: incoming.batches.filter { !existingBatchIds.contains($0.id) })

        let existingSopIds = Set(state.sopDocs.map(\.id))
        state.sopDocs.append(contentsOf: incoming.sopDocs.filter { !existingSopIds.contains($0.id) })
        for cat in incoming.settings.prepCategories where !state.settings.prepCategories.contains(cat) {
            state.settings.prepCategories.append(cat)
        }

        saveNow()
        showToast("已合并导入备份数据")
        return true
    }

    func resetDemoData() {
        var next = ShopState.defaultState
        next.settings.printer = state.settings.printer
        state = next
        refreshCustomBgImage(from: next.settings.customBg)
        saveNow()
        showToast("已重置为默认示范数据（保留打印机配置）")
    }

    // MARK: - 飞鹅云标签打印（SHA-1 签名 + 严格表单编码）

    func bindFeiePrinter(sn: String, key: String, region: String) async -> (ok: Bool, message: String, alreadyBound: Bool) {
        guard isCloudSignedIn else {
            return (false, "请先登录门店账号后再绑定打印机", false)
        }
        guard isCloudOwner else {
            return (false, "仅店长可绑定或修改打印机", false)
        }
        let cleanSn = sn.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanRegion = (region == "cn") ? "cn" : "intl"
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
        guard p.isConfigured else {
            return (false, "请先填写打印机编号（SN）")
        }
        return await sendFeieyun(apiname: "Open_queryPrinterStatus", sn: p.sn, content: nil, times: nil, printer: p)
    }

    @discardableResult
    func printLabel(_ payload: LabelPrintPayload, copies: Int? = nil) async -> (ok: Bool, message: String) {
        let printer = trimmedPrinter(state.settings.printer)
        guard printer.isConfigured else {
            let msg = "请先在「我的 → 飞鹅云标签打印」绑定打印机 SN"
            showToast(msg, isError: true)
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
        showToast(result.ok ? "已发送打印任务（\(times) 份）" : result.message, isError: !result.ok)
        return result
    }

    @discardableResult
    func printBatchLabel(_ batch: ExpiryBatch, copiesOverride: Int? = nil) async -> (ok: Bool, message: String) {
        let payload = LabelPrintPayload.from(
            batch: batch,
            warnMinutes: state.settings.expiryWarningMinutes,
            storeName: state.account.storeName,
            copies: copiesOverride ?? state.settings.printer.copies
        )
        return await printLabel(payload, copies: copiesOverride)
    }

    @discardableResult
    func printTestLabel() async -> (ok: Bool, message: String) {
        let printer = trimmedPrinter(state.settings.printer)
        guard printer.isConfigured else {
            let msg = "请先填写打印机编号（SN）"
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

    // MARK: - 智能 AI 助手（本地结构化卡片 + 自然语言录入 + 可选云端 LLM）

    private func loadAIMessages() -> [ChatMessage] {
        let key = aiChatStorageKey()
        if let data = defaults.data(forKey: key),
           let decoded = try? JSONDecoder().decode([ChatMessage].self, from: data) {
            return Array(decoded.suffix(40))
        }
        if activeStoreId == "guest",
           let data = defaults.data(forKey: legacyAIChatStorageKey),
           let decoded = try? JSONDecoder().decode([ChatMessage].self, from: data) {
            return Array(decoded.suffix(40))
        }
        return []
    }

    func saveAIMessages() {
        let payload = Array(messages.suffix(40))
        if let data = try? JSONEncoder().encode(payload) {
            defaults.set(data, forKey: aiChatStorageKey())
        }
    }

    func clearAIChat() {
        messages = []
        aiLastRecipeId = nil
        defaults.removeObject(forKey: aiChatStorageKey())
        showToast("已清空对话记录")
    }

    /// 点击候选配方按钮时直接按配方 ID 展示详情卡片，避免再次走模糊搜索陷入循环
    func showRecipeInAI(_ recipe: Recipe) {
        let current = state.recipes.first(where: { $0.id == recipe.id }) ?? recipe
        let chosen = activeVariant(for: current).size
        aiLastRecipeId = current.id
        messages.append(ChatMessage(isUser: true, text: "\(current.name)怎么做？"))
        messages.append(ChatMessage(
            isUser: false,
            text: "找到配方【\(current.name)】· \(current.category)（可继续问“大杯呢？”切换规格）：",
            cards: [AIChatCard(type: "recipe", recipeId: current.id, size: chosen)],
            source: "local"
        ))
        saveAIMessages()
    }

    func sendAIMessage(_ query: String, attachment: AIAttachment? = nil) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty || attachment != nil else { return }

        let userText: String
        if let att = attachment {
            userText = trimmed.isEmpty ? "已上传附件：\(att.name)\n请帮我提取里面的饮品配方" : "[\(att.name)] \(trimmed)"
        } else {
            userText = trimmed
        }
        messages.append(ChatMessage(isUser: true, text: userText))

        let aiCfg = state.settings.ai

        // 带附件场景：优先走云端多模态提取；离线时仅支持纯文本文档规则解析
        if let att = attachment {
            if aiCfg.isConfigured {
                let pendingId = UUID()
                messages.append(ChatMessage(id: pendingId, isUser: false, text: "正在识别附件「\(att.name)」中的配方信息…", source: "cloud", pending: true))
                Task {
                    let result = await extractRecipesWithCloudLLM(prompt: trimmed, attachment: att, config: aiCfg)
                    if let idx = messages.firstIndex(where: { $0.id == pendingId }) {
                        if result.ok && !result.cards.isEmpty {
                            let reply = result.text.isEmpty ? "已识别到 \(result.cards.count) 款配方，确认无误后点击「确认添加配方」入库：" : result.text
                            messages[idx] = ChatMessage(id: pendingId, isUser: false, text: reply, cards: result.cards, source: "cloud")
                        } else if result.ok {
                            messages[idx] = ChatMessage(id: pendingId, isUser: false, text: result.text.isEmpty ? "暂未在附件中识别到完整的饮品配方。" : result.text, source: "cloud")
                        } else {
                            if let textDoc = att.textContent, let localDraft = parseNaturalRecipeDraft(textDoc) {
                                messages[idx] = ChatMessage(
                                    id: pendingId,
                                    isUser: false,
                                    text: "云端识别失败（\(result.text)），已改用本地规则为你提取：",
                                    cards: [localDraft],
                                    source: "local"
                                )
                            } else {
                                messages[idx] = ChatMessage(
                                    id: pendingId,
                                    isUser: false,
                                    text: "识别失败：\(result.text)\n\n请检查左上角「AI 设置」中的 API Key、模型名称与网络。",
                                    source: "local"
                                )
                            }
                        }
                        saveAIMessages()
                    }
                }
                return
            }

            if let textDoc = att.textContent {
                if let localDraft = parseNaturalRecipeDraft(textDoc) {
                    messages.append(ChatMessage(
                        isUser: false,
                        text: "已从文档「\(att.name)」离线解析出配方草稿，确认后点击按钮入库（如需识别更复杂排版，可在左上角 AI 设置中启用云端模型）：",
                        cards: [localDraft],
                        source: "local"
                    ))
                } else {
                    messages.append(ChatMessage(
                        isUser: false,
                        text: "离线模式暂未在「\(att.name)」里识别到标准配方格式（建议包含“原料 / 步骤”或带单位配比）。你也可以在左上角「AI 设置」中配置 Gemini / OpenAI 模型以自动提取。",
                        source: "local"
                    ))
                }
                saveAIMessages()
                return
            }

            messages.append(ChatMessage(
                isUser: false,
                text: "图片和 PDF 需要云端多模态模型才能识别。\n\n请点击左上角设置按钮启用「云端大模型」（推荐 Google Gemini 或支持视觉的 OpenAI 兼容接口）后重新发送。",
                source: "local"
            ))
            saveAIMessages()
            return
        }

        let localRes = buildLocalAIResult(for: trimmed)
        let wantsDeep = matches(trimmed, anyOf: ["建议", "总结", "分析", "采购单", "话术", "怎么卖", "如何", "推荐", "规划", "培训"])
        let shouldTryCloud = aiCfg.isConfigured && (!localRes.matched || wantsDeep)

        if !shouldTryCloud {
            messages.append(ChatMessage(isUser: false, text: localRes.text, cards: localRes.cards, source: "local"))
            saveAIMessages()
            return
        }

        let pendingId = UUID()
        messages.append(ChatMessage(id: pendingId, isUser: false, text: "正在结合门店数据思考中…", source: "cloud", pending: true))

        Task {
            let result = await askCloudLLM(question: trimmed, config: aiCfg)
            if let idx = messages.firstIndex(where: { $0.id == pendingId }) {
                if result.ok {
                    messages[idx] = ChatMessage(id: pendingId, isUser: false, text: result.text, source: "cloud")
                } else {
                    messages[idx] = ChatMessage(
                        id: pendingId,
                        isUser: false,
                        text: "\(localRes.text)\n\n（云端模型暂不可用：\(result.text)）",
                        cards: localRes.cards,
                        source: "local"
                    )
                }
                saveAIMessages()
            }
        }
    }

    func switchAICardRecipeSize(messageId: UUID, cardId: UUID, recipeId: String, size: String) {
        selectedSizes[recipeId] = size
        if let mIdx = messages.firstIndex(where: { $0.id == messageId }),
           let cIdx = messages[mIdx].cards.firstIndex(where: { $0.id == cardId }) {
            messages[mIdx].cards[cIdx].size = size
            saveAIMessages()
        }
    }

    func confirmExpiryDraft(messageId: UUID, cardId: UUID) {
        guard let mIdx = messages.firstIndex(where: { $0.id == messageId }),
              let cIdx = messages[mIdx].cards.firstIndex(where: { $0.id == cardId }) else { return }
        let card = messages[mIdx].cards[cIdx]
        guard !card.done, let name = card.name, let expiryDate = card.expiryDate else { return }
        let batch = ExpiryBatch(
            name: name,
            storage: card.storage ?? "冷藏",
            expiryDate: expiryDate,
            expiryMode: card.expiryMode,
            shelfLifeValue: card.shelfLifeValue,
            shelfLifeUnit: card.shelfLifeUnit,
            note: "AI 快捷录入"
        )
        upsertBatch(batch)
        messages[mIdx].cards[cIdx].done = true
        saveAIMessages()
    }

    func confirmStockDraft(messageId: UUID, cardId: UUID) {
        guard let mIdx = messages.firstIndex(where: { $0.id == messageId }),
              let cIdx = messages[mIdx].cards.firstIndex(where: { $0.id == cardId }) else { return }
        let card = messages[mIdx].cards[cIdx]
        guard !card.done, let itemId = card.itemId, let nextQty = card.nextQty else { return }
        setStock(id: itemId, qty: nextQty)
        messages[mIdx].cards[cIdx].done = true
        saveAIMessages()
    }

    func dismissAICard(messageId: UUID, cardId: UUID) {
        guard let mIdx = messages.firstIndex(where: { $0.id == messageId }) else { return }
        messages[mIdx].cards.removeAll { $0.id == cardId }
        saveAIMessages()
    }

    func switchAIDraftRecipeSize(messageId: UUID, cardId: UUID, size: String) {
        guard let mIdx = messages.firstIndex(where: { $0.id == messageId }),
              let cIdx = messages[mIdx].cards.firstIndex(where: { $0.id == cardId }) else { return }
        messages[mIdx].cards[cIdx].size = size
        saveAIMessages()
    }

    func confirmRecipeDraft(messageId: UUID, cardId: UUID, categoryOverride: String? = nil) {
        guard let mIdx = messages.firstIndex(where: { $0.id == messageId }),
              let cIdx = messages[mIdx].cards.firstIndex(where: { $0.id == cardId }) else { return }
        let card = messages[mIdx].cards[cIdx]
        guard !card.done else { return }
        let name = (card.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let variants = (card.variants ?? []).filter { !$0.size.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard !name.isEmpty, !variants.isEmpty else {
            showToast("配方草稿缺少名称或杯型规格", isError: true)
            return
        }
        let chosen = (categoryOverride ?? card.category ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let defaultCat = state.settings.recipeCategories.first ?? "经典奶茶"
        let category = chosen.isEmpty ? defaultCat : chosen
        if !state.settings.recipeCategories.contains(category) {
            state.settings.recipeCategories.append(category)
        }
        let primary = variants[0]
        let recipe = Recipe(
            id: "r_\(Int(Date().timeIntervalSince1970 * 1000))_\(Int.random(in: 100...999))",
            name: name,
            category: category,
            size: primary.size,
            favorite: false,
            ingredients: primary.ingredients,
            steps: primary.steps,
            variants: variants
        )
        upsertRecipe(recipe)
        messages[mIdx].cards[cIdx].done = true
        messages[mIdx].cards[cIdx].category = category
        messages[mIdx].cards[cIdx].categoryNeedsPick = false
        messages[mIdx].cards[cIdx].recipeId = recipe.id
        saveAIMessages()
    }

    private func buildLocalAIResult(for query: String) -> (text: String, cards: [AIChatCard], matched: Bool) {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let low = q.lowercased()
        var cards: [AIChatCard] = []
        var textParts: [String] = []

        // A. 自然语言录入（支持一次粘贴多条文本配方）
        let recipeDrafts = parseNaturalRecipeDrafts(q)
        if !recipeDrafts.isEmpty {
            var outCards: [AIChatCard] = []
            var newNames: [String] = []
            var existingNames: [String] = []
            for draft in recipeDrafts {
                let draftName = (draft.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                if !draftName.isEmpty,
                   let existing = state.recipes.first(where: { $0.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == draftName }) {
                    let variants = resolvedVariants(for: existing)
                    let chosen = variants.first { $0.size == draft.size }?.size ?? activeVariant(for: existing).size
                    aiLastRecipeId = existing.id
                    existingNames.append(existing.name)
                    outCards.append(AIChatCard(type: "recipe", recipeId: existing.id, size: chosen))
                } else {
                    newNames.append(draft.name ?? "新配方")
                    outCards.append(draft)
                }
            }
            if recipeDrafts.count == 1 {
                if let existingName = existingNames.first {
                    return ("配方库中已存在【\(existingName)】，为你展示当前配方（如需另存请修改名称）：", outCards, true)
                }
                return ("配方库暂未收录【\(newNames.first ?? "新配方")】，已解析草稿，确认无误后点击「确认添加配方」入库：", outCards, true)
            }
            var summaryParts: [String] = ["已识别 \(recipeDrafts.count) 款配方"]
            if !newNames.isEmpty { summaryParts.append("可新增 \(newNames.count) 款（点击下方「确认添加配方」入库）") }
            if !existingNames.isEmpty { summaryParts.append("库内已有 \(existingNames.count) 款（\(existingNames.joined(separator: "、"))）") }
            return (summaryParts.joined(separator: "，") + "：", outCards, true)
        }
        if let expDraft = parseNaturalExpiryDraft(q) {
            return ("已为你解析效期记录，确认无误后点击下方按钮写入：", [expDraft], true)
        }
        if let stockDraft = parseNaturalStockDraft(q) {
            return ("已识别库存调整，确认后立即更新仓库：", [stockDraft], true)
        }

        // B. 追问上一款配方的杯型
        if let prevId = aiLastRecipeId,
           let prevRecipe = state.recipes.first(where: { $0.id == prevId }) {
            let variants = resolvedVariants(for: prevRecipe)
            if let hitVar = variants.first(where: {
                q == $0.size || q.contains("\($0.size)呢") || q.contains("换成\($0.size)") || q.contains("看\($0.size)")
            }) {
                selectedSizes[prevRecipe.id] = hitVar.size
                return (
                    "已切换到【\(prevRecipe.name)】\(hitVar.size)：",
                    [AIChatCard(type: "recipe", recipeId: prevRecipe.id, size: hitVar.size)],
                    true
                )
            }
        }

        // C. 多意图组合查询
        if matches(low, anyOf: ["效期", "过期", "临期", "到期", "保质", "快坏"]) {
            let warnMins = warnMinutes
            let warnLabel = DateHelper.formatWarnThreshold(warnMins)
            var expiredIds: [String] = []
            var soonIds: [String] = []
            for b in state.batches {
                let info = DateHelper.expiryInfo(for: b, warnMinutes: warnMins)
                if info.status == .expired { expiredIds.append(b.id) }
                else if info.status == .soon { soonIds.append(b.id) }
            }
            if expiredIds.isEmpty && soonIds.isEmpty {
                textParts.append("效期状态良好：共 \(state.batches.count) 条记录，暂无已过期或临期（≤\(warnLabel)）原料。")
            } else {
                var sum: [String] = []
                if !expiredIds.isEmpty { sum.append("已过期 \(expiredIds.count) 项") }
                if !soonIds.isEmpty { sum.append("临期 \(soonIds.count) 项") }
                textParts.append("效期预警：\(sum.joined(separator: "，"))（阈值 ≤\(warnLabel)）。")
                cards.append(AIChatCard(type: "expiry", expiredIds: expiredIds, soonIds: soonIds))
            }
        }

        if matches(low, anyOf: ["缺货", "补货", "库存", "仓库", "进货", "不够", "买什么", "采购"]) {
            let lowItems = state.inventory.filter(\.isLowStock)
            if lowItems.isEmpty {
                textParts.append("仓库状态充足：共 \(state.inventory.count) 种原料均高于警戒值，暂时无需补货。")
            } else {
                textParts.append("共有 \(lowItems.count) 项原料偏低，建议及时补货：")
                cards.append(AIChatCard(type: "stock", itemIds: lowItems.map(\.id)))
            }
        }

        if matches(low, anyOf: ["收藏", "喜欢", "常用", "星标", "红心"]) {
            let favs = state.recipes.filter(\.favorite)
            if favs.isEmpty {
                textParts.append("你还没有收藏任何配方。在「配方」页点击爱心图标即可收藏。")
            } else {
                textParts.append("你已收藏 \(favs.count) 款配方：")
                cards.append(AIChatCard(type: "recipeList", title: "已收藏配方", recipeIds: favs.map(\.id)))
            }
        }

        if matches(low, anyOf: ["打印", "飞鹅", "贴纸", "标签", "小票"]) {
            let cfg = state.settings.printer
            textParts.append(cfg.isConfigured
                ? "飞鹅标签打印机已配置（SN：\(cfg.sn)，\(cfg.paperWidth)×\(cfg.paperHeight)mm，默认 \(cfg.copies) 份）。"
                : "飞鹅标签打印机尚未配置，请到「我的 → 打印与 AI → 飞鹅云标签打印」填写 USER / UKEY / SN。")
        }

        if matches(low, anyOf: ["统计", "概况", "汇总", "总览", "多少"]) {
            let favCount = state.recipes.filter(\.favorite).count
            let lowCount = state.inventory.filter(\.isLowStock).count
            let alertCount = expiryAlertCount
            textParts.append("当前门店数据总览：\n• 配方：\(state.recipes.count) 款（收藏 \(favCount) 款）\n• 仓库原料：\(state.inventory.count) 种（需补货 \(lowCount) 项）\n• 效期批次：\(state.batches.count) 条（临期/过期 \(alertCount) 项）\n• 备料：\(state.sopDocs.count) 项")
        }

        if !textParts.isEmpty || !cards.isEmpty {
            return (textParts.joined(separator: "\n\n"), cards, true)
        }

        // D. 加权搜索配方（名称包含关键词时返回全部匹配项）
        let cleanedQuery = q.replacingOccurrences(
            of: #"(怎么做|怎么|配方|配比|制作|步骤|做法|有哪些|有没有|帮我|请问|搜索|查一下|看看|一下|查|找|的|了|吗|呢|[?？!！。，,、；;]+|\s+)"#,
            with: "",
            options: .regularExpression
        )
        let nameKey = (cleanedQuery.isEmpty ? q : cleanedQuery).lowercased()

        let exactMatch = state.recipes.first {
            $0.name.lowercased().trimmingCharacters(in: .whitespaces) == low
            || (!nameKey.isEmpty && $0.name.lowercased().trimmingCharacters(in: .whitespaces) == nameKey)
        }
        if let exact = exactMatch {
            let variants = resolvedVariants(for: exact)
            let chosen = variants.first { q.contains($0.size) }?.size ?? activeVariant(for: exact).size
            aiLastRecipeId = exact.id
            return (
                "找到配方【\(exact.name)】· \(exact.category)（可继续问“大杯呢？”切换规格）：",
                [AIChatCard(type: "recipe", recipeId: exact.id, size: chosen)],
                true
            )
        }

        let nameMatches = state.recipes.filter {
            !nameKey.isEmpty && $0.name.lowercased().contains(nameKey)
        }
        if nameMatches.count == 1, let single = nameMatches.first {
            let variants = resolvedVariants(for: single)
            let chosen = variants.first { q.contains($0.size) }?.size ?? activeVariant(for: single).size
            aiLastRecipeId = single.id
            return (
                "找到配方【\(single.name)】· \(single.category)（可继续问“大杯呢？”切换规格）：",
                [AIChatCard(type: "recipe", recipeId: single.id, size: chosen)],
                true
            )
        } else if nameMatches.count > 1 {
            return (
                "找到 \(nameMatches.count) 款名称包含「\(cleanedQuery.isEmpty ? q : cleanedQuery)」的配方：",
                [AIChatCard(type: "recipeList", title: "匹配配方（\(nameMatches.count)）", recipeIds: nameMatches.map(\.id))],
                true
            )
        }

        let scoredRecipes: [(recipe: Recipe, score: Double)] = state.recipes.compactMap { r in
            let vs = resolvedVariants(for: r)
            let best = max(
                scoreMatch(q, target: r.name),
                scoreMatch(q, target: r.category) * 0.6,
                vs.map { scoreMatch(q, target: $0.ingredients) * 0.5 }.max() ?? 0,
                vs.map { scoreMatch(q, target: $0.steps) * 0.4 }.max() ?? 0
            )
            return best >= 24 ? (r, best) : nil
        }.sorted { $0.score > $1.score }

        if let top = scoredRecipes.first, top.score >= 55, scoredRecipes.count == 1 {
            let variants = resolvedVariants(for: top.recipe)
            let chosen = variants.first { q.contains($0.size) }?.size ?? activeVariant(for: top.recipe).size
            aiLastRecipeId = top.recipe.id
            return (
                "找到配方【\(top.recipe.name)】· \(top.recipe.category)（可继续问“大杯呢？”切换规格）：",
                [AIChatCard(type: "recipe", recipeId: top.recipe.id, size: chosen)],
                true
            )
        }

        // E. 加权搜索备料
        let scoredDocs: [(doc: SopDoc, score: Double)] = state.sopDocs.compactMap { doc in
            let vText = doc.variants.map { "\($0.size) \($0.ingredients) \($0.yieldInfo)" }.joined(separator: " ")
            let best = max(
                scoreMatch(q, target: doc.title),
                scoreMatch(q, target: doc.category) * 0.7,
                scoreMatch(q, target: "\(doc.summary) \(doc.content) \(doc.tips) \(vText)") * 0.45
            )
            return best >= 30 ? (doc, best) : nil
        }.sorted { $0.score > $1.score }

        if let hitDoc = scoredDocs.first?.doc, scoredRecipes.isEmpty {
            var parts: [String] = ["【备料 · \(hitDoc.category)】\(hitDoc.title)"]
            let meta = [hitDoc.storage, hitDoc.shelfLife.isEmpty ? "" : "保质期：\(hitDoc.shelfLife)"].filter { !$0.isEmpty }.joined(separator: " · ")
            if !meta.isEmpty { parts.append(meta) }
            if !hitDoc.variants.isEmpty {
                let av = hitDoc.variants.first { $0.size == selectedPortions[hitDoc.id] } ?? hitDoc.variants[0]
                parts.append("\n原料配比（\(av.size)）：\n\(av.ingredients)")
                if !av.yieldInfo.isEmpty { parts.append("\n参考杯量：\n\(av.yieldInfo)") }
            }
            if !hitDoc.content.isEmpty { parts.append("\n\(hitDoc.content)") }
            if !hitDoc.tips.isEmpty { parts.append("\n注意事项：\n\(hitDoc.tips)") }
            return (parts.joined(separator: "\n"), [], true)
        }

        if !scoredRecipes.isEmpty {
            return (
                "找到 \(scoredRecipes.count) 款相关配方：",
                [AIChatCard(type: "recipeList", title: "相关配方（\(scoredRecipes.count)）", recipeIds: scoredRecipes.map(\.recipe.id))],
                true
            )
        }

        return (
            "离线助手暂未找到与「\(q)」直接匹配的数据。\n\n你可以试试：\n• 今天哪些快过期？\n• 哪些原料需要补货？\n• 开封一盒鲜牛奶，明天过期\n• 黑糖珍珠少了 2 袋",
            [],
            false
        )
    }

    private func splitGluedTitleLine(_ line: String) -> (String, String)? {
        let s = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty, s.contains("：") || s.contains(":") else { return nil }
        let patterns = [
            #"^(.+[：:].*?)\s+([^\s：:→。；;（(]{2,24}[（(][^）)]+[）)])\s*$"#,
            #"^(.+[：:].*?)\s+([^\s：:→。；;｜|]{2,20}\s*[｜|]\s*[^\s：:→。；;]{1,10})\s*$"#,
            #"^(.+[：:].*?)\s+([^\s：:→。；;]{2,20})\s*$"#
        ]
        for pat in patterns {
            if let rx = try? NSRegularExpression(pattern: pat),
               let m = rx.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)),
               let r1 = Range(m.range(at: 1), in: s),
               let r2 = Range(m.range(at: 2), in: s) {
                let left = String(s[r1]).trimmingCharacters(in: .whitespacesAndNewlines)
                let right = String(s[r2]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !left.isEmpty && !right.isEmpty {
                    return (left, right)
                }
            }
        }
        return nil
    }

    private func normalizeSingleLineRecipeText(_ raw: String) -> String {
        var text = raw.replacingOccurrences(of: "\r\n", with: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        let existingLines = text
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        if existingLines.count >= 3 { return text }
        let hasCue = matches(text, anyOf: ["原料配比", "原料", "配料", "配比", "用料", "食材", "制作步骤", "步骤", "做法"])
        let hasColon = text.contains("：") || text.contains(":")
        guard hasCue && hasColon else { return text }
        if let rx1 = try? NSRegularExpression(pattern: #"\s+(原料配比|制作步骤|原料|配料|配比|用料|食材|步骤|做法)([：:]?)\s+"#) {
            text = rx1.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "\n$1$2\n")
        }
        if let rx2 = try? NSRegularExpression(pattern: #"\s+([^\s：:]{1,12}[：:])"#) {
            text = rx2.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "\n$1")
        }
        return text
    }

    private func parseNaturalRecipeDrafts(_ raw: String) -> [AIChatCard] {
        let normalized = normalizeSingleLineRecipeText(raw)
        let rawLines = normalized
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard rawLines.count >= 2 else { return [] }

        let headerPattern = #"^(原料|配料|配比|原料配比|用料|食材)[：:]?$"#
        var lines: [String] = []
        for i in 0..<rawLines.count {
            let cur = rawLines[i]
            let next = (i + 1 < rawLines.count) ? rawLines[i + 1] : ""
            if !next.isEmpty,
               next.range(of: headerPattern, options: .regularExpression) != nil,
               cur.contains("：") || cur.contains(":"),
               let split = splitGluedTitleLine(cur) {
                lines.append(split.0)
                lines.append(split.1)
                continue
            }
            lines.append(cur)
        }

        let headerIndices = lines.indices.filter {
            lines[$0].range(of: headerPattern, options: .regularExpression) != nil
        }
        var starts: [Int] = []
        for idx in headerIndices where idx > 0 {
            let prev = lines[idx - 1]
            let looksLikeStep = prev.range(of: #"^\d+[\.、\)）]"#, options: .regularExpression) != nil
            if !looksLikeStep && prev.count <= 36 && !prev.contains("：") && !prev.contains(":") {
                starts.append(idx - 1)
            }
        }
        if starts.count >= 2 {
            var cards: [AIChatCard] = []
            for i in 0..<starts.count {
                let s = starts[i]
                let e = (i + 1 < starts.count) ? starts[i + 1] : lines.count
                let chunk = lines[s..<e].joined(separator: "\n")
                if let draft = parseNaturalRecipeDraft(chunk) {
                    cards.append(draft)
                }
            }
            if !cards.isEmpty { return cards }
        }
        return parseNaturalRecipeDraft(lines.joined(separator: "\n")).map { [$0] } ?? []
    }

    private func parseNaturalRecipeDraft(_ raw: String) -> AIChatCard? {
        let normalized = normalizeSingleLineRecipeText(raw)
        let lines = normalized
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard lines.count >= 2 else { return nil }

        let full = lines.joined(separator: "\n")
        let hasRecipeCue = matches(full, anyOf: ["原料", "配料", "配方", "配比", "步骤", "做法", "制作"])
        let unitRegex = try? NSRegularExpression(pattern: #"\d+(?:\.\d+)?\s*(ml|ML|mL|g|G|克|毫升|泵|勺|片|颗|粒|份|oz|OZ|cc)"#)
        let unitMatches = unitRegex?.numberOfMatches(in: full, range: NSRange(full.startIndex..., in: full)) ?? 0
        guard hasRecipeCue || unitMatches >= 2 else { return nil }

        var name = ""
        var category = ""
        var categoryMatched = false
        if let hitCat = state.settings.recipeCategories.first(where: { full.contains($0) }) {
            category = hitCat
            categoryMatched = true
        }
        var size = "中杯"
        var ingredients: [String] = []
        var steps: [String] = []
        var mode = "ing"

        let sizeHintRegex = try? NSRegularExpression(pattern: #"(中杯|大杯|超大杯|霸王杯|标准杯|常规杯|热饮|冰饮)"#)
        let stripHeaderRegex = try? NSRegularExpression(pattern: #"^(配方名称|饮品名称|配方|名称|品名)\s*[:：]\s*"#)
        let stripCatRegex = try? NSRegularExpression(pattern: #"^(分类|系列|类别)\s*[:：]\s*"#)
        let stripSizeRegex = try? NSRegularExpression(pattern: #"^(杯型|规格)\s*[:：]\s*"#)

        func stripRegex(_ rx: NSRegularExpression?, _ text: String) -> String {
            guard let rx else { return text }
            return rx.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "")
        }

        for (idx, line) in lines.enumerated() {
            if line.range(of: #"^(分类|系列|类别)\s*[:：]"#, options: .regularExpression) != nil {
                let c = stripRegex(stripCatRegex, line).trimmingCharacters(in: .whitespacesAndNewlines)
                if !c.isEmpty {
                    category = c
                    categoryMatched = true
                }
                continue
            }
            if line.range(of: #"^(杯型|规格)\s*[:：]"#, options: .regularExpression) != nil {
                let sz = stripRegex(stripSizeRegex, line).trimmingCharacters(in: .whitespacesAndNewlines)
                if !sz.isEmpty { size = sz }
                continue
            }
            if line.range(of: #"^(原料|配料|配比|原料配比|用料|食材)[：:]?$"#, options: .regularExpression) != nil {
                mode = "ing"
                continue
            }
            if line.range(of: #"^(步骤|制作步骤|做法|制作|操作)[：:]?$"#, options: .regularExpression) != nil {
                mode = "step"
                continue
            }
            if idx == 0 && name.isEmpty {
                var candidate = stripRegex(stripHeaderRegex, line)
                    .replacingOccurrences(of: "【", with: "")
                    .replacingOccurrences(of: "】", with: "")
                    .replacingOccurrences(of: "《", with: "")
                    .replacingOccurrences(of: "》", with: "")
                    .replacingOccurrences(of: "「", with: "")
                    .replacingOccurrences(of: "」", with: "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if let m = sizeHintRegex?.firstMatch(in: candidate, range: NSRange(candidate.startIndex..., in: candidate)),
                   let r = Range(m.range(at: 1), in: candidate) {
                    size = String(candidate[r])
                    candidate = candidate.replacingOccurrences(of: String(candidate[r]), with: "")
                }
                candidate = candidate.trimmingCharacters(in: CharacterSet(charactersIn: " ·-—｜|/:："))
                if candidate.hasPrefix("(") && candidate.hasSuffix(")") {
                    candidate = String(candidate.dropFirst().dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
                } else if candidate.hasPrefix("（") && candidate.hasSuffix("）") {
                    candidate = String(candidate.dropFirst().dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
                }
                let looksLikeIng = (unitRegex?.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) != nil) && line.count < 24
                if !candidate.isEmpty && candidate.count <= 32 && !looksLikeIng {
                    name = candidate
                    continue
                }
            }
            let stepPrefix = line.range(of: #"^\d+[\.、\)）]\s*"#, options: .regularExpression) != nil
            if mode == "step" || stepPrefix {
                mode = "step"
                steps.append(line)
            } else {
                ingredients.append(line)
            }
        }

        if name.isEmpty {
            name = "未命名配方"
        }
        guard !ingredients.isEmpty || !steps.isEmpty else { return nil }

        let variant = CupVariant(
            size: size,
            ingredients: ingredients.joined(separator: "\n"),
            steps: steps.joined(separator: "\n")
        )
        return AIChatCard(
            type: "recipeDraft",
            size: variant.size,
            name: name,
            category: categoryMatched ? category : "",
            categoryNeedsPick: !categoryMatched,
            variants: [variant],
            done: false
        )
    }

    private func extractRecipesFromJsonText(_ rawText: String) -> [AIChatCard] {
        var cleaned = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        if let start = cleaned.range(of: "```json") {
            cleaned = String(cleaned[start.upperBound...])
            if let end = cleaned.range(of: "```") { cleaned = String(cleaned[..<end.lowerBound]) }
        } else if let start = cleaned.range(of: "```") {
            cleaned = String(cleaned[start.upperBound...])
            if let end = cleaned.range(of: "```") { cleaned = String(cleaned[..<end.lowerBound]) }
        }
        cleaned = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)

        func parseJSON(_ s: String) -> Any? {
            guard let d = s.data(using: .utf8) else { return nil }
            return try? JSONSerialization.jsonObject(with: d)
        }

        var obj = parseJSON(cleaned)
        if obj == nil, let l = cleaned.firstIndex(of: "{"), let r = cleaned.lastIndex(of: "}"), l < r {
            obj = parseJSON(String(cleaned[l...r]))
        }
        if obj == nil, let l = cleaned.firstIndex(of: "["), let r = cleaned.lastIndex(of: "]"), l < r {
            obj = parseJSON(String(cleaned[l...r]))
        }
        guard let root = obj else { return [] }

        let arr: [[String: Any]]
        if let dict = root as? [String: Any], let recipes = dict["recipes"] as? [[String: Any]] {
            arr = recipes
        } else if let dict = root as? [String: Any], dict["name"] != nil {
            arr = [dict]
        } else if let list = root as? [[String: Any]] {
            arr = list
        } else {
            return []
        }

        let defaultCat = state.settings.recipeCategories.first ?? "经典奶茶"
        var cards: [AIChatCard] = []
        for item in arr {
            let name = ((item["name"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }
            let rawCat = ((item["category"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let category = rawCat.isEmpty ? defaultCat : rawCat
            var variants: [CupVariant] = []
            if let vArr = item["variants"] as? [[String: Any]] {
                for v in vArr {
                    let sz = ((v["size"] as? String) ?? "大杯").trimmingCharacters(in: .whitespacesAndNewlines)
                    let ing = ((v["ingredients"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    let st = ((v["steps"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    if !ing.isEmpty || !st.isEmpty {
                        variants.append(CupVariant(size: sz.isEmpty ? "大杯" : sz, ingredients: ing, steps: st))
                    }
                }
            }
            if variants.isEmpty {
                let sz = ((item["size"] as? String) ?? "大杯").trimmingCharacters(in: .whitespacesAndNewlines)
                let ing = ((item["ingredients"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let st = ((item["steps"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                if !ing.isEmpty || !st.isEmpty {
                    variants.append(CupVariant(size: sz.isEmpty ? "大杯" : sz, ingredients: ing, steps: st))
                }
            }
            guard !variants.isEmpty else { continue }
            cards.append(AIChatCard(
                type: "recipeDraft",
                size: variants[0].size,
                name: name,
                category: category,
                variants: variants,
                done: false
            ))
        }
        return cards
    }

    private func extractRecipesWithCloudLLM(prompt: String, attachment: AIAttachment, config: AISettings) async -> (ok: Bool, text: String, cards: [AIChatCard]) {
        let cats = state.settings.recipeCategories.joined(separator: "、")
        let instruction = """
        你是奶茶店配方录入助手。请从用户提供的图片、PDF 或文本中提取所有饮品配方，并严格只返回如下 JSON（不要附加 Markdown 解释）：
        {"recipes":[{"name":"饮品名","category":"分类（优先从：\(cats) 中选择）","variants":[{"size":"中杯/大杯/霸王杯等","ingredients":"每行一项原料及用量，用\\n分隔","steps":"每行一步制作步骤，用\\n分隔"}]}]}
        要求：保留准确数字与单位（ml/g/泵/勺等）；若只有一种杯型则 variants 仅含 1 项；未提及步骤时 steps 留空字符串。若附件中完全没有饮品配方，返回 {"recipes":[]}。
        \(prompt.isEmpty ? "" : "\n用户补充说明：\(prompt)")
        """

        let key = config.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let model = config.model.trimmingCharacters(in: .whitespacesAndNewlines)
        let baseUrl = config.apiUrl.trimmingCharacters(in: .whitespacesAndNewlines)

        if config.provider != "gemini" && attachment.isPdf {
            return (false, "当前 OpenAI 兼容接口不支持直接解析 PDF，请切换为 Google Gemini 或上传图片/文本文件", [])
        }

        guard let url: URL = {
            if config.provider == "gemini" {
                let trimmed = baseUrl.hasSuffix("/") ? String(baseUrl.dropLast()) : baseUrl
                var comps = URLComponents(string: "\(trimmed)/\(model):generateContent")
                comps?.queryItems = [URLQueryItem(name: "key", value: key)]
                return comps?.url
            }
            return URL(string: baseUrl)
        }(), url.scheme?.lowercased() == "https" else {
            return (false, "API 地址无效（需要 HTTPS）", [])
        }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 35
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let bodyObj: [String: Any]
        if config.provider == "gemini" {
            var parts: [[String: Any]] = [["text": instruction]]
            if let b64 = attachment.base64, (attachment.isImage || attachment.isPdf) {
                parts.append(["inlineData": ["mimeType": attachment.mimeType, "data": b64]])
            } else if let text = attachment.textContent {
                parts.append(["text": "文档内容（\(attachment.name)）：\n\(String(text.prefix(12000)))"])
            }
            bodyObj = [
                "contents": [["role": "user", "parts": parts]],
                "generationConfig": ["temperature": 0.1, "responseMimeType": "application/json"]
            ]
        } else {
            req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            var contentArr: [[String: Any]] = [["type": "text", "text": instruction]]
            if let b64 = attachment.base64, attachment.isImage {
                contentArr.append(["type": "image_url", "image_url": ["url": "data:\(attachment.mimeType);base64,\(b64)"]])
            } else if let text = attachment.textContent {
                contentArr.append(["type": "text", "text": "文档内容（\(attachment.name)）：\n\(String(text.prefix(12000)))"])
            }
            bodyObj = [
                "model": model,
                "messages": [["role": "user", "content": contentArr]],
                "temperature": 0.1
            ]
        }
        req.httpBody = try? JSONSerialization.data(withJSONObject: bodyObj)

        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                var rawText = ""
                if config.provider == "gemini",
                   let cands = json["candidates"] as? [[String: Any]],
                   let content = cands.first?["content"] as? [String: Any],
                   let parts = content["parts"] as? [[String: Any]] {
                    rawText = parts.compactMap { $0["text"] as? String }.joined()
                } else if config.provider != "gemini",
                          let choices = json["choices"] as? [[String: Any]],
                          let msg = choices.first?["message"] as? [String: Any],
                          let text = msg["content"] as? String {
                    rawText = text
                }
                if !rawText.isEmpty && (200...299).contains(code) {
                    let cards = extractRecipesFromJsonText(rawText)
                    if cards.isEmpty {
                        return (true, "未在附件中识别到完整配方，请确认内容清晰或补充说明。", [])
                    }
                    return (true, "已识别出 \(cards.count) 款配方，确认无误后点击「确认添加配方」入库：", cards)
                }
                if let err = json["error"] as? [String: Any], let msg = err["message"] as? String {
                    return (false, msg, [])
                }
            }
            return (false, "HTTP \(code)", [])
        } catch {
            return (false, error.localizedDescription, [])
        }
    }

    private func parseNaturalExpiryDraft(_ q: String) -> AIChatCard? {
        guard matches(q, anyOf: ["开封", "新增效期", "记录效期", "贴标", "到期", "过期", "打烊", "保质"]),
              !matches(q, anyOf: ["哪些", "什么", "查", "看看", "有没有", "多少", "怎么", "?", "？"]) else {
            return nil
        }
        var mode: ExpiryMode = .duration
        var value = 24
        var unit: ShelfLifeUnit = .hour
        if matches(q, anyOf: ["当天打烊", "今晚打烊", "打烊"]) {
            mode = .closing
        } else if q.contains("后天") {
            value = 2; unit = .day
        } else if q.contains("明天") {
            value = 1; unit = .day
        } else if let regex = try? NSRegularExpression(pattern: #"(\d+)\s*(分钟|分|小时|天)"#),
                  let m = regex.firstMatch(in: q, range: NSRange(q.startIndex..., in: q)),
                  let r1 = Range(m.range(at: 1), in: q),
                  let r2 = Range(m.range(at: 2), in: q) {
            value = max(1, Int(q[r1]) ?? 1)
            let u = String(q[r2])
            unit = u.hasPrefix("分") ? .minute : (u == "小时" ? .hour : .day)
        } else if !q.contains("开封") {
            return nil
        }

        var storage = "冷藏"
        if q.contains("冷冻") { storage = "冷冻" }
        else if q.contains("保温") { storage = "常温保温" }
        else if q.contains("常温") { storage = "常温" }
        else if q.contains("阴凉") || q.contains("干燥") { storage = "阴凉干燥" }

        var cleaned = q
        let stripPatterns = [
            #"^(帮我|请)?\s*(记录|新增|添加|记一下)?\s*(效期|开封了?|开了一?[盒瓶袋桶罐包个份]?|贴标)?\s*"#,
            #"\d+\s*(分钟|分|小时|天)(后|内)?(过期|到期)?"#,
            #"(当天打烊|今晚打烊|打烊|后天|明天)(过期|到期)?"#,
            #"(冷冻|常温保温|保温|常温|阴凉干燥|冷藏)"#,
            #"[，,。；;：:]+"#
        ]
        for pat in stripPatterns {
            if let rx = try? NSRegularExpression(pattern: pat) {
                cleaned = rx.stringByReplacingMatches(in: cleaned, range: NSRange(cleaned.startIndex..., in: cleaned), withTemplate: " ")
            }
        }
        cleaned = cleaned.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        guard cleaned.count >= 2 else { return nil }

        let computed = DateHelper.computeExpiry(mode: mode, value: value, unit: unit)
        return AIChatCard(
            type: "expiryDraft",
            name: cleaned,
            storage: storage,
            expiryMode: computed.mode,
            shelfLifeValue: computed.value,
            shelfLifeUnit: computed.unit,
            expiryDate: computed.expiryDate,
            displayExpiry: computed.display
        )
    }

    private func parseNaturalStockDraft(_ q: String) -> AIChatCard? {
        guard !matches(q, anyOf: ["哪些", "什么", "查", "看看", "有没有", "多少", "需要补", "?", "？"]),
              let item = state.inventory.first(where: { q.lowercased().contains($0.name.lowercased()) }) else {
            return nil
        }
        func firstNum(_ pattern: String) -> Double? {
            guard let rx = try? NSRegularExpression(pattern: pattern),
                  let m = rx.firstMatch(in: q, range: NSRange(q.startIndex..., in: q)),
                  let r = Range(m.range(at: 1), in: q) else { return nil }
            return Double(q[r])
        }
        if let v = firstNum(#"(?:少了?|用了?|消耗了?|减了?|减少|-)\s*([0-9]+(?:\.[0-9]+)?)"#) {
            let next = max(0, ((item.qty - v) * 100).rounded() / 100)
            return AIChatCard(type: "stockDraft", name: item.name, itemId: item.id, unit: item.unit, prevQty: item.qty, nextQty: next, opLabel: "减少 \(InventoryItem.formatNumber(v))\(item.unit)")
        }
        if let v = firstNum(#"(?:加了?|多了?|补了?|进了?|进货|入库|增加|\+)\s*([0-9]+(?:\.[0-9]+)?)"#) {
            let next = max(0, ((item.qty + v) * 100).rounded() / 100)
            return AIChatCard(type: "stockDraft", name: item.name, itemId: item.id, unit: item.unit, prevQty: item.qty, nextQty: next, opLabel: "入库 +\(InventoryItem.formatNumber(v))\(item.unit)")
        }
        if let v = firstNum(#"(?:剩|还有|改成|设为|盘点为?|更新为?)\s*([0-9]+(?:\.[0-9]+)?)"#) {
            let next = max(0, (v * 100).rounded() / 100)
            return AIChatCard(type: "stockDraft", name: item.name, itemId: item.id, unit: item.unit, prevQty: item.qty, nextQty: next, opLabel: "设为 \(InventoryItem.formatNumber(v))\(item.unit)")
        }
        return nil
    }

    private func scoreMatch(_ q: String, target: String) -> Double {
        let lowQ = q.lowercased().trimmingCharacters(in: .whitespaces)
        let lowT = target.lowercased().trimmingCharacters(in: .whitespaces)
        guard !lowQ.isEmpty, !lowT.isEmpty else { return 0 }
        if lowT == lowQ { return 100 }
        if lowT.contains(lowQ) { return 75 }
        if lowQ.contains(lowT) && lowT.count >= 2 { return 65 }
        var score: Double = 0
        let chars = Array(lowQ)
        if chars.count >= 2 {
            for i in 0..<(chars.count - 1) {
                let bg = String(chars[i...i+1])
                if lowT.contains(bg) { score += 12 }
            }
        }
        return score
    }

    private func buildStoreContextText() -> String {
        let rText = state.recipes.prefix(30).map { r -> String in
            let v = activeVariant(for: r)
            return "- \(r.name)(\(r.category)\(r.favorite ? ",收藏" : ""),\(v.size)): \(v.ingredients.replacingOccurrences(of: "\n", with: " / "))"
        }.joined(separator: "\n")
        let iText = state.inventory.map {
            "- \($0.name): \($0.formattedQty)\($0.unit)（警戒\($0.formattedMinQty)\($0.unit)\($0.isLowStock ? ",缺货" : "")）"
        }.joined(separator: "\n")
        let bText = state.batches.map { b -> String in
            let info = DateHelper.expiryInfo(for: b, warnMinutes: warnMinutes)
            return "- \(b.name)(\(b.storage)): \(info.displayExpiry) [\(info.badgeText)]"
        }.joined(separator: "\n")
        return "你是「Tea Space」奶茶门店助手，请用简洁中文回答。\n\n【配方】\n\(rText)\n\n【仓库库存】\n\(iText)\n\n【效期批次】\n\(bText)"
    }

    private func askCloudLLM(question: String, config: AISettings) async -> (ok: Bool, text: String) {
        let sysPrompt = buildStoreContextText()
        let key = config.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let model = config.model.trimmingCharacters(in: .whitespacesAndNewlines)
        let baseUrl = config.apiUrl.trimmingCharacters(in: .whitespacesAndNewlines)

        guard let url: URL = {
            if config.provider == "gemini" {
                let trimmed = baseUrl.hasSuffix("/") ? String(baseUrl.dropLast()) : baseUrl
                var comps = URLComponents(string: "\(trimmed)/\(model):generateContent")
                comps?.queryItems = [URLQueryItem(name: "key", value: key)]
                return comps?.url
            }
            return URL(string: baseUrl)
        }(), url.scheme?.lowercased() == "https" else {
            return (false, "API 地址无效（需要 HTTPS）")
        }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 20
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let bodyObj: [String: Any]
        if config.provider == "gemini" {
            bodyObj = [
                "systemInstruction": ["parts": [["text": sysPrompt]]],
                "contents": [["role": "user", "parts": [["text": question]]]]
            ]
        } else {
            req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            bodyObj = [
                "model": model,
                "messages": [
                    ["role": "system", "content": sysPrompt],
                    ["role": "user", "content": question]
                ],
                "temperature": 0.4
            ]
        }
        req.httpBody = try? JSONSerialization.data(withJSONObject: bodyObj)

        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                if config.provider == "gemini",
                   let cands = json["candidates"] as? [[String: Any]],
                   let content = cands.first?["content"] as? [String: Any],
                   let parts = content["parts"] as? [[String: Any]] {
                    let text = parts.compactMap { $0["text"] as? String }.joined()
                    if !text.isEmpty && (200...299).contains(code) { return (true, text.trimmingCharacters(in: .whitespacesAndNewlines)) }
                } else if config.provider != "gemini",
                          let choices = json["choices"] as? [[String: Any]],
                          let msg = choices.first?["message"] as? [String: Any],
                          let text = msg["content"] as? String,
                          (200...299).contains(code) {
                    return (true, text.trimmingCharacters(in: .whitespacesAndNewlines))
                }
                if let err = json["error"] as? [String: Any], let msg = err["message"] as? String {
                    return (false, msg)
                }
            }
            return (false, "HTTP \(code)")
        } catch {
            return (false, error.localizedDescription)
        }
    }

    private var warnMinutes: Int {
        let m = state.settings.expiryWarningMinutes
        return m >= 1 ? m : 60
    }

    private func matches(_ text: String, anyOf keywords: [String]) -> Bool {
        keywords.contains { text.contains($0) }
    }

    private func resolvedVariants(for recipe: Recipe) -> [CupVariant] {
        if !recipe.variants.isEmpty { return recipe.variants }
        let size = recipe.size.isEmpty ? "中杯" : recipe.size
        return [CupVariant(size: size, ingredients: recipe.ingredients, steps: recipe.steps)]
    }

    private func activeVariant(for recipe: Recipe) -> CupVariant {
        let variants = resolvedVariants(for: recipe)
        if let chosen = selectedSizes[recipe.id],
           let hit = variants.first(where: { $0.size == chosen }) {
            return hit
        }
        return variants.first { $0.size == recipe.size } ?? variants[0]
    }
}


// MARK: - WebDAV 云备份模型与 XML 解析

struct WebDAVBackupSelection: Codable, Equatable {
    var recipes: Bool = true
    var inventory: Bool = true
    var batches: Bool = true
    var sopDocs: Bool = true
    var account: Bool = true
    var customBg: Bool = false
    var aiConfig: Bool = false
    var webdavConfig: Bool = false
    var printerConfig: Bool = false

    static let businessOnly = WebDAVBackupSelection()
    static let all = WebDAVBackupSelection(
        recipes: true, inventory: true, batches: true, sopDocs: true,
        account: true, customBg: true, aiConfig: true, webdavConfig: true, printerConfig: true
    )
    static let none = WebDAVBackupSelection(
        recipes: false, inventory: false, batches: false, sopDocs: false,
        account: false, customBg: false, aiConfig: false, webdavConfig: false, printerConfig: false
    )

    var selectedKeys: [String] {
        var keys: [String] = []
        if recipes { keys.append("recipes") }
        if inventory { keys.append("inventory") }
        if batches { keys.append("batches") }
        if sopDocs { keys.append("sopDocs") }
        if account { keys.append("account") }
        if customBg { keys.append("customBg") }
        if aiConfig { keys.append("aiConfig") }
        if webdavConfig { keys.append("webdavConfig") }
        if printerConfig { keys.append("printerConfig") }
        return keys
    }

    var hasAnySelected: Bool { !selectedKeys.isEmpty }
    var isFullBusinessAndMeta: Bool { recipes && inventory && batches && sopDocs && account && customBg && aiConfig && webdavConfig && printerConfig }
    var selectedCount: Int { selectedKeys.count }
}

struct WebDAVConfig: Codable, Equatable {
    var serverUrl: String = ""
    var remoteDir: String = "TeaSpaceBackups"
    var username: String = ""
    var includeCustomBg: Bool = false
    var backupSelection: WebDAVBackupSelection? = nil
    var lastBackupAt: String = ""

    var effectiveSelection: WebDAVBackupSelection {
        if let sel = backupSelection { return sel }
        var fallback = WebDAVBackupSelection.businessOnly
        fallback.customBg = includeCustomBg
        return fallback
    }

    var isConfigured: Bool {
        !serverUrl.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

struct WebDAVRemoteFile: Identifiable, Equatable {
    let id: String
    let name: String
    let url: URL
    let sizeBytes: Int64
    let lastModified: String

    var formattedSize: String {
        guard sizeBytes > 0 else { return "" }
        return ByteCountFormatter.string(fromByteCount: sizeBytes, countStyle: .file)
    }
}

private final class WebDAVPropfindParser: NSObject, XMLParserDelegate {
    private let baseURL: URL
    private var currentElement = ""
    private var currentHref = ""
    private var currentLength = ""
    private var currentModified = ""
    private var inResponse = false
    private var isCollection = false
    private(set) var files: [WebDAVRemoteFile] = []

    init(baseURL: URL) {
        self.baseURL = baseURL
    }

    func parse(data: Data) -> [WebDAVRemoteFile] {
        let parser = XMLParser(data: data)
        parser.delegate = self
        parser.parse()
        let rfc1123 = DateFormatter()
        rfc1123.locale = Locale(identifier: "en_US_POSIX")
        rfc1123.timeZone = TimeZone(secondsFromGMT: 0)
        rfc1123.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        let iso = ISO8601DateFormatter()
        func parseDate(_ raw: String) -> Date? {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return nil }
            return rfc1123.date(from: trimmed) ?? iso.date(from: trimmed)
        }
        return files.sorted { a, b in
            if let da = parseDate(a.lastModified), let db = parseDate(b.lastModified), da != db {
                return da > db
            }
            return a.name > b.name
        }
    }

    private func localName(_ elementName: String) -> String {
        elementName.split(separator: ":").last.map(String.init) ?? elementName
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        let name = localName(elementName).lowercased()
        currentElement = name
        if name == "response" {
            inResponse = true
            currentHref = ""
            currentLength = ""
            currentModified = ""
            isCollection = false
        } else if inResponse && name == "collection" {
            isCollection = true
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        guard inResponse else { return }
        switch currentElement {
        case "href": currentHref += string
        case "getcontentlength": currentLength += string
        case "getlastmodified": currentModified += string
        default: break
        }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        let name = localName(elementName).lowercased()
        if name == "response" {
            defer { inResponse = false }
            guard !isCollection else { return }
            let trimmedHref = currentHref.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedHref.isEmpty else { return }
            let resolvedURL: URL?
            if trimmedHref.lowercased().hasPrefix("http") {
                resolvedURL = URL(string: trimmedHref)
            } else {
                var origin = URLComponents()
                origin.scheme = baseURL.scheme
                origin.host = baseURL.host
                origin.port = baseURL.port
                resolvedURL = URL(string: trimmedHref, relativeTo: origin.url ?? baseURL)?.absoluteURL
            }
            guard let url = resolvedURL else { return }
            let rawName = url.lastPathComponent.removingPercentEncoding ?? url.lastPathComponent
            guard rawName.lowercased().hasSuffix(".json") else { return }
            let size = Int64(currentLength.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
            let modified = currentModified.trimmingCharacters(in: .whitespacesAndNewlines)
            files.append(WebDAVRemoteFile(id: url.absoluteString, name: rawName, url: url, sizeBytes: size, lastModified: modified))
        }
        currentElement = ""
    }
}

extension ShopStore {
    private static let webdavConfigKey = "teaspace_webdav_config_v1"
    private static let webdavPasswordAccount = "webdav_password"

    func loadWebDAVConfig() -> (config: WebDAVConfig, password: String) {
        let cfg: WebDAVConfig
        if let data = UserDefaults.standard.data(forKey: Self.webdavConfigKey),
           let decoded = try? JSONDecoder().decode(WebDAVConfig.self, from: data) {
            cfg = decoded
        } else {
            cfg = WebDAVConfig()
        }
        let pwd = KeychainHelper.read(account: Self.webdavPasswordAccount) ?? ""
        return (cfg, pwd)
    }

    @discardableResult
    func saveWebDAVConfig(_ config: WebDAVConfig, password: String) -> WebDAVConfig {
        var clean = config
        clean.serverUrl = config.serverUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        clean.remoteDir = config.remoteDir.trimmingCharacters(in: CharacterSet(charactersIn: "/ \n\t"))
        clean.username = config.username.trimmingCharacters(in: .whitespacesAndNewlines)
        if let data = try? JSONEncoder().encode(clean) {
            UserDefaults.standard.set(data, forKey: Self.webdavConfigKey)
        }
        if !KeychainHelper.save(password, account: Self.webdavPasswordAccount) {
            showToast("WebDAV 密码保存到 Keychain 失败，请重试", isError: true)
        }
        return clean
    }

    private func webdavAuthHeader(username: String, password: String) -> String {
        let token = Data("\(username):\(password)".utf8).base64EncodedString()
        return "Basic \(token)"
    }

    private static func isPrivateOrLocalHost(_ host: String) -> Bool {
        let h = host.lowercased()
        if h == "localhost" || h == "127.0.0.1" || h == "::1" || h.hasSuffix(".local") { return true }
        if h.hasPrefix("192.168.") || h.hasPrefix("10.") { return true }
        if h.hasPrefix("172.") {
            let parts = h.split(separator: ".")
            if parts.count >= 2, let second = Int(parts[1]), (16...31).contains(second) { return true }
        }
        return false
    }

    private func resolveWebDAVURLs(_ config: WebDAVConfig) -> (serverBase: URL, folderURL: URL, segments: [String])? {
        var raw = config.serverUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        while raw.hasSuffix("/") { raw.removeLast() }
        guard !raw.isEmpty,
              let base = URL(string: raw + "/"),
              let scheme = base.scheme?.lowercased(),
              let host = base.host, !host.isEmpty else {
            return nil
        }
        if scheme == "http" && !Self.isPrivateOrLocalHost(host) {
            return nil
        }
        guard scheme == "https" || scheme == "http" else {
            return nil
        }
        let dir = config.remoteDir.trimmingCharacters(in: CharacterSet(charactersIn: "/ \n\t"))
        let segments = dir.split(separator: "/").map(String.init).filter { !$0.isEmpty }
        var folder = base
        for seg in segments {
            folder = folder.appendingPathComponent(seg, isDirectory: true)
        }
        return (base, folder, segments)
    }

    private func ensureWebDAVFolder(_ config: WebDAVConfig, password: String) async -> (ok: Bool, message: String, folderURL: URL?) {
        guard let resolved = resolveWebDAVURLs(config) else {
            return (false, "WebDAV 服务器地址无效（公网需使用 https://，仅局域网支持 http://）", nil)
        }
        guard !resolved.segments.isEmpty else {
            return (true, "ok", resolved.folderURL)
        }
        let auth = webdavAuthHeader(username: config.username, password: password)
        var acc = resolved.serverBase
        for seg in resolved.segments {
            acc = acc.appendingPathComponent(seg, isDirectory: true)
            var req = URLRequest(url: acc)
            req.httpMethod = "MKCOL"
            req.timeoutInterval = 15
            req.setValue(auth, forHTTPHeaderField: "Authorization")
            do {
                let (_, resp) = try await URLSession.shared.data(for: req)
                let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
                if code == 401 || code == 403 {
                    return (false, "认证失败（HTTP \(code)），请检查账号或应用密码", nil)
                }
            } catch {
                return (false, "创建云端目录失败：\(error.localizedDescription)", nil)
            }
        }
        return (true, "ok", resolved.folderURL)
    }

    func testWebDAVConnection(_ config: WebDAVConfig, password: String) async -> (ok: Bool, message: String) {
        guard !config.username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !password.isEmpty else {
            return (false, "请填写账号和应用密码")
        }
        guard let resolved = resolveWebDAVURLs(config) else {
            return (false, "WebDAV 服务器地址无效")
        }
        var req = URLRequest(url: resolved.serverBase)
        req.httpMethod = "PROPFIND"
        req.timeoutInterval = 15
        req.setValue(webdavAuthHeader(username: config.username, password: password), forHTTPHeaderField: "Authorization")
        req.setValue("0", forHTTPHeaderField: "Depth")
        do {
            let (_, resp) = try await URLSession.shared.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if (200...299).contains(code) || code == 207 {
                return (true, "连接成功（HTTP \(code)）")
            }
            if code == 401 || code == 403 {
                return (false, "认证失败（HTTP \(code)），请检查账号或应用密码")
            }
            return (false, "服务器返回 HTTP \(code)")
        } catch {
            return (false, "连接失败：\(error.localizedDescription)")
        }
    }

    func buildWebDAVBackupData(config: WebDAVConfig, password: String) -> (data: Data, keys: [String], isPartial: Bool)? {
        let sel = config.effectiveSelection
        let keys = sel.selectedKeys
        guard !keys.isEmpty else { return nil }

        var exportState = state
        if !sel.recipes {
            exportState.recipes = []
            exportState.settings.recipeCategories = []
            exportState.settings.ingredientSnippets = []
            exportState.settings.stepSnippets = []
        }
        if !sel.inventory {
            exportState.inventory = []
            exportState.stocktakeLogs = []
            exportState.settings.inventoryCategories = []
        }
        if !sel.batches {
            exportState.batches = []
        }
        if !sel.sopDocs {
            exportState.sopDocs = []
            exportState.settings.prepCategories = []
        }
        if !sel.account {
            exportState.account = AccountInfo()
        }
        if !sel.customBg {
            exportState.settings.customBg = ""
        }
        if !sel.aiConfig {
            exportState.settings.ai = AISettings()
        }
        if !sel.printerConfig {
            exportState.settings.printer = PrinterSettings()
        }

        let encoder = JSONEncoder()
        guard let stateData = try? encoder.encode(exportState),
              var rootObj = try? JSONSerialization.jsonObject(with: stateData) as? [String: Any] else {
            return nil
        }
        rootObj["_backupModules"] = keys
        if sel.webdavConfig {
            rootObj["webdavAccount"] = [
                "serverUrl": config.serverUrl.trimmingCharacters(in: .whitespacesAndNewlines),
                "remoteDir": config.remoteDir.trimmingCharacters(in: CharacterSet(charactersIn: "/ \n\t")),
                "username": config.username.trimmingCharacters(in: .whitespacesAndNewlines),
                "password": password
            ]
        }
        guard let finalData = try? JSONSerialization.data(withJSONObject: rootObj, options: [.prettyPrinted, .sortedKeys]) else {
            return nil
        }
        return (finalData, keys, !sel.isFullBusinessAndMeta)
    }

    private static func sanitizeBackupFileNamePrefix(_ raw: String) -> String {
        var name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.lowercased().hasSuffix(".json") {
            name = String(name.dropLast(5)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard !name.isEmpty else { return "" }
        let replaced = name.replacingOccurrences(
            of: #"[\\/:*?"<>|\u0000-\u001F\s]+"#,
            with: "_",
            options: .regularExpression
        )
        let collapsed = replaced
            .replacingOccurrences(of: #"_+"#, with: "_", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "_."))
        return String(collapsed.prefix(40))
    }

    func uploadWebDAVBackup(_ config: WebDAVConfig, password: String, customFileName: String = "") async -> (ok: Bool, message: String, lastBackupAt: String?) {
        guard !config.username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !password.isEmpty else {
            return (false, "请先填写账号和应用密码", nil)
        }
        let sel = config.effectiveSelection
        guard sel.hasAnySelected else {
            return (false, "请至少勾选一个要备份的模块", nil)
        }
        let ensured = await ensureWebDAVFolder(config, password: password)
        guard ensured.ok, let folderURL = ensured.folderURL else {
            return (false, ensured.message, nil)
        }
        guard let built = buildWebDAVBackupData(config: config, password: password) else {
            return (false, "生成备份 JSON 失败", nil)
        }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd_HHmmss"
        let customPrefix = Self.sanitizeBackupFileNamePrefix(customFileName)
        let prefix = customPrefix.isEmpty ? (built.isPartial ? "teaspace_partial" : "teaspace_backup") : customPrefix
        let fileName = "\(prefix)_\(formatter.string(from: Date())).json"
        let targetURL = folderURL.appendingPathComponent(fileName)

        var req = URLRequest(url: targetURL)
        req.httpMethod = "PUT"
        req.timeoutInterval = 30
        req.setValue(webdavAuthHeader(username: config.username, password: password), forHTTPHeaderField: "Authorization")
        req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        req.httpBody = built.data

        do {
            let (_, resp) = try await URLSession.shared.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if (200...299).contains(code) || code == 201 || code == 204 {
                let nowStr = DateHelper.formatDateTime(Date())
                var updated = config
                updated.includeCustomBg = sel.customBg
                updated.lastBackupAt = nowStr
                saveWebDAVConfig(updated, password: password)
                return (true, "已上传 \(fileName)（\(built.keys.count) 个模块）", nowStr)
            }
            if code == 401 || code == 403 {
                return (false, "上传失败（HTTP \(code)），请检查账号权限", nil)
            }
            return (false, "上传失败（HTTP \(code)）", nil)
        } catch {
            return (false, "上传失败：\(error.localizedDescription)", nil)
        }
    }

    func listWebDAVBackups(_ config: WebDAVConfig, password: String) async -> (ok: Bool, message: String, files: [WebDAVRemoteFile]) {
        guard !config.username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !password.isEmpty else {
            return (false, "请先填写账号和应用密码", [])
        }
        guard let resolved = resolveWebDAVURLs(config) else {
            return (false, "WebDAV 服务器地址无效", [])
        }
        var req = URLRequest(url: resolved.folderURL)
        req.httpMethod = "PROPFIND"
        req.timeoutInterval = 20
        req.setValue(webdavAuthHeader(username: config.username, password: password), forHTTPHeaderField: "Authorization")
        req.setValue("1", forHTTPHeaderField: "Depth")

        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if code == 404 {
                return (true, "云端备份目录尚未创建，上传一次备份后自动创建", [])
            }
            if code == 401 || code == 403 {
                return (false, "认证失败（HTTP \(code)），请检查账号或应用密码", [])
            }
            guard (200...299).contains(code) || code == 207 else {
                return (false, "读取列表失败（HTTP \(code)）", [])
            }
            let files = WebDAVPropfindParser(baseURL: resolved.folderURL).parse(data: data)
            return (true, "找到 \(files.count) 个云端备份", files)
        } catch {
            return (false, "读取列表失败：\(error.localizedDescription)", [])
        }
    }

    func downloadWebDAVBackup(url: URL, username: String, password: String) async -> (ok: Bool, message: String, data: Data?) {
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.timeoutInterval = 30
        req.setValue(webdavAuthHeader(username: username, password: password), forHTTPHeaderField: "Authorization")
        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            guard (200...299).contains(code) else {
                return (false, "下载失败（HTTP \(code)）", nil)
            }
            return (true, "下载完成", data)
        } catch {
            return (false, "下载失败：\(error.localizedDescription)", nil)
        }
    }
}

// MARK: - CloudBase V2 门店云同步与多角色权限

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
    private static let lastCloudStoreIdKey = "teaspace_last_cloud_store_id_v1"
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
        if activeStoreId != nextSid {
            persistCurrentCloudMeta()
            saveNow()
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
        saveNow()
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
            let meRes = await self.cloudRefreshSession()
            if meRes.ok {
                if self.isCloudOwner && self.cloudConfig.hasPendingPush {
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
            if self.isCloudOwner && self.cloudConfig.hasPendingPush {
                let res = await self.cloudIncrementalPush(silent: true)
                if res.conflictCount > 0 {
                    self.showToast("检测到 \(res.conflictCount) 条云端并发冲突，请在「我的 → 门店云同步」处理", isError: true)
                }
            }
        }
    }

    private func cloudPost(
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
        return CloudUser(userId: userId, username: username, displayName: displayName, role: role, active: active, storeId: storeId, email: email, emailVerified: emailVerified)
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
            saveNow()
            suppressCloudAutoPush = false
        }
        showToast("已创建门店并登录店长账号")
        return (true, "创建成功")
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
            saveNow()
            suppressCloudAutoPush = false
        }
        let pullRes = await cloudIncrementalPull(silent: true)
        if !pullRes.ok {
            showToast("登录成功（云端暂无数据或拉取跳过）")
        } else {
            showToast("登录成功并已同步门店数据")
        }
        return (true, "登录成功")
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
        cloudUser = parseCloudUser(res.json["user"] as? [String: Any])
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
            saveNow()
            suppressCloudAutoPush = false
        }
        let pullRes = await cloudIncrementalPull(silent: true)
        if !pullRes.ok {
            showToast("登录成功（云端暂无数据或拉取跳过）")
        } else {
            showToast("登录成功并已同步门店数据")
        }
        return (true, "登录成功")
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

    private func buildCloudPayload() -> [String: Any]? {
        var sanitized = state
        sanitized.settings.printer.ukey = ""
        sanitized.settings.printer.user = ""
        sanitized.settings.printer.apiUrl = ""
        sanitized.settings.ai.apiKey = ""
        sanitized.settings.customBg = ""
        guard let data = try? JSONEncoder().encode(sanitized),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        return obj
    }

    private func applyCloudPayload(_ payload: [String: Any], storeName: String?, version: Int) {
        guard JSONSerialization.isValidJSONObject(payload),
              let data = try? JSONSerialization.data(withJSONObject: payload),
              var decoded = try? JSONDecoder().decode(ShopState.self, from: data) else {
            return
        }
        // 保留本机私有敏感凭证与自定义背景图
        decoded.settings.printer.ukey = state.settings.printer.ukey
        decoded.settings.printer.user = state.settings.printer.user
        decoded.settings.printer.apiUrl = state.settings.printer.apiUrl
        decoded.settings.ai.apiKey = state.settings.ai.apiKey
        decoded.settings.customBg = state.settings.customBg
        if let storeName, !storeName.isEmpty {
            decoded.account.storeName = storeName
        }
        isApplyingCloudPull = true
        state = decoded
        saveNow()
        isApplyingCloudPull = false
        var cfg = cloudConfig
        cfg.dataVersion = version
        cfg.lastSyncAt = DateHelper.formatDateTime(Date())
        saveCloudConfig(cfg)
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
            applyCloudPayload(payload, storeName: sName, version: ver)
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

    private func applyIncrementalItems(_ items: [[String: Any]], itemRevs: [String: Int]) -> (changed: Bool, itemRevs: [String: Int]) {
        guard !items.isEmpty else { return (false, itemRevs) }
        var nextRevs = itemRevs
        var changed = false
        guard var draft = buildCloudPayload() else { return (false, itemRevs) }
        var typeToKey: [String: String] = [:]
        for map in Self.cloudEntityMap { typeToKey[map.entityType] = map.key }

        for row in items {
            guard let entityType = row["entityType"] as? String,
                  let itemId = row["itemId"] as? String,
                  !entityType.isEmpty, !itemId.isEmpty else { continue }
            let deleted = (row["deleted"] as? Bool) ?? false
            let rev = (row["rev"] as? Int) ?? 0
            nextRevs["\(entityType):\(itemId)"] = rev

            if entityType == "settings", !deleted, let data = row["data"] as? [String: Any] {
                var mergedSettings = (draft["settings"] as? [String: Any]) ?? [:]
                for (k, v) in data { mergedSettings[k] = v }
                draft["settings"] = mergedSettings
                changed = true
                continue
            }
            guard let key = typeToKey[entityType] else { continue }
            var arr = (draft[key] as? [[String: Any]]) ?? []
            let idx = arr.firstIndex { ($0["id"] as? String) == itemId }
            if deleted {
                if let idx { arr.remove(at: idx); changed = true }
            } else if let data = row["data"] as? [String: Any] {
                if let idx { arr[idx] = data } else { arr.insert(data, at: 0) }
                changed = true
            }
            draft[key] = arr
        }

        if changed {
            applyCloudPayload(draft, storeName: cloudStore?.name, version: cloudConfig.dataVersion)
        }
        return (changed, nextRevs)
    }

    @discardableResult
    func cloudIncrementalPull(silent: Bool = false) async -> (ok: Bool, mode: String, message: String) {
        guard isCloudSignedIn else { return (false, "snapshot", "请先登录门店云账号") }
        if !silent { cloudSyncBusy = true }
        defer { if !silent { cloudSyncBusy = false } }

        var sinceRev = cloudConfig.syncRev ?? 0
        var currentRev = sinceRev
        var hasMore = true
        var guardPages = 0
        let baseline = loadCloudBaseline()
        var itemRevs = baseline.itemRevs
        var totalItems = 0

        while hasMore && guardPages < 20 {
            guardPages += 1
            let res = await cloudPost(action: "syncPull", body: ["sinceRev": sinceRev, "limit": 500])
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
                let applied = applyIncrementalItems(items, itemRevs: itemRevs)
                itemRevs = applied.itemRevs
            }
            currentRev = max(currentRev, (res.json["currentRev"] as? Int) ?? 0)
            let nextSince = (res.json["nextSinceRev"] as? Int) ?? sinceRev
            hasMore = ((res.json["hasMore"] as? Bool) ?? false) && nextSince > sinceRev
            sinceRev = nextSince
        }

        if let payload = buildCloudPayload() {
            saveCloudBaseline(payload: payload, itemRevs: itemRevs)
        }
        var cfg = cloudConfig
        cfg.syncMode = "incremental"
        cfg.syncRev = currentRev
        cfg.dataVersion = currentRev
        cfg.lastSyncAt = DateHelper.formatDateTime(Date())
        cfg.pendingPush = false
        cfg.pendingAt = ""
        cfg.lastPushError = ""
        cfg.conflictVersion = 0
        saveCloudConfig(cfg)
        cloudOfflineBanner = nil
        if !silent {
            showToast(totalItems > 0 ? "已增量同步 \(totalItems) 条数据（v\(currentRev)）" : "已是最新状态（v\(currentRev)）")
        }
        return (true, "incremental", "已增量同步（v\(currentRev)）")
    }

    @discardableResult
    func cloudIncrementalPush(silent: Bool = false) async -> (ok: Bool, mode: String, appliedCount: Int, conflictCount: Int, message: String) {
        guard isCloudSignedIn else { return (false, "snapshot", 0, 0, "请先登录门店云账号") }
        guard isCloudOwner else { return (false, "snapshot", 0, 0, "当前为只读账号，仅店长可推送数据") }
        guard let currentPayload = buildCloudPayload() else {
            return (false, "incremental", 0, 0, "序列化门店数据失败")
        }

        let baseline = loadCloudBaseline()
        let changes = computeIncrementalChanges(baseline: baseline.payload, current: currentPayload, itemRevs: baseline.itemRevs)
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

        let res = await cloudPost(action: "syncPush", body: [
            "clientId": getCloudClientId(),
            "changes": changes
        ])
        guard res.ok else {
            if isUnknownActionError(res.error) {
                var cfg = cloudConfig
                cfg.syncMode = "snapshot"
                saveCloudConfig(cfg)
                let fallback = await cloudPushData(force: false)
                return (fallback.ok, "snapshot", fallback.ok ? changes.count : 0, fallback.conflict ? 1 : 0, fallback.message)
            }
            if res.statusCode != 401 && res.statusCode != 403 {
                var cfg = cloudConfig
                cfg.pendingPush = true
                cfg.pendingAt = cfg.pendingAt?.isEmpty == false ? cfg.pendingAt : DateHelper.formatDateTime(Date())
                cfg.lastPushError = res.error
                saveCloudConfig(cfg)
                cloudOfflineBanner = "云端暂不可用，本地改动已暂存待同步"
            }
            if !silent { showToast("增量推送失败：\(res.error)", isError: true) }
            return (false, "incremental", 0, 0, res.error)
        }

        var nextRevs = baseline.itemRevs
        let appliedList = (res.json["applied"] as? [[String: Any]]) ?? []
        for a in appliedList {
            if let et = a["entityType"] as? String,
               let id = a["itemId"] as? String,
               let rev = a["rev"] as? Int {
                nextRevs["\(et):\(id)"] = rev
            }
        }
        let conflicts = (res.json["conflicts"] as? [[String: Any]]) ?? []
        let currentRev = max(cloudConfig.syncRev ?? 0, (res.json["currentRev"] as? Int) ?? 0)
        saveCloudBaseline(payload: currentPayload, itemRevs: nextRevs)

        var cfg = cloudConfig
        cfg.syncMode = "incremental"
        cfg.syncRev = currentRev
        cfg.dataVersion = currentRev
        cfg.lastSyncAt = DateHelper.formatDateTime(Date())
        cfg.pendingPush = !conflicts.isEmpty
        cfg.pendingAt = conflicts.isEmpty ? "" : (cfg.pendingAt ?? DateHelper.formatDateTime(Date()))
        cfg.lastPushError = conflicts.isEmpty ? "" : "\(conflicts.count) 条记录存在并发冲突"
        cfg.conflictVersion = conflicts.isEmpty ? 0 : currentRev
        saveCloudConfig(cfg)
        if conflicts.isEmpty { cloudOfflineBanner = nil }
        if !silent {
            if !conflicts.isEmpty {
                showToast("已推送 \(appliedList.count) 条，\(conflicts.count) 条存在并发冲突", isError: true)
            } else {
                showToast("已增量推送 \(appliedList.count) 条变更（v\(currentRev)）")
            }
        }
        return (true, "incremental", appliedList.count, conflicts.count, "已增量推送（v\(currentRev)）")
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
}

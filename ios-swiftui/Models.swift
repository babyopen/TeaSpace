import Foundation

// Tea Space 数据模型：配方 / 仓库 / 效期 / 备料

// MARK: - 配方与规格

struct CupVariant: Identifiable, Codable, Equatable, Hashable {
    var id: String { size }
    var size: String
    var ingredients: String
    var steps: String
}

struct RecipeRevision: Identifiable, Codable, Equatable {
    var id: String
    var version: Int
    var savedAt: String
    var note: String
    var source: String?
    var name: String
    var category: String
    var size: String
    var ingredients: String
    var steps: String
    var variants: [CupVariant]

    init(
        id: String = "rv_\(UUID().uuidString.prefix(8))",
        version: Int,
        savedAt: String = DateHelper.formatDateTime(Date()),
        note: String = "",
        source: String? = "manual",
        name: String,
        category: String,
        size: String,
        ingredients: String,
        steps: String,
        variants: [CupVariant]
    ) {
        self.id = id
        self.version = version
        self.savedAt = savedAt
        self.note = note
        self.source = source
        self.name = name
        self.category = category
        self.size = size
        self.ingredients = ingredients
        self.steps = steps
        self.variants = variants
    }
}

struct Recipe: Identifiable, Codable, Equatable {
    var id: String
    var name: String
    var category: String
    var size: String
    var favorite: Bool
    var isNew: Bool?
    var newUntil: String?
    var ingredients: String
    var steps: String
    var variants: [CupVariant]
    var version: Int?
    var revisions: [RecipeRevision]?
    var origin: String?

    init(
        id: String = "r_\(UUID().uuidString.prefix(8))",
        name: String,
        category: String,
        size: String = "中杯",
        favorite: Bool = false,
        isNew: Bool? = nil,
        newUntil: String? = nil,
        ingredients: String = "",
        steps: String = "",
        variants: [CupVariant] = [],
        version: Int? = nil,
        revisions: [RecipeRevision]? = nil,
        origin: String? = nil
    ) {
        self.id = id
        self.name = name
        self.category = category
        self.size = size
        self.favorite = favorite
        self.isNew = isNew
        self.newUntil = newUntil
        self.ingredients = ingredients
        self.steps = steps
        self.variants = variants
        self.version = version
        self.revisions = revisions
        self.origin = origin
    }

    var isStoreOrigin: Bool { origin == "store" }

    var currentVersion: Int {
        max(1, version ?? 1)
    }

    var isCurrentlyNew: Bool {
        if category == "饮品上新" { return true }
        guard isNew == true else { return false }
        let until = (newUntil ?? "").trimmingCharacters(in: .whitespacesAndNewlines).prefix(10)
        if until.isEmpty { return true }
        return String(until) >= DateHelper.offsetDate(0)
    }

    enum CodingKeys: String, CodingKey {
        case id, name, category, size, favorite, isNew, newUntil, ingredients, steps, variants, version, revisions, origin
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? "r_\(UUID().uuidString.prefix(8))"
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        category = try c.decodeIfPresent(String.self, forKey: .category) ?? "奶茶系列"
        size = try c.decodeIfPresent(String.self, forKey: .size) ?? "中杯"
        favorite = try c.decodeIfPresent(Bool.self, forKey: .favorite) ?? false
        isNew = try c.decodeIfPresent(Bool.self, forKey: .isNew)
        newUntil = try c.decodeIfPresent(String.self, forKey: .newUntil)
        ingredients = try c.decodeIfPresent(String.self, forKey: .ingredients) ?? ""
        steps = try c.decodeIfPresent(String.self, forKey: .steps) ?? ""
        variants = try c.decodeIfPresent([CupVariant].self, forKey: .variants) ?? []
        version = try c.decodeIfPresent(Int.self, forKey: .version)
        revisions = try c.decodeIfPresent([RecipeRevision].self, forKey: .revisions)
        origin = try c.decodeIfPresent(String.self, forKey: .origin)
    }
}

// MARK: - 仓库库存（支持小数）

struct InventoryItem: Identifiable, Codable, Equatable {
    var id: String
    var name: String
    var category: String
    var qty: Double
    var unit: String
    var minQty: Double

    init(
        id: String = "i_\(UUID().uuidString.prefix(8))",
        name: String,
        category: String,
        qty: Double,
        unit: String,
        minQty: Double
    ) {
        self.id = id
        self.name = name
        self.category = category
        self.qty = qty
        self.unit = unit
        self.minQty = minQty
    }

    var isLowStock: Bool { qty <= minQty }

    var formattedQty: String {
        Self.formatNumber(qty)
    }

    var formattedMinQty: String {
        Self.formatNumber(minQty)
    }

    static func formatNumber(_ value: Double) -> String {
        let rounded = (value * 100).rounded() / 100
        if rounded.truncatingRemainder(dividingBy: 1) == 0 {
            return String(Int(rounded))
        }
        return String(format: "%g", rounded)
    }

    enum CodingKeys: String, CodingKey {
        case id, name, category, qty, unit, minQty
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? "i_\(UUID().uuidString.prefix(8))"
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        category = try c.decodeIfPresent(String.self, forKey: .category) ?? "小料"
        let rawQty = try c.decodeIfPresent(Double.self, forKey: .qty) ?? 0
        qty = rawQty.isFinite ? max(0, rawQty) : 0
        unit = try c.decodeIfPresent(String.self, forKey: .unit) ?? "个"
        let rawMinQty = try c.decodeIfPresent(Double.self, forKey: .minQty) ?? 0
        minQty = rawMinQty.isFinite ? max(0, rawMinQty) : 0
    }
}

// MARK: - 效期批次（支持时长与当天打烊）

enum ExpiryMode: String, Codable, CaseIterable, Identifiable {
    case duration
    case closing

    var id: String { rawValue }
}

enum ShelfLifeUnit: String, Codable, CaseIterable, Identifiable {
    case minute
    case hour
    case day

    var id: String { rawValue }

    var label: String {
        switch self {
        case .minute: return "分钟"
        case .hour: return "小时"
        case .day: return "天"
        }
    }
}

struct ExpiryBatch: Identifiable, Codable, Equatable {
    var id: String
    var name: String
    var storage: String
    var expiryDate: String
    var expiryMode: String?
    var shelfLifeValue: Int?
    var shelfLifeUnit: String?
    var note: String

    init(
        id: String = "b_\(UUID().uuidString.prefix(8))",
        name: String,
        storage: String = "冷藏",
        expiryDate: String,
        expiryMode: String? = "duration",
        shelfLifeValue: Int? = nil,
        shelfLifeUnit: String? = nil,
        note: String = ""
    ) {
        self.id = id
        self.name = name
        self.storage = storage
        self.expiryDate = expiryDate
        self.expiryMode = expiryMode
        self.shelfLifeValue = shelfLifeValue
        self.shelfLifeUnit = shelfLifeUnit
        self.note = note
    }

    enum CodingKeys: String, CodingKey {
        case id, name, storage, expiryDate, expiryMode, shelfLifeValue, shelfLifeUnit, note
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? "b_\(UUID().uuidString.prefix(8))"
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        storage = try c.decodeIfPresent(String.self, forKey: .storage) ?? "冷藏"
        expiryDate = try c.decodeIfPresent(String.self, forKey: .expiryDate) ?? ""
        expiryMode = try c.decodeIfPresent(String.self, forKey: .expiryMode)
        shelfLifeValue = try c.decodeIfPresent(Int.self, forKey: .shelfLifeValue)
        shelfLifeUnit = try c.decodeIfPresent(String.self, forKey: .shelfLifeUnit)
        note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
    }
}

enum ExpiryStatus: String {
    case expired
    case soon
    case ok
    case invalid
}

struct ExpiryInfo {
    let msLeft: TimeInterval?
    let daysLeft: Int?
    let status: ExpiryStatus
    let badgeText: String
    let displayExpiry: String
    let labelExpiry: String
}

// MARK: - 备料 / SOP

struct PrepVariant: Identifiable, Codable, Equatable, Hashable {
    var id: String { size }
    var size: String
    var ingredients: String
    var yieldInfo: String

    init(size: String, ingredients: String = "", yieldInfo: String = "") {
        self.size = size
        self.ingredients = ingredients
        self.yieldInfo = yieldInfo
    }
}

struct SopRevision: Identifiable, Codable, Equatable {
    var id: String
    var version: Int
    var savedAt: String
    var note: String
    var source: String?
    var title: String
    var category: String
    var storage: String
    var shelfLife: String
    var vessel: String
    var utensils: String
    var summary: String
    var content: String
    var tips: String
    var yieldInfo: String
    var variants: [PrepVariant]

    init(
        id: String = "sv_\(UUID().uuidString.prefix(8))",
        version: Int,
        savedAt: String = DateHelper.formatDateTime(Date()),
        note: String = "",
        source: String? = "manual",
        title: String,
        category: String,
        storage: String,
        shelfLife: String,
        vessel: String,
        utensils: String,
        summary: String,
        content: String,
        tips: String,
        yieldInfo: String,
        variants: [PrepVariant]
    ) {
        self.id = id
        self.version = version
        self.savedAt = savedAt
        self.note = note
        self.source = source
        self.title = title
        self.category = category
        self.storage = storage
        self.shelfLife = shelfLife
        self.vessel = vessel
        self.utensils = utensils
        self.summary = summary
        self.content = content
        self.tips = tips
        self.yieldInfo = yieldInfo
        self.variants = variants
    }
}

struct SopDoc: Identifiable, Codable, Equatable {
    var id: String
    var title: String
    var category: String
    var storage: String
    var shelfLife: String
    var vessel: String
    var utensils: String
    var summary: String
    var content: String
    var tips: String
    var yieldInfo: String
    var variants: [PrepVariant]
    var updatedAt: String
    var version: Int?
    var revisions: [SopRevision]?
    var origin: String?

    init(
        id: String = "bl_\(UUID().uuidString.prefix(8))",
        title: String,
        category: String,
        storage: String = "",
        shelfLife: String = "",
        vessel: String = "",
        utensils: String = "",
        summary: String = "",
        content: String = "",
        tips: String = "",
        yieldInfo: String = "",
        variants: [PrepVariant] = [],
        updatedAt: String = DateHelper.offsetDate(0),
        version: Int? = nil,
        revisions: [SopRevision]? = nil,
        origin: String? = nil
    ) {
        self.id = id
        self.title = title
        self.category = category
        self.storage = storage
        self.shelfLife = shelfLife
        self.vessel = vessel
        self.utensils = utensils
        self.summary = summary
        self.content = content
        self.tips = tips
        self.yieldInfo = yieldInfo
        self.variants = variants
        self.updatedAt = updatedAt
        self.version = version
        self.revisions = revisions
        self.origin = origin
    }

    var isStoreOrigin: Bool { origin == "store" }

    var currentVersion: Int {
        max(1, version ?? 1)
    }

    enum CodingKeys: String, CodingKey {
        case id, title, category, storage, shelfLife, vessel, utensils
        case summary, content, tips, yieldInfo, variants, updatedAt, version, revisions, origin
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? "bl_\(UUID().uuidString.prefix(8))"
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        category = try c.decodeIfPresent(String.self, forKey: .category) ?? ShopState.defaultPrepCategories[0]
        storage = try c.decodeIfPresent(String.self, forKey: .storage) ?? ""
        shelfLife = try c.decodeIfPresent(String.self, forKey: .shelfLife) ?? ""
        vessel = try c.decodeIfPresent(String.self, forKey: .vessel) ?? ""
        utensils = try c.decodeIfPresent(String.self, forKey: .utensils) ?? ""
        summary = try c.decodeIfPresent(String.self, forKey: .summary) ?? ""
        content = try c.decodeIfPresent(String.self, forKey: .content) ?? ""
        tips = try c.decodeIfPresent(String.self, forKey: .tips) ?? ""
        yieldInfo = try c.decodeIfPresent(String.self, forKey: .yieldInfo) ?? ""
        variants = try c.decodeIfPresent([PrepVariant].self, forKey: .variants) ?? []
        updatedAt = try c.decodeIfPresent(String.self, forKey: .updatedAt) ?? "" // 缺失保持缺失，不补今天（跨天补日期制造假差异）
        version = try c.decodeIfPresent(Int.self, forKey: .version)
        revisions = try c.decodeIfPresent([SopRevision].self, forKey: .revisions)
        origin = try c.decodeIfPresent(String.self, forKey: .origin)
    }
}

// MARK: - 账号与设置

struct AccountInfo: Codable, Equatable {
    var loggedIn: Bool
    var storeName: String
    var userName: String
    var role: String
    var phone: String
    var avatar: String

    init(
        loggedIn: Bool = false,
        storeName: String = "",
        userName: String = "",
        role: String = "",
        phone: String = "",
        avatar: String = ""
    ) {
        self.loggedIn = loggedIn
        self.storeName = storeName
        self.userName = userName
        self.role = role
        self.phone = phone
        self.avatar = avatar
    }
}

struct PrinterSettings: Codable, Equatable {
    var enabled: Bool
    var region: String? // "cn" | "intl"
    var apiUrl: String
    var user: String
    var ukey: String
    var sn: String
    var paperWidth: Int
    var paperHeight: Int
    var direction: Int
    var copies: Int

    init(
        enabled: Bool = false,
        region: String? = "cn",
        apiUrl: String = "https://api.feieyun.cn/Api/Open/",
        user: String = "",
        ukey: String = "",
        sn: String = "",
        paperWidth: Int = 40,
        paperHeight: Int = 30,
        direction: Int = 1,
        copies: Int = 1
    ) {
        self.enabled = enabled
        self.region = (region == "intl") ? "intl" : "cn"
        self.apiUrl = apiUrl
        self.user = user
        self.ukey = ukey
        self.sn = sn
        self.paperWidth = paperWidth
        self.paperHeight = paperHeight
        self.direction = direction
        self.copies = copies
    }

    var regionValue: String {
        if let r = region?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), r == "cn" || r == "intl" {
            return r
        }
        return apiUrl.lowercased().contains("api.de.feieyun.com") ? "intl" : "cn"
    }

    var regionLabel: String {
        regionValue == "cn" ? "国内节点" : "国际节点"
    }

    var isConfigured: Bool {
        !sn.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var hasDirectCreds: Bool {
        !user.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !ukey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    // 可打印判定：有 SN，且（已登录走云端代理，或填了应急直连 USER/UKEY）
    func canPrint(cloudSignedIn: Bool) -> Bool {
        isConfigured && (cloudSignedIn || hasDirectCreds)
    }

    enum CodingKeys: String, CodingKey {
        case enabled, region, apiUrl, user, ukey, sn, paperWidth, paperHeight, direction, copies
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
        apiUrl = try c.decodeIfPresent(String.self, forKey: .apiUrl) ?? "https://api.feieyun.cn/Api/Open/"
        let rawRegion = try c.decodeIfPresent(String.self, forKey: .region)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if rawRegion == "cn" || rawRegion == "intl" {
            region = rawRegion
        } else {
            region = apiUrl.lowercased().contains("api.de.feieyun.com") ? "intl" : "cn"
        }
        user = try c.decodeIfPresent(String.self, forKey: .user) ?? ""
        ukey = try c.decodeIfPresent(String.self, forKey: .ukey) ?? ""
        sn = try c.decodeIfPresent(String.self, forKey: .sn) ?? ""
        paperWidth = try c.decodeIfPresent(Int.self, forKey: .paperWidth) ?? 40
        paperHeight = try c.decodeIfPresent(Int.self, forKey: .paperHeight) ?? 30
        direction = try c.decodeIfPresent(Int.self, forKey: .direction) ?? 1
        copies = try c.decodeIfPresent(Int.self, forKey: .copies) ?? 1
    }
}

struct AISettings: Codable, Equatable {
    var enabled: Bool
    var replyMode: String // "auto" | "local" | "cloud"，与 Web ai-core.js sanitizeAiSettings 对齐
    var provider: String // "gemini" | "openai"
    var apiUrl: String
    var apiKey: String
    var model: String

    init(
        enabled: Bool = false,
        replyMode: String = "auto",
        provider: String = "gemini",
        apiUrl: String = "https://generativelanguage.googleapis.com/v1beta/models",
        apiKey: String = "",
        model: String = "gemini-2.5-flash"
    ) {
        self.enabled = enabled
        self.replyMode = replyMode
        self.provider = provider
        self.apiUrl = apiUrl
        self.apiKey = apiKey
        self.model = model
    }

    var isConfigured: Bool {
        enabled && !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    enum CodingKeys: String, CodingKey {
        case enabled, replyMode, provider, apiUrl, apiKey, model
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
        let rm = try c.decodeIfPresent(String.self, forKey: .replyMode) ?? "auto"
        replyMode = (rm == "local" || rm == "cloud") ? rm : "auto"
        let prov = try c.decodeIfPresent(String.self, forKey: .provider) ?? "gemini"
        provider = prov == "openai" ? "openai" : "gemini"
        let defaultUrl = provider == "openai"
            ? "https://api.openai.com/v1/chat/completions"
            : "https://generativelanguage.googleapis.com/v1beta/models"
        let defaultModel = provider == "openai" ? "gpt-4o-mini" : "gemini-2.5-flash"
        apiUrl = try c.decodeIfPresent(String.self, forKey: .apiUrl) ?? defaultUrl
        apiKey = try c.decodeIfPresent(String.self, forKey: .apiKey) ?? ""
        model = try c.decodeIfPresent(String.self, forKey: .model) ?? defaultModel
    }
}

struct AppSettings: Codable, Equatable {
    var expiryWarningMinutes: Int
    var expiryWarningDays: Int
    var ambientAnim: Bool
    var themeMode: String // "auto" | "light" | "dark"
    var accentColor: String
    var customBg: String
    var customBgCleared: Bool // 与 Web store.js state.settings.customBgCleared 对齐
    var recipeCategories: [String]
    var inventoryCategories: [String]
    var prepCategories: [String]
    var ingredientSnippets: [String]
    var stepSnippets: [String]
    var hiddenBrandRecipeIds: [String]?
    var hiddenBrandSopIds: [String]?
    var hiddenInventoryIds: [String]?
    var printer: PrinterSettings
    var ai: AISettings

    init(
        expiryWarningMinutes: Int = 60,
        expiryWarningDays: Int = 2,
        ambientAnim: Bool = true,
        themeMode: String = "auto",
        accentColor: String = "",
        customBg: String = "",
        customBgCleared: Bool = false,
        recipeCategories: [String] = ShopState.defaultRecipeCategories,
        inventoryCategories: [String] = ShopState.defaultInventoryCategories,
        prepCategories: [String] = ShopState.defaultPrepCategories,
        ingredientSnippets: [String] = ShopState.defaultIngredientSnippets,
        stepSnippets: [String] = ShopState.defaultStepSnippets,
        hiddenBrandRecipeIds: [String]? = nil,
        hiddenBrandSopIds: [String]? = nil,
        hiddenInventoryIds: [String]? = nil,
        printer: PrinterSettings = PrinterSettings(),
        ai: AISettings = AISettings()
    ) {
        self.expiryWarningMinutes = expiryWarningMinutes
        self.expiryWarningDays = expiryWarningDays
        self.ambientAnim = ambientAnim
        self.themeMode = themeMode
        self.accentColor = accentColor
        self.customBg = customBg
        self.customBgCleared = customBgCleared
        self.recipeCategories = recipeCategories
        self.inventoryCategories = inventoryCategories
        self.prepCategories = prepCategories
        self.ingredientSnippets = ingredientSnippets
        self.stepSnippets = stepSnippets
        self.hiddenBrandRecipeIds = hiddenBrandRecipeIds
        self.hiddenBrandSopIds = hiddenBrandSopIds
        self.hiddenInventoryIds = hiddenInventoryIds
        self.printer = printer
        self.ai = ai
    }

    enum CodingKeys: String, CodingKey {
        case expiryWarningMinutes, expiryWarningDays, ambientAnim, themeMode, accentColor
        case customBg, customBgCleared, recipeCategories, inventoryCategories, prepCategories
        case ingredientSnippets, stepSnippets, hiddenBrandRecipeIds, hiddenBrandSopIds, hiddenInventoryIds, printer, ai
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let legacyDays = try c.decodeIfPresent(Int.self, forKey: .expiryWarningDays) ?? 2
        expiryWarningDays = legacyDays
        // 旧版 Web 档位 180/360 映射到统一档位 240/480，避免 Picker 无匹配项
        let rawWarnMinutes = try c.decodeIfPresent(Int.self, forKey: .expiryWarningMinutes) ?? 60
        expiryWarningMinutes = rawWarnMinutes == 180 ? 240 : (rawWarnMinutes == 360 ? 480 : rawWarnMinutes)
        ambientAnim = try c.decodeIfPresent(Bool.self, forKey: .ambientAnim) ?? true
        themeMode = try c.decodeIfPresent(String.self, forKey: .themeMode) ?? "auto"
        accentColor = try c.decodeIfPresent(String.self, forKey: .accentColor) ?? ""
        customBg = try c.decodeIfPresent(String.self, forKey: .customBg) ?? ""
        customBgCleared = try c.decodeIfPresent(Bool.self, forKey: .customBgCleared) ?? false
        recipeCategories = try c.decodeIfPresent([String].self, forKey: .recipeCategories) ?? ShopState.defaultRecipeCategories
        inventoryCategories = try c.decodeIfPresent([String].self, forKey: .inventoryCategories) ?? ShopState.defaultInventoryCategories
        prepCategories = try c.decodeIfPresent([String].self, forKey: .prepCategories) ?? ShopState.defaultPrepCategories
        ingredientSnippets = try c.decodeIfPresent([String].self, forKey: .ingredientSnippets) ?? ShopState.defaultIngredientSnippets
        stepSnippets = try c.decodeIfPresent([String].self, forKey: .stepSnippets) ?? ShopState.defaultStepSnippets
        hiddenBrandRecipeIds = try c.decodeIfPresent([String].self, forKey: .hiddenBrandRecipeIds)
        hiddenBrandSopIds = try c.decodeIfPresent([String].self, forKey: .hiddenBrandSopIds)
        hiddenInventoryIds = try c.decodeIfPresent([String].self, forKey: .hiddenInventoryIds)
        printer = try c.decodeIfPresent(PrinterSettings.self, forKey: .printer) ?? PrinterSettings()
        ai = try c.decodeIfPresent(AISettings.self, forKey: .ai) ?? AISettings()
    }
}

// MARK: - 门店完整状态

// MARK: - 仓库盘点记录

struct StocktakeDiffItem: Identifiable, Codable, Equatable {
    var id: String { "\(name)|\(unit)" }
    var name: String
    var category: String
    var unit: String
    var bookQty: Double
    var actualQty: Double
    var diffQty: Double

    var formattedDiff: String {
        let sign = diffQty > 0 ? "+" : ""
        return "\(sign)\(InventoryItem.formatNumber(diffQty))"
    }
}

struct StocktakeRecord: Identifiable, Codable, Equatable {
    var id: String
    var savedAt: String
    var scopeLabel: String
    var total: Int
    var counted: Int
    var diffCount: Int
    var gainCount: Int
    var lossCount: Int
    var diffs: [StocktakeDiffItem]

    init(
        id: String = "st_\(UUID().uuidString.prefix(8))",
        savedAt: String = DateHelper.formatDateTime(Date()),
        scopeLabel: String,
        total: Int,
        counted: Int,
        diffCount: Int,
        gainCount: Int,
        lossCount: Int,
        diffs: [StocktakeDiffItem]
    ) {
        self.id = id
        self.savedAt = savedAt
        self.scopeLabel = scopeLabel
        self.total = total
        self.counted = counted
        self.diffCount = diffCount
        self.gainCount = gainCount
        self.lossCount = lossCount
        self.diffs = diffs
    }

    var reportText: String {
        var lines = [
            "仓库盘点报告（\(savedAt)）",
            "范围：\(scopeLabel)",
            "已核对：\(counted)/\(total) 项 · 有差异：\(diffCount) 项（盘盈 \(gainCount) / 盘亏 \(lossCount)）"
        ]
        if !diffs.isEmpty {
            lines.append("")
            lines.append("差异明细：")
            for d in diffs {
                lines.append("• \(d.name)：账面 \(InventoryItem.formatNumber(d.bookQty))\(d.unit) → 实盘 \(InventoryItem.formatNumber(d.actualQty))\(d.unit)（\(d.formattedDiff)）")
            }
        } else if counted > 0 {
            lines.append("")
            lines.append("所有已核对原料均账实相符。")
        }
        return lines.joined(separator: "\n")
    }
}

struct MaterialCatalogItem: Identifiable, Codable, Equatable {
    var id: String
    var name: String
    var category: String
    var unit: String
    var spec: String
    var shelfLife: String
    var minQty: Double
    var note: String

    init(
        id: String = "mc_\(UUID().uuidString.prefix(8))",
        name: String,
        category: String = "小料",
        unit: String = "个",
        spec: String = "",
        shelfLife: String = "",
        minQty: Double = 0,
        note: String = ""
    ) {
        self.id = id
        self.name = name
        self.category = category
        self.unit = unit
        self.spec = spec
        self.shelfLife = shelfLife
        self.minQty = minQty
        self.note = note
    }

    enum CodingKeys: String, CodingKey {
        case id, name, category, unit, spec, shelfLife, minQty, note
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? "mc_\(UUID().uuidString.prefix(8))"
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        category = try c.decodeIfPresent(String.self, forKey: .category) ?? "小料"
        unit = try c.decodeIfPresent(String.self, forKey: .unit) ?? "个"
        spec = try c.decodeIfPresent(String.self, forKey: .spec) ?? ""
        shelfLife = try c.decodeIfPresent(String.self, forKey: .shelfLife) ?? ""
        minQty = try c.decodeIfPresent(Double.self, forKey: .minQty) ?? 0
        note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
    }
}

struct ShopState: Codable, Equatable {
    var recipes: [Recipe]
    var inventory: [InventoryItem]
    var batches: [ExpiryBatch]
    var sopDocs: [SopDoc]
    var materialCatalog: [MaterialCatalogItem]?
    var stocktakeLogs: [StocktakeRecord]?
    var account: AccountInfo
    var settings: AppSettings

    static let storageKey = "teaspace_manager_v1"
    static let bgStorageKey = "teaspace_manager_bg_v1"
    /// 旧版存储键（茶铺管家时期），仅用于一次性数据迁移
    static let legacyStorageKeys = ["milktea_manager_v1"]
    /// 旧版背景图存储键（茶铺管家时期），仅用于一次性数据迁移
    static let legacyBgStorageKeys = ["milktea_manager_bg_v1"]
    static let appVersion = "3.26.8"
    static let appBuildDate = "2026-12-30"
    static let cupSizePresets = ["中杯", "大杯", "霸王杯"]
    static let storageOptions = ["冷藏", "常温", "常温保温", "冷冻", "阴凉干燥"]

    static let defaultRecipeCategories = ["奶茶系列", "鲜奶系列", "果茶系列", "纯茶奶盖", "季节限定"]
    static let defaultInventoryCategories = ["乳制品", "茶叶", "小料", "果酱", "包材", "糖浆"]
    static let defaultPrepCategories = ["茶汤与奶底", "小料与奶盖", "备料制作表", "现炸小食与小串", "注意事项与糖机"]
    static let defaultIngredientSnippets = ["冰沙版：", "去冰版：", "常温版：", "热饮版："]
    static let defaultStepSnippets = ["冰饮：", "去冰：", "常温：", "热饮：", "注："]

    static var defaultState: ShopState {
        ShopState(
            recipes: [],
            inventory: [],
            batches: [],
            sopDocs: [],
            materialCatalog: [],
            stocktakeLogs: [],
            account: AccountInfo(),
            settings: AppSettings()
        )
    }

    enum CodingKeys: String, CodingKey {
        case recipes, inventory, batches, sopDocs, materialCatalog, stocktakeLogs, account, settings
    }

    init(
        recipes: [Recipe],
        inventory: [InventoryItem],
        batches: [ExpiryBatch],
        sopDocs: [SopDoc],
        materialCatalog: [MaterialCatalogItem]? = nil,
        stocktakeLogs: [StocktakeRecord]? = nil,
        account: AccountInfo,
        settings: AppSettings
    ) {
        self.recipes = recipes
        self.inventory = inventory
        self.batches = batches
        self.sopDocs = sopDocs
        self.materialCatalog = materialCatalog
        self.stocktakeLogs = stocktakeLogs
        self.account = account
        self.settings = settings
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        recipes = try c.decodeIfPresent([Recipe].self, forKey: .recipes) ?? []
        inventory = try c.decodeIfPresent([InventoryItem].self, forKey: .inventory) ?? []
        batches = try c.decodeIfPresent([ExpiryBatch].self, forKey: .batches) ?? []
        sopDocs = try c.decodeIfPresent([SopDoc].self, forKey: .sopDocs) ?? []
        materialCatalog = try c.decodeIfPresent([MaterialCatalogItem].self, forKey: .materialCatalog)
        stocktakeLogs = try c.decodeIfPresent([StocktakeRecord].self, forKey: .stocktakeLogs)
        account = try c.decodeIfPresent(AccountInfo.self, forKey: .account) ?? AccountInfo()
        settings = try c.decodeIfPresent(AppSettings.self, forKey: .settings) ?? AppSettings()
    }
}

// MARK: - 日期与效期计算工具

enum DateHelper {
    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    private static let dateTimeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f
    }()

    private static let dateTimeSecFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f
    }()

    static func offsetDate(_ days: Int) -> String {
        let start = Calendar.current.startOfDay(for: Date())
        let target = Calendar.current.date(byAdding: .day, value: days, to: start) ?? Date()
        return dateFormatter.string(from: target)
    }

    static func formatDateTime(_ date: Date) -> String {
        dateTimeFormatter.string(from: date)
    }

    static func daysLeft(from dateStr: String) -> Int? {
        let part = String(dateStr.trimmingCharacters(in: .whitespaces).prefix(10))
        guard let target = dateFormatter.date(from: part) else { return nil }
        let today = Calendar.current.startOfDay(for: Date())
        let comps = Calendar.current.dateComponents([.day], from: today, to: Calendar.current.startOfDay(for: target))
        return comps.day
    }

    static func parseExpiryTarget(_ batch: ExpiryBatch) -> Date? {
        let raw = batch.expiryDate.trimmingCharacters(in: .whitespaces)
        guard !raw.isEmpty else { return nil }
        let datePart = String(raw.prefix(10))
        if batch.expiryMode == ExpiryMode.closing.rawValue {
            return dateTimeSecFormatter.date(from: "\(datePart) 23:59:59")
        }
        let normalized = raw.replacingOccurrences(of: "T", with: " ")
        if normalized.count >= 19, let dt = dateTimeSecFormatter.date(from: String(normalized.prefix(19))) {
            return dt
        }
        if normalized.count >= 16, let dt = dateTimeFormatter.date(from: String(normalized.prefix(16))) {
            return dt
        }
        return dateTimeSecFormatter.date(from: "\(datePart) 23:59:59")
    }

    static func computeExpiry(mode: ExpiryMode, value: Int, unit: ShelfLifeUnit) -> (expiryDate: String, display: String, mode: String, value: Int?, unit: String?) {
        if mode == .closing {
            let today = offsetDate(0)
            return (today, "当天打烊（\(today)）", ExpiryMode.closing.rawValue, nil, nil)
        }
        let safeVal = max(1, value)
        let now = Date()
        switch unit {
        case .minute:
            let target = Calendar.current.date(byAdding: .minute, value: safeVal, to: now) ?? now
            let s = formatDateTime(target)
            return (s, s, ExpiryMode.duration.rawValue, safeVal, unit.rawValue)
        case .hour:
            let target = Calendar.current.date(byAdding: .hour, value: safeVal, to: now) ?? now
            let s = formatDateTime(target)
            return (s, s, ExpiryMode.duration.rawValue, safeVal, unit.rawValue)
        case .day:
            let target = Calendar.current.date(byAdding: .day, value: safeVal, to: now) ?? now
            let s = formatDateTime(target)
            return (s, s, ExpiryMode.duration.rawValue, safeVal, unit.rawValue)
        }
    }

    static func formatWarnThreshold(_ minutes: Int) -> String {
        let mins = max(1, minutes)
        if mins < 60 { return "\(mins) 分钟" }
        let hrs = mins / 60
        let rem = mins % 60
        return rem > 0 ? "\(hrs) 小时 \(rem) 分钟" : "\(hrs) 小时"
    }

    static func expiryInfo(for batch: ExpiryBatch, warnMinutes: Int) -> ExpiryInfo {
        let safeWarnMin = max(1, warnMinutes)
        let warnSeconds = TimeInterval(safeWarnMin * 60)
        let raw = batch.expiryDate.trimmingCharacters(in: .whitespaces)
        let isClosing = batch.expiryMode == ExpiryMode.closing.rawValue
        let hasTime = raw.count >= 16 && (raw.contains(":") )

        guard let target = parseExpiryTarget(batch) else {
            return ExpiryInfo(
                msLeft: nil,
                daysLeft: nil,
                status: .invalid,
                badgeText: "日期异常",
                displayExpiry: raw.isEmpty ? "未设置" : raw,
                labelExpiry: raw.isEmpty ? "未设置" : raw
            )
        }

        let secLeft = target.timeIntervalSinceNow
        let dLeft = daysLeft(from: raw)
        let datePart = String(raw.prefix(10))
        let displayExpiry = isClosing ? "当天打烊（\(datePart)）" : raw
        let labelExpiry = isClosing ? "当天打烊(\(datePart))" : raw

        if secLeft < 0 {
            let absMin = max(1, Int(floor(abs(secLeft) / 60.0)))
            var text = "已过期 \(max(1, abs(dLeft ?? 0))) 天"
            if hasTime && absMin < 60 {
                text = "已过期 \(absMin) 分钟"
            } else if hasTime && absMin < 1440 {
                text = "已过期 \(absMin / 60) 小时"
            } else if dLeft == 0 {
                text = isClosing ? "已打烊过期" : "已过期"
            }
            return ExpiryInfo(msLeft: secLeft * 1000, daysLeft: dLeft, status: .expired, badgeText: text, displayExpiry: displayExpiry, labelExpiry: labelExpiry)
        }

        let minsLeft = max(1, Int(ceil(secLeft / 60.0)))
        let isSoon = secLeft <= warnSeconds
        let status: ExpiryStatus = isSoon ? .soon : .ok

        if isClosing && dLeft == 0 {
            let text = (isSoon && minsLeft < 60) ? "打烊剩 \(minsLeft) 分钟" : "当天打烊"
            return ExpiryInfo(msLeft: secLeft * 1000, daysLeft: dLeft, status: status, badgeText: text, displayExpiry: displayExpiry, labelExpiry: labelExpiry)
        }

        if hasTime {
            if minsLeft < 60 {
                return ExpiryInfo(msLeft: secLeft * 1000, daysLeft: dLeft, status: status, badgeText: "剩 \(minsLeft) 分钟", displayExpiry: displayExpiry, labelExpiry: labelExpiry)
            }
            if minsLeft < 1440 {
                let hrs = minsLeft / 60
                let rem = minsLeft % 60
                let text = rem > 0 ? "剩 \(hrs) 小时 \(rem) 分" : "剩 \(hrs) 小时"
                return ExpiryInfo(msLeft: secLeft * 1000, daysLeft: dLeft, status: status, badgeText: text, displayExpiry: displayExpiry, labelExpiry: labelExpiry)
            }
        }

        if dLeft == 0 {
            return ExpiryInfo(msLeft: secLeft * 1000, daysLeft: dLeft, status: status, badgeText: "今天到期", displayExpiry: displayExpiry, labelExpiry: labelExpiry)
        }
        return ExpiryInfo(msLeft: secLeft * 1000, daysLeft: dLeft, status: status, badgeText: "剩 \(dLeft ?? 0) 天", displayExpiry: displayExpiry, labelExpiry: labelExpiry)
    }
}

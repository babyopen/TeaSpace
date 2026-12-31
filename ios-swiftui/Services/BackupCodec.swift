import Foundation

/// 备份 JSON 编解码、格式校验与安全清洗纯函数服务（不依赖 ShopStore / UIKit）
enum BackupCodec {

    static let maxImportBytes = 15 * 1024 * 1024
    static let defaultFeieApiUrl = "https://api.feieyun.cn/Api/Open/"

    enum ParseError: Error, Equatable {
        case tooLarge
        case invalidFormat
    }

    enum ParsedPayload {
        case partial(modules: Set<String>, rootDict: [String: Any], settingsDict: [String: Any])
        case full(ShopState)
    }

    /// 导出状态为格式化 JSON 字符串（默认剥离打印机 UKEY，始终剥离 AI API Key）
    static func encode(
        state: ShopState,
        includePrinterSecret: Bool = false,
        includeCustomBg: Bool = true,
        bgFileSentinel: String,
        bgData: Data?
    ) -> String? {
        var exportState = state
        if !includePrinterSecret {
            exportState.settings.printer.ukey = ""
        }
        exportState.settings.ai.apiKey = ""
        if !includeCustomBg {
            exportState.settings.customBg = ""
        } else if exportState.settings.customBg == bgFileSentinel,
                  let bgData {
            exportState.settings.customBg = "data:image/jpeg;base64,\(bgData.base64EncodedString())"
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(exportState) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// 解析备份 JSON，自动识别分模块备份（含 `_backupModules`）与旧版全量备份
    static func parse(
        _ data: Data,
        maxBytes: Int = maxImportBytes,
        decoder: JSONDecoder = JSONDecoder()
    ) -> Result<ParsedPayload, ParseError> {
        guard data.count <= maxBytes else {
            return .failure(.tooLarge)
        }
        guard let rootDict = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return .failure(.invalidFormat)
        }
        let rawModules = (rootDict["_backupModules"] as? [String])?
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        if let rawModules, !rawModules.isEmpty {
            let settingsDict = (rootDict["settings"] as? [String: Any]) ?? [:]
            return .success(.partial(modules: Set(rawModules), rootDict: rootDict, settingsDict: settingsDict))
        }
        guard let incoming = try? decoder.decode(ShopState.self, from: data) else {
            return .failure(.invalidFormat)
        }
        return .success(.full(incoming))
    }

    /// 从 JSONSerialization 对象安全解码为指定 Decodable 类型
    static func decodeValue<T: Decodable>(
        _ obj: Any?,
        as type: T.Type,
        decoder: JSONDecoder = JSONDecoder()
    ) -> T? {
        guard let obj, !(obj is NSNull),
              JSONSerialization.isValidJSONObject(obj) else { return nil }
        guard let sub = try? JSONSerialization.data(withJSONObject: obj) else { return nil }
        return try? decoder.decode(T.self, from: sub)
    }

    /// 安全清洗打印机 API 地址：非空时仅允许有效的 https:// 地址
    static func sanitizePrinterApiUrl(_ rawUrl: String) -> String {
        let trimmed = rawUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return rawUrl }
        guard let parsedUrl = URL(string: trimmed),
              parsedUrl.scheme?.lowercased() == "https",
              !(parsedUrl.host ?? "").isEmpty else {
            return defaultFeieApiUrl
        }
        return rawUrl
    }

    /// 安全清洗自定义背景图：仅允许合法 data:image/ 前缀
    static func sanitizeCustomBg(_ rawBg: String) -> String {
        let trimmed = rawBg.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty && !trimmed.hasPrefix("data:image/") {
            return ""
        }
        return trimmed
    }

    enum CustomBgRestoreAction: Equatable {
        case setImage(String)
        case clear
        case keep
    }

    /// 覆盖恢复背景图口径：字段明确为空或 null 才清除，缺少字段或非法非图片字符串则保留原背景
    static func customBgRestoreAction(in settingsDict: [String: Any]) -> CustomBgRestoreAction {
        guard settingsDict.keys.contains("customBg") else { return .keep }
        guard let raw = settingsDict["customBg"], !(raw is NSNull) else { return .clear }
        guard let str = raw as? String else { return .keep }
        let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return .clear }
        return trimmed.hasPrefix("data:image/") ? .setImage(trimmed) : .keep
    }

    /// 从全量备份原始 JSON 中判断背景图恢复策略
    static func customBgRestoreAction(inFullBackup data: Data) -> CustomBgRestoreAction {
        guard let rootDict = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let settingsDict = rootDict["settings"] as? [String: Any] else {
            return .keep
        }
        return customBgRestoreAction(in: settingsDict)
    }
}

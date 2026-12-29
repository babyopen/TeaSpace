import Foundation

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
                let absolute = URL(string: trimmedHref)
                // 校验绝对 href 必须与 baseURL 同源（同 host+port），防止恶意服务端返回外站链接泄露凭证
                if let abs = absolute, abs.host == baseURL.host && abs.port == baseURL.port {
                    resolvedURL = abs
                } else {
                    resolvedURL = nil
                }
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

    static func isPrivateOrLocalHost(_ host: String) -> Bool {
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
                // 仅接受成功(2xx/207)或已存在(409)，其余状态码视为创建失败，避免误报"ok"
                if !(200...299).contains(code) && code != 207 && code != 409 {
                    return (false, "创建云端目录失败（HTTP \(code)）", nil)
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
        } else if exportState.settings.customBg == Self.bgFileSentinel {
            if let fileData = Self.readBgData(storeId: activeStoreId), !fileData.isEmpty {
                exportState.settings.customBg = "data:image/jpeg;base64,\(fileData.base64EncodedString())"
            } else {
                exportState.settings.customBg = ""
            }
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

    func downloadWebDAVBackup(url: URL, username: String, password: String, expectedHost: String? = nil) async -> (ok: Bool, message: String, data: Data?) {
        // 下载前校验目标 host，防止凭证被发到非 WebDAV 服务器
        if let expectedHost = expectedHost, let host = url.host, host.lowercased() != expectedHost.lowercased() {
            return (false, "下载地址与 WebDAV 服务器不一致，已阻止", nil)
        }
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


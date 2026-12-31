import Foundation

/// iOS SwiftUI 原生版更新管理：纯逻辑（版本比较、IPA 精确筛选、错误分类）
/// 与 GitHub Releases 拉取分离，便于单元测试。
///
/// 通道隔离原则：本服务只认 SwiftUI 原生版产物
/// `TeaSpace-vX.Y.Z-bN-unsigned.ipa`，且文件名中的 X.Y.Z 必须与
/// Release tag 的版本一致；Legacy Capacitor 产物
/// （`TeaSpace-Legacy-vX.Y.Z-bN-unsigned.ipa`）永远不会被选中，
/// 找不到合格资产时返回缺失状态，绝不回退到其他 .ipa。
enum AppUpdateService {

    // MARK: - 语义版本

    struct SemanticVersion: Equatable, Comparable, CustomStringConvertible {
        let major: Int
        let minor: Int
        let patch: Int

        var description: String { "\(major).\(minor).\(patch)" }

        /// 解析 `vX.Y.Z` / `X.Y.Z`（严格三段非负整数，允许 v 前缀）。
        /// 形如 `3.27`、`3.27.0-beta`、`v3.x.0` 一律返回 nil，避免误判。
        static func parse(_ raw: String) -> SemanticVersion? {
            var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if text.hasPrefix("v") || text.hasPrefix("V") {
                text.removeFirst()
            }
            let parts = text.split(separator: ".", omittingEmptySubsequences: false)
            guard parts.count == 3 else { return nil }
            var numbers: [Int] = []
            for part in parts {
                guard !part.isEmpty,
                      part.allSatisfy({ $0.isNumber }),
                      let value = Int(part) else { return nil }
                numbers.append(value)
            }
            return SemanticVersion(major: numbers[0], minor: numbers[1], patch: numbers[2])
        }

        static func < (lhs: SemanticVersion, rhs: SemanticVersion) -> Bool {
            if lhs.major != rhs.major { return lhs.major < rhs.major }
            if lhs.minor != rhs.minor { return lhs.minor < rhs.minor }
            return lhs.patch < rhs.patch
        }
    }

    /// semver + build 联合比较：先比版本，版本相同再比 build。
    /// 低版本即使 build 更大也不算更新；build 未知（资产缺失）时
    /// 仅凭版本判断，同版本不宣称有更新。
    static func isNewer(remoteVersion: SemanticVersion,
                        remoteBuild: Int?,
                        than currentVersion: SemanticVersion,
                        currentBuild: Int) -> Bool {
        if remoteVersion != currentVersion {
            return remoteVersion > currentVersion
        }
        guard let remoteBuild else { return false }
        return remoteBuild > currentBuild
    }

    // MARK: - GitHub Release 模型

    struct GitHubRelease: Decodable {
        struct Asset: Decodable, Equatable {
            let name: String
            let browserDownloadURL: String?

            enum CodingKeys: String, CodingKey {
                case name
                case browserDownloadURL = "browser_download_url"
            }

            init(name: String, browserDownloadURL: String?) {
                self.name = name
                self.browserDownloadURL = browserDownloadURL
            }
        }

        let tagName: String
        let name: String?
        let body: String?
        let htmlURL: String?
        let publishedAt: String?
        let createdAt: String?
        let draft: Bool?
        let prerelease: Bool?
        let assets: [Asset]?

        enum CodingKeys: String, CodingKey {
            case tagName = "tag_name"
            case name
            case body
            case htmlURL = "html_url"
            case publishedAt = "published_at"
            case createdAt = "created_at"
            case draft
            case prerelease
            case assets
        }

        init(tagName: String,
             name: String? = nil,
             body: String? = nil,
             htmlURL: String? = nil,
             publishedAt: String? = nil,
             createdAt: String? = nil,
             draft: Bool? = nil,
             prerelease: Bool? = nil,
             assets: [Asset]? = nil) {
            self.tagName = tagName
            self.name = name
            self.body = body
            self.htmlURL = htmlURL
            self.publishedAt = publishedAt
            self.createdAt = createdAt
            self.draft = draft
            self.prerelease = prerelease
            self.assets = assets
        }

        /// 发布时间：优先 published_at，回退 created_at（ISO 8601）。
        var releaseDate: Date? {
            Self.parseISO8601(publishedAt) ?? Self.parseISO8601(createdAt)
        }

        private static func parseISO8601(_ raw: String?) -> Date? {
            guard let raw, !raw.isEmpty else { return nil }
            let withFraction = ISO8601DateFormatter()
            withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = withFraction.date(from: raw) { return date }
            let plain = ISO8601DateFormatter()
            plain.formatOptions = [.withInternetDateTime]
            return plain.date(from: raw)
        }
    }

    // MARK: - 原生 IPA 精确筛选

    struct NativeIPAAsset: Equatable {
        let name: String
        let version: SemanticVersion
        let build: Int
        let downloadURL: URL
    }

    /// 唯一合格的 SwiftUI 原生 IPA 文件名形态（锚定全名、大小写敏感）。
    /// `TeaSpace-Legacy-*`、缺 build、后缀多余字符等全部不匹配。
    private static let nativeIPANamePattern =
        #"^TeaSpace-v(\d+)\.(\d+)\.(\d+)-b(\d+)-unsigned\.ipa$"#

    /// 解析单个文件名；合格时返回 (版本, build)，否则 nil。
    /// 额外要求文件名与规范重构结果完全一致，拒绝 `v03.27.0`、`b007`
    /// 这类非规范写法，避免与 tag 表面一致、实际对不上的资产混入。
    static func parseNativeIPAName(_ name: String) -> (version: SemanticVersion, build: Int)? {
        guard let regex = try? NSRegularExpression(pattern: nativeIPANamePattern) else {
            return nil
        }
        let range = NSRange(name.startIndex..<name.endIndex, in: name)
        guard let match = regex.firstMatch(in: name, range: range),
              match.numberOfRanges == 5 else { return nil }

        var numbers: [Int] = []
        for index in 1...4 {
            guard let partRange = Range(match.range(at: index), in: name),
                  let value = Int(name[partRange]) else { return nil }
            numbers.append(value)
        }
        let version = SemanticVersion(major: numbers[0], minor: numbers[1], patch: numbers[2])
        let build = numbers[3]
        guard build > 0 else { return nil }
        guard name == "TeaSpace-v\(version)-b\(build)-unsigned.ipa" else { return nil }
        return (version, build)
    }

    /// 从 Release 资产中精确筛选 SwiftUI 原生 IPA：
    /// 文件名形态合格、版本与 tag 一致、下载地址为 https；
    /// 多个候选时取 build 最大者；无候选返回 nil（资产缺失，
    /// 调用方必须明确提示且不得提供其他文件下载）。
    static func selectNativeIPA(from assets: [GitHubRelease.Asset],
                                tagVersion: SemanticVersion) -> NativeIPAAsset? {
        var best: NativeIPAAsset?
        for asset in assets {
            guard let parsed = parseNativeIPAName(asset.name),
                  parsed.version == tagVersion,
                  let rawURL = asset.browserDownloadURL,
                  let url = URL(string: rawURL),
                  url.scheme?.lowercased() == "https",
                  let host = url.host, !host.isEmpty else { continue }
            let candidate = NativeIPAAsset(name: asset.name,
                                           version: parsed.version,
                                           build: parsed.build,
                                           downloadURL: url)
            if let current = best {
                if candidate.build > current.build {
                    best = candidate
                }
            } else {
                best = candidate
            }
        }
        return best
    }

    // MARK: - 评估结果

    struct ReleaseEvaluation {
        let tagName: String
        let remoteVersion: SemanticVersion
        /// 仅来自合格原生 IPA 文件名；资产缺失时为 nil（未知），
        /// 不再像旧实现那样从任意 .ipa 里混算 build。
        let remoteBuild: Int?
        let releaseName: String?
        let changelog: String
        let releaseURL: URL?
        let releaseDate: Date?
        let ipa: NativeIPAAsset?
        let isUpdateAvailable: Bool
        let isPrerelease: Bool

        var isAssetMissing: Bool { ipa == nil }
    }

    static func evaluate(release: GitHubRelease,
                         currentVersion: SemanticVersion,
                         currentBuild: Int) throws -> ReleaseEvaluation {
        guard let remoteVersion = SemanticVersion.parse(release.tagName) else {
            throw AppUpdateError.invalidReleaseTag(release.tagName)
        }
        let ipa = selectNativeIPA(from: release.assets ?? [], tagVersion: remoteVersion)
        let releaseURL = release.htmlURL.flatMap { raw -> URL? in
            guard let url = URL(string: raw),
                  url.scheme?.lowercased() == "https" else { return nil }
            return url
        }
        return ReleaseEvaluation(
            tagName: release.tagName,
            remoteVersion: remoteVersion,
            remoteBuild: ipa?.build,
            releaseName: release.name,
            changelog: (release.body ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
            releaseURL: releaseURL,
            releaseDate: release.releaseDate,
            ipa: ipa,
            isUpdateAvailable: isNewer(remoteVersion: remoteVersion,
                                       remoteBuild: ipa?.build,
                                       than: currentVersion,
                                       currentBuild: currentBuild),
            isPrerelease: release.prerelease ?? false
        )
    }

    // MARK: - 错误分类

    enum AppUpdateError: Error, Equatable, LocalizedError {
        case invalidUpdateSource
        case invalidReleaseTag(String)
        case invalidResponse
        case rateLimited(resetDate: Date?)
        case releaseNotFound
        case httpStatus(Int)
        case network(String)

        var errorDescription: String? {
            switch self {
            case .invalidUpdateSource:
                return "更新地址无效：必须是有效的 https:// 地址，请检查「高级：自定义更新源」配置。"
            case .invalidReleaseTag(let tag):
                return "最新 Release 的标签「\(tag)」不是 vX.Y.Z 形式，无法判断版本，已停止提供下载。"
            case .invalidResponse:
                return "更新信息解析失败：GitHub 返回的数据格式异常，请稍后再试。"
            case .rateLimited(let resetDate):
                if let resetDate {
                    let time = resetDate.formatted(date: .omitted, time: .shortened)
                    return "GitHub API 请求过于频繁，已被限流（HTTP 403/429）。预计 \(time) 后恢复，请稍后再检查。"
                }
                return "GitHub API 请求过于频繁，已被限流（HTTP 403/429），请稍后再检查。"
            case .releaseNotFound:
                return "未找到最新 Release（HTTP 404）：仓库地址可能不正确，或尚未发布正式版本。"
            case .httpStatus(let code) where (500...599).contains(code):
                return "GitHub 服务暂时异常（HTTP \(code)），请稍后再检查。"
            case .httpStatus(let code):
                return "检查更新失败（HTTP \(code)），请稍后再试；若持续出现，请核对更新源地址。"
            case .network(let message):
                return message
            }
        }
    }

    /// HTTP 状态分类（纯函数）：区分 404、403 限流、429、5xx 与其他状态。
    /// GitHub 限流的 403 以 `x-ratelimit-remaining: 0` 或响应体含
    /// "rate limit" 为据；普通 403 不误报为限流。
    static func httpError(statusCode: Int,
                          headers: [String: String],
                          body: String?) -> AppUpdateError {
        func header(_ key: String) -> String? {
            for (name, value) in headers where name.lowercased() == key {
                return value
            }
            return nil
        }
        func resetDate() -> Date? {
            guard let raw = header("x-ratelimit-reset"),
                  let epoch = TimeInterval(raw) else { return nil }
            return Date(timeIntervalSince1970: epoch)
        }

        switch statusCode {
        case 404:
            return .releaseNotFound
        case 429:
            return .rateLimited(resetDate: resetDate())
        case 403:
            let remaining = header("x-ratelimit-remaining")?
                .trimmingCharacters(in: .whitespaces)
            let bodyHintsLimit = (body ?? "").lowercased().contains("rate limit")
            if remaining == "0" || bodyHintsLimit {
                return .rateLimited(resetDate: resetDate())
            }
            return .httpStatus(403)
        default:
            return .httpStatus(statusCode)
        }
    }

    /// URLError 友好文案（纯函数）。
    static func networkErrorMessage(for error: URLError) -> String {
        switch error.code {
        case .notConnectedToInternet:
            return "当前无网络连接，无法检查更新。请连接网络后重试。"
        case .timedOut:
            return "连接 GitHub 超时，无法检查更新。请检查网络后重试。"
        case .cannotFindHost, .dnsLookupFailed:
            return "无法解析 GitHub 地址，可能是网络或 DNS 异常，请稍后再试。"
        case .cannotConnectToHost, .networkConnectionLost:
            return "无法连接 GitHub，网络可能已中断，请稍后再试。"
        case .secureConnectionFailed, .serverCertificateUntrusted:
            return "与 GitHub 的安全连接失败，已停止检查更新。请检查系统时间与网络环境后重试。"
        default:
            return "无法连接更新服务：\(error.localizedDescription)"
        }
    }

    // MARK: - 拉取最新 Release

    static func fetchLatestRelease(from url: URL,
                                   session: URLSession = .shared) async throws -> GitHubRelease {
        guard url.scheme?.lowercased() == "https", let host = url.host, !host.isEmpty else {
            throw AppUpdateError.invalidUpdateSource
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch let error as URLError {
            throw AppUpdateError.network(networkErrorMessage(for: error))
        }

        guard let http = response as? HTTPURLResponse else {
            throw AppUpdateError.invalidResponse
        }
        guard (200...299).contains(http.statusCode) else {
            var headers: [String: String] = [:]
            for (key, value) in http.allHeaderFields {
                if let key = key as? String, let value = value as? String {
                    headers[key] = value
                }
            }
            let body = String(data: data, encoding: .utf8)
            throw httpError(statusCode: http.statusCode, headers: headers, body: body)
        }

        do {
            return try JSONDecoder().decode(GitHubRelease.self, from: data)
        } catch {
            throw AppUpdateError.invalidResponse
        }
    }
}

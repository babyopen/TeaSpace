import XCTest
@testable import TeaSpace

final class TeaSpaceCoreTests: XCTestCase {

    func testOffsetDateAndDaysLeftMatch() {
        let today = DateHelper.offsetDate(0)
        let plus3 = DateHelper.offsetDate(3)
        let minus2 = DateHelper.offsetDate(-2)

        XCTAssertEqual(today.count, 10)
        XCTAssertEqual(DateHelper.daysLeft(from: today), 0)
        XCTAssertEqual(DateHelper.daysLeft(from: plus3), 3)
        XCTAssertEqual(DateHelper.daysLeft(from: minus2), -2)
    }

    func testFormatWarnThreshold() {
        XCTAssertEqual(DateHelper.formatWarnThreshold(15), "15 分钟")
        XCTAssertEqual(DateHelper.formatWarnThreshold(60), "1 小时")
        XCTAssertEqual(DateHelper.formatWarnThreshold(90), "1 小时 30 分钟")
        XCTAssertEqual(DateHelper.formatWarnThreshold(120), "2 小时")
    }

    func testExpiryInfoClassifications() {
        let expiredBatch = ExpiryBatch(name: "过期测试", expiryDate: DateHelper.offsetDate(-1))
        XCTAssertEqual(DateHelper.expiryInfo(for: expiredBatch, warnMinutes: 60).status, .expired)

        let okBatch = ExpiryBatch(name: "正常测试", expiryDate: DateHelper.offsetDate(10))
        XCTAssertEqual(DateHelper.expiryInfo(for: okBatch, warnMinutes: 60).status, .ok)

        let soonDate = DateHelper.formatDateTime(Date().addingTimeInterval(25 * 60))
        let soonBatch = ExpiryBatch(name: "临期测试", expiryDate: soonDate)
        XCTAssertEqual(DateHelper.expiryInfo(for: soonBatch, warnMinutes: 60).status, .soon)

        let invalidBatch = ExpiryBatch(name: "异常测试", expiryDate: "not-a-date")
        XCTAssertEqual(DateHelper.expiryInfo(for: invalidBatch, warnMinutes: 60).status, .invalid)
    }

    func testShopStateRoundTripsCrossPlatformContractFields() throws {
        var state = ShopState.defaultState
        state.recipes = [
            Recipe(
                id: "r_contract",
                name: "契约测试饮品",
                category: "奶茶系列",
                size: "中杯",
                favorite: true,
                isNew: true,
                newUntil: "2027-01-10",
                ingredients: "牛奶 200ml",
                steps: "摇匀",
                variants: [CupVariant(size: "中杯", ingredients: "牛奶 200ml", steps: "摇匀")],
                version: 3
            )
        ]
        state.settings.customBgCleared = true
        state.settings.printer = PrinterSettings(enabled: true, region: "intl", sn: "921500001")
        state.settings.ai = AISettings(enabled: true, replyMode: "cloud", provider: "gemini")

        let data = try JSONEncoder().encode(state)
        let decoded = try JSONDecoder().decode(ShopState.self, from: data)

        XCTAssertEqual(decoded.recipes.first?.isNew, true)
        XCTAssertEqual(decoded.recipes.first?.newUntil, "2027-01-10")
        XCTAssertEqual(decoded.recipes.first?.version, 3)
        XCTAssertEqual(decoded.settings.customBgCleared, true)
        XCTAssertEqual(decoded.settings.printer.region, "intl")
        XCTAssertEqual(decoded.settings.ai.replyMode, "cloud")
    }

    func testLegacyBackupDecodesSafelyWithDefaults() throws {
        let json = """
        {
          "recipes": [{ "id": "r_old", "name": "旧版配方" }],
          "inventory": [{ "id": "i_old", "name": "旧版原料", "qty": 1.5, "unit": "盒", "minQty": 2 }],
          "batches": []
        }
        """
        let data = try XCTUnwrap(json.data(using: .utf8))
        let decoded = try JSONDecoder().decode(ShopState.self, from: data)

        XCTAssertEqual(decoded.recipes.first?.name, "旧版配方")
        XCTAssertEqual(decoded.recipes.first?.currentVersion, 1)
        XCTAssertEqual(decoded.inventory.first?.qty, 1.5)
        XCTAssertEqual(decoded.settings.customBgCleared, false)
        XCTAssertEqual(decoded.settings.ai.replyMode, "auto")
        XCTAssertEqual(decoded.settings.printer.regionValue, "cn")
    }

    // MARK: - CategoryService

    func testCategoryMergeDeduplicatesAndPreservesOrder() {
        let merged = CategoryService.mergeCategories(
            configured: [" 奶茶系列 ", "", "果茶系列", "奶茶系列"],
            used: ["果茶系列", "  限定季 ", "   ", "咖啡系列"]
        )
        XCTAssertEqual(merged, ["奶茶系列", "果茶系列", "限定季", "咖啡系列"])
    }

    func testCategoryAddHandlesEmptyAndDuplicate() {
        XCTAssertEqual(CategoryService.add("   ", to: ["奶茶"]), .empty)
        XCTAssertEqual(CategoryService.add(" 奶茶 ", to: ["奶茶"]), .duplicate("奶茶"))
        XCTAssertEqual(CategoryService.add(" 果茶 ", to: ["奶茶"]), .added(["奶茶", "果茶"], name: "果茶"))
    }

    func testCategoryRenameAndDeleteEdgeCases() {
        XCTAssertEqual(
            CategoryService.rename(from: "奶茶", to: "鲜奶茶", in: ["奶茶", "果茶"]),
            .renamed(["鲜奶茶", "果茶"], oldName: "奶茶", newName: "鲜奶茶")
        )
        XCTAssertEqual(CategoryService.rename(from: "奶茶", to: "果茶", in: ["奶茶", "果茶"]), .duplicate("果茶"))
        XCTAssertEqual(CategoryService.rename(from: "奶茶", to: "奶茶", in: ["奶茶", "果茶"]), .unchanged)
        XCTAssertEqual(CategoryService.rename(from: "不存在", to: "新类", in: ["奶茶", "果茶"]), .notFound)

        XCTAssertEqual(CategoryService.delete("奶茶", from: ["奶茶"]), .lastCategory)
        XCTAssertEqual(
            CategoryService.delete("奶茶", from: ["奶茶", "果茶", "冰沙"]),
            .deleted(["果茶", "冰沙"], target: "奶茶", fallback: "果茶")
        )
    }

    func testCategoryMoveReordersCorrectly() {
        let moved = CategoryService.move(from: IndexSet(integer: 0), to: 3, in: ["奶茶", "果茶", "冰沙"])
        XCTAssertEqual(moved, ["果茶", "冰沙", "奶茶"])
    }

    // MARK: - BackupCodec

    func testBackupCodecStripsSecretsOnExport() throws {
        var state = ShopState.defaultState
        state.settings.printer.ukey = "printer-secret"
        state.settings.ai.apiKey = "ai-secret"
        state.settings.customBg = "__store_bg__"

        let exported = try XCTUnwrap(
            BackupCodec.encode(
                state: state,
                includePrinterSecret: false,
                includeCustomBg: true,
                bgFileSentinel: "__store_bg__",
                bgData: Data("fake".utf8)
            )
        )
        let data = try XCTUnwrap(exported.data(using: .utf8))
        guard case .full(let decoded) = try BackupCodec.parse(data).get() else {
            return XCTFail("Expected full backup payload")
        }
        XCTAssertEqual(decoded.settings.printer.ukey, "")
        XCTAssertEqual(decoded.settings.ai.apiKey, "")
        XCTAssertTrue(decoded.settings.customBg.hasPrefix("data:image/jpeg;base64,"))
    }

    func testBackupCodecDetectsPartialModulesAndSanitizesInputs() throws {
        let partialJSON = """
        {
          "_backupModules": [" recipes ", "batches"],
          "recipes": [{ "id": "r1", "name": "模块测试饮品" }],
          "settings": { "recipeCategories": ["果茶"] }
        }
        """
        let data = try XCTUnwrap(partialJSON.data(using: .utf8))
        guard case let .partial(modules, rootDict, settingsDict) = try BackupCodec.parse(data).get() else {
            return XCTFail("Expected partial backup payload")
        }
        XCTAssertEqual(modules, Set(["recipes", "batches"]))
        let recipes = BackupCodec.decodeValue(rootDict["recipes"], as: [Recipe].self)
        XCTAssertEqual(recipes?.first?.name, "模块测试饮品")
        XCTAssertEqual(settingsDict["recipeCategories"] as? [String], ["果茶"])

        let insecureUrl = ["http", "://localhost/api"].joined()
        XCTAssertEqual(
            BackupCodec.sanitizePrinterApiUrl(insecureUrl),
            BackupCodec.defaultFeieApiUrl
        )
        XCTAssertEqual(
            BackupCodec.sanitizePrinterApiUrl(BackupCodec.defaultFeieApiUrl),
            BackupCodec.defaultFeieApiUrl
        )
        XCTAssertEqual(BackupCodec.sanitizeCustomBg("not-a-data-uri"), "")
        XCTAssertEqual(BackupCodec.sanitizeCustomBg("data:image/png;base64,abc"), "data:image/png;base64,abc")
    }

    func testBackupCodecRejectsOversizedAndInvalidData() {
        let invalid = Data("not-json".utf8)
        if case .failure(.invalidFormat) = BackupCodec.parse(invalid) {
            // ok
        } else {
            XCTFail("Expected invalidFormat")
        }
        let oversized = Data(repeating: 0x41, count: 64)
        if case .failure(.tooLarge) = BackupCodec.parse(oversized, maxBytes: 16) {
            // ok
        } else {
            XCTFail("Expected tooLarge")
        }
    }

    // MARK: - AppUpdateService（SwiftUI 原生更新）

    private typealias SemanticVersion = AppUpdateService.SemanticVersion
    private typealias ReleaseAsset = AppUpdateService.GitHubRelease.Asset

    /// url 传空字符串（默认）时拼官方下载地址；传 nil 表示资产无下载地址。
    private func asset(_ name: String,
                       url: String? = "") -> ReleaseAsset {
        ReleaseAsset(
            name: name,
            browserDownloadURL: url == ""
                ? "https://github.com/babyopen/TeaSpace/releases/download/v3.27.0/\(name)"
                : url
        )
    }

    func testSemanticVersionParsing() {
        XCTAssertEqual(SemanticVersion.parse("v3.27.0"),
                       SemanticVersion(major: 3, minor: 27, patch: 0))
        XCTAssertEqual(SemanticVersion.parse("3.27.0"),
                       SemanticVersion(major: 3, minor: 27, patch: 0))
        XCTAssertNil(SemanticVersion.parse("3.27"))
        XCTAssertNil(SemanticVersion.parse("v3.27.0-beta"))
        XCTAssertNil(SemanticVersion.parse("v3.x.0"))
        XCTAssertNil(SemanticVersion.parse(""))
        XCTAssertNil(SemanticVersion.parse("latest"))
    }

    func testVersionAndBuildComparison() throws {
        let current = try XCTUnwrap(SemanticVersion.parse("3.26.8"))
        // 版本更高：即使 build 更小也是更新
        XCTAssertTrue(AppUpdateService.isNewer(
            remoteVersion: try XCTUnwrap(SemanticVersion.parse("3.27.0")),
            remoteBuild: 1, than: current, currentBuild: 99))
        // 同版本 build 更高才是更新
        XCTAssertTrue(AppUpdateService.isNewer(
            remoteVersion: current, remoteBuild: 2,
            than: current, currentBuild: 1))
        XCTAssertFalse(AppUpdateService.isNewer(
            remoteVersion: current, remoteBuild: 1,
            than: current, currentBuild: 1))
        XCTAssertFalse(AppUpdateService.isNewer(
            remoteVersion: current, remoteBuild: 1,
            than: current, currentBuild: 2))
        // 版本更低：build 再大也不是更新
        XCTAssertFalse(AppUpdateService.isNewer(
            remoteVersion: try XCTUnwrap(SemanticVersion.parse("3.26.7")),
            remoteBuild: 999, than: current, currentBuild: 1))
        // build 未知（资产缺失）：同版本不宣称有更新，高版本仍算有新版
        XCTAssertFalse(AppUpdateService.isNewer(
            remoteVersion: current, remoteBuild: nil,
            than: current, currentBuild: 1))
        XCTAssertTrue(AppUpdateService.isNewer(
            remoteVersion: try XCTUnwrap(SemanticVersion.parse("3.27.0")),
            remoteBuild: nil, than: current, currentBuild: 1))
    }

    func testNativeIPASelectionExactMatchAndMaxBuild() throws {
        let tag = try XCTUnwrap(SemanticVersion.parse("v3.27.0"))
        let selected = AppUpdateService.selectNativeIPA(from: [
            asset("TeaSpace-v3.27.0-b2-unsigned.ipa"),
            asset("TeaSpace-v3.27.0-b10-unsigned.ipa"),
            asset("TeaSpace-v3.27.0-b3-unsigned.ipa"),
        ], tagVersion: tag)
        XCTAssertEqual(selected?.name, "TeaSpace-v3.27.0-b10-unsigned.ipa")
        XCTAssertEqual(selected?.build, 10)
        XCTAssertEqual(selected?.version, tag)
    }

    func testNativeIPASelectionRejectsLegacyAndMismatchedAssets() throws {
        let tag = try XCTUnwrap(SemanticVersion.parse("v3.27.0"))
        // 只有 Legacy（哪怕 build 更高）也绝不选中
        XCTAssertNil(AppUpdateService.selectNativeIPA(from: [
            asset("TeaSpace-Legacy-v3.27.0-b99-unsigned.ipa"),
        ], tagVersion: tag))
        // 版本与 tag 不一致、形态不规范、非 https 下载地址全部拒绝
        XCTAssertNil(AppUpdateService.selectNativeIPA(from: [
            asset("TeaSpace-v3.26.8-b99-unsigned.ipa"),
            asset("TeaSpace-v3.27.0-unsigned.ipa"),
            asset("TeaSpace-v3.27-b1-unsigned.ipa"),
            asset("TeaSpace-v3.27.0-b1-unsigned.IPA"),
            asset("xTeaSpace-v3.27.0-b1-unsigned.ipa"),
            asset("TeaSpace-v3.27.0-b1-unsigned.ipa.bak"),
            asset("TeaSpace-v03.27.0-b1-unsigned.ipa"),
            asset("TeaSpace-v3.27.0-b0-unsigned.ipa"),
            asset("TeaSpace-v3.27.0-b1-debug.apk"),
            asset("TeaSpace-v3.27.0-b5-unsigned.ipa",
                  url: "http://example.com/TeaSpace-v3.27.0-b5-unsigned.ipa"),
            asset("TeaSpace-v3.27.0-b6-unsigned.ipa", url: nil),
        ], tagVersion: tag))
        // Legacy 混在候选里时只取原生版，不被 Legacy 的高 build 带偏
        let mixed = AppUpdateService.selectNativeIPA(from: [
            asset("TeaSpace-Legacy-v3.27.0-b99-unsigned.ipa"),
            asset("TeaSpace-v3.27.0-b4-unsigned.ipa"),
        ], tagVersion: tag)
        XCTAssertEqual(mixed?.build, 4)
    }

    func testEvaluateReportsAssetMissingWithoutDownload() throws {
        let current = try XCTUnwrap(SemanticVersion.parse("3.26.8"))
        // 有新版本但只有 Legacy 资产：报告有更新、资产缺失、无 IPA 可下
        let release = AppUpdateService.GitHubRelease(
            tagName: "v3.27.0",
            body: "更新日志",
            htmlURL: "https://github.com/babyopen/TeaSpace/releases/tag/v3.27.0",
            publishedAt: "2026-12-31T12:00:00Z",
            assets: [asset("TeaSpace-Legacy-v3.27.0-b9-unsigned.ipa")]
        )
        let evaluation = try AppUpdateService.evaluate(
            release: release, currentVersion: current, currentBuild: 1)
        XCTAssertTrue(evaluation.isUpdateAvailable)
        XCTAssertTrue(evaluation.isAssetMissing)
        XCTAssertNil(evaluation.ipa)
        XCTAssertNil(evaluation.remoteBuild)
        XCTAssertNotNil(evaluation.releaseDate)
        XCTAssertNotNil(evaluation.releaseURL)

        // 无任何资产同样是缺失状态
        let empty = try AppUpdateService.evaluate(
            release: AppUpdateService.GitHubRelease(tagName: "v3.27.0", assets: []),
            currentVersion: current, currentBuild: 1)
        XCTAssertTrue(empty.isAssetMissing)
        XCTAssertNil(empty.ipa)
    }

    func testEvaluateUsesSelectedIPABuildForSameVersionUpdate() throws {
        let current = try XCTUnwrap(SemanticVersion.parse("3.27.0"))
        let release = AppUpdateService.GitHubRelease(
            tagName: "v3.27.0",
            assets: [
                asset("TeaSpace-Legacy-v3.27.0-b99-unsigned.ipa"),
                asset("TeaSpace-v3.27.0-b3-unsigned.ipa"),
            ]
        )
        // build 只来自合格原生 IPA（b3），不被 Legacy 的 b99 混算
        let newer = try AppUpdateService.evaluate(
            release: release, currentVersion: current, currentBuild: 2)
        XCTAssertEqual(newer.remoteBuild, 3)
        XCTAssertTrue(newer.isUpdateAvailable)
        let same = try AppUpdateService.evaluate(
            release: release, currentVersion: current, currentBuild: 3)
        XCTAssertFalse(same.isUpdateAvailable)
    }

    func testEvaluateRejectsInvalidTag() throws {
        let current = try XCTUnwrap(SemanticVersion.parse("3.26.8"))
        XCTAssertThrowsError(try AppUpdateService.evaluate(
            release: AppUpdateService.GitHubRelease(tagName: "nightly"),
            currentVersion: current, currentBuild: 1)) { error in
            XCTAssertEqual(error as? AppUpdateService.AppUpdateError,
                           .invalidReleaseTag("nightly"))
        }
    }

    func testGitHubReleaseDecodingAndChangelogPreserved() throws {
        let json = """
        {
          "tag_name": "v3.27.0",
          "name": "Tea Space 3.27.0",
          "body": "第一行\\n第二行\\n第三行",
          "html_url": "https://github.com/babyopen/TeaSpace/releases/tag/v3.27.0",
          "published_at": "2026-12-31T12:00:00Z",
          "prerelease": false,
          "assets": [
            { "name": "TeaSpace-Legacy-v3.27.0-b9-unsigned.ipa",
              "browser_download_url": "https://example.com/legacy.ipa" },
            { "name": "TeaSpace-v3.27.0-b2-unsigned.ipa",
              "browser_download_url": "https://example.com/native.ipa" }
          ]
        }
        """
        let release = try JSONDecoder().decode(
            AppUpdateService.GitHubRelease.self,
            from: XCTUnwrap(json.data(using: .utf8)))
        let current = try XCTUnwrap(SemanticVersion.parse("3.26.8"))
        let evaluation = try AppUpdateService.evaluate(
            release: release, currentVersion: current, currentBuild: 1)
        XCTAssertEqual(evaluation.changelog, "第一行\n第二行\n第三行")
        XCTAssertEqual(evaluation.ipa?.build, 2)
        XCTAssertNotNil(evaluation.releaseDate)
        XCTAssertFalse(evaluation.isPrerelease)
    }

    func testHTTPErrorClassification() {
        // 403 + 剩余配额 0 = 限流，并带恢复时间
        let limited = AppUpdateService.httpError(
            statusCode: 403,
            headers: ["X-RateLimit-Remaining": "0",
                      "X-RateLimit-Reset": "1767225600"],
            body: #"{"message":"API rate limit exceeded"}"#)
        guard case .rateLimited(let reset) = limited else {
            return XCTFail("Expected rateLimited, got \(limited)")
        }
        XCTAssertEqual(reset, Date(timeIntervalSince1970: 1767225600))
        XCTAssertTrue(limited.errorDescription?.contains("限流") ?? false)

        // 普通 403 不误报限流
        XCTAssertEqual(AppUpdateService.httpError(
            statusCode: 403, headers: [:], body: "Forbidden"),
            .httpStatus(403))
        // 429 一律限流；404 单独提示；5xx 提示服务异常
        guard case .rateLimited = AppUpdateService.httpError(
            statusCode: 429, headers: [:], body: nil) else {
            return XCTFail("Expected rateLimited for 429")
        }
        XCTAssertEqual(AppUpdateService.httpError(
            statusCode: 404, headers: [:], body: nil),
            .releaseNotFound)
        let serverError = AppUpdateService.httpError(
            statusCode: 502, headers: [:], body: nil)
        XCTAssertEqual(serverError, .httpStatus(502))
        XCTAssertTrue(serverError.errorDescription?.contains("502") ?? false)
    }

    func testNetworkErrorMessages() {
        XCTAssertTrue(AppUpdateService.networkErrorMessage(
            for: URLError(.notConnectedToInternet)).contains("无网络"))
        XCTAssertTrue(AppUpdateService.networkErrorMessage(
            for: URLError(.timedOut)).contains("超时"))
    }
}

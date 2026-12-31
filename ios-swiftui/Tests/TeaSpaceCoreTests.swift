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
            BackupCodec.sanitizePrinterApiUrl("not a valid url"),
            BackupCodec.defaultFeieApiUrl
        )
        XCTAssertEqual(
            BackupCodec.sanitizePrinterApiUrl("https://[invalid"),
            BackupCodec.defaultFeieApiUrl
        )
        XCTAssertEqual(
            BackupCodec.sanitizePrinterApiUrl(BackupCodec.defaultFeieApiUrl),
            BackupCodec.defaultFeieApiUrl
        )
        XCTAssertEqual(BackupCodec.sanitizeCustomBg("not-a-data-uri"), "")
        XCTAssertEqual(BackupCodec.sanitizeCustomBg("data:image/png;base64,abc"), "data:image/png;base64,abc")
    }

    func testInventoryItemClampsNegativeAndNonFiniteValues() throws {
        let negativeJSON = """
        { "id": "i_neg", "name": "负数测试", "qty": -5.5, "unit": "盒", "minQty": -2 }
        """
        let negData = try XCTUnwrap(negativeJSON.data(using: .utf8))
        let negItem = try JSONDecoder().decode(InventoryItem.self, from: negData)
        XCTAssertEqual(negItem.qty, 0)
        XCTAssertEqual(negItem.minQty, 0)

        let nonFiniteJSON = """
        { "id": "i_nf", "name": "非有限测试", "qty": "NaN", "unit": "盒", "minQty": "Inf" }
        """
        let nfData = try XCTUnwrap(nonFiniteJSON.data(using: .utf8))
        let decoder = JSONDecoder()
        decoder.nonConformingFloatDecodingStrategy = .convertFromString(
            positiveInfinity: "Inf",
            negativeInfinity: "-Inf",
            nan: "NaN"
        )
        let nfItem = try decoder.decode(InventoryItem.self, from: nfData)
        XCTAssertEqual(nfItem.qty, 0)
        XCTAssertEqual(nfItem.minQty, 0)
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

    func testCustomBgRestoreActionSemantics() {
        XCTAssertEqual(BackupCodec.customBgRestoreAction(in: [:]), .keep)
        XCTAssertEqual(BackupCodec.customBgRestoreAction(in: ["customBg": ""]), .clear)
        XCTAssertEqual(BackupCodec.customBgRestoreAction(in: ["customBg": "   "]), .clear)
        XCTAssertEqual(BackupCodec.customBgRestoreAction(in: ["customBg": NSNull()]), .clear)
        XCTAssertEqual(BackupCodec.customBgRestoreAction(in: ["customBg": "https://example.com/x.png"]), .keep)
        XCTAssertEqual(
            BackupCodec.customBgRestoreAction(in: ["customBg": "data:image/jpeg;base64,abc"]),
            .setImage("data:image/jpeg;base64,abc")
        )

        let missingJson = Data(#"{"settings":{}}"#.utf8)
        let emptyJson = Data(#"{"settings":{"customBg":""}}"#.utf8)
        XCTAssertEqual(BackupCodec.customBgRestoreAction(inFullBackup: missingJson), .keep)
        XCTAssertEqual(BackupCodec.customBgRestoreAction(inFullBackup: emptyJson), .clear)
    }
}

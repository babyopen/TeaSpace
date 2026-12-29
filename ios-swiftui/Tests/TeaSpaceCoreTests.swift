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
}

import Foundation
import XCTest
@testable import WineCellar

final class BottleEntryTests: XCTestCase {
    private let us = Locale(identifier: "en_US")

    private func draft() -> BottleDraft {
        var entry = BottleDraft()
        entry.name = "  Côte du Rhône\n"
        entry.currency = ""
        return entry
    }

    func testNameCannotBeWhitespace() {
        var entry = draft()
        entry.name = " \n\t "
        assertIssue(.missingName, entry)
    }

    func testGiftInformationIsHiddenFromSavedPurchaseWithoutErasingDraft() throws {
        var entry = draft()
        entry.acquisition = .gift
        entry.giver = "  Sam "
        entry.source = "  Beaune  "
        let gift = try BottleEntry.validated(entry, locale: us)
        XCTAssertEqual(gift.giver, "Sam")
        XCTAssertEqual(gift.source, "Beaune")
        XCTAssertEqual(gift.name, "Côte du Rhône")

        for kind in [Acquisition.purchase, .other] {
            entry.acquisition = kind
            let saved = try BottleEntry.validated(entry, locale: us)
            XCTAssertEqual(saved.giver, "")
            XCTAssertEqual(saved.source, "Beaune")
            XCTAssertEqual(entry.giver, "  Sam ")
        }
    }

    func testLocalizedDecimalCommaAndEqualEndpoints() throws {
        var entry = draft()
        entry.currency = " eur "
        entry.priceLow = " 0009,050 "
        entry.priceHigh = "9.05"
        entry.drinkFrom = " 2026"
        entry.drinkThrough = "2026 "
        let saved = try BottleEntry.validated(entry, locale: Locale(identifier: "fr_FR"))
        XCTAssertEqual(saved.priceLow, "9.05")
        XCTAssertEqual(saved.priceHigh, "9.05")
        XCTAssertEqual(saved.currency, "EUR")
        XCTAssertEqual(saved.drinkFrom, "2026")
        XCTAssertEqual(saved.drinkThrough, "2026")
    }

    func testOpenEndedRangesAndZeroAreNotFilledOrDropped() throws {
        var entry = draft()
        entry.currency = "USD"
        entry.priceHigh = "0"
        entry.drinkFrom = "٢٠٣١"
        let saved = try BottleEntry.validated(entry, locale: us)
        XCTAssertEqual(saved.priceLow, "")
        XCTAssertEqual(saved.priceHigh, "0")
        XCTAssertEqual(saved.drinkFrom, "2031")
        XCTAssertEqual(saved.drinkThrough, "")
    }

    func testMalformedPricesAreNotPartiallyParsedOrRounded() {
        var entry = draft()
        entry.currency = "USD"
        for invalid in ["17 USD", "-0.50", "1e3", ".", "10.2.5", "1,000", String(repeating: "9", count: 50)] {
            entry.priceLow = invalid
            assertIssue(.lowerPrice, entry)
        }
        entry.priceLow = ""
        entry.priceHigh = "$20"
        assertIssue(.upperPrice, entry)
    }

    func testRangeInversionIsDetectedNumericallyAndLeavesDraftUnchanged() {
        var entry = draft()
        entry.currency = "usd"
        entry.priceLow = "10"
        entry.priceHigh = " 9.99 "
        assertIssue(.priceOrder, entry)
        XCTAssertEqual(entry.priceHigh, " 9.99 ")
        entry.priceHigh = "100"
        entry.drinkFrom = "2035"
        entry.drinkThrough = "2034"
        assertIssue(.yearOrder, entry)
    }

    func testCurrencyRequiredOnlyForAmountOrNonemptyCurrencyField() throws {
        var entry = draft()
        XCTAssertEqual(try BottleEntry.validated(entry, locale: us).currency, "")
        entry.priceLow = "0"
        assertIssue(.currency, entry)
        entry.currency = "ZZZ"
        assertIssue(.currency, entry)
        entry.priceLow = ""
        assertIssue(.currency, entry)
    }

    func testYearsRejectPartialAndOutOfRangeInput() {
        var entry = draft()
        for invalid in ["25", "0000", "2026?", "20.6", "20311"] {
            entry.drinkFrom = invalid
            assertIssue(.startYear, entry)
        }
        entry.drinkFrom = ""
        entry.drinkThrough = "later"
        assertIssue(.endYear, entry)
    }

    private func assertIssue(_ expected: BottleEntry.Issue, _ entry: BottleDraft,
                             file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try BottleEntry.validated(entry, locale: us), file: file, line: line) {
            XCTAssertEqual($0 as? BottleEntry.Issue, expected, file: file, line: line)
        }
    }
}

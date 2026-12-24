import XCTest
@testable import WineCellar

final class CellarSelectionTests: XCTestCase {
    func testInclusiveWindowAndExplicitAdvice() {
        var draft = BottleDraft()
        draft.drinkFrom = "2024"
        draft.drinkThrough = "2028"
        draft.drinkingNote = "Drikkeklar nå, men kan også lagres"
        let wine = Bottle(draft)
        XCTAssertEqual(DrinkingStatus(wine, year: 2023), .later)
        XCTAssertEqual(DrinkingStatus(wine, year: 2024), .ready)
        XCTAssertEqual(DrinkingStatus(wine, year: 2028), .ready)
        XCTAssertEqual(DrinkingStatus(wine, year: 2029), .past)
        wine.drinkThrough = ""
        XCTAssertEqual(DrinkingStatus(wine, year: 2029), .ready)
        wine.drinkFrom = ""
        XCTAssertEqual(DrinkingStatus(wine, year: 2026), .ready)
        wine.drinkingNote = "Kan drikkes nå, blir bedre ved lagring"
        XCTAssertEqual(DrinkingStatus(wine, year: 2026), .ready)
        wine.drinkingNote = "Not ready to drink"
        XCTAssertEqual(DrinkingStatus(wine, year: 2026), .unknown)
        wine.drinkingNote = ""
        wine.drinkThrough = "2031"
        XCTAssertEqual(DrinkingStatus(wine, year: 2026), .unknown)
        XCTAssertEqual(DrinkingStatus(wine, year: 2032), .past)
    }

    func testCombinedSearchAndFiltersKeepEachPhysicalBottleOnceInOrder() {
        var draft = BottleDraft()
        draft.name = "Cuvée du Clos"
        draft.vintage = "2019"
        draft.producer = "Morel"
        draft.region = "Rhône"
        draft.drinkFrom = "2023"
        let bought = Bottle(draft)
        draft.acquisition = .gift
        draft.giver = "Émilie"
        draft.source = "Paris"
        let gift = Bottle(draft)
        draft.drinkFrom = "2030"
        let later = Bottle(draft)
        let bottles = [bought, later, gift]
        var selection = CellarSelection()
        let all = selection.results(in: bottles, year: 2026)
        XCTAssertEqual(all.ready.map(\.bottles), [[bought, later, gift]])
        XCTAssertEqual(all.readyCount, 2)
        XCTAssertEqual(all.count, 3)
        XCTAssertTrue(all.remaining.isEmpty)
        selection.search = "  cuvee Rhone 2019 MOREL "
        selection.acquisition = .gift
        selection.status = .ready
        let matches = selection.results(in: bottles, year: 2026)
        XCTAssertEqual(matches.ready.map(\.bottles), [[gift]])
        XCTAssertTrue(matches.remaining.isEmpty)
        selection.search = "emilie Paris"
        selection.status = .later
        XCTAssertEqual(selection.results(in: bottles, year: 2026).remaining.map(\.bottles), [[later]])
        selection.acquisition = .purchase
        XCTAssertEqual(selection.results(in: bottles, year: 2026).count, 0)
    }
}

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

    func testRetailReadinessAndEstimatedWindowStayVisibleTogether() throws {
        var draft = BottleDraft()
        draft.name = "BAROLO"
        draft.producer = "PALLADINO"
        draft.vintage = "2021"
        let advice = "Drikkeklar nå, men kan også lagres"
        draft.retailReference = RetailReference(productID: "4934101", name: "Palladino Barolo 2021", vintage: "2021",
                                                volume: "75 cl", priceNOK: "429.00", advice: advice, checkedOn: .now)
        draft.drinkingNote = advice
        let preview = draft.drinkingPlan(year: 2026)
        XCTAssertEqual(preview.status, .ready)
        XCTAssertEqual(preview.window, "2026–2036")
        XCTAssertNotNil(preview.estimate)
        let bottle = Bottle(draft)
        XCTAssertEqual(bottle.listedAdvice, advice)
        XCTAssertEqual(bottle.drinkingPlan(year: 2037).status, .past)
        XCTAssertNil(bottle.drinkingWindow)
        let group = try XCTUnwrap(CellarSelection().results(in: [bottle, Bottle(draft)], year: 2026).ready.first)
        XCTAssertEqual(group.displaySummary, "Ready now · Est. 2026–2036")
        XCTAssertEqual(group.readyCount, 2)
        draft.drinkFrom = "2028"
        draft.drinkThrough = "2032"
        let manual = draft.drinkingPlan(year: 2026)
        XCTAssertEqual(manual.status, .later)
        XCTAssertEqual(manual.window, "2028–2032")
        XCTAssertNil(manual.estimate)
        let mixed = try XCTUnwrap(CellarSelection().results(in: [bottle, Bottle(draft)], year: 2026).ready.first)
        XCTAssertTrue(mixed.hasDifferentWindows)
        XCTAssertEqual(mixed.readyCount, 1)
    }

    func testYearsAcrossBoundariesAndMissingInformation() {
        var draft = BottleDraft()
        draft.name = "Barolo"
        draft.drinkingNote = "Keep for our anniversary"
        XCTAssertNil(draft.drinkingPlan(year: 2026).window)
        XCTAssertEqual(draft.drinkingPlan(year: 2026).status, .unknown)
        draft.vintage = "2021"
        for (year, expected) in [(2025, DrinkingStatus.later), (2026, .ready), (2036, .ready), (2037, .past)] {
            let plan = draft.drinkingPlan(year: year)
            XCTAssertEqual(plan.window, "2026–2036")
            XCTAssertEqual(plan.status, expected)
            XCTAssertEqual(Bottle(draft).drinkingPlan(year: year).summary, plan.summary)
        }
        draft.drinkThrough = "2030"
        XCTAssertEqual(draft.drinkingPlan(year: 2026).window, "By 2030")
        XCTAssertEqual(draft.drinkingPlan(year: 2026).status, .unknown)
        draft.drinkFrom = "2030"
        XCTAssertEqual(draft.drinkingPlan(year: 2030).window, "2030")
        XCTAssertEqual(draft.drinkingPlan(year: 2030).status, .ready)
        draft.drinkThrough = "2028"
        XCTAssertNil(draft.drinkingPlan(year: 2026).window)
        draft.drinkThrough = ""
        XCTAssertEqual(draft.drinkingPlan(year: 2026).window, "From 2030")
        draft.drinkFrom = ""
        draft.name = "Unidentified cuvée"
        draft.drinkingNote = "Drink now"
        XCTAssertNil(draft.drinkingPlan(year: 2026).window)
        XCTAssertEqual(draft.drinkingPlan(year: 2026).status, .ready)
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

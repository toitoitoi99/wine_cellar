import SwiftData
import XCTest
@testable import WineCellar

final class RetailReferenceTests: XCTestCase {
    private let product = RetailProduct(id: "10878701", name: "Dom. Hatzimichalis Assyrtiko Sauvignon Blanc 2024",
                                        vintage: "2024", volume: "75 cl", priceNOK: "319.90",
                                        advice: "Drikkeklar nå, men kan også lagres", drinkFrom: nil, drinkThrough: nil)

    @MainActor func testConfirmedListingFillsOnePriceAndKeepsAdviceWithoutInventingYears() throws {
        let container = try ModelContainer(for: Bottle.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none))
        var draft = BottleDraft()
        draft.name = "My white wine"
        let date = Date(timeIntervalSince1970: 1_780_000_000)
        draft.applyRetailSuggestion(product, checkedOn: date)
        let validated = try BottleEntry.validated(draft)
        let context = ModelContext(container)
        context.insert(Bottle(validated))
        try context.save()
        let reopened = ModelContext(container)
        let saved = try XCTUnwrap(reopened.fetch(FetchDescriptor<Bottle>()).first)
        XCTAssertEqual(saved.priceLow, saved.priceHigh)
        XCTAssertEqual(Decimal(string: saved.priceLow), Decimal(string: "319.90"))
        XCTAssertEqual(saved.currency, "NOK")
        XCTAssertEqual(saved.drinkingNote, product.advice)
        XCTAssertNil(saved.drinkingWindow)
        let listing = try XCTUnwrap(BottleDraft(saved).retailReference)
        XCTAssertEqual(listing.url.absoluteString, "https://www.vinmonopolet.no/p/10878701")
        XCTAssertEqual(listing.checkedOn, date)
        XCTAssertEqual(listing.volume, "75 cl")
        XCTAssertEqual(listing.priceNOK, "319.90")
    }

    func testSuggestionPreservesPersonalNotesAndPartialRanges() {
        var draft = BottleDraft()
        draft.currency = "EUR"
        draft.priceHigh = "45"
        draft.drinkThrough = "2030"
        draft.drinkingNote = "Open for our anniversary"
        let dated = RetailProduct(id: product.id, name: product.name, vintage: product.vintage, volume: product.volume,
                                  priceNOK: product.priceNOK, advice: "Drikk 2026–2032", drinkFrom: "2026", drinkThrough: "2032")
        draft.applyRetailSuggestion(dated)
        XCTAssertEqual(draft.currency, "EUR")
        XCTAssertEqual(draft.priceLow, "")
        XCTAssertEqual(draft.priceHigh, "45")
        XCTAssertEqual(draft.drinkFrom, "")
        XCTAssertEqual(draft.drinkThrough, "2030")
        XCTAssertEqual(draft.drinkingNote, "Open for our anniversary")
        XCTAssertEqual(draft.retailReference?.advice, "Drikk 2026–2032")

        var fresh = BottleDraft()
        fresh.applyRetailSuggestion(dated)
        XCTAssertEqual(fresh.drinkFrom, "2026")
        XCTAssertEqual(fresh.drinkThrough, "2032")
    }
}

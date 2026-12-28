import SwiftData
import XCTest
@testable import WineCellar

final class RetailReferenceTests: XCTestCase {
    @MainActor func testExistingListingSurvivesAnEditWithoutInventingYears() throws {
        let container = try ModelContainer(for: Bottle.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none))
        var draft = BottleDraft()
        draft.name = "My white wine"
        let date = Date(timeIntervalSince1970: 1_780_000_000)
        let product = RetailReference(productID: "10878701", name: "Dom. Hatzimichalis Assyrtiko Sauvignon Blanc 2024",
                                      vintage: "2024", volume: "75 cl", priceNOK: "319.90",
                                      advice: "Drikkeklar nå, men kan også lagres", checkedOn: date)
        draft.retailReference = product
        draft.vintage = "2024"
        draft.priceLow = "319.90"
        draft.priceHigh = "319.90"
        draft.currency = "NOK"
        draft.drinkingNote = product.advice!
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
}

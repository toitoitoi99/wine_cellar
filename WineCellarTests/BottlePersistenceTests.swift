import SwiftData
import XCTest
@testable import WineCellar

final class BottlePersistenceTests: XCTestCase {
    @MainActor func testGiftRoundTripAndConversionToPurchase() throws {
        let container = try ModelContainer(for: Bottle.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none))
        let context = ModelContext(container)
        var gift = BottleDraft()
        gift.name = "Les Terrasses"
        gift.producer = "Domaine des Pins"
        gift.vintage = "2020"
        gift.region = "Rhône"
        gift.recognizedText = "Les Terrasses\n2020"
        gift.labelImage = Data([0xff, 0xd8, 0xff, 0xd9])
        gift.acquisition = .gift
        gift.source = "Birthday dinner"
        gift.giver = "Camille"
        gift.acquiredOn = Date(timeIntervalSince1970: 1_700_000_000)
        gift.currency = "EUR"
        gift.priceLow = "20"
        gift.priceHigh = "35.5"
        gift.drinkFrom = "2026"
        gift.drinkThrough = "2031"
        context.insert(Bottle(gift))
        try context.save()

        let reopened = ModelContext(container)
        let bottle = try XCTUnwrap(reopened.fetch(FetchDescriptor<Bottle>()).first)
        var edit = BottleDraft(bottle)
        XCTAssertEqual(edit.labelImage, gift.labelImage)
        XCTAssertEqual(edit.recognizedText, gift.recognizedText)
        XCTAssertEqual(edit.name, gift.name)
        XCTAssertEqual(edit.producer, gift.producer)
        XCTAssertEqual(edit.vintage, gift.vintage)
        XCTAssertEqual(edit.region, gift.region)
        XCTAssertEqual(edit.giver, gift.giver)
        XCTAssertEqual(edit.source, gift.source)
        XCTAssertEqual(edit.acquiredOn, gift.acquiredOn)
        XCTAssertEqual(edit.acquisition, .gift)
        XCTAssertEqual(bottle.priceRange, "EUR 20–35.5")
        XCTAssertEqual(bottle.drinkingWindow, "2026–2031")

        edit.acquisition = .purchase
        edit.source = "Winery shop"
        edit.priceLow = ""
        edit.drinkThrough = ""
        bottle.apply(edit)
        try reopened.save()
        let finalContext = ModelContext(container)
        let purchased = try XCTUnwrap(finalContext.fetch(FetchDescriptor<Bottle>()).first)
        XCTAssertEqual(purchased.acquisition, .purchase)
        XCTAssertEqual(purchased.source, "Winery shop")
        XCTAssertEqual(purchased.giver, "")
        XCTAssertEqual(purchased.priceRange, "Up to EUR 35.5")
        XCTAssertEqual(purchased.drinkingWindow, "From 2026")
    }
}

import SwiftData
import UIKit
import XCTest
@testable import WineCellar

// Frozen persisted fields from c1088f3, before drinking history and iCloud sync.
// Keep these independent of the current app model so changes exercise migration.
private enum LegacyCellar {
    struct RetailReference: Codable {
        let productID: String
        let name: String
        let vintage: String?
        let volume: String?
        let priceNOK: String?
        let advice: String?
        let checkedOn: Date
    }

    @Model
    final class Bottle {
        var createdAt = Date.now
        var name = ""
        var producer = ""
        var vintage = ""
        var region = ""
        var recognizedText = ""
        @Attribute(.externalStorage) var labelImage: Data?
        var source = ""
        var giver = ""
        var acquisitionValue = "Purchase"
        var acquiredOn = Date.now
        var priceLow = ""
        var priceHigh = ""
        var currency = ""
        var drinkFrom = ""
        var drinkThrough = ""
        var drinkingNote = ""
        var retailReference: RetailReference?

        init() {}
    }
}

final class StoreUpgradeTests: XCTestCase {
    @MainActor func testLegacyGiftSurvivesUpgradeAndRecordingATasting() throws {
        let files = FileManager.default
        let directory = files.temporaryDirectory.appending(path: UUID().uuidString)
        try files.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? files.removeItem(at: directory) }
        let url = directory.appending(path: "default.store")
        let checkedOn = Date(timeIntervalSince1970: 1_720_000_000)
        let tastedOn = Date(timeIntervalSince1970: 1_740_000_000)
        let bounds = CGRect(x: 0, y: 0, width: 120, height: 180)
        let label = UIGraphicsImageRenderer(bounds: bounds).jpegData(withCompressionQuality: 0.9) { context in
            UIColor.purple.setFill()
            context.fill(bounds)
        }

        // Release each container before opening the same file with the next schema.
        try autoreleasepool {
            let store = try ModelContainer(for: LegacyCellar.Bottle.self, configurations: ModelConfiguration(url: url, cloudKitDatabase: .none))
            let context = ModelContext(store)
            let gift = LegacyCellar.Bottle()
            gift.name = "Test Estate"
            gift.vintage = "2018"
            gift.acquisitionValue = "Gift"
            gift.giver = "Alex"
            gift.labelImage = label
            gift.priceLow = "285"
            gift.priceHigh = "320"
            gift.currency = "NOK"
            gift.drinkFrom = "2025"
            gift.drinkThrough = "2030"
            gift.drinkingNote = "Save for a birthday"
            gift.retailReference = .init(productID: "123456", name: "Estate Red", vintage: "2018", volume: "75 cl",
                                         priceNOK: "299.90", advice: "Can be cellared", checkedOn: checkedOn)
            context.insert(gift)
            try context.save()
        }

        func openCellar() throws -> ModelContainer {
            try ModelContainer(for: Bottle.self, configurations: ModelConfiguration(url: url, cloudKitDatabase: .none))
        }

        try autoreleasepool {
            let context = ModelContext(try openCellar())
            let records = try context.fetch(FetchDescriptor<Bottle>())
            XCTAssertEqual(records.count, 1)
            let bottle = try XCTUnwrap(records.first)
            XCTAssertEqual(bottle.name, "Test Estate")
            XCTAssertEqual(bottle.vintage, "2018")
            XCTAssertEqual(bottle.acquisition, .gift)
            XCTAssertEqual(bottle.giver, "Alex")
            XCTAssertEqual(bottle.priceRange, "NOK 285–320")
            XCTAssertEqual(bottle.drinkingWindow, "2025–2030")
            XCTAssertEqual(bottle.drinkingNote, "Save for a birthday")
            XCTAssertEqual(bottle.labelImage, label)
            XCTAssertNil(bottle.drunkOn)
            XCTAssertNil(bottle.rating)
            XCTAssertEqual(bottle.tastingNotes, "")
            XCTAssertEqual(bottle.sharedWith, "")
            bottle.drunkOn = tastedOn
            bottle.rating = 4
            bottle.tastingNotes = "Black cherry"
            bottle.sharedWith = "Sam"
            try context.save()
        }

        let reopened = ModelContext(try openCellar())
        let bottle = try XCTUnwrap(reopened.fetch(FetchDescriptor<Bottle>()).first)
        XCTAssertEqual(bottle.drunkOn, tastedOn)
        XCTAssertEqual(bottle.rating, 4)
        XCTAssertEqual(bottle.tastingNotes, "Black cherry")
        XCTAssertEqual(bottle.sharedWith, "Sam")
        XCTAssertEqual(bottle.labelImage, label)
        let listing = try XCTUnwrap(bottle.retailReference)
        XCTAssertEqual(listing.productID, "123456")
        XCTAssertEqual(listing.priceNOK, "299.90")
        XCTAssertEqual(listing.advice, "Can be cellared")
        XCTAssertEqual(listing.checkedOn, checkedOn)
    }
}

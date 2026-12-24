import SwiftData
import XCTest
@testable import WineCellar

final class BottleBatchTests: XCTestCase {
    @MainActor func testRestockAndDrinkOneFromCaseWithoutChangingOtherBottles() throws {
        let container = try ModelContainer(for: Bottle.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none))
        let context = ModelContext(container)
        var draft = BottleAction.add.draft
        draft.name = "Clos du Lac"
        draft.vintage = "2018"
        draft.producer = "Martin"
        draft.labelImage = Data([1, 2, 3])
        draft.recognizedText = "Clos du Lac 2018"
        draft.acquisition = .gift
        draft.acquiredOn = Date(timeIntervalSince1970: 1_700_000_000)
        draft.giver = "Emma"
        draft.source = "Wedding"
        draft.priceLow = "30"
        draft.drinkFrom = "2024"
        try BottleAction.add.save(draft, quantity: 6, in: context)
        let active = FetchDescriptor<Bottle>(predicate: #Predicate { $0.drunkOn == nil })
        let initial = try context.fetch(active)
        XCTAssertEqual(initial.count, 6)
        let first = try XCTUnwrap(initial.first)
        first.drunkOn = Date(timeIntervalSince1970: 1_730_000_000)
        first.rating = 4
        first.tastingNotes = "Spice"
        try context.save()
        let remaining = try context.fetch(active)
        XCTAssertEqual(remaining.count, 5)
        let restock = BottleAction.restock(first)
        var more = restock.draft
        XCTAssertEqual(more.labelImage, draft.labelImage)
        XCTAssertEqual(more.recognizedText, draft.recognizedText)
        XCTAssertEqual(more.acquisition, .purchase)
        XCTAssertTrue(more.giver.isEmpty && more.source.isEmpty)
        XCTAssertNotEqual(more.acquiredOn, draft.acquiredOn)
        more.source = "Winery"
        more.priceLow = "45"
        try restock.save(more, quantity: 12, in: context)
        let reopened = ModelContext(container)
        let inventory = try reopened.fetch(active)
        let groups = CellarSelection().results(in: inventory, year: 2026)
        XCTAssertEqual(groups.ready.map { $0.bottles.count }, [17])
        XCTAssertEqual(inventory.filter { $0.giver == "Emma" && $0.priceLow == "30" }.count, 5)
        XCTAssertEqual(inventory.filter { $0.source == "Winery" && $0.priceLow == "45" }.count, 12)
        XCTAssertTrue(inventory.allSatisfy { $0.rating == nil && $0.tastingNotes.isEmpty })
        let single = try XCTUnwrap(inventory.first)
        var edit = BottleDraft(single)
        edit.vintage = "2019"
        try BottleAction.edit(single).save(edit, quantity: 1, in: reopened)
        let edited = CellarSelection().results(in: try reopened.fetch(active), year: 2026)
        XCTAssertEqual(edited.ready.map { $0.bottles.count }.sorted(), [1, 16])
        XCTAssertEqual(first.rating, 4)
    }

    func testGroupingNormalizesSpacingAndCaseButKeepsProducersAndVintagesSeparate() {
        var draft = BottleDraft()
        draft.name = "Grand Cru"
        draft.vintage = "2017"
        draft.producer = "Morel"
        let original = Bottle(draft)
        draft.name = "  GRAND  cru "
        draft.producer = "morel"
        let same = Bottle(draft)
        draft.producer = "Martin"
        let another = Bottle(draft)
        draft.vintage = ""
        let undated = Bottle(draft)
        let groups = CellarSelection().results(in: [original, another, same, undated], year: 2026)
        XCTAssertEqual(groups.remaining.map(\.bottles), [[original, same], [another], [undated]])
        XCTAssertEqual(groups.remainingCount, 4)
    }
}

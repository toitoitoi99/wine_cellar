import SwiftData
import XCTest
@testable import WineCellar

final class TastingPersistenceTests: XCTestCase {
    @MainActor func testUndoRestoresOnlySelectedBottleIncludingOriginalLabelAndGift() throws {
        let store = try ModelContainer(for: Bottle.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none))
        let context = ModelContext(store)
        var draft = BottleDraft()
        draft.name = "Barbaresco"
        draft.giver = "Daniel"
        draft.acquisition = .gift
        draft.labelImage = Data([1, 2, 3])
        draft.drinkingNote = "Drink now"
        let consumed = Bottle(draft)
        let other = Bottle(draft)
        context.insert(consumed)
        context.insert(other)
        consumed.drunkOn = Date(timeIntervalSince1970: 1_730_000_000)
        consumed.tastingNotes = "Berries"
        consumed.rating = 4
        consumed.sharedWith = "Emma"
        try context.save()
        let active = FetchDescriptor<Bottle>(predicate: #Predicate { $0.drunkOn == nil })
        XCTAssertEqual(try context.fetch(active), [other])
        consumed.returnToCellar()
        try context.save()
        let reopened = ModelContext(store)
        let bottles = try reopened.fetch(active)
        XCTAssertEqual(bottles.count, 2)
        let restored = try XCTUnwrap(bottles.first { $0.persistentModelID == consumed.persistentModelID })
        XCTAssertNil(restored.rating)
        XCTAssertTrue(restored.sharedWith.isEmpty)
        XCTAssertTrue(restored.tastingNotes.isEmpty)
        XCTAssertEqual(restored.giver, draft.giver)
        XCTAssertEqual(restored.labelImage, draft.labelImage)
        XCTAssertEqual(restored.drinkingNote, draft.drinkingNote)
    }
}

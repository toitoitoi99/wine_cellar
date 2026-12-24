import Foundation
import SwiftData

enum BottleAction {
    case add
    case restock(Bottle)
    case edit(Bottle)

    var addsBottles: Bool {
        if case .edit = self { return false }
        return true
    }

    var title: String {
        switch self {
        case .add: "Add bottle"
        case .restock: "Add more bottles"
        case .edit: "Edit bottle"
        }
    }

    var draft: BottleDraft {
        switch self {
        case .add: return BottleDraft()
        case .edit(let bottle): return BottleDraft(bottle)
        case .restock(let bottle):
            var copy = BottleDraft(bottle)
            copy.acquisition = .purchase
            copy.acquiredOn = .now
            copy.source = ""
            copy.giver = ""
            return copy
        }
    }

    func save(_ draft: BottleDraft, quantity: Int, in context: ModelContext) throws {
        switch self {
        case .edit(let bottle):
            bottle.apply(draft)
        case .add, .restock:
            // One record per physical bottle, but only one store commit for the batch.
            for _ in 0..<quantity { context.insert(Bottle(draft)) }
        }
        do { try context.save() } catch { context.rollback(); throw error }
    }
}

import Foundation
import SwiftData

enum Acquisition: String, CaseIterable, Identifiable {
    case gift = "Gift", purchase = "Purchase", other = "Other"
    var id: Self { self }
}

// Forms edit an isolated value. Cancel never mutates a stored bottle.
struct BottleDraft {
    var name = ""
    var producer = ""
    var vintage = ""
    var region = ""
    var recognizedText = ""
    var labelImage: Data?
    var source = ""
    var giver = ""
    var acquisition = Acquisition.purchase
    var acquiredOn = Date.now
    var priceLow = ""
    var priceHigh = ""
    var currency = Locale.current.currency?.identifier ?? "USD"
    var drinkFrom = ""
    var drinkThrough = ""
    var drinkingNote = ""
    var retailReference: RetailReference?

    init() {}

    init(_ bottle: Bottle) {
        name = bottle.name
        producer = bottle.producer
        vintage = bottle.vintage
        region = bottle.region
        recognizedText = bottle.recognizedText
        labelImage = bottle.labelImage
        source = bottle.source
        giver = bottle.giver
        acquisition = bottle.acquisition
        acquiredOn = bottle.acquiredOn
        priceLow = bottle.priceLow
        priceHigh = bottle.priceHigh
        currency = bottle.currency
        drinkFrom = bottle.drinkFrom
        drinkThrough = bottle.drinkThrough
        drinkingNote = bottle.drinkingNote
        retailReference = bottle.retailReference
    }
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
    private var acquisitionValue = Acquisition.purchase.rawValue
    var acquiredOn = Date.now
    var priceLow = ""
    var priceHigh = ""
    var currency = ""
    var drinkFrom = ""
    var drinkThrough = ""
    var drinkingNote = ""
    var retailReference: RetailReference?

    // A nil date means this physical bottle is still in the cellar.
    var drunkOn: Date?
    var rating: Int?
    var tastingNotes = ""
    var sharedWith = ""

    func returnToCellar() {
        drunkOn = nil
        rating = nil
        tastingNotes = ""
        sharedWith = ""
    }

    var acquisition: Acquisition { Acquisition(rawValue: acquisitionValue) ?? .other }

    init(_ draft: BottleDraft) { apply(draft) }

    func apply(_ draft: BottleDraft) {
        name = draft.name
        producer = draft.producer
        vintage = draft.vintage
        region = draft.region
        recognizedText = draft.recognizedText
        labelImage = draft.labelImage
        source = draft.source
        acquisitionValue = draft.acquisition.rawValue
        giver = draft.acquisition == .gift ? draft.giver : ""
        acquiredOn = draft.acquiredOn
        priceLow = draft.priceLow
        priceHigh = draft.priceHigh
        currency = draft.currency
        drinkFrom = draft.drinkFrom
        drinkThrough = draft.drinkThrough
        drinkingNote = draft.drinkingNote
        retailReference = draft.retailReference
    }

    var drinkingWindow: String? {
        switch (drinkFrom.isEmpty, drinkThrough.isEmpty) {
        case (false, false): drinkFrom == drinkThrough ? drinkFrom : "\(drinkFrom)–\(drinkThrough)"
        case (false, true): "From \(drinkFrom)"
        case (true, false): "By \(drinkThrough)"
        case (true, true): nil
        }
    }

    var priceRange: String? {
        switch (priceLow.isEmpty, priceHigh.isEmpty) {
        case (false, false): priceLow == priceHigh ? "\(currency) \(priceLow)" : "\(currency) \(priceLow)–\(priceHigh)"
        case (false, true): "From \(currency) \(priceLow)"
        case (true, false): "Up to \(currency) \(priceHigh)"
        case (true, true): nil
        }
    }
}

import Foundation

enum DrinkingStatus: String, CaseIterable {
    case ready = "Ready to drink"
    case later = "Drink later"
    case past = "Past window"
    case unknown = "Readiness unknown"

    init(_ bottle: Bottle, year: Int) {
        if let end = Int(bottle.drinkThrough), end < year {
            self = .past
        } else if let start = Int(bottle.drinkFrom) {
            self = start <= year ? .ready : .later
        } else {
            // A last year alone says nothing about when to start. Recognize explicit
            // readiness, not a vintage, a general cellaring note or a negated phrase.
            let note = bottle.drinkingNote.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let lead = note.prefix { !",.;!".contains($0) }
            switch lead {
            case "drikkeklar nå", "drikkeklar", "kan drikkes nå", "vinen er drikkeklar nå",
                 "drink now", "ready to drink now", "ready to drink": self = .ready
            default: self = .unknown
            }
        }
    }
}

struct CellarSelection {
    var search = ""
    var status: DrinkingStatus?
    var acquisition: Acquisition?

    var hasFilters: Bool { status != nil || acquisition != nil }

    struct Results {
        var ready: [Bottle] = []
        var remaining: [Bottle] = []
        var count: Int { ready.count + remaining.count }
    }

    func results(in bottles: [Bottle], year: Int) -> Results {
        let terms = search.split(whereSeparator: \.isWhitespace).map(String.init)
        var matches = Results()
        for bottle in bottles {
            if let acquisition, acquisition != bottle.acquisition { continue }
            if !terms.isEmpty {
                let fields = [bottle.name, bottle.producer, bottle.region, bottle.vintage, bottle.source, bottle.giver]
                guard terms.allSatisfy({ term in fields.contains { $0.localizedStandardContains(term) } }) else { continue }
            }
            let readiness = DrinkingStatus(bottle, year: year)
            if let status, readiness != status { continue }
            if readiness == .ready {
                matches.ready.append(bottle)
            } else {
                matches.remaining.append(bottle)
            }
        }
        return matches
    }
}

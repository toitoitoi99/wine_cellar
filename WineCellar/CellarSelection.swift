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

    struct WineKey: Hashable {
        private let name: String
        private let producer: String
        private let vintage: String

        init(_ bottle: Bottle) {
            func normalize(_ text: String) -> String {
                text.split(whereSeparator: \.isWhitespace).joined(separator: " ").lowercased()
            }
            name = normalize(bottle.name)
            producer = normalize(bottle.producer)
            vintage = normalize(bottle.vintage)
        }
    }

    struct WineGroup: Identifiable {
        let id: WineKey
        var bottles: [Bottle] = []
        var readyCount = 0
    }

    struct Results {
        var ready: [WineGroup] = []
        var remaining: [WineGroup] = []
        var readyCount = 0
        var remainingCount = 0
        var count = 0
    }

    func results(in bottles: [Bottle], year: Int) -> Results {
        let terms = search.split(whereSeparator: \.isWhitespace).map(String.init)
        var indices: [WineKey: Int] = [:]
        var groups: [WineGroup] = []
        for bottle in bottles {
            if let acquisition, acquisition != bottle.acquisition { continue }
            if !terms.isEmpty {
                let fields = [bottle.name, bottle.producer, bottle.region, bottle.vintage, bottle.source, bottle.giver]
                guard terms.allSatisfy({ term in fields.contains { $0.localizedStandardContains(term) } }) else { continue }
            }
            let readiness = DrinkingStatus(bottle, year: year)
            if let status, readiness != status { continue }
            let key = WineKey(bottle)
            let index = indices[key] ?? groups.count
            if index == groups.count {
                indices[key] = index
                groups.append(WineGroup(id: key))
            }
            groups[index].bottles.append(bottle)
            if readiness == .ready { groups[index].readyCount += 1 }
        }

        // A mixed group appears once, with the number actually ready shown separately.
        var matches = Results()
        for group in groups {
            matches.count += group.bottles.count
            if group.readyCount > 0 {
                matches.ready.append(group)
                matches.readyCount += group.readyCount
            } else {
                matches.remaining.append(group)
                matches.remainingCount += group.bottles.count
            }
        }
        return matches
    }
}

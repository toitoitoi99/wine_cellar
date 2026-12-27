import Foundation

enum DrinkingStatus: String, CaseIterable {
    case ready = "Ready to drink"
    case later = "Drink later"
    case past = "Past window"
    case unknown = "Readiness unknown"

    init(_ bottle: Bottle, year: Int) {
        self = bottle.drinkingPlan(year: year).status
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
        var summary: String?
        var hasDifferentWindows = false

        mutating func add(_ bottle: Bottle, plan: DrinkingPlan) {
            if bottles.isEmpty { summary = plan.summary }
            else if !hasDifferentWindows && summary != plan.summary { hasDifferentWindows = true }
            bottles.append(bottle)
            if plan.status == .ready { readyCount += 1 }
        }

        var displaySummary: String? {
            guard hasDifferentWindows else { return summary }
            return readyCount > 0 ? "\(readyCount) ready now · Windows vary" : "Windows vary by bottle"
        }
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
            let plan = bottle.drinkingPlan(year: year)
            if let status, plan.status != status { continue }
            let key = WineKey(bottle)
            let index = indices[key] ?? groups.count
            if index == groups.count {
                indices[key] = index
                groups.append(WineGroup(id: key))
            }
            groups[index].add(bottle, plan: plan)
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

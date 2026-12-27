import Foundation

extension DrinkingEstimate {
    static var currentYear: Int { Calendar(identifier: .gregorian).component(.year, from: .now) }

    // When a cuvée occupies the name field, the grape may only appear on another label line.
    static func local(name: String, producer: String, region: String, vintage: String,
                      label: String, year: Int) -> DrinkingEstimate? {
        if let primary = estimate(name: name, producer: producer, region: region, vintage: vintage, currentYear: year) {
            return primary
        }
        guard !vintage.isEmpty, !label.isEmpty else { return nil }
        let styles = label.split(whereSeparator: \.isNewline).compactMap { line -> DrinkingEstimate? in
            guard line.count <= 32, line.allSatisfy({ $0.isLetter || $0.isWhitespace || $0 == "-" }) else { return nil }
            return estimate(name: String(line), producer: producer, region: "", vintage: vintage, currentYear: year)
        }
        guard let first = styles.first, styles.dropFirst().allSatisfy({ $0 == first }) else { return nil }
        return first
    }
}

/// Stored dates take precedence. A readiness statement answers a different question
/// from the age range, so a note must not hide an otherwise useful estimate.
struct DrinkingPlan {
    let status: DrinkingStatus
    let window: String?
    let estimate: DrinkingEstimate?
    let adviceStatus: DrinkingStatus?

    static func years(from: String, through: String) -> String? {
        switch (from.isEmpty, through.isEmpty) {
        case (false, false): from == through ? from : "\(from)–\(through)"
        case (false, true): "From \(from)"
        case (true, false): "By \(through)"
        case (true, true): nil
        }
    }

    init(from: String, through: String, note: String, estimate: DrinkingEstimate?, year: Int) {
        self.estimate = estimate
        if let estimate {
            window = "\(estimate.from)–\(estimate.through)"
        } else {
            window = Self.years(from: from, through: through)
        }

        if let end = Int(through) ?? estimate?.through, end < year {
            // A saved “ready now” is a snapshot, not a promise that the wine keeps forever.
            status = .past
            adviceStatus = nil
        } else if let start = Int(from) {
            status = start <= year ? .ready : .later
            adviceStatus = nil
        } else {
            let lead = note.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                .prefix { !",.;!\n".contains($0) }
            switch lead {
            case "drikkeklar nå", "drikkeklar", "kan drikkes nå", "vinen er drikkeklar nå",
                 "drink now", "ready to drink now", "ready to drink": adviceStatus = .ready
            case "bør lagres", "ikke drikkeklar ennå", "not ready to drink yet", "hold", "drink later": adviceStatus = .later
            case "not ready to drink", "ikke drikkeklar": adviceStatus = .unknown
            default: adviceStatus = nil
            }
            if let adviceStatus {
                status = adviceStatus
            } else if let estimate {
                status = year < estimate.from ? .later : .ready
            } else {
                // A last year alone does not tell us when to start.
                status = .unknown
            }
        }
    }

    var readiness: String {
        switch status {
        case .ready: "Ready now"
        case .later: "Wait before opening"
        case .past: "Past the suggested window"
        case .unknown: "Readiness unknown"
        }
    }

    var summary: String? {
        guard let window else { return status == .unknown ? nil : readiness }
        return readiness + " · " + (estimate == nil ? window : "Est. " + window)
    }
}

extension BottleDraft {
    var canCheckWindow: Bool {
        let year = vintage.trimmingCharacters(in: .whitespacesAndNewlines)
        return drinkFrom.isEmpty && drinkThrough.isEmpty && year.count == 4 &&
            (1800...DrinkingEstimate.currentYear).contains(Int(year) ?? 0)
    }

    mutating func applyWindow(_ suggestion: WindowSuggestion) {
        guard canCheckWindow, let search = WineSearch(self) else { return }
        switch suggestion {
        case .wine(let window):
            guard VintageWindow.matches(search, name: window.name, producer: window.producer, vintage: window.vintage) else { return }
        case .regional(let guide, let year, _):
            guard year == Int(search.vintage), RegionalGuide.match(self) == guide else { return }
        }
        drinkFrom = String(suggestion.years.start)
        drinkThrough = String(suggestion.years.end)
        let citation = suggestion.citation
        if !drinkingNote.contains(citation) {
            if !drinkingNote.isEmpty { drinkingNote += "\n" }
            drinkingNote += citation
        }
    }

    var listedAdvice: String? {
        guard let advice = retailReference?.advice, drinkingNote == advice else { return nil }
        return advice
    }

    func drinkingPlan(year: Int) -> DrinkingPlan {
        let start = drinkFrom.trimmingCharacters(in: .whitespacesAndNewlines)
        let end = drinkThrough.trimmingCharacters(in: .whitespacesAndNewlines)
        let estimate = start.isEmpty && end.isEmpty
            ? DrinkingEstimate.local(name: name, producer: producer, region: region, vintage: vintage,
                                     label: recognizedText, year: year) : nil
        guard (start.isEmpty || (start.count == 4 && Int(start) != nil)),
              (end.isEmpty || (end.count == 4 && Int(end) != nil)),
              start.isEmpty || end.isEmpty || start <= end else {
            return DrinkingPlan(from: "", through: "", note: "", estimate: nil, year: year)
        }
        return DrinkingPlan(from: start, through: end, note: drinkingNote, estimate: estimate, year: year)
    }
}

extension Bottle {
    var listedAdvice: String? {
        guard let advice = retailReference?.advice, drinkingNote == advice else { return nil }
        return advice
    }

    func drinkingPlan(year: Int) -> DrinkingPlan {
        let estimate = drinkFrom.isEmpty && drinkThrough.isEmpty
            ? DrinkingEstimate.local(name: name, producer: producer, region: region, vintage: vintage,
                                     label: recognizedText, year: year) : nil
        return DrinkingPlan(from: drinkFrom, through: drinkThrough, note: drinkingNote, estimate: estimate, year: year)
    }
}

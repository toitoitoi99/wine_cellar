import Foundation

/// Read dates independently of the wine name: the name parser skips entire lines
/// containing packaging or legal text, even when a vintage precedes that text.
struct LabelVintage {
    private enum Evidence: Int { case inline, standalone, marked }
    private var strength = Evidence.inline
    private var confident = false
    private(set) var candidates: [String] = []
    var year: String? { candidates.count == 1 && confident ? candidates.first : nil }

    init(lines: [LabelSuggestions.Line]) {
        let current = DrinkingEstimate.currentYear
        var heading = ""
        for line in lines {
            for row in line.text.split(whereSeparator: \.isNewline) {
                let text = row.trimmingCharacters(in: .whitespaces)
                guard !text.isEmpty else { continue }
                let previous = heading
                heading = ""
                if text.wholeMatch(of: #/(?i)(?:vintage|mill[ée]sime|annata|årgang|cosecha|vendemmia|jahrgang|harvest|since|est\.?|established|founded|depuis|dal|desde|seit|bottled(?: in)?|medal|lot)\s*:?/#) != nil {
                    heading = text
                    continue
                }
                guard text.contains(where: \.isNumber) else { continue }
                let standalone = text.wholeMatch(of: #/[(\[–—-]?\s*((?:1\s*[89]|2\s*0)\s*\d\s*\d)\s*[)\]–—-]?/#)
                let value = standalone.map { String($0.1.filter(\.isNumber)) } ?? text
                let source = previous.isEmpty || standalone == nil ? value : previous + " " + value
                let marked = source.matches(of: #/(?i)\b(?:vintage|mill[ée]sime|annata|årgang|cosecha|vendemmia|jahrgang|harvest)\s*[:.-]?\s*((?:18|19|20)\d{2})\b(?![/-]\d)/#)
                if !marked.isEmpty {
                    for match in marked {
                        record(String(match.1), as: .marked, confidence: line.confidence, current: current)
                    }
                    continue
                }
                if standalone != nil, previous.isEmpty {
                    record(value, as: .standalone, confidence: line.confidence, current: current)
                    continue
                }
                // Keep a year before fine print, but never use a date from that fine print.
                let prefix = source.prefix(upTo: source.firstMatch(of: #/(?i)©|@|www\.|https?:|\b(?:since|est|established|founded|depuis|dal|desde|seit|fond[ée]e?|bottled|bottling|mis(?:e)? en bouteille|imbottigliato|embotellado|imported|importer|contains|copyright|lot|batch|best before|drink by|drink from|harvested on|medal|awards?|points|concours|po box|tel|barcode|ean|upc)\b/#)?.range.lowerBound ?? source.endIndex)
                guard !prefix.contains(#/\d[.\/-]\d{1,2}[.\/-]\d|\d{4}[\/-]\d/#) else { continue }
                for match in prefix.matches(of: #/\b(?:18|19|20)\d{2}\b/#) {
                    record(String(match.output), as: .inline, confidence: line.confidence, current: current)
                }
            }
        }
    }

    init(text: String) {
        self.init(lines: [.init(text: text, height: 0, confidence: 1)])
    }

    private mutating func record(_ year: String, as evidence: Evidence, confidence: Float, current: Int) {
        guard evidence.rawValue >= strength.rawValue, let number = Int(year), (1800...current).contains(number) else { return }
        if evidence.rawValue > strength.rawValue {
            candidates.removeAll(keepingCapacity: true)
            strength = evidence
            confident = false
        }
        if confidence >= (evidence == .inline ? 0.8 : 0.5) { confident = true }
        if !candidates.contains(year) { candidates.append(year) }
    }
}

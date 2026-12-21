import Foundation

struct LabelSuggestions: Sendable {
    struct Line: Sendable {
        let text: String
        let height: CGFloat
        let confidence: Float
    }

    let name: String?
    let producer: String?
    let vintage: String?
    let region: String?

    init(lines: [Line]) {
        var names = Set<String>(), producers = Set<String>(), years = Set<String>(), regions = Set<String>()
        var titleCandidates: [Line] = []
        let currentYear = Calendar(identifier: .gregorian).component(.year, from: Date())
        for line in lines where line.confidence >= 0.8 {
            let text = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            if let value = Self.value(in: text, prefixes: ["wine name:", "wine:", "nom du vin:"]) {
                names.insert(value)
            } else if let value = Self.value(in: text, prefixes: ["producer:", "winery:", "produced by ", "producteur:"]) {
                producers.insert(value)
            } else if let value = Self.value(in: text, prefixes: ["region:", "région:", "appellation:"]) {
                regions.insert(value)
            } else {
                let year = Self.value(in: text, prefixes: ["vintage:", "vintage ", "millésime:", "millésime "]) ?? text
                if year.count == 4, let number = Int(year), (1800...currentYear).contains(number) {
                    years.insert(year)
                } else if Self.possibleTitle(text) {
                    titleCandidates.append(line)
                }
            }
        }
        producer = Self.unique(producers)
        vintage = Self.unique(years)
        region = Self.unique(regions)
        if names.isEmpty, producer != nil || vintage != nil || region != nil {
            // Only infer an unlabeled name when one plausible title clearly stands out.
            let ranked = titleCandidates.sorted { $0.height > $1.height }
            if let first = ranked.first, ranked.count == 1 || first.height > ranked[1].height * 1.4 {
                name = first.text.trimmingCharacters(in: .whitespacesAndNewlines)
            } else {
                name = nil
            }
        } else {
            name = Self.unique(names)
        }
    }

    @MainActor
    func fillBlanks(in draft: inout BottleDraft) {
        if draft.name.isEmpty, let name { draft.name = name }
        if draft.producer.isEmpty, let producer { draft.producer = producer }
        if draft.vintage.isEmpty, let vintage { draft.vintage = vintage }
        if draft.region.isEmpty, let region { draft.region = region }
    }

    private static func unique(_ values: Set<String>) -> String? {
        values.count == 1 ? values.first : nil
    }

    private static func value(in text: String, prefixes: [String]) -> String? {
        for prefix in prefixes {
            guard let range = text.range(of: prefix, options: [.anchored, .caseInsensitive, .diacriticInsensitive]) else { continue }
            let value = text[range.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
            return value.isEmpty ? nil : value
        }
        return nil
    }

    private static func possibleTitle(_ text: String) -> Bool {
        guard (3...70).contains(text.count), text.contains(where: \.isLetter),
              text.allSatisfy({ $0.isLetter || $0.isWhitespace || "’'-.&".contains($0) }) else { return false }
        let lower = text.lowercased()
        let boilerplate = ["bottled", "contains", "sulfite", "sulphite", "appellation", "product of", "imported",
                           "produced", "mis en bouteille", "denominazione", "red wine", "white wine", "vin rouge", "vin blanc"]
        return !boilerplate.contains(where: lower.contains)
    }
}

import Foundation

/// Positive evidence only. A missing grape or designation is not a contradiction.
struct WineStyle: Equatable {
    let grapes: Set<String>
    private let designation: String?

    private static let variety = #/\b(?:pinot (?:gris|grigio|noir|blanc|bianco|nero|meunier)|cabernet (?:sauvignon|franc)|sauvignon blanc|chenin blanc|gruner veltliner|riesling|gewurztraminer|auxerrois|chardonnay|merlot|syrah|shiraz|malbec|grenache|garnacha|tempranillo|nebbiolo|sangiovese|barbera|zinfandel|primitivo|viognier|assyrtiko|albarino|verdejo|glera)\b/#
    private static let grade = #/\b(?:grande reserve|reserve person(?:n)?elle|gran reserva|reserva|riserva|crianza|grand cru(?: classe)?|premier cru)\b/#

    static func isVariety(_ folded: String) -> Bool { folded.wholeMatch(of: variety) != nil }
    static func isDesignation(_ folded: String) -> Bool { folded.wholeMatch(of: grade) != nil }

    /// Keep the printed spelling of a vineyard or cuvée, not its grape or reserve tier.
    static func shortName(_ title: String, excluding producer: Set<String>) -> String {
        let folded = RetailMatch.words(title).joined(separator: " ")
        let core = folded.replacing(variety, with: " ").replacing(grade, with: " ")
        let words = Set(core.split(separator: " ").map(String.init)).subtracting(producer)
        guard !words.isEmpty else { return "" }
        let parts = title.split(separator: " ")
        func isName(_ part: Substring) -> Bool {
            RetailMatch.words(String(part)).contains(where: words.contains)
        }
        // Keep punctuation inside the name, e.g. “Cuvée + 1 & 2”.
        guard let first = parts.firstIndex(where: isName), let last = parts.lastIndex(where: isName) else { return "" }
        return String(title[parts[first].startIndex..<parts[last].endIndex])
    }

    init(_ title: String) {
        let folded = RetailMatch.words(title).joined(separator: " ")
        grapes = Set(folded.matches(of: Self.variety).map { match in
            switch match.output {
            case "pinot grigio": "pinot gris"
            case "pinot bianco": "pinot blanc"
            case "pinot nero": "pinot noir"
            case "shiraz": "syrah"
            case "garnacha": "grenache"
            case "primitivo": "zinfandel"
            default: String(match.output)
            }
        })
        designation = folded.firstMatch(of: Self.grade).map { String($0.output).replacingOccurrences(of: "personelle", with: "personnelle") }
    }

    func conflicts(with title: String) -> Bool {
        guard !grapes.isEmpty || designation != nil else { return false }
        let other = WineStyle(title)
        if !grapes.isEmpty, !other.grapes.isEmpty, grapes.isDisjoint(with: other.grapes) { return true }
        if let designation, let listed = other.designation, designation != listed {
            // A shorter name may omit a qualifier, e.g. “Reserva” for “Gran Reserva”.
            return !designation.hasSuffix(" " + listed) && !listed.hasSuffix(" " + designation)
        }
        return false
    }
}

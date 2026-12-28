import Foundation

// When correcting an older bottle, distinguish dates copied from a saved
// listing from dates entered by the owner. No web page is fetched or parsed.
extension RetailReference {
    private static func pattern(_ source: String) -> NSRegularExpression {
        try! NSRegularExpression(pattern: source, options: [.caseInsensitive, .anchorsMatchLines])
    }
    private static let year = #"((?:19|20|21)[0-9]{2})"#
    private static let windowPrefix = #"^(?:(?:Anbefalt )?Drikkevindu *:? *|(?:Bør drikkes|Drikk(?:es)?|Drikkeklar|Kan drikkes) +)"#
    private static let window = pattern(windowPrefix + #"(?:fra |mellom )?"# + year + #" *(?:[–—-]|til(?: og med)?|og) *"# + year + #"\.?$"#)
    private static let from = pattern(windowPrefix + "fra " + year + #"\.?$"#)
    private static let through = pattern(windowPrefix + "(?:innen|til og med) " + year + #"\.?$"#)

    private static func fields(_ regex: NSRegularExpression, in s: String) -> [String]? {
        let range = NSRange(s.startIndex..., in: s)
        guard let hit = regex.firstMatch(in: s, range: range) else { return nil }
        let end = NSMaxRange(hit.range)
        guard regex.firstMatch(in: s, options: [.withoutAnchoringBounds], range: NSRange(location: end, length: range.length - end)) == nil else { return nil }
        return (0..<hit.numberOfRanges).compactMap { Range(hit.range(at: $0), in: s).map { String(s[$0]) } }
    }

    var drinkingYears: (String?, String?) {
        guard let advice else { return (nil, nil) }
        if let dates = Self.fields(Self.window, in: advice), dates[1] <= dates[2] {
            return (dates[1], dates[2])
        }
        return (Self.fields(Self.from, in: advice)?[1], Self.fields(Self.through, in: advice)?[1])
    }
}

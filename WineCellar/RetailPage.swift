import Foundation

struct RetailProduct: Sendable {
    let id: String
    let name: String
    let vintage: String?
    let volume: String?
    let priceNOK: String?
    let advice: String?
    let drinkFrom: String?
    let drinkThrough: String?

    var url: URL { URL(string: "https://www.vinmonopolet.no/p/\(id)")! }
}

enum RetailPage {
    static func searchURL(name: String, producer: String, vintage: String) -> URL? {
        // The store may sell another vintage under the same item number.
        let year = vintage.trimmingCharacters(in: .whitespacesAndNewlines)
        let words = name.split(whereSeparator: \.isWhitespace).filter {
            !(year.count == 4 && year.allSatisfy(\.isNumber) && $0 == year)
        }
        let wine = words.joined(separator: " ")
        let maker = producer.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        func tokens(_ s: String) -> [Substring] {
            s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "nb_NO"))
                .split { !$0.isLetter && !$0.isNumber }
        }
        let includesMaker = Set(tokens(maker)).isSubset(of: Set(tokens(wine)))
        let query = [wine, includesMaker ? "" : maker].filter { !$0.isEmpty }.joined(separator: " ")
        guard query.contains(where: { $0.isLetter || $0.isNumber }) else { return nil }
        var url = URLComponents(string: "https://www.vinmonopolet.no/search")!
        url.queryItems = [URLQueryItem(name: "q", value: query)]
        url.percentEncodedQuery = url.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return url.url
    }

    static func productID(_ url: URL) -> String? {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.scheme?.lowercased() == "https", parts.percentEncodedHost?.lowercased() == "www.vinmonopolet.no",
              parts.port == nil, parts.user == nil, parts.password == nil else { return nil }
        let path = parts.percentEncodedPath.components(separatedBy: "/")
        guard path.count >= 3, path[0].isEmpty, path[path.count - 2] == "p",
              path.count == 3 || path[1] == "Land",
              path.dropFirst().allSatisfy({ part in
                  guard let decoded = part.removingPercentEncoding else { return false }
                  return !decoded.isEmpty && decoded != "." && decoded != ".." && !decoded.contains("/") && !decoded.contains("\\")
              }), let id = path.last, id.utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
        return id
    }

    // Regexes operate on rendered text only. Horizontal whitespace is normalized and
    // blank lines removed, but line boundaries distinguish fields from descriptions.
    private static func pattern(_ source: String) -> NSRegularExpression {
        try! NSRegularExpression(pattern: source, options: [.caseInsensitive, .anchorsMatchLines])
    }
    private static let item = pattern(#"^Varenummer *:?\s*([0-9]+)$"#)
    private static let yearField = pattern(#"^Årgang *:?\s*((?:18|19|20)[0-9]{2})$"#)
    private static let amount = #"((?:[0-9]{1,3}(?:[ .][0-9]{3})+|[0-9]+),[0-9]{2})"#
    private static let size = #"([0-9]+(?:[,.][0-9]+)? *(?:cl|ml|l))"#
    private static let unitPrice = #"(?: +[0-9 ,.]+ *kr */ *(?:l|liter))?"#
    private static let offer = pattern("^kr *" + amount + #"\s+"# + size + unitPrice + "$")
    private static let bottleSize = pattern("^" + size + unitPrice + "$")
    private static let guidance = pattern(#"^(?:(?:Vinen (?:er )?)?(?:Drikkeklar\b|Kan drikkes\b)|(?:Anbefalt )?Drikkevindu\b|(?:Bør drikkes|Bør lagres|Ikke egnet for lagring|Drikk(?:es)? (?:fra|mellom|innen|[0-9]{4}))\b)[^\n]*$"#)
    private static let year = #"((?:19|20|21)[0-9]{2})"#
    private static let windowPrefix = #"^(?:(?:Anbefalt )?Drikkevindu *:? *|(?:Bør drikkes|Drikk(?:es)?|Drikkeklar|Kan drikkes) +)"#
    private static let window = pattern(windowPrefix + #"(?:fra |mellom )?"# + year + #" *(?:[–—-]|til(?: og med)?|og) *"# + year + #"\.?$"#)
    private static let from = pattern(windowPrefix + "fra " + year + #"\.?$"#)
    private static let through = pattern(windowPrefix + "(?:innen|til og med) " + year + #"\.?$"#)

    private static func fields(_ regex: NSRegularExpression, in s: String) -> [String]? {
        // An ambiguous price or field is not a suggestion.
        let range = NSRange(s.startIndex..., in: s)
        guard let hit = regex.firstMatch(in: s, range: range) else { return nil }
        let end = NSMaxRange(hit.range)
        guard regex.firstMatch(in: s, options: [.withoutAnchoringBounds], range: NSRange(location: end, length: range.length - end)) == nil else { return nil }
        return (0..<hit.numberOfRanges).compactMap { Range(hit.range(at: $0), in: s).map { String(s[$0]) } }
    }

    static func product(url: URL, title: String, text: String) -> RetailProduct? {
        guard let id = productID(url) else { return nil }
        func clean(_ s: Substring) -> String { s.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
        let name = clean(title[...])
        let lines = text.split(whereSeparator: \.isNewline).map(clean).filter { !$0.isEmpty }
        guard !name.isEmpty, let heading = lines.firstIndex(of: name) else { return nil }
        let body = lines.dropFirst(heading + 1).prefix { $0.caseInsensitiveCompare("Produkter som ligner") != .orderedSame }
        guard let details = body.firstIndex(where: { $0.caseInsensitiveCompare("Varetype") == .orderedSame }) else { return nil }
        let facts = body[details...].joined(separator: "\n")
        guard fields(item, in: facts)?[1] == id else { return nil }

        let summary = body[..<details]
        let header = summary.prefix { line in
            !["Kjøp", "Passer til", "Karakteristikk", "Stil, lagring og råstoff"].contains { $0.caseInsensitiveCompare(line) == .orderedSame }
        }.joined(separator: "\n")
        let priceAndSize = fields(offer, in: header)
        let price = priceAndSize?[1].filter { $0 != " " && $0 != "." }.replacingOccurrences(of: ",", with: ".")
        let volume = priceAndSize?[2] ?? fields(bottleSize, in: header)?[1]
        var advice: String?
        if let storage = summary.firstIndex(where: { $0.caseInsensitiveCompare("Stil, lagring og råstoff") == .orderedSame }) {
            advice = fields(guidance, in: summary.suffix(from: storage + 1).joined(separator: "\n"))?.first
        }
        guard price != nil || advice != nil else { return nil }
        var first: String?, last: String?
        if let advice {
            if let dates = fields(window, in: advice), dates[1] <= dates[2] {
                first = dates[1]; last = dates[2]
            } else {
                first = fields(from, in: advice)?[1]
                last = fields(through, in: advice)?[1]
            }
        }
        return RetailProduct(id: id, name: name, vintage: fields(yearField, in: facts)?[1], volume: volume,
                             priceNOK: price, advice: advice, drinkFrom: first, drinkThrough: last)
    }
}

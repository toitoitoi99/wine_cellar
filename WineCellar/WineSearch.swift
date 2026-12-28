import Foundation

/// Keep the full identity for international matching and the short store query for Vinmonopolet.
struct WineSearch {
    let identity: String
    let base: String
    let vintage: String
    var query: String { vintage.isEmpty ? base : "\(base) \(vintage)" }
    var url: URL { Self.url(for: query) }

    static func url(for query: String) -> URL {
        var url = URLComponents(string: "https://www.vinmonopolet.no/search")!
        url.queryItems = [URLQueryItem(name: "q", value: query)]
        url.percentEncodedQuery = url.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return url.url!
    }

    init?(_ draft: BottleDraft) {
        func clean(_ value: String) -> String {
            let title = value.replacing(#/(?i)\b(?:mise? en bouteille|bottled by|produced and bottled|embotellado por|imbottigliato da|contains sul(?:ph|f)ites|product of|imported by|appellation d[’']origine|denominazione di origine)\b.*/#, with: "")
                .replacing(#/(?i)\b\d+(?:[.,]\d+)?\s*(?:%|(?:ml|cl|l)\b).*/#, with: "")
            return title.split(whereSeparator: \.isWhitespace).filter { word in
                let token = word.trimmingCharacters(in: .punctuationCharacters)
                return !(token.count == 4 && (1800...2100).contains(Int(token) ?? 0))
            }.joined(separator: " ")
        }
        let name = clean(draft.name)
        let producer = clean(draft.producer).replacing(#/(?i)^(?:azienda\s+(?:vinicola|agricola|vitivinicola)|az\.\s*(?:vin|agr)\.)\s+/#, with: "")
        let maker = Set(RetailMatch.words(producer))
        let title = Set(RetailMatch.words(name))
        if maker.isSubset(of: title) {
            identity = name
        } else if title.isSubset(of: maker) {
            identity = producer
        } else {
            // A label can repeat part of the producer: “Domaine Morel” + “Morel Chablis”.
            let rest = name.split(separator: " ").drop { word in
                let tokens = RetailMatch.words(String(word))
                return !tokens.isEmpty && tokens.allSatisfy(maker.contains)
            }
            identity = producer + " " + rest.joined(separator: " ")
        }
        let short = WineStyle.shortName(name, excluding: maker)
        let prefixes: Set<String> = ["de", "du", "des", "la", "le", "the", "di", "del", "della", "da", "dom", "domaine", "chateau", "bodega", "bodegas", "estate", "winery", "tenuta", "azienda", "agricola", "vinicola", "vitivinicola", "vin", "wine", "comune"]
        if !maker.isEmpty && !short.isEmpty && RetailMatch.words(short).allSatisfy(prefixes.contains) {
            base = producer
        } else if !short.isEmpty {
            base = short
        } else {
            base = identity
        }
        guard base.contains(where: \.isLetter) else { return nil }
        let year = draft.vintage.trimmingCharacters(in: .whitespacesAndNewlines)
        vintage = year.count == 4 && (1800...DrinkingEstimate.currentYear).contains(Int(year) ?? 0) ? year : ""
    }
}

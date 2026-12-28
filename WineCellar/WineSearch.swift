import Foundation

/// Build the exact query shown beside the external link, never a transcription or a note.
struct WineSearch {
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
        let short = WineStyle.shortName(name, excluding: maker)
        let prefixes: Set<String> = ["de", "du", "des", "la", "le", "the", "di", "del", "della", "da", "dom", "domaine", "chateau", "bodega", "bodegas", "estate", "winery", "tenuta", "azienda", "agricola", "vinicola", "vitivinicola", "vin", "wine", "comune"]
        if !maker.isEmpty && !short.isEmpty && RetailMatch.words(short).allSatisfy(prefixes.contains) {
            base = producer
        } else if !short.isEmpty {
            base = short
        } else if maker.isEmpty || maker.isSubset(of: RetailMatch.words(name)) {
            base = name
        } else if name.isEmpty || Set(RetailMatch.words(name)).isSubset(of: maker) {
            base = producer
        } else {
            base = producer + " " + name
        }
        guard base.contains(where: \.isLetter) else { return nil }
        let year = draft.vintage.trimmingCharacters(in: .whitespacesAndNewlines)
        vintage = year.count == 4 && (1800...DrinkingEstimate.currentYear).contains(Int(year) ?? 0) ? year : ""
    }
}

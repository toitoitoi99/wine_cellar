import Foundation

/// Only named fields leave the editor. Never use the raw transcription as a query.
struct WineSearch: Equatable, Identifiable {
    var id: URL { url }
    let name: String
    let vintage: String
    let style: WineStyle
    let identity: String
    let terms: [String]
    let barcodeWords: Set<String>
    private let automaticCount: Int
    private var position = 0
    var query: String { terms[position] }

    var url: URL { Self.url(for: query) }

    static func url(for query: String) -> URL {
        var url = URLComponents(string: "https://www.vinmonopolet.no/search")!
        url.queryItems = [URLQueryItem(name: "q", value: query)]
        url.percentEncodedQuery = url.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return url.url!
    }

    /// An explicit correction replaces the scan for this lookup, never the bottle or its vintage.
    init?(query: String, vintage: String, bottleStyle: WineStyle? = nil) {
        let term = query.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !RetailMatch.words(term).isEmpty else { return nil }
        name = term
        self.vintage = vintage
        style = bottleStyle ?? WineStyle(term)
        identity = term
        terms = [term]
        automaticCount = 1
        barcodeWords = []
    }

    init?(_ draft: BottleDraft, barcode: BarcodeProduct? = nil, labelTitle: String? = nil) {
        let year = draft.vintage.trimmingCharacters(in: .whitespacesAndNewlines)
        func clean(_ value: String) -> String {
            let title = value.replacing(#/(?i)\b(?:mise? en bouteille|bottled by|produced and bottled|embotellado por|imbottigliato da|contains sul(?:ph|f)ites|product of|imported by|appellation d[’']origine|denominazione di origine)\b.*/#, with: "")
                .replacing(#/(?i)\b\d+(?:[.,]\d+)?\s*(?:%|(?:ml|cl|l)\b).*/#, with: "")
            return title.split(whereSeparator: \.isWhitespace).filter { word in
                let token = word.trimmingCharacters(in: .punctuationCharacters)
                return !(token.count == 4 && (1800...2100).contains(Int(token) ?? 0))
            }.joined(separator: " ")
        }
        func producerName(_ value: String) -> String {
            let full = clean(value)
            let short = full.replacing(#/(?i)^(?:azienda\s+(?:vinicola|agricola|vitivinicola)|az\.\s*(?:vin|agr)\.)\s+/#, with: "")
            return short.isEmpty ? full : short
        }
        let wine = clean(draft.name), maker = producerName(draft.producer)
        let makerWords = Set(RetailMatch.words(maker))
        var choices: [String] = []
        var seen = Set<[String]>()
        func add(_ value: String) {
            let words = RetailMatch.words(value)
            guard !words.isEmpty, seen.insert(words).inserted else { return }
            choices.append(value)
        }
        func combined(_ maker: String, _ title: String) -> String {
            if title.isEmpty { return maker }
            let house = Set(RetailMatch.words(maker))
            let wine = Set(RetailMatch.words(title))
            if house.isSubset(of: wine) { return title }
            if wine.isSubset(of: house) { return maker }
            // The name often repeats part of the producer, e.g. “Domaine Morel” + “Morel Chablis”.
            let rest = title.split(separator: " ").drop { word in
                let tokens = RetailMatch.words(String(word))
                return !tokens.isEmpty && tokens.allSatisfy(house.contains)
            }
            return ([maker] + rest.map(String.init)).joined(separator: " ")
        }
        // Barcode first: the editable title may still be the catalog's generic grape or style.
        let label = draft.name == barcode?.name ? labelTitle.map(clean) : nil
        let bottleTitle = combined(maker, wine)
        let catalogTitle = barcode.map { combined(producerName($0.producer), clean($0.name)) }
        barcodeWords = Set(RetailMatch.words(catalogTitle ?? ""))
        let preferred: String
        if let label, !label.isEmpty {
            preferred = label
            identity = combined(maker, label)
        } else if let barcode, let catalogTitle, !barcode.producer.isEmpty, !barcode.name.isEmpty,
                  Set(RetailMatch.words(bottleTitle)).isSubset(of: barcodeWords) || barcode.conflicts(name: wine, producer: maker) {
            preferred = clean(barcode.name)
            identity = catalogTitle
        } else {
            preferred = wine
            identity = bottleTitle
        }
        guard !RetailMatch.words(identity).isEmpty else { return nil }
        name = wine.isEmpty ? maker : wine
        vintage = year
        style = WineStyle(label ?? wine)

        // The shop gets the short title, but ranking and exact confirmation retain
        // the full identity. A grape or grade alone needs the producer to be useful.
        let generic: Set<String> = ["de", "du", "des", "la", "le", "the", "di", "del", "della", "da", "dom", "domaine", "chateau", "bodega", "bodegas", "estate", "winery", "tenuta", "azienda", "agricola", "vinicola", "vitivinicola", "vin", "wine", "comune"]
        let short = WineStyle.shortName(preferred, excluding: makerWords)
        let onlyPrefix = !short.isEmpty && RetailMatch.words(short).allSatisfy(generic.contains)
        let base = onlyPrefix && !maker.isEmpty ? maker : (short.isEmpty ? identity : short)
        if year.utf8.count == 4, let number = Int(year), (1800...DrinkingEstimate.currentYear).contains(number) {
            add("\(base) \(year)")
        }
        add(base)
        if !maker.isEmpty && !short.isEmpty && !onlyPrefix { add(combined(maker, short)) }
        automaticCount = choices.count
        add(identity)
        add(bottleTitle)
        if let barcode, let catalogTitle {
            add(catalogTitle)
            add(clean(barcode.name))
        }
        // Extra search choices remain available in the menu.
        func distinctive(_ field: String, excluding: Set<String> = []) -> [Substring] {
            field.split(whereSeparator: \.isWhitespace).filter {
                guard let word = RetailMatch.words(String($0)).first else { return false }
                return word.count >= 3 && !generic.contains(word) && !excluding.contains(word)
            }
        }
        let shortMaker = distinctive(maker).first
        let shortWine = distinctive(wine, excluding: makerWords)
        if let shortMaker, let first = shortWine.first { add("\(shortMaker) \(first)") }
        else if shortWine.count > 2 { add(shortWine.prefix(2).joined(separator: " ")) }
        add(wine)
        add(maker)
        if let last = shortMaker ?? shortWine.first { add(String(last)) }
        terms = choices
    }

    /// A year search can return only other wines, not just zero hits. Retry without
    /// the year once. Further automatic alternatives are for empty pages only.
    func broaderSearch(total: Int?, cards: [WineCard]) -> Self? {
        guard let total, position + 1 < automaticCount else { return nil }
        if total != 0 {
            guard position == 0, query == terms[1] + " " + vintage,
                  !cards.contains(where: \.matchesVintage) else { return nil }
        }
        var next = self
        next.position += 1
        return next
    }
}

struct WineCard: Identifiable {
    let id: String
    let url: URL
    let name: String
    let image: URL?
    let price: String?
    let score: Int
    let matchesVintage: Bool

    static func ranked(_ rows: [[String]], for search: WineSearch) -> [WineCard] {
        var wanted = Set(RetailMatch.words(search.query))
        wanted.remove(search.vintage)
        let details = Set(RetailMatch.words(search.identity)).union(search.barcodeWords).subtracting(wanted)
        var seen = Set<String>()
        return rows.compactMap { row -> WineCard? in
            guard row.count == 4, let url = URL(string: row[0]), let id = RetailPage.productID(url),
                  !row[1].isEmpty, seen.insert(id).inserted else { return nil }
            let words = Set(RetailMatch.words(row[1]))
            let shared = words.intersection(wanted).count
            guard shared > 0 || wanted.contains(id), !search.style.conflicts(with: row[1]) else { return nil }
            let corroborated = words.intersection(details).count
            // Keep identity ahead of year alone, but prefer the requested vintage over
            // a shorter title when both listings match the same wine words.
            let matchesVintage = RetailMatch.titleYear(row[1]) == search.vintage
            let score = 20 * shared + 8 * corroborated + (matchesVintage ? 7 : 0) - min(6, words.subtracting(wanted).count)
            let image = URL(string: row[2]).flatMap { url -> URL? in
                guard url.scheme == "https", url.host == "bilder.vinmonopolet.no", url.port == nil,
                      url.user == nil, url.password == nil, url.lastPathComponent.hasPrefix(id + "-") else { return nil }
                return url
            }
            let price = row[3].firstMatch(of: #/(?i)\bkr\s*\d[\d\h.]*,\d{2}/#).map { String($0.output) }
            return WineCard(id: id, url: url, name: row[1], image: image, price: price, score: score, matchesVintage: matchesVintage)
        }.sorted { $0.score > $1.score }
    }
}

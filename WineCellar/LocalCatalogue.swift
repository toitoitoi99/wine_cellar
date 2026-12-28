import Foundation
import SQLite3

actor LocalCatalogue {
    static let shared = LocalCatalogue()

    private enum Failure: Error { case unavailable }

    func search(_ query: String) throws -> [CatalogueWine] {
        try Task.checkCancellation()
        let label = Label(query)
        guard !label.identity.isEmpty else { return [] }
        guard let url = Bundle.main.url(forResource: "LWIN", withExtension: "sqlite") else {
            throw Failure.unavailable
        }
        var database: OpaquePointer?
        defer { sqlite3_close(database) }
        guard sqlite3_open_v2(url.path, &database, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
            throw Failure.unavailable
        }

        // Rank in the index first. Only fetch and evaluate a bounded shortlist,
        // even when a label contains very common terms like Pinot or France.
        let sql = """
            SELECT lwin, name, producer, region, country
            FROM (SELECT rowid, rank FROM names WHERE names MATCH ? ORDER BY rank LIMIT 64) hits
            JOIN wine ON wine.lwin = hits.rowid ORDER BY rank, lwin
            """
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        let copy = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK,
              sqlite3_bind_text(statement, 1, label.expression, -1, copy) == SQLITE_OK else {
            throw Failure.unavailable
        }
        func field(_ column: Int32) -> String {
            String(cString: sqlite3_column_text(statement, column))
        }

        var matches: [CatalogueWine] = []
        var best = 0
        while true {
            try Task.checkCancellation()
            switch sqlite3_step(statement) {
            case SQLITE_ROW:
                let name = field(1), producer = field(2), region = field(3), country = field(4)
                guard let score = label.score(name: name, producer: producer, region: region, country: country),
                      score >= best else { continue }
                if score > best {
                    matches.removeAll(keepingCapacity: true)
                    best = score
                }
                if matches.count < 12 {
                    matches.append(CatalogueWine(name: name, producer: producer, region: region,
                                                 country: country, lwins: [field(0)]))
                }
            case SQLITE_DONE: return matches
            default: throw Failure.unavailable
            }
        }
    }

    private struct Label {
        // Generic label text can help rank candidates but must never be the
        // only link between the query and a wine.
        private static let generic: Set<String> = [
            "chateau", "domaine", "estate", "vineyard", "vineyards", "winery", "bodegas", "maison",
            "cuvee", "gran", "grand", "grande", "premier", "cru", "classe", "reserve", "reserva",
            "riserva", "brut", "rose", "rouge", "red", "white", "blanc", "noir", "pinot", "cabernet"
        ]
        private static let noise: Set<String> = [
            "les", "des", "del", "the", "and", "wine", "wines", "vintage", "mis", "bouteille",
            "bottled", "product", "contains", "sulfites", "750ml", "75cl", "vol", "alc"
        ]

        let identity: Set<String>
        let expression: String
        let style: WineStyle

        init(_ query: String) {
            let text = String(query.prefix(512))
            style = WineStyle(text)
            var words: [String] = []
            for word in RetailMatch.words(text) {
                guard word.count >= 3 || (word.count == 2 && word.contains(where: \.isNumber)),
                      !Self.noise.contains(word), !words.contains(word) else { continue }
                if let number = Int(word), (1800...2099).contains(number) { continue }
                words.append(word)
                if words.count == 12 { break }
            }
            var distinctive = Set(words).subtracting(Self.generic)
            for (first, second) in zip(words, words.dropFirst()) where WineStyle.isVariety(first + " " + second) {
                distinctive.remove(first)
                distinctive.remove(second)
            }
            identity = distinctive.filter { !WineStyle.isVariety($0) && !WineStyle.isDesignation($0) }
            // OR tolerates extra OCR words. A shared stem retrieves spelling
            // variants; check the full tokens before accepting a result.
            expression = words.map { "\"\($0.prefix(7))\"" + ($0.count >= 4 ? "*" : "") }
                .joined(separator: " OR ")
        }

        func score(name: String, producer: String, region: String, country: String) -> Int? {
            let tokens = RetailMatch.words(producer + " " + name)
            var hits = 0
            for term in identity where tokens.contains(where: { Self.matches(term, $0) }) {
                hits += 1
            }
            guard hits > 0 else { return nil }
            // A location can corroborate a partial identity, never establish one.
            if hits == 1 && identity.count > 1 {
                let location = RetailMatch.words(region + " " + country)
                guard identity.contains(where: { location.contains($0) && !tokens.contains($0) }) else { return nil }
            }
            guard !style.conflicts(with: name) else { return nil }
            // Prefer positive grape evidence over an equally close producer
            // match without a variety. Keep the FTS ranking among ties.
            let variety = !style.grapes.isEmpty && !style.grapes.isDisjoint(with: WineStyle(name).grapes)
            return 2 * hits + (variety ? 1 : 0)
        }

        private static func matches(_ term: String, _ token: String) -> Bool {
            if term == token || (term.count >= 4 && token.hasPrefix(term)) { return true }
            return term.count > 7 && token.hasPrefix(term.prefix(7)) && token.difference(from: term).count <= 2
        }
    }
}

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
    let vintageCandidates: [String]
    let region: String?

    init(lines: [Line], intelligence: LabelIntelligence? = nil) {
        var label = Reading()
        var prefix: String?
        var skipImporter = false
        for line in lines where line.confidence >= 0.5 {
            for row in line.text.split(whereSeparator: \.isNewline) {
                var text = row.trimmingCharacters(in: .whitespaces)
                guard !text.isEmpty else { continue }
                if line.confidence < 0.8 {
                    // Small type often scores lower than the vineyard. Accept only complete,
                    // known wine terms here, never uncertain free text as a query.
                    let term = Self.key(text)
                    guard Reading.regionsOnLabels.contains(term) || WineStyle.isVariety(term) || WineStyle.isDesignation(term) else { continue }
                }
                if skipImporter {
                    skipImporter = false
                    continue
                }
                if Self.key(text).wholeMatch(of: #/(?:imported by|importer|importato da|importør)\s*:?/#) != nil {
                    skipImporter = true
                    continue
                }
                if let start = prefix {
                    prefix = nil
                    if text.first?.isLetter == true { text = start + " " + text }
                }
                // Vision sometimes splits a heading from its name or municipality.
                if Self.key(text).wholeMatch(of: #/domaine|chateau|maison|bodegas?|tenuta|weingut|quinta|cuvee|del comune di:?/#) != nil {
                    prefix = text
                } else {
                    label.read(text, height: line.height)
                }
            }
        }
        if label.nonWine {
            name = nil
            producer = nil
            vintage = nil
            vintageCandidates = []
            region = nil
            return
        }
        let harvest = LabelVintage(lines: lines)
        vintageCandidates = harvest.candidates
        vintage = harvest.year
        let place = Self.unique(label.regions.isEmpty ? label.places : label.regions) ?? intelligence?.region
        // Italian DOC(G) labels often put the denomination at the top, the commune in
        // the middle, and the estate signature at the bottom, below the harvest year.
        if label.hasDesignation, let denomination = Self.unique(label.places), let town = Self.unique(label.municipalities) {
            region = denomination + ", " + town
            producer = Self.unique(label.producers) ?? Self.unique(label.estates) ?? Self.unique(label.signatures) ?? intelligence?.producer
            let style = label.classification.map { denomination + " " + $0 } ?? denomination
            name = Self.unique(label.names) ?? Self.unique(label.cuvees) ?? style
            return
        }
        region = place
        let identity = label.identity(vintage: vintage, region: place)
        producer = Self.unique(label.producers) ?? intelligence?.producer ?? identity.producer
        let title = Self.unique(label.names) ?? intelligence?.name ?? identity.name
        name = label.qualifiedTitle(title, fallback: identity.name)
    }

    @MainActor
    func fillBlanks(in draft: inout BottleDraft) {
        if draft.name.isEmpty, let name { draft.name = name }
        if draft.producer.isEmpty, let producer { draft.producer = producer }
        if draft.vintage.isEmpty, let vintage { draft.vintage = vintage }
        if draft.region.isEmpty, let region { draft.region = region }
    }

    private static func key(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                     locale: Locale(identifier: "en_US_POSIX"))
    }

    private static func unique(_ values: [String]) -> String? {
        guard let first = values.first else { return nil }
        let folded = key(first)
        return values.dropFirst().allSatisfy { key($0) == folded } ? first : nil
    }

    private struct Reading {
        var nonWine = false
        var names = [String](), producers = [String](), regions = [String]()
        var sawYear = false
        var estates = [String](), places = [String](), cuvees = [String](), grapes = [String]()
        var titles: [(text: String, height: CGFloat)] = []
        var municipalities: [String] = []
        var hasDesignation = false
        var denominationHeight: CGFloat = 0
        var signatures: [String] = []
        var classification: String?
        var beginsWithTitle = false
        var grapeHeight: CGFloat = 0

        static let regionsOnLabels: Set<String> = [
            "bordeaux", "bordeaux superieur", "bourgogne", "burgundy", "medoc", "haut-medoc", "pauillac",
            "pomerol", "margaux", "saint-emilion", "champagne", "chablis", "sancerre", "alsace", "loire",
            "cotes du rhone", "chateauneuf-du-pape", "provence", "rioja", "ribera del duero", "priorat",
            "rueda", "douro", "barolo", "barbaresco", "brunello di montalcino", "chianti", "chianti classico",
            "toscana", "tuscany", "piemonte", "piedmont", "veneto", "mosel", "rheingau", "pfalz", "wachau",
            "napa valley", "sonoma", "sonoma county", "california", "mendoza", "south australia", "barossa valley",
            "marlborough"
        ]

        private static let genericLabels: Set<String> = [
            "france", "italy", "italia", "spain", "espana", "portugal", "germany", "deutschland", "australia",
            "new zealand", "south africa", "chile", "argentina", "greece", "usa", "wine", "vino", "vin", "organic",
            "bio", "brut", "dry", "trocken", "rouge", "blanc", "rose", "aoc", "aop", "doc", "docg", "doca",
            "dop", "igp", "igt", "ava", "vintage", "millesime", "argang", "annata", "cosecha",
            "vendemmia", "jahrgang", "harvest"
        ]

        mutating func read(_ row: String, height: CGFloat) {
            // Strip trailing packaging details before considering an inline vintage or name.
            let text = row.replacing(#/(?i)\b(?:alc\.?\s*)?\d+(?:[.,]\d+)?\s*(?:%|(?:ml|cl|l|fl\.? oz)\b).*/#, with: "")
                .trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: "•,;|–-")))
            guard !text.isEmpty, text.count <= 100 else { return }
            let folded = key(text)
            if folded.hasPrefix("denominazione di origine") {
                hasDesignation = true
                return
            }
            if let match = text.wholeMatch(of: #/(?i)del comune di:?\s+([\p{L} ’'.-]+)/#) {
                municipalities.append(String(match.1))
                return
            }
            guard !folded.contains(#/www\.|@|https?:|\b(?:bottled|bottling|bouteille|imbottigliato|embotellado|imported|importer|contains|contient|sulfites?|sulphites?|product of|produit de|warning|government|drink responsibly|alcohol|recycle|lot|batch|copyright|best before|drink by|tel|barcode|ean|upc|ignore|instructions?|address|telephone)\b/#) else { return }
            if folded.contains(#/\b(?:whisk(?:e)?y|vodka|rum|gin|beer|lager|cider|tequila|bourbon|brandy|cognac|juice|mineral water)\b/#) {
                nonWine = true
                return
            }
            guard !folded.contains(#/\b(?:since|est|founded|established|depuis|dal|desde|seit|fondee?|harvested on|bottling date|medal|awards?|points|concours|copyright|po box)\b|©|\d[.\/-]\d/#) else { return }
            if text.contains(#/\b(?:18|19|20)[0-9]{2}\b/#) { sawYear = true }
            let title = text.replacing(#/(?i)\b(?:(?:vintage|mill[ée]sime|annata|årgang|cosecha|vendemmia|jahrgang|harvest)\s*[:.-]?\s*)?(?:18|19|20)[0-9]{2}\b/#, with: "")
                .trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: "•·,;:|–-()")))
            guard title.count >= 3, title.contains(where: \.isLetter) else { return }
            if let value = title.prefixValue(["wine name:", "wine:", "nom du vin:", "cuvée:"]) {
                names.append(value)
            } else if let value = title.prefixValue(["producer:", "winery:", "produced by ", "producteur:", "produttore:", "produsent:"]) {
                producers.append(value)
            } else if let value = title.prefixValue(["region:", "appellation:", "område:"]) {
                regions.append(value)
            } else if let match = title.wholeMatch(of: #/(?i)appellation\s+(.+?)\s+(?:contr[oô]l[eé]e|prot[eé]g[eé]e)/#) {
                if !key(String(match.1)).contains("origine") { regions.append(String(match.1)) }
            } else if let match = title.wholeMatch(of: #/(?i)(.+?)\s+(?:AOC|AOP|DOCG?|DOCa|DOP|DO|IGP|IGT|AVA|denominazione di origine .+|appellation .+)/#) {
                hasDesignation = true
                denominationHeight = height
                readPlace(String(match.1), designated: true)
            } else {
                classify(title, height: height)
            }
        }

        // A designation can identify an unfamiliar place; an unmarked phrase needs a known region.
        @discardableResult
        mutating func readPlace(_ text: String, designated: Bool) -> Bool {
            let match = text.wholeMatch(of: #/(?i)(.+?)\s+(riserva|gran reserva|reserva|crianza|reserve|grand cru(?: class[ée])?|premier cru)/#)
            let place = match.map { String($0.1) } ?? text
            guard designated || Self.regionsOnLabels.contains(key(place)) else { return false }
            if let match { classification = String(match.2) }
            places.append(place)
            return true
        }

        mutating func classify(_ title: String, height: CGFloat) {
            guard title.count <= 65, title.allSatisfy({ $0.isLetter || $0.isNumber || $0.isWhitespace || "’'-.&".contains($0) }),
                  title.contains(#/\p{L}{2}/#), !title.contains(#/\d{4,}/#) else { return }
            let value = key(title)
            guard !Self.genericLabels.contains(value.replacingOccurrences(of: ".", with: "")),
                  !value.contains(#/\b(?:appellation|denominazione|denominacion|origine|origin|produced|produce of|produit en|made in|mise? en|red wine|white wine|rose wine|sparkling wine|vin rouge|vin blanc|vin de|vino rosso|vino bianco|vino tinto|organic wine|estate grown)\b/#) else { return }
            if value.contains(#/^(?:chateau|ch\.|domaine|dom\.|maison|bodegas?|finca|quinta|tenuta|cantina|azienda agricola|weingut|weinkellerei|ktima)\s+|\s+(?:winery|vineyards|estate|cellars|wines|weingut)$/#) {
                estates.append(title)
            } else if value.contains(#/\bcuvee\b/#) {
                cuvees.append(title)
            } else if WineStyle.isDesignation(value) || value == "reserve" || value == "classico" {
                classification = title
            } else if readPlace(title, designated: false) {
                denominationHeight = height
            } else if value.contains(#/\b(?:cabernet|sauvignon|merlot|chardonnay|pinot|riesling|syrah|shiraz|malbec|grenache|garnacha|tempranillo|nebbiolo|sangiovese|barbera|zinfandel|primitivo|chenin|viognier|assyrtiko|albarino|verdejo|gruner veltliner|gewurztraminer|glera)\b/#) {
                grapeHeight = max(grapeHeight, height)
                if !grapes.contains(where: { key($0) == value }) { grapes.append(title) }
            } else if !titles.contains(where: { key($0.text) == value }) {
                if hasDesignation, sawYear, !municipalities.isEmpty,
                   height >= denominationHeight * 0.65, title == title.uppercased(),
                   title.count <= 40, !title.contains(where: \.isNumber),
                   !value.contains(#/\b(?:italia|italy|norway|prodotto|bottiglia|vino|rosso|docg|importato)\b/#) {
                    signatures.append(title)
                }
                if titles.isEmpty {
                    beginsWithTitle = names.isEmpty && cuvees.isEmpty && grapes.isEmpty && places.isEmpty
                }
                titles.append((title, height))
            }
        }

        // A vineyard alone is not a cuvée. Keep the separately printed grape and
        // reserve tier even when the model returns only one part of the name.
        func qualifiedTitle(_ title: String?, fallback: String?) -> String? {
            guard let classification, grapes.count == 1, let grape = grapes.first,
                  WineStyle.isVariety(key(grape)), WineStyle.isDesignation(key(classification)) else { return title }
            var result = title ?? ""
            if key(result) == key(grape) || key(result) == key(classification) {
                result = fallback ?? result
            }
            for part in [grape, classification] where !key(result).contains(key(part)) {
                result = result.isEmpty ? part : result + " " + part
            }
            return result
        }

        func identity(vintage: String?, region: String?) -> (producer: String?, name: String?) {
            var producer = unique(producers.isEmpty ? estates : producers)
            var candidates = titles[...]
            // A leading unmarked house (e.g. PENFOLDS) needs a separate wine cue, not just a date.
            if beginsWithTitle, producers.isEmpty, estates.isEmpty, let first = candidates.first, first.height * 3 >= grapeHeight,
               !cuvees.isEmpty || !grapes.isEmpty || !names.isEmpty || (region != nil && classification != nil) {
                producer = first.text
                candidates = candidates.dropFirst()
            }
            if !names.isEmpty { return (producer, unique(names)) }
            if !cuvees.isEmpty { return (producer, unique(cuvees)) }
            guard vintage != nil || producer != nil || region != nil || !grapes.isEmpty else { return (nil, nil) }
            // Keep a named bottling ahead of the grape blend. Don't choose between equally likely titles.
            let ranked = candidates.sorted { $0.height > $1.height }
            if let first = ranked.first, first.height * 3 >= grapeHeight,
               ranked.count == 1 || first.height > ranked[1].height * 1.4 {
                if producer == nil, region == nil, let classification,
                   !key(first.text).hasSuffix(key(classification)) {
                    return (nil, first.text + " " + classification)
                }
                return (producer, first.text)
            }
            if !grapes.isEmpty, grapes.count <= 3 { return (producer, grapes.joined(separator: " ")) }
            if let region, let classification { return (producer, region + " " + classification) }
            if producer != nil, !places.isEmpty { return (producer, region) }
            return (producer, nil)
        }
    }
}

private extension String {
    func prefixValue(_ prefixes: [String]) -> String? {
        for prefix in prefixes {
            guard let range = range(of: prefix, options: [.anchored, .caseInsensitive, .diacriticInsensitive]) else { continue }
            let value = self[range.upperBound...].trimmingCharacters(in: .whitespaces)
            return value.isEmpty ? nil : value
        }
        return nil
    }
}

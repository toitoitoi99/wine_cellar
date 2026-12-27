import Foundation

/// Approximate drinking ages for a well-stored bottle, not release dates or expiry dates.
/// The ranges are local heuristics, not published recommendations for a specific wine.
struct DrinkingEstimate: Equatable {
    let from: Int
    let through: Int
    let reason: String

    static func estimate(name: String, producer: String, region: String, vintage: String,
                         currentYear: Int) -> DrinkingEstimate? {
        let value = vintage.trimmingCharacters(in: .whitespacesAndNewlines)
        guard value.utf8.count == 4, let year = Int(value), year >= 1800, year <= currentYear else { return nil }

        func window(_ age: ClosedRange<Int>, _ reason: String) -> Self {
            Self(from: year + age.lowerBound, through: year + age.upperBound, reason: reason)
        }

        // A producer like Produttori del Barbaresco can also make other wines.
        let title = words(name)
        let maker = words(producer)
        let wine = title.dropFirst(title.starts(with: maker) ? maker.count : 0)
        let place = words(region)
        var clues = Set(wine)
        clues.formUnion(place)
        func has(_ word: Substring) -> Bool { clues.contains(word) }
        func phrase(_ first: Substring, _ second: Substring, _ third: Substring? = nil) -> Bool {
            guard has(first) else { return false }
            func matches(_ field: ArraySlice<Substring>) -> Bool {
                for index in field.indices where field[index] == first {
                    guard index + 1 < field.endIndex, field[index + 1] == second else { continue }
                    if third == nil || (index + 2 < field.endIndex && field[index + 2] == third) { return true }
                }
                return false
            }
            // Never join the end of a wine name to the start of a region.
            return matches(wine) || matches(place[...])
        }

        guard !has("nv"), !phrase("n", "v"), !phrase("non", "vintage"), !has("nonvintage") else { return nil }

        // Style can completely change the aging potential of a region or grape.
        if has("port") || has("porto") || has("portvin") {
            if has("lbv") || phrase("late", "bottled") {
                return window(5...10, "Late bottled vintage Port is usually ready after aging in wood.")
            }
            if has("vintage") {
                return window(15...35, "Vintage Port often takes many years for its tannins to soften.")
            }
            return nil
        }
        if has("sauternes") || has("barsac") || has("eiswein") || has("icewine") || has("beerenauslese")
            || has("trockenbeerenauslese") || has("vinsanto") || phrase("vin", "santo") || phrase("tokaji", "aszu") {
            return window(5...20, "Sugar and acidity can help these sweet wines age for years.")
        }
        if has("champagne") {
            return window(5...15, "Vintage Champagne often develops richer flavors after several years.")
        }
        if has("cava") || has("cremant") || has("franciacorta") {
            return window(has("reserva") || has("riserva") ? 4...9 : 2...5,
                          "These sparkling wines usually mature on the yeast before release.")
        }
        if has("prosecco") || has("sparkling") || has("musserende") || has("spumante") || has("sekt") {
            return window(0...3, "Many sparkling wines are best enjoyed while the fruit is fresh.")
        }
        // Plain “Rose” may instead be part of a château or vineyard name.
        if has("rosato") || has("rosado") || has("rosevin") || phrase("white", "zinfandel")
            || (has("rose") && (wine.count == 1 || phrase("dry", "rose") || phrase("rose", "wine")
                || name.range(of: "rosé", options: .caseInsensitive) != nil)) {
            return window(0...2, "Most rosés are made for fresh fruit rather than long aging.")
        }

        // Prefer the appellation and its aging designation over the grape alone.
        if has("chinato") || has("vermouth") { return nil }
        if has("barolo") {
            return window(has("riserva") ? 7...17 : 5...15, "Barolo’s firm Nebbiolo tannins often soften with age.")
        }
        if has("barbaresco") {
            return window(has("riserva") ? 5...15 : 4...12, "Barbaresco’s Nebbiolo tannins often benefit from a few years.")
        }
        if has("brunello") {
            return window(has("riserva") ? 7...18 : 5...15, "Brunello’s acidity and tannins can sustain long aging.")
        }
        if has("amarone") {
            return window(5...15, "Amarone’s concentrated fruit can develop for many years.")
        }
        if has("chianti") {
            if has("riserva") || phrase("gran", "selezione") {
                return window(4...12, "These longer-aged Chiantis often have tannins that soften over time.")
            }
            return window(has("classico") ? 2...8 : 1...5, "Chianti often balances fresh fruit with firm acidity.")
        }
        if has("valpolicella") || phrase("rosso", "di", "montalcino") {
            return window(has("ripasso") ? 2...7 : 1...4, "These Italian reds often show their fruit early.")
        }
        if has("rioja") || phrase("ribera", "del", "duero") {
            if phrase("gran", "reserva") {
                return window(6...16, "Gran Reserva wines mature for years before release and can keep developing.")
            }
            if has("reserva") || has("crianza") {
                return window(has("reserva") ? 4...10 : 2...7, "These Spanish wines typically age in oak before release.")
            }
            if has("joven") { return window(0...3, "Joven usually means a fresh, young style.") }
            if has("blanco") || has("viura") {
                return window(1...5, "Young Spanish whites are often enjoyed for their fresh fruit.")
            }
            if has("tinto") { return window(1...6, "These reds can be approachable without long aging.") }
        }
        let premier = phrase("premier", "cru") || phrase("1er", "cru")
        let grand = phrase("grand", "cru")
        if has("chablis") {
            if grand { return window(5...15, "Grand Cru Chablis often develops slowly thanks to its acidity and concentration.") }
            if has("petit") { return window(1...3, "Petit Chablis is usually enjoyed for its youthful freshness.") }
            return window(premier ? 3...10 : 2...6, "Chablis often keeps its freshness as it develops.")
        }
        if has("beaujolais") {
            if has("nouveau") { return window(0...1, "Beaujolais Nouveau is made to drink soon after harvest.") }
            return window(1...4, "Most Beaujolais is enjoyed for its fresh fruit.")
        }
        if has("pauillac") || has("pomerol") || has("margaux") || has("medoc") || has("emilion")
            || phrase("saint", "julien") || phrase("saint", "estephe") {
            return window(5...15, "Reds from this part of Bordeaux often benefit from time to soften.")
        }
        if has("bordeaux") {
            if phrase("bordeaux", "blanc") || has("white") || has("semillon") || phrase("sauvignon", "blanc") {
                return window(1...5, "Dry white Bordeaux is often enjoyed for its youthful freshness.")
            }
            if has("rouge") || has("red") || has("merlot") || has("cabernet") {
                return window(2...8, "Many Bordeaux reds soften after a few years in bottle.")
            }
        }
        if phrase("chateauneuf", "du", "pape") || phrase("cote", "rotie") || has("hermitage") {
            return window(has("crozes") ? 2...8 : 4...12, "These Rhône wines often have enough concentration to age.")
        }
        if phrase("cotes", "du", "rhone") {
            return window(1...5, "Côtes du Rhône is often made to show its fruit early.")
        }
        if has("burgundy") || has("bourgogne") || has("burgund") {
            if premier || grand {
                return window(grand ? 5...15 : 3...10, "Higher-grade Burgundy often develops over several years.")
            }
            if has("blanc") || has("white") || has("chardonnay") {
                return window(1...6, "White Burgundy can develop richer flavors after a few years.")
            }
            if has("rouge") || has("red") || phrase("pinot", "noir") {
                return window(2...7, "Red Burgundy often balances youthful fruit with gentle aging.")
            }
        }

        if has("riesling") {
            let laterHarvest = (has("spatlese") || has("auslese")) && !has("trocken")
            return window(laterHarvest ? 3...15 : 1...8, "Riesling’s acidity can preserve freshness as flavors develop.")
        }
        if has("assyrtiko") || has("assirtiko") {
            return window(has("santorini") ? 2...8 : 1...5, "Assyrtiko often keeps its freshness thanks to high acidity.")
        }
        if has("chardonnay") || has("semillon") || phrase("chenin", "blanc") || has("meursault") {
            return window(1...6, "These whites can develop richer flavors after a few years.")
        }
        if phrase("sauvignon", "blanc") {
            return window(0...3, "Sauvignon Blanc often shows its brightest fruit when young.")
        }
        if has("alsace") && phrase("pinot", "gris") {
            return window(3...14, "Alsace Pinot Gris can develop richer flavors with age.")
        }
        if phrase("pinot", "grigio") || phrase("pinot", "gris")
            || has("albarino") || has("alvarinho") || has("verdejo") || has("vermentino") || has("moscato") {
            return window(0...3, "These aromatic whites are often enjoyed for their fresh fruit.")
        }
        if has("nebbiolo") || has("aglianico") || has("xinomavro") || has("tannat") {
            return window(3...10, "These grapes often give firm tannins that soften with age.")
        }
        if phrase("cabernet", "sauvignon") || has("syrah") || has("shiraz") {
            let grape = has("shiraz") ? "Shiraz" : has("syrah") ? "Syrah" : "Cabernet Sauvignon"
            let structured = has("napa") || has("barossa")
            return window(structured ? 4...12 : 2...8, "The tannins in \(grape) often mellow with time.")
        }
        if phrase("pinot", "noir") || has("spatburgunder") || has("merlot") || has("tempranillo")
            || has("sangiovese") || has("grenache") || has("garnacha") || has("malbec") || has("primitivo")
            || has("zinfandel") || has("barbera") || phrase("cabernet", "franc") || has("ripasso") {
            return window(1...6, "Many reds in this style are approachable while the fruit is still fresh.")
        }

        // A broad region, a producer, or a color in a brand name isn't a wine type.
        if has("hvitvin") || phrase("white", "wine") || phrase("white", "blend") || phrase("vin", "blanc")
            || phrase("vino", "bianco") || phrase("vino", "blanco") {
            return window(0...3, "Most everyday whites are made to drink young.")
        }
        if has("rødvin") || phrase("red", "wine") || phrase("red", "blend") || phrase("vin", "rouge")
            || phrase("vino", "rosso") || phrase("vino", "tinto") || has("claret") {
            return window(1...5, "Many everyday reds are ready within a few years of harvest.")
        }
        return nil
    }

    private static func words(_ value: String) -> [Substring] {
        value.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                      locale: Locale(identifier: "en_US_POSIX"))
            .split { !$0.isLetter && !$0.isNumber }
    }
}

import Foundation

/// Only known public chart paths leave the device, never arbitrary label text.
enum RegionalGuide: String, CaseIterable {
    case alsacePinotGris = "Alsace Pinot Gris"
    case alsacePinotBlanc = "Alsace Pinot Blanc"
    case alsacePinotNoir = "Alsace Pinot Noir"
    case alsaceRiesling = "Alsace Riesling"
    case alsaceGewurztraminer = "Alsace Gewurztraminer"
    case napaCabernet = "Napa Valley Cabernet Sauvignon"
    case barolo = "Barolo"
    case barbaresco = "Barbaresco"
    case brunello = "Brunello di Montalcino"
    case chablis = "Chablis"
    case petitChablis = "Petit Chablis"
    case chablisPremier = "Chablis Premier Cru"
    case chablisGrand = "Chablis Grand Cru"
    case sauternes = "Sauternes"
    case pauillac = "Pauillac"
    case pomerol = "Pomerol"
    case margaux = "Margaux"
    case chianti = "Chianti"
    case chiantiClassico = "Chianti Classico"
    case amarone = "Amarone della Valpolicella"
    case amaroneClassico = "Amarone della Valpolicella Classico"

    var url: URL {
        let path = rawValue.lowercased().replacingOccurrences(of: " ", with: "-")
        return URL(string: "https://cavisteapp.com/appellations/\(path).html")!
    }

    static func match(_ draft: BottleDraft) -> Self? {
        let maker = RetailMatch.words(draft.producer)
        let title = RetailMatch.words(draft.name)
        let name = " " + title.dropFirst(title.starts(with: maker) ? maker.count : 0).joined(separator: " ") + " "
        let region = " " + RetailMatch.words(draft.region).joined(separator: " ") + " "
        func has(_ phrase: String) -> Bool {
            let term = " " + phrase + " "
            return name.contains(term) || region.contains(term)
        }
        let exclusions = ["cremant", "sparkling", "rose", "vendanges tardives", "selection de grains nobles",
                          "chinato", "vermouth", "lalande de pomerol", "vin santo"]
        guard !exclusions.contains(where: has) else { return nil }

        // A regional chart is useful only when the bottle identifies a single style.
        let regions = ["alsace", "napa valley", "chablis", "chianti", "amarone della valpolicella",
                       "barolo", "barbaresco", "brunello di montalcino", "sauternes", "pauillac", "pomerol", "margaux"]
        let matches = regions.filter(has)
        guard matches.count == 1, let area = matches.first else { return nil }
        let grapes = WineStyle(name).grapes.union(WineStyle(region).grapes)
        switch area {
        case "alsace", "napa valley":
            guard grapes.count == 1, let grape = grapes.first, !has("grand cru") else { return nil }
            return allCases.first { $0.rawValue.lowercased() == area + " " + grape }
        case "chablis":
            guard grapes.isSubset(of: ["chardonnay"]) else { return nil }
            if has("petit chablis") { return .petitChablis }
            if has("grand cru") { return .chablisGrand }
            if has("premier cru") || has("1er cru") { return .chablisPremier }
            return .chablis
        case "chianti":
            return has("classico") ? .chiantiClassico : .chianti
        case "amarone della valpolicella":
            return has("classico") ? .amaroneClassico : .amarone
        case "barolo", "barbaresco":
            guard grapes.isSubset(of: ["nebbiolo"]) else { return nil }
            return area == "barolo" ? .barolo : .barbaresco
        default:
            return allCases.first { $0.rawValue.lowercased() == area }
        }
    }

    func lookup(vintage: Int) async throws -> VintageWindow.Years? {
        let data = try await WineService.data(for: URLRequest(url: url))
        guard let html = String(data: data, encoding: .utf8) else { throw URLError(.cannotDecodeContentData) }
        return years(in: html, vintage: vintage)
    }

    // Ignore examples and neighbouring vintages. If the page layout or chart changes,
    // declining a suggestion is safer than interpreting an unrelated pair of years.
    func years(in html: String, vintage: Int) -> VintageWindow.Years? {
        guard html.contains("<link rel=\"canonical\" href=\"\(url.absoluteString)\">"),
              let heading = html.range(of: "<h2>Vintage by vintage</h2>"),
              let end = html[heading.upperBound...].range(of: "</table>"),
              let header = html[heading.upperBound..<end.lowerBound].firstMatch(of: #/<th>Vintage</th>\s*<th>Rating</th>\s*<th>Drink</th>/#) else { return nil }
        let table = html[header.range.upperBound..<end.lowerBound]
        let rows = table.matches(of: #/<tr>\s*<td>([0-9]{4})</td>\s*<td>[^<]+</td>\s*<td>([0-9]{4})[–-]([0-9]{4})</td>\s*</tr>/#)
        let matches = rows.filter { Int($0.1) == vintage }
        guard matches.count == 1, let row = matches.first, let start = Int(row.2), let endYear = Int(row.3),
              start >= vintage, endYear >= start else { return nil }
        return .init(start: start, end: endYear)
    }
}

enum WindowSuggestion {
    case wine(VintageWindow)
    case regional(RegionalGuide, vintage: Int, years: VintageWindow.Years)

    var years: VintageWindow.Years {
        switch self {
        case .wine(let window): window.optimalWindow
        case .regional(_, _, let years): years
        }
    }

    var citation: String {
        switch self {
        case .wine(let window): window.citation
        case .regional(let guide, let year, let years):
            "Caviste (cavisteapp.com) · \(guide.rawValue) \(year) · \(years.start)–\(years.end) · Regional estimate, not specific to this producer"
        }
    }

    static func lookup(_ search: WineSearch, guide: RegionalGuide?) async throws -> Self? {
        var failure: Error?
        do {
            if let exact = try await VintageWindow.lookup(search) { return .wine(exact) }
        } catch {
            try Task.checkCancellation()
            failure = error
        }
        try Task.checkCancellation()
        if let guide, let year = Int(search.vintage), let years = try await guide.lookup(vintage: year) {
            return .regional(guide, vintage: year, years: years)
        }
        if let failure { throw failure }
        return nil
    }
}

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
}

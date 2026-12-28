import Foundation

extension BottleDraft {
    mutating func fillFromBarcode(_ product: BarcodeProduct) {
        if name.isEmpty { name = product.name }
        if producer.isEmpty { producer = product.producer }
        if region.isEmpty {
            let lines = [product.name, product.producer].map { LabelSuggestions.Line(text: $0, height: 1, confidence: 1) }
            region = LabelSuggestions(lines: lines).region ?? ""
        }
    }
}

struct BarcodeProduct: Equatable, Sendable {
    let code: String
    let name: String
    let producer: String
    let quantity: String?

    func conflicts(name: String?, producer: String?) -> Bool {
        if let name, WineStyle(name).conflicts(with: self.name) { return true }
        func distinctive(_ value: String) -> Set<String> {
            Set(RetailMatch.words(value)).subtracting(["domaine", "chateau", "estate", "bodegas", "bodega", "winery", "de", "la", "du", "del", "the"])
        }
        let maker = distinctive(producer ?? "")
        let catalogMaker = distinctive(self.producer)
        let title = distinctive(name ?? "")
        let catalogTitle = distinctive(self.name)
        if !maker.isEmpty && !catalogMaker.isEmpty {
            return maker.isDisjoint(with: catalogMaker.union(catalogTitle))
        }
        return !title.isEmpty && !catalogTitle.isEmpty && title.isDisjoint(with: catalogTitle.union(catalogMaker))
    }

    var url: URL {
        URL(string: "https://world.openfoodfacts.org/product/\(code)")!
    }

    init?(barcode: String, returnedCode: String, title: String?, brand: String?, quantity: String?) {
        // UPC-A is also returned as EAN-13 with one leading zero. Don't equate EAN-8 with a longer code.
        func normalized(_ value: String) -> String { value.count == 12 ? "0" + value : value }
        guard WineBarcode.validated(barcode) != nil, normalized(barcode) == normalized(returnedCode) else { return nil }
        let raw = title ?? ""
        let measure = raw.firstMatch(of: #/(?i)\b\d+(?:[.,]\d+)?\s*(?:ml|cl|l)\b/#).map { String($0.output) }
        // A shared barcode does not establish the harvest year. Strip catalog years and packaging text.
        func clean(_ value: String) -> String {
            value.replacing(#/\b(?:18|19|20)\d{2}\b/#, with: "")
                .replacing(#/(?i)\b\d+(?:[.,]\d+)?\s*(?:ml|cl|l)\b.*/#, with: "")
                .replacing(#/(?i)\b(?:(?:red|white|rosé|sparkling) )?wine\b[\s,–-]*$/#, with: "")
                .split(whereSeparator: \.isWhitespace).joined(separator: " ")
                .trimmingCharacters(in: CharacterSet(charactersIn: " ,.-–()"))
        }
        name = clean(raw)
        producer = clean(brand?.components(separatedBy: ",").first ?? "")
        guard !name.isEmpty || !producer.isEmpty, name.count <= 120, producer.count <= 90,
              !(name + " " + producer).contains(#/(?i)@|www\.|https?:|\b(?:beer|whisk[e]?y|vodka|cider|gin|vinegar|juice|wine glasses|corkscrew)\b/#) else { return nil }
        code = barcode
        self.quantity = quantity?.isEmpty == false ? quantity : measure
    }

    static func lookup(_ barcode: String) async throws -> BarcodeProduct? {
        guard WineBarcode.validated(barcode) != nil else { return nil }
        struct Response: Decodable {
            struct Product: Decodable {
                let code: String
                let product_name, product_name_en, brands, quantity: String?
            }
            let product: Product?
        }
        let url = URL(string: "https://world.openfoodfacts.org/api/v3.6/product/\(barcode).json?fields=code,product_name,product_name_en,brands,quantity")!
        do {
            let response = try await WineService.fetch(url, as: Response.self)
            guard let product = response.product else { return nil }
            return Self(barcode: barcode, returnedCode: product.code, title: product.product_name ?? product.product_name_en,
                        brand: product.brands, quantity: product.quantity)
        } catch URLError.resourceUnavailable {
            return nil
        }
    }
}

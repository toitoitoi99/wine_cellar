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
    enum Source: String {
        case foodFacts = "Open Food Facts"
        case itemDB = "UPCitemdb"
    }
    let code: String
    let name: String
    let producer: String
    let quantity: String?
    let source: Source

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
        let base = source == .foodFacts ? "https://world.openfoodfacts.org/product/" : "https://www.upcitemdb.com/upc/"
        return URL(string: base + code)!
    }

    init?(barcode: String, returnedCode: String, title: String?, brand: String?, quantity: String?, source: Source) {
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
        self.source = source
    }

    static func lookup(_ barcode: String) async throws -> BarcodeProduct? {
        guard WineBarcode.validated(barcode) != nil else { return nil }
        return try await resolve(primary: { try await openFoodFacts(barcode) },
                                 secondary: { try await upcItemDB(barcode) })
    }

    /// Never turn an outage into “not found”, or discard a partial match when the second service is down.
    static func resolve(primary: () async throws -> BarcodeProduct?,
                        secondary: () async throws -> BarcodeProduct?) async throws -> BarcodeProduct? {
        var first: BarcodeProduct?
        var failure: Error?
        do { first = try await primary() }
        catch is CancellationError { throw CancellationError() }
        catch URLError.cancelled { throw CancellationError() }
        catch URLError.resourceUnavailable { /* No catalog record. */ }
        catch { failure = error }
        try Task.checkCancellation()
        if let first, !first.producer.isEmpty && !first.name.isEmpty { return first }
        do {
            let second = try await secondary()
            try Task.checkCancellation()
            if let second, first == nil || (!second.name.isEmpty && !second.producer.isEmpty) {
                return second
            }
        } catch is CancellationError { throw CancellationError() }
        catch URLError.cancelled { throw CancellationError() }
        catch URLError.resourceUnavailable { /* No catalog record. */ }
        catch { failure = error }
        try Task.checkCancellation()
        if first == nil, let failure { throw failure }
        return first
    }

    private static func openFoodFacts(_ code: String) async throws -> BarcodeProduct? {
        struct Response: Decodable {
            struct Product: Decodable {
                let code: String
                let product_name, product_name_en, brands, quantity: String?
            }
            let product: Product?
        }
        let url = URL(string: "https://world.openfoodfacts.org/api/v3.6/product/\(code).json?fields=code,product_name,product_name_en,brands,quantity")!
        let response = try await WineService.fetch(URLRequest(url: url), as: Response.self)
        guard let product = response.product else { return nil }
        return Self(barcode: code, returnedCode: product.code, title: product.product_name ?? product.product_name_en,
                    brand: product.brands, quantity: product.quantity, source: .foodFacts)
    }

    struct ItemResponse: Decodable {
        struct Item: Decodable {
            let ean, upc, title, brand, size, category: String?
        }
        let items: [Item]

        func match(_ code: String) -> BarcodeProduct? {
            var result: BarcodeProduct?
            for item in items {
                if let category = item.category, !category.isEmpty,
                   !category.contains(#/(?i)\bwines?\s*$/#) { continue }
                guard let candidate = BarcodeProduct(barcode: code, returnedCode: item.ean ?? item.upc ?? "",
                                                      title: item.title, brand: item.brand, quantity: item.size, source: .itemDB)
                else { continue }
                if let result, result != candidate { return nil }
                result = candidate
            }
            return result
        }
    }

    private static func upcItemDB(_ code: String) async throws -> BarcodeProduct? {
        var request = URLRequest(url: URL(string: "https://api.upcitemdb.com/prod/trial/lookup?upc=\(code)")!)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let response = try await WineService.fetch(request, as: ItemResponse.self)
        return response.match(code)
    }
}

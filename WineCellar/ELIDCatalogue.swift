import Foundation

/// Matching and review share the same fair-use limit. Never automatically retry a lookup.
actor ELIDCatalogue {
    private static let shared = ELIDCatalogue { try await WineService.response(for: $0) }
    private let send: @Sendable (URLRequest) async throws -> (Data, HTTPURLResponse)
    private var retryAt = Date.distantPast

    init(send: @escaping @Sendable (URLRequest) async throws -> (Data, HTTPURLResponse)) {
        self.send = send
    }

    static func search(_ query: String) async throws -> [CatalogueWine] {
        try await shared.matches(for: query)
    }

    static func details(_ wine: CatalogueWine) async throws -> CatalogueWine {
        try await shared.enriched(wine)
    }

    private enum Failure: LocalizedError {
        case invalidQuery, invalidResponse, unavailable, notFound, limited(Date)

        var errorDescription: String? {
            switch self {
            case .invalidQuery: String(localized: "Enter one wine on a single line, up to 500 characters.")
            case .invalidResponse: String(localized: "ELID.wine returned an invalid wine record. Try searching again.")
            case .unavailable: String(localized: "Couldn’t reach ELID.wine. Check your connection or try again later.")
            case .notFound: String(localized: "This wine is no longer available on ELID.wine. Try searching again.")
            case .limited(let date): String(localized: "ELID.wine’s request limit was reached. Try again after \(date.formatted(date: .abbreviated, time: .standard)).")
            }
        }
    }

    private struct Response<T: Decodable>: Decodable { let data: T }

    // Decode only the core catalogue fields, never vintage fact sheets.
    private struct Record: Decodable {
        let elid: String
        let wine, display_name, producer_name, region, country, lwin: String?
        let lwins: [String]?

        static func isBaseID(_ value: String) -> Bool {
            value.wholeMatch(of: #/[A-Z]{2}-[A-Z]{3}-[A-Z0-9]{6}/#) != nil
        }

        func identity(reviewing selected: CatalogueWine? = nil) throws -> CatalogueWine {
            guard Self.isBaseID(elid), selected == nil || selected?.elid == elid else { throw Failure.invalidResponse }
            func clean(_ value: String?) -> String { value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" }
            let title = clean(wine)
            let name = selected?.name ?? (title.isEmpty ? clean(display_name) : title)
            guard !name.isEmpty else { throw Failure.invalidResponse }

            var identifiers = selected?.lwins ?? []
            func include(_ code: String) throws {
                guard code.wholeMatch(of: #/[0-9]{7}/#) != nil else { throw Failure.invalidResponse }
                if !identifiers.contains(code) { identifiers.append(code) }
            }
            if let lwin { try include(lwin) }
            for alias in lwins ?? [] { try include(alias) }
            return CatalogueWine(name: name, producer: selected?.producer ?? clean(producer_name),
                                 region: clean(region), country: clean(country), lwins: identifiers, elid: elid)
        }
    }

    func matches(for query: String) async throws -> [CatalogueWine] {
        try Task.checkCancellation()
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard term.unicodeScalars.count <= 500, term.contains(where: { $0.isLetter || $0.isNumber }),
              !term.contains(where: \.isNewline) else { throw Failure.invalidQuery }
        var request = URLRequest(url: URL(string: "https://elid.wine/api/v1/match")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["raw": term, "top_n": 5])
        let rows = try await load(request, as: [Record].self)
        let style = WineStyle(term)
        // Preserve the provider’s rank, not its top choice: a different grape can score higher.
        return try rows.compactMap { row in
            let wine = try row.identity()
            return style.conflicts(with: wine.name) ? nil : wine
        }
    }

    func enriched(_ wine: CatalogueWine) async throws -> CatalogueWine {
        try Task.checkCancellation()
        guard let id = wine.elid, Record.isBaseID(id) else { throw Failure.invalidResponse }
        let url = URL(string: "https://elid.wine/api/v1/wines")!.appendingPathComponent(id)
        let row = try await load(URLRequest(url: url), as: Record.self)
        return try row.identity(reviewing: wine)
    }

    private func load<T: Decodable>(_ request: URLRequest, as type: T.Type) async throws -> T {
        guard retryAt <= .now else { throw Failure.limited(retryAt) }
        var request = request
        request.httpShouldHandleCookies = false
        let data: Data, http: HTTPURLResponse
        do {
            (data, http) = try await send(request)
        } catch is CancellationError { throw CancellationError() }
        catch URLError.cancelled { throw CancellationError() }
        catch {
            try Task.checkCancellation()
            throw Failure.unavailable
        }
        if http.statusCode == 429 {
            // ELID documents Retry-After in seconds. Keep a concurrent, longer limit if present.
            let seconds = Int(http.value(forHTTPHeaderField: "Retry-After") ?? "") ?? 60
            retryAt = max(retryAt, Date.now.addingTimeInterval(TimeInterval(max(0, seconds))))
        }
        try Task.checkCancellation()
        switch http.statusCode {
        case 200:
            guard let response = try? JSONDecoder().decode(Response<T>.self, from: data) else { throw Failure.invalidResponse }
            return response.data
        case 404: throw Failure.notFound
        case 429: throw Failure.limited(retryAt)
        default: throw Failure.unavailable
        }
    }
}

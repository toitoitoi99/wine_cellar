import Foundation

enum WineService {
    // Check redirects before a code or search term can leave the disclosed service.
    private final class RedirectPolicy: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                        completionHandler: @escaping (URLRequest?) -> Void) {
            let sameOrigin = request.url?.scheme == "https" && request.url?.host == task.originalRequest?.url?.host
                && request.url?.port == task.originalRequest?.url?.port
            completionHandler(sameOrigin ? request : nil)
        }
    }

    private static let session = URLSession(configuration: .ephemeral, delegate: RedirectPolicy(), delegateQueue: nil)

    static func fetch<T: Decodable>(_ request: URLRequest, as type: T.Type) async throws -> T {
        let data = try await data(for: request)
        return try JSONDecoder().decode(type, from: data)
    }

    static func data(for request: URLRequest) async throws -> Data {
        let (data, http) = try await response(for: request)
        if http.statusCode == 404 { throw URLError(.resourceUnavailable) }
        guard http.statusCode == 200 else { throw URLError(.badServerResponse) }
        return data
    }

    static func response(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        var request = request
        request.timeoutInterval = 12
        request.setValue("WineCellar/1.0 (https://github.com/toitoitoi99/wine_cellar/issues)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, response.url?.host == request.url?.host else {
            throw URLError(.badServerResponse)
        }
        return (data, http)
    }
}

struct VintageWindow: Decodable, Equatable {
    struct Years: Decodable, Equatable { let start: Int; let end: Int }
    let name: String
    let producer: String?
    let vintage: Int
    let slug: String
    let optimalWindow: Years

    var url: URL { URL(string: "https://sommelierswindow.com/wine")!.appendingPathComponent(slug) }
    var citation: String {
        "Sommelier’s Window (sommelierswindow.com) · \(name) \(vintage) · \(optimalWindow.start)–\(optimalWindow.end) · AI estimate, moderate confidence"
    }

    private struct Envelope<T: Decodable>: Decodable {
        struct Result: Decodable { let structuredContent: T }
        let result: Result
    }

    private static func read<T: Decodable>(_ tool: String, arguments: [String: Any], as type: T.Type) async throws -> T {
        var request = URLRequest(url: URL(string: "https://sommelierswindow.com/api/mcp")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
        request.setValue("2025-06-18", forHTTPHeaderField: "MCP-Protocol-Version")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": ["name": tool, "arguments": arguments]
        ])
        return try await WineService.fetch(request, as: Envelope<T>.self).result.structuredContent
    }

    static func matches(_ search: WineSearch, name: String, producer: String?, vintage: Int?) -> Bool {
        guard let vintage, String(vintage) == search.vintage else { return false }
        let wine = Set(RetailMatch.words(name))
        let maker = Set(RetailMatch.words(producer ?? ""))
        let terms = Set(RetailMatch.words(search.identity))
        // A generic cuvée alone can't distinguish wineries, even when the provider returns one.
        guard !wine.isEmpty, maker.isSubset(of: terms) else { return false }
        return terms == wine.union(maker)
    }

    struct Candidate: Decodable {
        let name: String
        let producer: String?
        let vintage: Int?
        let slug: String
    }

    static func uniqueSlug(for search: WineSearch, in wines: [Candidate]) -> String? {
        let exact = wines.filter { matches(search, name: $0.name, producer: $0.producer, vintage: $0.vintage) }
        return exact.count == 1 ? exact.first?.slug : nil
    }

    static func lookup(_ search: WineSearch) async throws -> VintageWindow? {
        struct Results: Decodable { let wines: [Candidate]? }
        guard (2...120).contains(search.identity.count) else { return nil }
        // A vintage parameter can create a public analysis. Search WITHOUT it and filter locally.
        let result = try await read("search_wines", arguments: ["query": search.identity, "limit": 10], as: Results.self)
        guard let slug = uniqueSlug(for: search, in: result.wines ?? []) else { return nil }
        try Task.checkCancellation()
        let window = try await read("get_drinking_window", arguments: ["slug": slug], as: VintageWindow.self)
        guard window.slug == slug, matches(search, name: window.name, producer: window.producer, vintage: window.vintage),
              window.optimalWindow.start >= window.vintage, window.optimalWindow.end >= window.optimalWindow.start,
              window.optimalWindow.end <= 9999 else { return nil }
        return window
    }
}

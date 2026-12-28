import Foundation

enum WineService {
    // Check redirects before a barcode can leave the disclosed service.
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

    static func fetch<T: Decodable>(_ url: URL, as type: T.Type) async throws -> T {
        var request = URLRequest(url: url)
        request.timeoutInterval = 12
        request.setValue("WineCellar/1.0 (https://github.com/toitoitoi99/wine_cellar/issues)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, response.url?.host == request.url?.host else {
            throw URLError(.badServerResponse)
        }
        if http.statusCode == 404 { throw URLError(.resourceUnavailable) }
        guard http.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try JSONDecoder().decode(type, from: data)
    }
}

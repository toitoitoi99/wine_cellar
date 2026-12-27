import SwiftUI
import WebKit

@MainActor
final class RetailBrowser: NSObject, ObservableObject, WKNavigationDelegate {
    struct Preview: Identifiable {
        let id: Int
        let url: URL
        let product: RetailProduct
    }

    enum Stage {
        case loading, results(Int?, [WineCard]), differentStyle, product(Preview), message(String)
    }

    @Published private(set) var stage: Stage = .loading
    @Published private(set) var canGoBack = false
    let webView: WKWebView
    let original: WineSearch
    @Published private(set) var search: WineSearch
    private var searchURL: URL { search.url }
    private var canBroaden = true
    private var urlObservation: NSKeyValueObservation?
    private var readTask: Task<Void, Never>?
    private var revision = 0
    private var mayOpenExactResult = true
    private var started = false

    init(search: WineSearch) {
        original = search
        self.search = search
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        webView = WKWebView(frame: .zero, configuration: config)
        super.init()
        webView.navigationDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.allowsLinkPreview = false
        // pushState, replaceState and same-document Back don't necessarily call didFinish.
        urlObservation = webView.observe(\.url, options: [.new]) { [weak self] _, _ in
            Task { @MainActor [weak self] in self?.pageChanged() }
        }
    }

    func start() {
        guard !started else { return }
        started = true
        guard RetailStorefront.isSearch(searchURL) else {
            invalidate(.message("This is not a Vinmonopolet search URL.")); return
        }
        webView.load(URLRequest(url: searchURL))
    }

    func stop() {
        started = false
        readTask?.cancel()
        webView.stopLoading()
    }

    func pauseSuggestions() {
        canBroaden = false
        mayOpenExactResult = false
    }

    func chooseQuery(_ term: String) {
        guard let next = WineSearch(query: term, vintage: original.vintage, bottleStyle: original.style) else { return }
        pauseSuggestions()
        search = next
        invalidate(.loading)
        webView.load(URLRequest(url: searchURL))
    }

    func open(_ card: WineCard) {
        canBroaden = false
        mayOpenExactResult = false
        invalidate(.loading)
        webView.load(URLRequest(url: card.url))
    }

    func back() {
        canBroaden = false
        mayOpenExactResult = false
        invalidate(.loading)
        if webView.canGoBack { webView.goBack() }
        else if RetailStorefront.isSearch(searchURL) { webView.load(URLRequest(url: searchURL)) }
    }

    func retry() {
        invalidate(.loading)
        if let url = webView.url, RetailStorefront.mayBrowse(url) { webView.reload() }
        else if RetailStorefront.isSearch(searchURL) { webView.load(URLRequest(url: searchURL)) }
        else { invalidate(.message("This is not a Vinmonopolet search URL.")) }
    }

    private func invalidate(_ newStage: Stage) {
        revision += 1
        readTask?.cancel()
        stage = newStage
        canGoBack = webView.canGoBack || (webView.url != nil && webView.url != searchURL)
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url, RetailStorefront.mayBrowse(url),
              action.request.httpMethod == "GET", !action.shouldPerformDownload else {
            if action.targetFrame?.isMainFrame != false {
                invalidate(.message("Only public Vinmonopolet search and product pages open here. Choose another listing or go back."))
            }
            decisionHandler(.cancel); return
        }
        if action.targetFrame == nil {
            decisionHandler(.cancel)
            if action.navigationType == .linkActivated { webView.load(URLRequest(url: url)) }
            return
        }
        if action.targetFrame?.isMainFrame == true {
            if action.navigationType == .linkActivated || action.navigationType == .backForward { mayOpenExactResult = false }
            invalidate(.loading)
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse,
                 decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        let allowed = response.response.url.map(RetailStorefront.mayBrowse) == true && response.canShowMIMEType
            && response.response.mimeType == "text/html"
        if !allowed && response.isForMainFrame { invalidate(.message("The store did not return a public web page. Go back or retry.")) }
        decisionHandler(allowed ? .allow : .cancel)
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) { invalidate(.loading) }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { pageChanged() }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        handleFailure(error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { handleFailure(error) }

    private func handleFailure(_ error: Error) {
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled { return }
        invalidate(.message("Couldn’t open the store. Check your connection, then retry or close lookup."))
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        invalidate(.message("The store page closed unexpectedly. Retry to reopen it."))
    }

    private func pageChanged() {
        guard started else { return }
        invalidate(.loading)
        guard !webView.isLoading, let url = webView.url else { return }
        guard RetailStorefront.mayBrowse(url) else {
            invalidate(.message("This page is outside the storefront. Go back to search.")); return
        }
        let version = revision
        readTask = Task { [weak self] in
            // The storefront renders asynchronously after navigation, including its result count.
            // Retry only the current document. Never fetch another page to inspect its contents.
            for delay in [0, 250, 500, 1000, 2000, 4000] {
                if delay > 0 { try? await Task.sleep(for: .milliseconds(delay)) }
                guard !Task.isCancelled, let self, self.isCurrent(url, version) else { return }
                do {
                    if RetailPage.productID(url) != nil {
                        if let product = try await self.readProduct(url), self.isCurrent(url, version) {
                            self.stage = self.original.style.conflicts(with: product.name)
                                ? .differentStyle : .product(Preview(id: version, url: url, product: product))
                            return
                        }
                    } else if RetailStorefront.isSearch(url) {
                        guard let data = try await self.readVisible(Self.searchScript, url: url),
                              self.isCurrent(url, version) else { continue }
                        let count = data["total"] as? Int
                        // The storefront can briefly show a stale count during a search transition.
                        let rows = data["rows"] as? [[String]] ?? []
                        // The store has its own search field and back history. Never filter a
                        // corrected web search against the previous label or barcode.
                        let query = data["query"] as? String
                        let ownSearch = query == self.search.query
                        if !ownSearch, let query, let next = WineSearch(query: query, vintage: self.original.vintage, bottleStyle: self.original.style) {
                            self.pauseSuggestions()
                            self.search = next
                        }
                        let cards = WineCard.ranked(rows, for: self.search)
                        if ownSearch, self.canBroaden, count == 0 || !rows.isEmpty,
                           let next = self.search.broaderSearch(total: count, cards: cards) {
                            guard delay >= 500 else { continue }
                            self.search = next
                            self.invalidate(.loading)
                            self.webView.load(URLRequest(url: self.searchURL))
                            return
                        }
                        if cards.isEmpty, !rows.isEmpty, rows.contains(where: { $0.count == 4 && self.original.style.conflicts(with: $0[1]) }) {
                            self.stage = .differentStyle
                            return
                        }
                        self.stage = .results(count, cards)
                        // The store rewrites q with a sort suffix and adds searchType after rendering.
                        // Match the visible wine and vintage rather than the original URL spelling.
                        if ownSearch, self.mayOpenExactResult, count == 1, cards.count == 1 {
                            let links = rows.compactMap { row -> (URL, String)? in
                                guard row.count == 4, let url = URL(string: row[0]) else { return nil }
                                return (url, row[1])
                            }
                            if let exact = RetailMatch.automaticURL(name: self.search.identity, vintage: self.search.vintage, total: count, links: links) {
                                self.mayOpenExactResult = false
                                self.invalidate(.loading)
                                self.webView.load(URLRequest(url: exact)); return
                            }
                        }
                        if let count, count > 0, !rows.isEmpty { return }
                    } else {
                        self.stage = .message("Use the store search to open your bottle’s product page."); return
                    }
                } catch { /* A same-document transition may briefly have no readable content. */ }
            }
            guard let self, self.isCurrent(url, version) else { return }
            if case .results = self.stage { return }
            self.stage = .message("No readable listing details yet. Use the store below, retry after it loads, or go back to search.")
        }
    }

    private func isCurrent(_ url: URL, _ version: Int) -> Bool {
        started && version == revision && !webView.isLoading && webView.url == url
    }

    /// Re-read at acceptance: the store can change a listing in place, even at the same URL.
    func confirmedProduct(_ preview: Preview, mode: RetailImport) async -> RetailProduct? {
        guard isCurrent(preview.url, preview.id) else { return nil }
        let fresh = try? await readProduct(preview.url)
        guard isCurrent(preview.url, preview.id) else { return nil }
        let previous = preview.product
        guard let fresh, fresh.id == previous.id, fresh.name == previous.name, fresh.vintage == previous.vintage,
              fresh.volume == previous.volume, fresh.region == previous.region, fresh.producer == previous.producer,
              fresh.priceNOK == previous.priceNOK, fresh.advice == previous.advice,
              fresh.drinkFrom == previous.drinkFrom, fresh.drinkThrough == previous.drinkThrough,
              !mode.includesOffer || RetailMatch.review(name: search.identity, vintage: search.vintage, listingName: fresh.name, listingVintage: fresh.vintage).mayConfirm
        else { pageChanged(); return nil }
        return fresh
    }

    private func readProduct(_ url: URL) async throws -> RetailProduct? {
        guard let data = try await readVisible(Self.productScript, url: url),
              let title = data["title"] as? String, let text = data["text"] as? String else { return nil }
        // RetailPage also verifies the Varenummer printed on the page against the URL's item ID.
        return RetailPage.product(url: url, title: title, text: text)
    }

    private func readVisible(_ script: String, url: URL) async throws -> [String: Any]? {
        let value: Any = try await withCheckedThrowingContinuation { continuation in
            webView.evaluateJavaScript(script, in: nil, in: .defaultClient) { result in
                continuation.resume(with: result)
            }
        }
        guard let data = value as? [String: Any], let href = data["href"] as? String,
              URL(string: href) == url else { return nil }
        return data
    }

    // Read-only evaluations in WebKit's isolated client world. No page-world bridge,
    // injected observers, hidden fields, application state or network requests.
    private static let scriptStart = #"""
        (() => {
          const visible = e => e && e.getClientRects().length && getComputedStyle(e).visibility === 'visible';
          const main = [...document.querySelectorAll('main, [role="main"]')].find(visible);
          if (!main) return null;
        """#
    private static let productScript = scriptStart + #"""
          const heading = [...main.querySelectorAll('h1')].find(visible);
          return heading ? {href: location.href, title: heading.innerText, text: main.innerText} : null;
        })()
        """#
    private static let searchScript = scriptStart + #"""
          const count = main.innerText.match(/^\s*Varer\s*\(\s*(\d+)\s*\)\s*$/mi);
          const total = count ? Number(count[1]) : null;
          const rows = [...main.querySelectorAll('a[href*="/p/"]')]
            .filter(a => visible(a) && a.innerText.trim()).map(a => {
              const card = a.closest('li');
              const img = card?.querySelector('img');
              return [a.href, a.innerText.trim(), img?.currentSrc || img?.src || '', card?.innerText || ''];
            });
          const query = new URL(location.href).searchParams.get('q')?.split(':')[0];
          return {href: location.href, total, rows, query};
        })()
        """#
}

struct RetailWebPage: UIViewRepresentable {
    let webView: WKWebView
    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

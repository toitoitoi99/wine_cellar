import Foundation

/// Only the public storefront search, its home page and numeric product listings are browsable.
/// A product link may use either the short /p/ URL or its canonical category path.
enum RetailStorefront {
    private static func hasStoreOrigin(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "https" && url.host?.lowercased() == "www.vinmonopolet.no"
            && url.user == nil && url.password == nil && (url.port == nil || url.port == 443)
    }

    static func isSearch(_ url: URL) -> Bool {
        hasStoreOrigin(url) && ["/search", "/search/"].contains(url.path)
    }

    static func mayBrowse(_ url: URL) -> Bool {
        isSearch(url) || RetailPage.productID(url) != nil || (hasStoreOrigin(url) && ["", "/"].contains(url.path))
    }
}

enum RetailMatch: Equatable {
    case differentName, differentVintage, unverifiedVintage, needsReview, matchingVintage

    var mayConfirm: Bool { self == .needsReview || self == .matchingVintage }

    static func words(_ value: String) -> [String] {
        value.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                      locale: Locale(identifier: "en_US_POSIX"))
            .split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    static func titleYear(_ title: String) -> String? {
        title.firstMatch(of: #/(?:^|\s)\(?((?:18|19|20)\d{2})\)?\s*$/#).map { String($0.1) }
    }

    private static func nameWords(_ name: String, removingYear year: String) -> [String] {
        var result = words(name)
        if result.last == year { result.removeLast() }
        return result
    }

    static func review(name: String, vintage: String, listingName: String, listingVintage: String?) -> Self {
        if WineStyle(name).conflicts(with: listingName) { return .differentName }
        let bottleYear = vintage.trimmingCharacters(in: .whitespacesAndNewlines)
        let year = listingVintage?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if let printed = titleYear(listingName), printed != year { return .unverifiedVintage }
        if !bottleYear.isEmpty {
            guard !year.isEmpty else { return .unverifiedVintage }
            guard year == bottleYear else { return .differentVintage }
        }
        let bottle = nameWords(name, removingYear: year)
        let listed = nameWords(listingName, removingYear: year)
        if !bottleYear.isEmpty, !bottle.isEmpty, bottle == listed { return .matchingVintage }
        // A producer prefix or an abbreviated label needs the owner's confirmation.
        guard !bottle.isEmpty, !Set(bottle).isDisjoint(with: listed) else { return .differentName }
        return .needsReview
    }

    /// The count is the site's *total*, not the number of cards currently rendered on screen.
    /// Image and title links for the same product are common; never pick between distinct URLs.
    static func automaticURL(name: String, vintage: String, total: Int?, links: [(URL, String)]) -> URL? {
        let year = vintage.trimmingCharacters(in: .whitespacesAndNewlines)
        guard total == 1, year.utf8.count == 4, year.utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
        var candidate: URL?
        var exactTitle = false
        for (url, title) in links where RetailPage.productID(url) != nil {
            guard candidate == nil || candidate == url else { return nil }
            candidate = url
            guard !title.isEmpty else { continue }
            guard words(title).last == year,
                  review(name: name, vintage: year, listingName: title, listingVintage: year) == .matchingVintage
            else { return nil }
            exactTitle = true
        }
        return exactTitle ? candidate : nil
    }
}

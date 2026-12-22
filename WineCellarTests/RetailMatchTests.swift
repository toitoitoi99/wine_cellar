import XCTest
@testable import WineCellar

final class RetailMatchTests: XCTestCase {
    func testOnlyOneExactWineAndVintageCanOpenAutomatically() {
        let url = URL(string: "https://www.vinmonopolet.no/p/10878701")!
        let second = URL(string: "https://www.vinmonopolet.no/p/5405001")!
        let title = "Domaine des Prés 2022"
        let links = [(url, ""), (url, title)]
        func select(_ count: Int?, _ year: String, _ results: [(URL, String)]) -> URL? {
            RetailMatch.automaticURL(name: "Domaine des Pres", vintage: year, total: count, links: results)
        }
        XCTAssertEqual(select(1, "2022", links), url)
        XCTAssertNil(select(2, "2022", links))
        XCTAssertNil(select(nil, "2022", links))
        XCTAssertNil(select(1, "2021", links))
        XCTAssertNil(select(1, "", links))
        XCTAssertNil(select(1, "2022", links + [(second, title)]))
        XCTAssertNil(select(1, "2022", [(url, "Domaine des Prés Réserve 2022")]))
    }

    func testKnownVintageRequiresVerifiedMatchEvenIfNameIsSimilar() {
        func review(_ name: String, _ vintage: String, _ listing: String?) -> RetailMatch {
            RetailMatch.review(name: name, vintage: vintage, listingName: "Dom. Hatzimichalis Assyrtiko 2024", listingVintage: listing)
        }
        XCTAssertEqual(review("Assyrtiko", "2024", "2024"), .needsReview)
        XCTAssertEqual(review("Hatzimichalis", "", "2024"), .needsReview)
        XCTAssertFalse(review("Assyrtiko", "2023", "2024").mayConfirm)
        XCTAssertFalse(review("Assyrtiko", "2023", nil).mayConfirm)
        XCTAssertFalse(review("Barolo", "2024", "2024").mayConfirm)
    }
}

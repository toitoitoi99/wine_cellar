import XCTest
@testable import WineCellar

final class LabelSearchTests: XCTestCase {
    func testInternationalSearchExcludesPrivateTextAndDoesNotRequireVintage() throws {
        var draft = BottleDraft()
        draft.name = "Clos Blanc Pinot Gris Grande Réserve"
        draft.producer = "Morel"
        draft.recognizedText = "Private inscription"
        draft.drinkingNote = "My note"
        for vintage in ["", "2018"] {
            draft.vintage = vintage
            let search = try XCTUnwrap(WineSearch(draft))
            let url = try XCTUnwrap(LabelDestination.international.url(for: search.identity))
            XCTAssertEqual(url.host, "www.vivino.com")
            let fields = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
            XCTAssertEqual(fields?.count, 1)
            XCTAssertEqual(fields?.first?.name, "search_term")
            let query = try XCTUnwrap(fields?.first?.value)
            XCTAssertEqual(query, "Morel Clos Blanc Pinot Gris Grande Réserve")
        }
    }

    func testInternationalQueryKeepsProducerOnceAndDropsBottlingText() throws {
        var draft = BottleDraft()
        draft.producer = "Domaine Morel"
        draft.name = "Domaine Morel Chablis 2020 Mis en bouteille au domaine"
        XCTAssertEqual(try XCTUnwrap(WineSearch(draft)).identity, "Domaine Morel Chablis")
        draft.name = ""
        XCTAssertEqual(try XCTUnwrap(WineSearch(draft)).identity, "Domaine Morel")
    }

    func testWebsiteCorrectionsAreSingleParametersAndBlankSearchesStayLocal() throws {
        for destination in [LabelDestination.vinmonopolet, .international] {
            XCTAssertNil(destination.url(for: "  \n"))
            let term = "A & B + Réserve #1?"
            let url = try XCTUnwrap(destination.url(for: " \(term) "))
            XCTAssertEqual(url.host, destination == .international ? "www.vivino.com" : "www.vinmonopolet.no")
            XCTAssertTrue(url.absoluteString.contains("%2B"))
            XCTAssertNil(url.fragment)
            let fields = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
            XCTAssertEqual(fields, [URLQueryItem(name: destination == .international ? "search_term" : "q", value: term)])
        }
    }
}

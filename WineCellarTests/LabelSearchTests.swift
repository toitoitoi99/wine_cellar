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
            XCTAssertEqual(search.identity, "Morel Clos Blanc Pinot Gris Grande Réserve")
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

    func testStoreCorrectionIsASingleParameter() {
        let term = "A & B + Réserve #1?"
        let url = WineSearch.url(for: term)
        XCTAssertEqual(url.host, "www.vinmonopolet.no")
        XCTAssertTrue(url.absoluteString.contains("%2B"))
        XCTAssertNil(url.fragment)
        let fields = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
        XCTAssertEqual(fields, [URLQueryItem(name: "q", value: term)])
    }

    func testOverlappingIdentitiesUseAliasesNotSimilarNames() {
        let local = CatalogueWine(name: "Reserve", producer: "Maison", region: "Alsace", country: "France", lwins: ["1023456"])
        let alias = CatalogueWine(name: "Réserve", producer: "Maison", region: "", country: "",
                                  lwins: ["1023457", "1023456"], elid: "FR-ALS-AAAA01")
        let distinct = CatalogueWine(name: "Reserve", producer: "Maison", region: "", country: "",
                                     lwins: [], elid: "FR-ALS-AAAA02")
        XCTAssertEqual(CatalogueWine.additionalMatches([alias, distinct, distinct], beyond: [local]), [distinct])
    }

    func testCatalogueCanFillGapsWithoutErasingDesignationOrChangingVintage() {
        var draft = BottleDraft()
        draft.name = "Pinot Gris Grande Réserve"
        draft.vintage = "2019"
        draft.drinkingNote = "Personal note"
        draft.priceLow = "30"
        let match = CatalogueWine(name: "Pinot Gris", producer: "Morel", region: "Alsace", country: "France", lwins: ["1023456"])
        draft.applyCatalogueWine(match, replaceName: false, replaceProducer: false, replaceRegion: false)
        XCTAssertEqual(draft.name, "Pinot Gris Grande Réserve")
        XCTAssertEqual(draft.producer, "Morel")
        XCTAssertEqual(draft.region, "Alsace, France")
        XCTAssertEqual(draft.vintage, "2019")
        XCTAssertEqual(draft.drinkingNote, "Personal note")
        XCTAssertEqual(draft.priceLow, "30")
        XCTAssertNotNil(draft.drinkingPlan(year: 2026).estimate)
        draft.drinkFrom = "2023"
        draft.drinkThrough = "2031"
        draft.applyCatalogueWine(match, replaceName: true, replaceProducer: false, replaceRegion: false)
        XCTAssertEqual(draft.name, "Pinot Gris")
        XCTAssertEqual(draft.drinkingPlan(year: 2026).window, "2023–2031")
    }

    func testCatalogueCannotReassignExistingListingOrInventAYear() {
        var draft = BottleDraft()
        draft.name = "Chablis"
        draft.producer = "Morel"
        draft.retailReference = RetailReference(productID: "123", name: "Chablis", vintage: nil, volume: nil,
                                                priceNOK: "200", advice: nil, checkedOn: .now)
        let other = CatalogueWine(name: "Barolo", producer: "Other", region: "", country: "", lwins: ["1023457"])
        draft.applyCatalogueWine(other, replaceName: true, replaceProducer: true, replaceRegion: true)
        XCTAssertEqual(draft.name, "Chablis")
        XCTAssertEqual(draft.producer, "Morel")
        XCTAssertEqual(draft.vintage, "")
        XCTAssertEqual(draft.retailReference?.productID, "123")
    }
}

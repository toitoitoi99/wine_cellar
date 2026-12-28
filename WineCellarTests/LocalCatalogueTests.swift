import XCTest
@testable import WineCellar

final class LocalCatalogueTests: XCTestCase {
    func testGrangeAndReservaAreBaseWinesNotVintages() async throws {
        let grange = try await LocalCatalogue.shared.search("Penfolds Grange 2015")
        XCTAssertEqual(grange.first, CatalogueWine(name: "Grange", producer: "Penfolds",
                                                  region: "South Australia", country: "Australia", lwins: ["1004285"]))
        let campo = try await LocalCatalogue.shared.search("Campo Viejo Reserva")
        XCTAssertEqual(campo.first, CatalogueWine(name: "Reserva", producer: "Campo Viejo",
                                                 region: "Rioja", country: "Spain", lwins: ["1399662"]))
    }

    func testGrapeOutweighsExactVineyardSpellingWithoutInventingReserveTier() async throws {
        let results = try await LocalCatalogue.shared.search("Jean Paul Schmitt Rittersberg Pinot Gris Grande Réserve 2019")
        XCTAssertEqual(results.first, CatalogueWine(name: "Ritterseberg Pinot Gris", producer: "Jean-Paul Schmitt",
                                                   region: "Alsace", country: "France", lwins: ["2547048"]))
        XCTAssertTrue(results.allSatisfy { $0.name.contains("Pinot Gris") })
    }

    func testAccentsPartialWordsAndLabelNoise() async throws {
        let champagne = try await LocalCatalogue.shared.search("DOM PÉRIGNON")
        XCTAssertEqual(champagne.first?.lwins, ["1082656"])
        let partial = try await LocalCatalogue.shared.search("Penfo\nGrang 2018 ESTATE BOTTLED 75cl")
        XCTAssertEqual(partial.first?.lwins, ["1004285"])
    }

    func testProducerAloneReturnsMultipleWinesWithoutOtherProducers() async throws {
        let results = try await LocalCatalogue.shared.search("Jean-Paul Schmitt")
        XCTAssertTrue(results.allSatisfy { $0.producer == "Jean-Paul Schmitt" })
        XCTAssertTrue(results.contains { $0.lwins == ["2547048"] })
        XCTAssertTrue(results.contains { $0.lwins == ["1240049"] })
    }

    func testAppellationClassificationAndVineyardSurviveEvenWithoutCuvee() async throws {
        let results = try await LocalCatalogue.shared.search("Coffinet-Duvernay Chassagne-Montrachet Fairendes")
        XCTAssertEqual(results.first?.lwins, ["1595875"])
        XCTAssertEqual(results.first?.name, "Chassagne-Montrachet Premier Cru, Les Fairendes")
    }

    func testUnknownProducerDoesNotFallBackToGenericLabelText() async throws {
        for query in ["qxzzvfn", "Qxzzvfn Pinot Noir Grande Réserve", "2019 75cl"] {
            let results = try await LocalCatalogue.shared.search(query)
            XCTAssertTrue(results.isEmpty, query)
        }
    }
}

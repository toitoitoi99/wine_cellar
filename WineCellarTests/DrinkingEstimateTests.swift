import XCTest
@testable import WineCellar

final class DrinkingEstimateTests: XCTestCase {
    private func estimate(_ name: String, producer: String = "", region: String = "",
                          vintage: String = "2018", currentYear: Int = 2026) -> DrinkingEstimate? {
        DrinkingEstimate.estimate(name: name, producer: producer, region: region,
                                  vintage: vintage, currentYear: currentYear)
    }

    func testRequiresOnePlausibleVintageEvenWhenNameContainsAYear() {
        for year in ["", "NV", "0000", "1799", "18", "02018", "2018/19", "2018?", "2027"] {
            XCTAssertNil(estimate("Barolo 2018", vintage: year), year)
        }
        XCTAssertNil(estimate("Champagne N.V."))
        XCTAssertNil(estimate("Non-vintage Champagne"))
        XCTAssertEqual(estimate("Beaujolais Nouveau", vintage: " 2026\n")?.from, 2026)
    }

    func testWindowStaysAnchoredToHarvestEvenWhenPast() throws {
        let fresh = try XCTUnwrap(estimate("Rosé de Provence", currentYear: 2018))
        XCTAssertEqual(fresh, estimate("Rosé de Provence", currentYear: 2026))
        XCTAssertLessThan(fresh.through, 2026)
        let later = try XCTUnwrap(estimate("Rosé de Provence", vintage: "2024"))
        XCTAssertEqual(later.from - fresh.from, 6)
        XCTAssertEqual(later.through - fresh.through, 6)
    }

    func testDoesNotGuessFromBrandBroadRegionOrPartialMatches() {
        for name in ["", "Reserve", "Red Hill", "White House", "Rosendale", "Merlotta", "Barolotto", "Pinot"] {
            XCTAssertNil(estimate(name, producer: "Château La Rose", region: "France"), name)
        }
        XCTAssertNil(estimate("Reserve", producer: "Produttori del Barbaresco", region: "Piedmont"))
        XCTAssertNil(estimate("Pinot", region: "Noir"))
        XCTAssertEqual(estimate("Produttori del Barbaresco Langhe Nebbiolo", producer: "Produttori del Barbaresco"),
                       estimate("Langhe Nebbiolo"))
    }

    func testSpecificDesignationOutranksGrapeAndGenericRegion() throws {
        let riserva = try XCTUnwrap(estimate("Nebbiolo Riserva", region: "Barolo, Piemonte"))
        XCTAssertEqual(riserva.from, 2025)
        XCTAssertEqual(riserva.through, 2035)
        XCTAssertTrue(riserva.reason.contains("Barolo"))
        let ordinary = try XCTUnwrap(estimate("Barolo"))
        XCTAssertLessThan(ordinary.from, riserva.from)
        let crianza = try XCTUnwrap(estimate("Tempranillo Crianza", region: "Rioja"))
        let granReserva = try XCTUnwrap(estimate("Tempranillo Gran-Reserva", region: "Rioja"))
        XCTAssertGreaterThan(granReserva.from, crianza.from)
        XCTAssertGreaterThan(granReserva.through, crianza.through)
    }

    func testNormalizesAccentsPunctuationAndCaseWithoutLosingGrapeDistinctions() throws {
        let rhone = try XCTUnwrap(estimate("CHÂTEAUNEUF-DU-PAPE"))
        XCTAssertEqual(rhone, estimate("Domaine", region: "Chateauneuf du Pape"))
        let white = try XCTUnwrap(estimate("Sauvignon\nBlanc"))
        let red = try XCTUnwrap(estimate("Cabernet-Sauvignon"))
        XCTAssertLessThan(white.through, red.through)
        let island = try XCTUnwrap(estimate("Assyrtiko", region: "Santorini"))
        let blend = try XCTUnwrap(estimate("Assyrtiko Sauvignon Blanc", region: "Central Greece"))
        XCTAssertGreaterThan(island.through, blend.through)
    }

    func testAlsacePinotGrisCanAgeLongerThanFreshPinotGrigio() throws {
        let alsace = try XCTUnwrap(estimate("Rittersberg PINOT GRIS GRANDE RÉSERVE", region: "ALSACE", vintage: "2019"))
        XCTAssertLessThanOrEqual(alsace.from, 2026)
        XCTAssertGreaterThan(alsace.through, 2026)
        let fresh = try XCTUnwrap(estimate("Pinot Grigio", region: "Veneto", vintage: "2019"))
        XCTAssertLessThan(fresh.through, 2026)
        XCTAssertEqual(fresh, estimate("Pinot Gris", vintage: "2019"))
    }

    func testStyleOverridesGrapeAndMoreGeneralStyle() throws {
        let still = try XCTUnwrap(estimate("Pinot Noir Rosé"))
        let champagne = try XCTUnwrap(estimate("Pinot Noir Rosé", region: "Champagne"))
        XCTAssertLessThan(still.through, champagne.from)
        let lateBottled = try XCTUnwrap(estimate("Late Bottled Vintage Port"))
        let vintage = try XCTUnwrap(estimate("Vintage Port"))
        XCTAssertLessThan(lateBottled.through, vintage.from)
        XCTAssertNil(estimate("10 Year Old Tawny Port"))
        let white = try XCTUnwrap(estimate("Hvitvin"))
        XCTAssertEqual(white, estimate("White wine"))
        let red = try XCTUnwrap(estimate("Rødvin"))
        XCTAssertGreaterThan(red.through, white.through)
    }

    func testNamesSharedAcrossStylesNeedMoreThanARegion() throws {
        XCTAssertNil(estimate("Reserve", region: "Bordeaux"))
        let white = try XCTUnwrap(estimate("Bordeaux Blanc"))
        let red = try XCTUnwrap(estimate("Bordeaux Rouge"))
        XCTAssertLessThan(white.through, red.through)
        let sweet = try XCTUnwrap(estimate("Vin Santo del Chianti"))
        let dry = try XCTUnwrap(estimate("Chianti"))
        XCTAssertGreaterThan(sweet.through, dry.through)
        XCTAssertNil(estimate("Barolo Chinato"))
    }
}

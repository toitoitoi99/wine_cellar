import XCTest
@testable import WineCellar

final class WineLookupTests: XCTestCase {
    func testExternalLinkUsesOnlyReviewedFieldsAndEscapesPunctuation() throws {
        var draft = BottleDraft()
        draft.name = "  Cuvée + 1 & 2 (2018) "
        draft.producer = "Émile"
        draft.vintage = "2024"
        draft.recognizedText = "Address + private text"
        draft.drinkingNote = "My own note"
        let search = try XCTUnwrap(WineSearch(draft))
        XCTAssertEqual(search.query, "Cuvée + 1 & 2 2024")
        XCTAssertEqual(search.url.absoluteString, "https://www.vinmonopolet.no/search?q=Cuv%C3%A9e%20%2B%201%20%26%202%202024")
        draft.name = "2024"
        draft.producer = ""
        XCTAssertNil(WineSearch(draft))
        draft.producer = "Hatzimichalis"
        XCTAssertEqual(try XCTUnwrap(WineSearch(draft)).query, "Hatzimichalis 2024")
        draft.name = "Dom. Hatzimichalis Assyrtiko Sauvignon Blanc 2024"
        XCTAssertEqual(try XCTUnwrap(WineSearch(draft)).query, "Hatzimichalis 2024")
    }

    func testQueryRemovesRepeatedProducerAndBottlingText() throws {
        var draft = BottleDraft()
        draft.producer = "Domaine Morel"
        draft.name = "Morel Chablis 2020 Mis en bouteille au domaine"
        XCTAssertEqual(try XCTUnwrap(WineSearch(draft)).query, "Chablis")
        draft.name = "Chablis 750 ml 13% vol."
        XCTAssertEqual(try XCTUnwrap(WineSearch(draft)).query, "Chablis")
    }

    func testProducerSearchOmitsWineryBusinessPrefix() throws {
        var draft = BottleDraft()
        for maker in ["Azienda Vinicola Palladino", "Az. Vin. Palladino"] {
            draft.producer = maker
            XCTAssertEqual(try XCTUnwrap(WineSearch(draft)).query, "Palladino")
        }
    }

    func testShortSearchKeepsMultiwordNamesAndOmitsInvalidYears() throws {
        var draft = BottleDraft()
        draft.name = "Les Terrasses Pinot Gris Grande Réserve"
        draft.producer = "Domaine Morel"
        for year in ["", "NV", "2019 on back"] {
            draft.vintage = year
            XCTAssertEqual(try XCTUnwrap(WineSearch(draft)).query, "Les Terrasses")
        }
        draft.vintage = "2019"
        let search = try XCTUnwrap(WineSearch(draft))
        XCTAssertEqual(search.query, "Les Terrasses 2019")
    }

    func testCorrectingSavedVintageRemovesStaleOfferButPreservesPersonalEdits() {
        var draft = BottleDraft()
        draft.vintage = "2018"
        draft.currency = "NOK"
        draft.priceLow = "169.90"
        draft.priceHigh = "169.90"
        draft.drinkFrom = "2026"
        draft.drinkThrough = "2032"
        draft.drinkingNote = "Drikk 2026–2032"
        draft.retailReference = RetailReference(productID: "11", name: "Campo Viejo Reserva 2018",
                                                vintage: draft.vintage, volume: "75 cl", priceNOK: draft.priceLow,
                                                advice: draft.drinkingNote, checkedOn: .now)
        var personal = draft
        draft.useLabelVintage("2015")
        XCTAssertEqual(draft.vintage, "2015")
        XCTAssertNil(draft.retailReference)
        XCTAssertTrue(draft.priceLow.isEmpty && draft.priceHigh.isEmpty)
        XCTAssertTrue(draft.drinkingNote.isEmpty && draft.drinkFrom.isEmpty && draft.drinkThrough.isEmpty)
        personal.priceLow = "145"
        personal.drinkThrough = "2028"
        personal.drinkingNote = "Birthday"
        personal.useLabelVintage("2015")
        XCTAssertEqual(personal.priceLow, "145")
        XCTAssertEqual(personal.drinkThrough, "2028")
        XCTAssertEqual(personal.drinkingNote, "Birthday")
    }

    func testBarcodeStyleComparisonAllowsSynonymsAndPartialBlends() {
        XCTAssertFalse(WineStyle("Pinot Gris").conflicts(with: "Pinot Grigio"))
        XCTAssertFalse(WineStyle("Sauvignon Blanc").conflicts(with: "Sauvignon Blanc Sémillon"))
        XCTAssertFalse(WineStyle("Chardonnay").conflicts(with: "Chablis"))
    }

    func testRegionalLinkUsesOnlyTheChartPath() throws {
        var draft = BottleDraft()
        draft.producer = "Jean-Paul Schmitt"
        draft.name = "Rittersberg PINOT GRIS GRANDE RÉSERVE"
        draft.region = "Alsace, France"
        draft.vintage = "2019"
        draft.recognizedText = "Private label text\nRiesling"
        draft.drinkingNote = "Birthday gift"
        let chart = try XCTUnwrap(RegionalGuide.match(draft))
        XCTAssertEqual(chart.url.absoluteString, "https://cavisteapp.com/appellations/alsace-pinot-gris.html")
    }

    func testRegionalGuideDoesNotGuessFromProducerTranscriptionOrMixedStyles() {
        var draft = BottleDraft()
        draft.producer = "Produttori del Barbaresco"
        draft.name = "Produttori del Barbaresco Langhe Nebbiolo"
        XCTAssertNil(RegionalGuide.match(draft))
        draft.name = "Barolo Riserva"
        XCTAssertEqual(RegionalGuide.match(draft), .barolo)
        draft.region = "Alsace"
        draft.recognizedText = "PINOT GRIS"
        for name in ["Rittersberg", "Pinot Gris Riesling", "Pinot Gris Vendanges Tardives", "Barolo", "Crémant Pinot Noir"] {
            draft.name = name
            XCTAssertNil(RegionalGuide.match(draft), name)
        }
        draft.name = "Pinot Gris"
        draft.region = "Oregon"
        XCTAssertNil(RegionalGuide.match(draft))
        draft.name = "Chablis 1er Cru"
        draft.region = "Bourgogne"
        XCTAssertEqual(RegionalGuide.match(draft), .chablisPremier)
    }

    func testGrapeOnAnotherLabelLineProvidesOnlyLocalGuidance() throws {
        var draft = BottleDraft()
        draft.name = "Stone Hill"
        draft.vintage = "2020"
        draft.recognizedText = "Stone Hill\nCabernet Sauvignon\n2020"
        XCTAssertNotNil(draft.drinkingPlan(year: 2026).estimate)
        XCTAssertEqual(try XCTUnwrap(WineSearch(draft)).query, "Stone Hill 2020")
        draft.recognizedText += "\nChardonnay"
        XCTAssertNil(draft.drinkingPlan(year: 2026).estimate)
    }

    func testEstimateDrivesGroupingButYieldsToPersonalAndRetailGuidance() throws {
        var draft = BottleDraft()
        draft.name = "Barolo Riserva"
        draft.vintage = "2018"
        let bottle = Bottle(draft)
        let prediction = try XCTUnwrap(bottle.drinkingPlan(year: 2026).estimate)
        XCTAssertNil(bottle.drinkingWindow)
        XCTAssertEqual(DrinkingStatus(bottle, year: prediction.from - 1), .later)
        XCTAssertEqual(DrinkingStatus(bottle, year: prediction.from), .ready)
        XCTAssertEqual(DrinkingStatus(bottle, year: prediction.through + 1), .past)
        bottle.drinkingNote = "Drikkeklar nå, men kan også lagres"
        XCTAssertEqual(DrinkingStatus(bottle, year: prediction.from - 1), .ready)
        bottle.drinkFrom = "2030"
        XCTAssertEqual(DrinkingStatus(bottle, year: 2026), .later)
        bottle.drinkingNote = ""
        XCTAssertNil(bottle.drinkingPlan(year: 2026).estimate)
    }
}

import XCTest
@testable import WineCellar

final class WineLookupTests: XCTestCase {
    func testSearchUsesOnlyProposedFieldsAndOffersShorterFallbacks() throws {
        var draft = BottleDraft()
        draft.name = "Assyrtiko Sauvignon Blanc (2018)"
        draft.producer = "Domaine Hatzimichalis"
        draft.recognizedText = "Address + private text"
        let search = try XCTUnwrap(WineSearch(draft))
        XCTAssertEqual(search.terms.first, "Domaine Hatzimichalis Assyrtiko Sauvignon Blanc")
        XCTAssertTrue(search.terms.contains("Hatzimichalis Assyrtiko"))
        XCTAssertTrue(search.terms.contains("Domaine Hatzimichalis"))
        XCTAssertFalse(search.terms.contains { $0.contains("private") || $0.contains("2018") })
        XCTAssertEqual(search.terms.count, Set(search.terms).count)
    }

    func testQueryRemovesRepeatedProducerAndBottlingText() throws {
        var draft = BottleDraft()
        draft.producer = "Domaine Morel"
        draft.name = "Morel Chablis 2020 Mis en bouteille au domaine"
        XCTAssertEqual(try XCTUnwrap(WineSearch(draft)).query, "Chablis")
        draft.name = "Chablis 750 ml 13% vol."
        XCTAssertEqual(try XCTUnwrap(WineSearch(draft)).query, "Chablis")
    }

    func testWineryBusinessPrefixIsNotTheProducerSearchTerm() throws {
        var draft = BottleDraft()
        draft.name = "Barolo"
        for maker in ["Azienda Vinicola Palladino", "Az. Vin. Palladino"] {
            draft.producer = maker
            let terms = try XCTUnwrap(WineSearch(draft)).terms
            XCTAssertEqual(terms.first, "Barolo")
            XCTAssertTrue(terms.contains("Palladino Barolo"))
            XCTAssertFalse(terms.contains("Vinicola Barolo"))
        }
    }

    func testShortSearchRetriesWithoutYearWhenOnlyTheWrongWineAppears() throws {
        var draft = BottleDraft()
        draft.name = "Rittersberg Pinot Gris Grande Réserve"
        draft.producer = "Jean-Paul Schmitt"
        draft.vintage = "2019"
        draft.recognizedText = "Private label text"
        let search = try XCTUnwrap(WineSearch(draft))
        XCTAssertEqual(search.url.absoluteString, "https://www.vinmonopolet.no/search?q=Rittersberg%202019")
        let rows = [["https://www.vinmonopolet.no/p/11", "Jean-Paul Schmitt Ritterberg Les Pierres Blanches Riesling 2019", "", ""]]
        let cards = WineCard.ranked(rows, for: search)
        XCTAssertTrue(cards.isEmpty)
        let retry = try XCTUnwrap(search.broaderSearch(total: 1, cards: cards))
        XCTAssertEqual(retry.query, "Rittersberg")
        XCTAssertEqual(retry.vintage, "2019")
        XCTAssertTrue(WineCard.ranked(rows, for: retry).isEmpty)
        XCTAssertNil(retry.broaderSearch(total: 1, cards: []))
        XCTAssertEqual(search.broaderSearch(total: 0, cards: [])?.query, "Rittersberg")
        XCTAssertNil(search.broaderSearch(total: nil, cards: []))
        let edited = try XCTUnwrap(WineSearch(query: "Rittersberg", vintage: "2019"))
        XCTAssertEqual(edited.query, "Rittersberg")
        XCTAssertNil(edited.broaderSearch(total: 0, cards: []))
    }

    func testShortSearchKeepsMultiwordNamesAndProducerRanking() throws {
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
        let rows = [["https://www.vinmonopolet.no/p/13", "Other Les Terrasses 2019", "", ""],
                    ["https://www.vinmonopolet.no/p/14", "Domaine Morel Les Terrasses Pinot Gris Grande Réserve 2019", "", ""]]
        let cards = WineCard.ranked(rows, for: search)
        XCTAssertEqual(cards.first?.id, "14")
        XCTAssertNil(search.broaderSearch(total: 2, cards: cards))
        XCTAssertEqual(search.identity, "Domaine Morel Les Terrasses Pinot Gris Grande Réserve")
        XCTAssertNil(RetailMatch.automaticURL(name: search.identity, vintage: search.vintage, total: 1,
                                             links: [(URL(string: rows[0][0])!, "Les Terrasses 2019")]))
    }

    func testCorrectionReplacesBadScanForRankingAndReviewButKeepsVintage() throws {
        let search = try XCTUnwrap(WineSearch(query: "  Campo   Viejo Reserva ", vintage: "2015"))
        let rows = [
            ["https://www.vinmonopolet.no/p/10", "Chablis 2015", "", ""],
            ["https://www.vinmonopolet.no/p/11", "Campo Viejo Blanco 2015", "", ""],
            ["https://www.vinmonopolet.no/p/12", "Campo Viejo Reserva 2018", "", ""]
        ]
        let cards = WineCard.ranked(rows, for: search)
        XCTAssertEqual(cards.map(\.id), ["12", "11"])
        XCTAssertEqual(RetailMatch.review(name: search.terms[0], vintage: search.vintage, listingName: rows[2][1], listingVintage: "2018"), .differentVintage)
        XCTAssertEqual(search.terms, ["Campo Viejo Reserva"])
        XCTAssertNil(WineSearch(query: " − ", vintage: ""))
        let escaped = try XCTUnwrap(WineSearch(query: "A+B & C", vintage: ""))
        XCTAssertTrue(escaped.url.absoluteString.contains("A%2BB%20%26%20C"))
    }

    func testCardsDeduplicatePreferVintageAndRejectForeignImages() throws {
        var draft = BottleDraft()
        draft.name = "Campo Viejo Reserva"
        draft.vintage = "2018"
        let rows = [
            ["https://www.vinmonopolet.no/p/1351801", "Campo Viejo Gran Reserva", "https://other.test/1351801-1.jpg", "Kr 149,9075 cl"],
            ["https://www.vinmonopolet.no/p/344401", "Campo Viejo Reserva 2018", "https://bilder.vinmonopolet.no/cache/600x600-0/344401-1.jpg", "Kr 1 399,9075 cl"],
            ["https://other.test/p/1", "Campo Viejo Reserva 2018", "", ""],
            ["https://www.vinmonopolet.no/p/3", "Another wine 2018", "", ""]
        ]
        let cards = WineCard.ranked(rows + rows, for: try XCTUnwrap(WineSearch(draft)))
        XCTAssertEqual(cards.map(\.id), ["344401", "1351801"])
        XCTAssertEqual(cards.first?.price, "Kr 1 399,90")
        XCTAssertNotNil(cards.first?.image)
        XCTAssertNil(cards.last?.image)
    }

    func testYearAloneCannotMatchAndConflictingStoreYearsCannotSupplyAnOffer() throws {
        let search = try XCTUnwrap(WineSearch(query: "Campo Viejo Reserva 2015", vintage: "2015"))
        let cards = WineCard.ranked([
            ["https://www.vinmonopolet.no/p/10", "Another wine 2015", "", ""],
            ["https://www.vinmonopolet.no/p/11", "Campo Viejo Reserva 2018", "", ""],
            ["https://www.vinmonopolet.no/p/12", "Campo Viejo Reserva (2015)", "", ""]
        ], for: search)
        XCTAssertEqual(cards.filter(\.matchesVintage).map(\.id), ["12"])
        XCTAssertEqual(cards.filter { !$0.matchesVintage }.map(\.id), ["11"])
        let title = "Campo Viejo Reserva 2018"
        XCTAssertEqual(RetailMatch.review(name: "Reserva", vintage: "2015", listingName: title, listingVintage: "2015"), .unverifiedVintage)
        var draft = BottleDraft()
        draft.vintage = "2015"
        draft.applyRetailSuggestion(RetailProduct(id: "11", name: title, vintage: "2015", volume: "75 cl", priceNOK: "169.90",
                                                 advice: "Drikkeklar nå", drinkFrom: nil, drinkThrough: nil))
        XCTAssertNil(draft.retailReference)
        XCTAssertTrue(draft.priceLow.isEmpty)
        XCTAssertTrue(draft.drinkingNote.isEmpty)
    }

    func testCorrectingSavedVintageRemovesStaleOfferButPreservesPersonalEdits() {
        let listing = RetailProduct(id: "11", name: "Campo Viejo Reserva 2018", vintage: "2018", volume: "75 cl",
                                    priceNOK: "169.90", advice: "Drikk 2026–2032", drinkFrom: "2026", drinkThrough: "2032")
        var draft = BottleDraft()
        draft.applyRetailSuggestion(listing)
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

    func testSameEstateAndSiteCannotSubstituteAnotherGrapeOrReserveTier() throws {
        var draft = BottleDraft()
        draft.producer = "Jean-Paul Schmitt"
        draft.name = "Rittersberg Pinot Gris Grande Réserve"
        draft.vintage = "2019"
        let names = ["Jean-Paul Schmitt Rittersberg Grande Réserve Pinot Noir 2020",
                     "Jean-Paul Schmitt Rittersberg Réserve Personnelle Pinot Gris 2016",
                     "Jean-Paul Schmitt Rittersberg Riesling 2019",
                     "Jean-Paul Schmitt Rittersberg Grande Reserve Pinot Gris 2019"]
        let rows = names.enumerated().map { ["https://www.vinmonopolet.no/p/\($0.offset)", $0.element, "", ""] }
        let search = try XCTUnwrap(WineSearch(draft))
        let broader = try XCTUnwrap(WineSearch(query: "Schmitt", vintage: draft.vintage, bottleStyle: search.style))
        for request in [search, broader] {
            XCTAssertEqual(WineCard.ranked(rows, for: request).map(\.id), ["3"])
        }
        for title in names.dropLast() {
            let year = RetailMatch.titleYear(title)
            XCTAssertFalse(RetailMatch.review(name: draft.name, vintage: draft.vintage, listingName: title, listingVintage: year).mayConfirm)
            let product = RetailProduct(id: "123", name: title, vintage: year, volume: "75 cl", priceNOK: "349",
                                        advice: "Drink now", drinkFrom: nil, drinkThrough: nil, region: "Alsace")
            draft.applyRetailSuggestion(product, mode: .replaceIdentity)
            draft.applyRetailSuggestion(product, mode: .replaceName)
            XCTAssertEqual(draft.name, "Rittersberg Pinot Gris Grande Réserve")
            XCTAssertTrue(draft.region.isEmpty)
            XCTAssertNil(draft.retailReference)
        }
        XCTAssertFalse(WineStyle("Pinot Gris").conflicts(with: "Pinot Grigio"))
        XCTAssertFalse(WineStyle("Sauvignon Blanc").conflicts(with: "Sauvignon Blanc Sémillon"))
        XCTAssertFalse(WineStyle("Chardonnay").conflicts(with: "Chablis"))
    }

    func testDifferentVintageCanSupplyIdentityButNeverRetailData() {
        var draft = BottleDraft()
        draft.name = "Chablis"
        draft.vintage = "2017"
        draft.drinkingNote = "Birthday"
        let listing = RetailProduct(id: "42", name: "Domaine Example Chablis 2024", vintage: "2024", volume: "75 cl", priceNOK: "240.00", advice: "Drikkeklar nå", drinkFrom: "2025", drinkThrough: "2029")
        draft.applyRetailSuggestion(listing, mode: .identityOnly)
        XCTAssertEqual(draft.name, "Chablis")
        draft.applyRetailSuggestion(listing, mode: .replaceIdentity)
        XCTAssertEqual(draft.name, "Domaine Example Chablis")
        XCTAssertEqual(draft.vintage, "2017")
        draft.applyRetailSuggestion(listing)
        XCTAssertNil(draft.retailReference)
        XCTAssertEqual(draft.priceLow, "")
        XCTAssertEqual(draft.drinkFrom, "")
        XCTAssertEqual(draft.drinkingNote, "Birthday")
    }

    func testVintageWindowRequiresExactWineAndYearAndKeepsNotes() throws {
        var draft = BottleDraft()
        draft.name = "Grange"
        draft.producer = "Penfolds"
        draft.vintage = "2019"
        draft.drinkingNote = "Gift from Dad"
        let search = try XCTUnwrap(WineSearch(draft))
        XCTAssertFalse(VintageWindow.matches(search, name: "Penfolds Grange", producer: "Penfolds", vintage: 2018))
        XCTAssertFalse(VintageWindow.matches(search, name: "Penfolds Grange Reserve", producer: "Penfolds", vintage: 2019))
        let window = VintageWindow(name: "Penfolds Grange", producer: "Penfolds", vintage: 2019, slug: "2019-penfolds-grange", optimalWindow: .init(start: 2027, end: 2059))
        draft.drinkThrough = "2033"
        draft.applyWindow(.wine(window))
        XCTAssertEqual(draft.drinkFrom, "")
        draft.drinkThrough = ""
        draft.applyWindow(.wine(window))
        let bottle = Bottle(draft)
        XCTAssertEqual(bottle.drinkingWindow, "2027–2059")
        XCTAssertTrue(bottle.drinkingNote.contains("Gift from Dad"))
        XCTAssertTrue(bottle.drinkingNote.contains("sommelierswindow.com"))
        XCTAssertEqual(DrinkingStatus(bottle, year: 2026), .later)
        XCTAssertEqual(DrinkingStatus(bottle, year: 2027), .ready)
    }

    func testIndependentForecastRequiresOneExactMatch() throws {
        var draft = BottleDraft()
        draft.name = "Rittersberg Pinot Gris Grande Réserve"
        draft.producer = "Jean-Paul Schmitt"
        draft.vintage = "2019"
        let search = try XCTUnwrap(WineSearch(draft))
        let name = "Rittersberg Grande Reserve Pinot Gris"
        let wrong = [
            VintageWindow.Candidate(name: name, producer: "Other", vintage: 2019, slug: "other"),
            .init(name: name, producer: draft.producer, vintage: 2020, slug: "next"),
            .init(name: "Rittersberg Riesling Grande Réserve", producer: draft.producer, vintage: 2019, slug: "riesling")
        ]
        XCTAssertNil(VintageWindow.uniqueSlug(for: search, in: wrong))
        let exact = VintageWindow.Candidate(name: name, producer: "Jean Paul Schmitt", vintage: 2019, slug: "right")
        XCTAssertEqual(VintageWindow.uniqueSlug(for: search, in: wrong + [exact]), "right")
        let duplicate = VintageWindow.Candidate(name: name, producer: draft.producer, vintage: 2019, slug: "other-entry")
        XCTAssertNil(VintageWindow.uniqueSlug(for: search, in: [exact, duplicate]))
    }

    func testRegionalChartUsesNamedFieldsAndOnlyTheMatchingVintage() throws {
        var draft = BottleDraft()
        draft.producer = "Jean-Paul Schmitt"
        draft.name = "Rittersberg PINOT GRIS GRANDE RÉSERVE"
        draft.region = "Alsace, France"
        draft.vintage = "2019"
        draft.recognizedText = "Private label text\nRiesling"
        draft.drinkingNote = "Birthday gift"
        let chart = try XCTUnwrap(RegionalGuide.match(draft))
        XCTAssertEqual(chart.url.absoluteString, "https://cavisteapp.com/appellations/alsace-pinot-gris.html")
        let row = "<tr><td>2019</td><td>Great</td><td>2022–2034</td></tr>"
        let html = """
        <link rel="canonical" href="https://cavisteapp.com/appellations/alsace-pinot-gris.html">
        <h2>Vintage by vintage</h2>
        <table><thead><tr><th>Vintage</th><th>Rating</th><th>Drink</th></tr></thead><tbody>
        <tr><td>2020</td><td>Great</td><td>2023–2035</td></tr>
        \(row)
        </tbody></table>
        """
        let years = try XCTUnwrap(chart.years(in: html, vintage: 2019))
        XCTAssertEqual(years, .init(start: 2022, end: 2034))
        XCTAssertNil(chart.years(in: html, vintage: 2018))
        XCTAssertNil(RegionalGuide.alsaceRiesling.years(in: html, vintage: 2019))
        for replacement in [row + row, row.replacingOccurrences(of: "2022–2034", with: "2034–2022"),
                            row.replacingOccurrences(of: "2022", with: "2018")] {
            XCTAssertNil(chart.years(in: html.replacingOccurrences(of: row, with: replacement), vintage: 2019))
        }
        let suggestion = WindowSuggestion.regional(chart, vintage: 2019, years: years)
        draft.drinkFrom = "2021"
        draft.applyWindow(suggestion)
        XCTAssertEqual(draft.drinkFrom, "2021")
        XCTAssertTrue(draft.drinkThrough.isEmpty)
        draft.drinkFrom = ""
        draft.vintage = "2020"
        draft.applyWindow(suggestion)
        XCTAssertTrue(draft.drinkFrom.isEmpty)
        draft.vintage = "2019"
        draft.region = "Baden"
        draft.applyWindow(suggestion)
        XCTAssertTrue(draft.drinkThrough.isEmpty)
        XCTAssertEqual(draft.drinkingNote, "Birthday gift")
        draft.region = "Alsace"
        draft.applyWindow(suggestion)
        XCTAssertEqual(Bottle(draft).drinkingWindow, "2022–2034")
        XCTAssertTrue(draft.drinkingNote.hasPrefix("Birthday gift\nCaviste"))
        XCTAssertTrue(draft.drinkingNote.contains("Regional estimate"))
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
        XCTAssertFalse(try XCTUnwrap(WineSearch(draft)).terms.contains { $0.contains("Cabernet") })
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

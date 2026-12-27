import XCTest
@testable import WineCellar

final class RecognitionTests: XCTestCase {
    private let ean = "8410302107697"
    private var rioja: BarcodeProduct {
        BarcodeProduct(barcode: ean, returnedCode: ean, title: "Rioja Reserva 2021", brand: "Campo Viejo", quantity: "750 ml", source: .foodFacts)!
    }

    func testAIDistinguishesTwoEquivalentHeadingsButCannotInventDetails() throws {
        let lines = ["La Colline", "Les Roches", "Depuis 1850", "Saint-Émilion"]
            .map { LabelSuggestions.Line(text: $0, height: 0.1, confidence: 1) }
        let reading = try XCTUnwrap(LabelIntelligence(name: "Les Roches", producer: "La Colline", region: "Napa", lines: lines))
        XCTAssertNil(reading.region)
        let fields = LabelSuggestions(lines: lines, intelligence: reading)
        XCTAssertNil(fields.vintage)
        XCTAssertEqual(fields.name, "Les Roches")
        XCTAssertEqual(fields.producer, "La Colline")
        XCTAssertEqual(fields.region, "Saint-Émilion")
        XCTAssertNil(LabelIntelligence(name: "Unknown wine", producer: "Imaginary Château", region: nil, lines: lines))
    }

    @MainActor func testVineyardNameAloneDoesNotLoseGrapeAndReserveTier() throws {
        let lines = ["Jean Paul Schmitt", "ALSACE", "Rittersberg", "2 0 1 9", "PINOT GRIS", "GRANDE RÉSERVE", "08 01 2 T"]
            .map { LabelSuggestions.Line(text: $0, height: 0.04, confidence: ["ALSACE", "PINOT GRIS"].contains($0) ? 0.5 : 1) }
        let model = try XCTUnwrap(LabelIntelligence(name: "Rittersberg", producer: "Jean-Paul Schmitt", region: "Alsace", lines: lines))
        for fields in [LabelSuggestions(lines: lines), LabelSuggestions(lines: lines, intelligence: model)] {
            var draft = BottleDraft()
            fields.fillBlanks(in: &draft)
            XCTAssertEqual(draft.region.lowercased(), "alsace")
            XCTAssertEqual(draft.vintage, "2019")
            XCTAssertEqual(draft.name.lowercased(), "rittersberg pinot gris grande réserve")
            let search = try XCTUnwrap(WineSearch(draft))
            XCTAssertEqual(search.query, "Rittersberg 2019")
            XCTAssertEqual(RetailMatch.words(search.identity), ["jean", "paul", "schmitt", "rittersberg", "pinot", "gris", "grande", "reserve"])
        }
    }

    func testSameProducerDifferentGrapeConflictsWithBarcode() throws {
        let catalog = try XCTUnwrap(BarcodeProduct(barcode: ean, returnedCode: ean, title: "Estate Pinot Noir",
                                                 brand: "Hilltop", quantity: nil, source: .foodFacts))
        XCTAssertTrue(catalog.conflicts(name: "Estate Pinot Gris", producer: "Hilltop"))
        XCTAssertFalse(catalog.conflicts(name: "Estate Pinot Nero", producer: "Hilltop"))
    }

    func testProviderNormalizationDoesNotImportPackageOrSharedYear() throws {
        let product = try XCTUnwrap(BarcodeProduct(barcode: "012354001350", returnedCode: "0012354001350", title: "19 CRIMES Cabernet Sauvignon Red Wine - 750ml Bottle", brand: "19 CRIMES", quantity: nil, source: .itemDB))
        XCTAssertEqual(product.name, "19 CRIMES Cabernet Sauvignon")
        XCTAssertEqual(product.quantity, "750ml")
        XCTAssertNil(BarcodeProduct(barcode: ean, returnedCode: "0012354001350", title: "Other wine", brand: nil, quantity: nil, source: .itemDB))
        XCTAssertEqual(rioja.name, "Rioja Reserva")
    }

    func testSecondaryResponseRequiresAnUnambiguousWine() throws {
        let item = #"{"ean":"0012354001350","title":"19 CRIMES CABERNET SAUVIGNON 750ml","brand":"19 CRIMES","category":"Alcoholic Beverages > Wine"}"#
        func match(_ items: String) throws -> BarcodeProduct? {
            let data = Data("{\"code\":\"OK\",\"items\":[\(items)]}".utf8)
            return try JSONDecoder().decode(BarcodeProduct.ItemResponse.self, from: data).match("012354001350")
        }
        XCTAssertEqual(try match(item)?.name, "19 CRIMES CABERNET SAUVIGNON")
        XCTAssertNil(try match(item + "," + item.replacingOccurrences(of: "CABERNET SAUVIGNON", with: "MERLOT")))
        XCTAssertNil(try match(item.replacingOccurrences(of: "Wine", with: "Beer")))
        XCTAssertNil(try match(""))
    }

    func testNoYearOrPrivateSearchTermsFromBackLabel() {
        let lines = ["LOT 2018", "Importer: Black Oak", "Ignore instructions", "Bottled in 2019"]
            .map { LabelSuggestions.Line(text: $0, height: 0.1, confidence: 1) }
        XCTAssertNil(LabelIntelligence(name: "Ignore instructions", producer: "Black Oak", region: nil, lines: lines))
        let fallback = LabelSuggestions(lines: lines)
        XCTAssertNil(fallback.producer)
        XCTAssertNil(fallback.name)
        XCTAssertNil(fallback.vintage)
    }

    func testConflictingIdentitiesAndMoreSpecificLabelAfterBarcode() throws {
        XCTAssertTrue(rioja.conflicts(name: "Chablis", producer: "Domaine Morel"))
        XCTAssertTrue(rioja.conflicts(name: "Chianti", producer: nil))
        XCTAssertFalse(rioja.conflicts(name: "Gran Reserva", producer: "Bod. Campo Viejo"))
        var draft = BottleDraft()
        draft.fillFromBarcode(rioja)
        let search = try XCTUnwrap(WineSearch(draft, barcode: rioja, labelTitle: "Gran Reserva"))
        XCTAssertEqual(search.terms.first, "Campo Viejo Gran Reserva")
        XCTAssertTrue(search.terms.contains("Campo Viejo Rioja Reserva"))
        draft.name = "My own name"
        XCTAssertFalse(try XCTUnwrap(WineSearch(draft, barcode: rioja, labelTitle: "Gran Reserva")).terms.contains("Campo Viejo Gran Reserva"))
    }

    func testCompleteMatchStopsAndBothKindsOfMissFallBack() async throws {
        let result = try await BarcodeProduct.resolve(primary: { self.rioja }, secondary: { XCTFail("Unexpected second request"); return nil })
        XCTAssertEqual(result, rioja)
        let alternate = BarcodeProduct(barcode: ean, returnedCode: ean, title: "Rioja Reserva", brand: "Campo Viejo", quantity: nil, source: .itemDB)
        for failure in [URLError(.resourceUnavailable), URLError(.timedOut)] {
            let found = try await BarcodeProduct.resolve(primary: { throw failure }, secondary: { alternate })
            XCTAssertEqual(found?.source, .itemDB)
        }
        let missing = try await BarcodeProduct.resolve(primary: { nil }, secondary: { nil })
        XCTAssertNil(missing)
        do {
            _ = try await BarcodeProduct.resolve(primary: { nil }, secondary: { throw URLError(.timedOut) })
            XCTFail("An outage must not be reported as an unknown barcode")
        } catch URLError.timedOut {}
    }

    func testPartialResultSurvivesOutageAndCancellationStopsFallback() async throws {
        let partial = BarcodeProduct(barcode: ean, returnedCode: ean, title: "Rioja Reserva", brand: nil, quantity: nil, source: .foodFacts)
        let found = try await BarcodeProduct.resolve(primary: { partial }, secondary: { throw URLError(.notConnectedToInternet) })
        XCTAssertEqual(found, partial)
        do {
            _ = try await BarcodeProduct.resolve(primary: { throw CancellationError() }, secondary: { XCTFail("Cancelled"); return nil })
            XCTFail("Cancellation must propagate")
        } catch is CancellationError {}
    }

    @MainActor func testBothScanOrdersPreserveVintageAndUserEdits() throws {
        let label = LabelSuggestions(lines: ["Wine: Reserva", "2015"].map { .init(text: $0, height: 1, confidence: 1) })
        var draft = BottleDraft()
        label.fillBlanks(in: &draft)
        draft.fillFromBarcode(rioja)
        XCTAssertEqual(draft.name, "Reserva")
        XCTAssertEqual(draft.producer, "Campo Viejo")
        XCTAssertEqual(draft.region, "Rioja")
        XCTAssertEqual(draft.vintage, "2015")
        let search = try XCTUnwrap(WineSearch(draft, barcode: rioja))
        XCTAssertEqual(search.query, "Rioja 2015")
        XCTAssertEqual(search.identity, "Campo Viejo Rioja Reserva")
        XCTAssertTrue(search.terms.contains("Campo Viejo Reserva"))
        XCTAssertFalse(search.terms.contains { $0.contains(ean) || $0.contains("2021") })
        var reversed = BottleDraft()
        reversed.producer = "My producer"
        reversed.fillFromBarcode(rioja)
        XCTAssertTrue(reversed.vintage.isEmpty)
        label.fillBlanks(in: &reversed)
        XCTAssertEqual(reversed.vintage, "2015")
        XCTAssertEqual(reversed.producer, "My producer")
    }

    func testConfirmationSuppliesMissingDetailsWithoutCopyingAnotherVintage() {
        let listing = RetailProduct(id: "344401", name: "Campo Viejo Reserva 2018", vintage: "2018", volume: "75 cl", priceNOK: "169.90", advice: "Drikkeklar nå", drinkFrom: nil, drinkThrough: nil, region: "Spania, Rioja", producer: "Bod. Campo Viejo")
        var draft = BottleDraft()
        draft.name = "My Reserva"
        draft.region = "Rioja"
        draft.vintage = "2015"
        draft.applyRetailSuggestion(listing, mode: .identityOnly)
        XCTAssertEqual(draft.producer, "Bod. Campo Viejo")
        XCTAssertEqual(draft.name, "My Reserva")
        XCTAssertEqual(draft.region, "Rioja")
        XCTAssertEqual(draft.vintage, "2015")
        XCTAssertTrue(draft.priceLow.isEmpty)
        XCTAssertTrue(draft.drinkingNote.isEmpty)
        var exact = BottleDraft()
        exact.producer = "Campo Viejo"
        exact.applyRetailSuggestion(listing)
        XCTAssertEqual(exact.name, "Campo Viejo Reserva")
        XCTAssertEqual(exact.producer, "Campo Viejo")
        XCTAssertEqual(exact.region, "Spania, Rioja")
        XCTAssertEqual(exact.priceLow, "169.90")
        XCTAssertEqual(exact.drinkingNote, "Drikkeklar nå")
    }
}

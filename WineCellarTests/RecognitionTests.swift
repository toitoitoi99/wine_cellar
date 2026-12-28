import XCTest
@testable import WineCellar

final class RecognitionTests: XCTestCase {
    private let ean = "8410302107697"
    private var rioja: BarcodeProduct {
        BarcodeProduct(barcode: ean, returnedCode: ean, title: "Rioja Reserva 2021", brand: "Campo Viejo", quantity: "750 ml")!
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
        }
    }

    func testSameProducerDifferentGrapeConflictsWithBarcode() throws {
        let catalog = try XCTUnwrap(BarcodeProduct(barcode: ean, returnedCode: ean, title: "Estate Pinot Noir",
                                                 brand: "Hilltop", quantity: nil))
        XCTAssertTrue(catalog.conflicts(name: "Estate Pinot Gris", producer: "Hilltop"))
        XCTAssertFalse(catalog.conflicts(name: "Estate Pinot Nero", producer: "Hilltop"))
    }

    func testProviderNormalizationDoesNotImportPackageOrSharedYear() throws {
        let product = try XCTUnwrap(BarcodeProduct(barcode: "012354001350", returnedCode: "0012354001350", title: "19 CRIMES Cabernet Sauvignon Red Wine - 750ml Bottle", brand: "19 CRIMES", quantity: nil))
        XCTAssertEqual(product.name, "19 CRIMES Cabernet Sauvignon")
        XCTAssertEqual(product.quantity, "750ml")
        XCTAssertNil(BarcodeProduct(barcode: ean, returnedCode: "0012354001350", title: "Other wine", brand: nil, quantity: nil))
        XCTAssertEqual(product.url.absoluteString, "https://world.openfoodfacts.org/product/012354001350")
        XCTAssertEqual(rioja.name, "Rioja Reserva")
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

    func testConflictingBarcodeIdentities() {
        XCTAssertTrue(rioja.conflicts(name: "Chablis", producer: "Domaine Morel"))
        XCTAssertTrue(rioja.conflicts(name: "Chianti", producer: nil))
        XCTAssertFalse(rioja.conflicts(name: "Gran Reserva", producer: "Bod. Campo Viejo"))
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
        let search = try XCTUnwrap(WineSearch(draft))
        XCTAssertEqual(search.query, "Campo Viejo Reserva 2015")
        var reversed = BottleDraft()
        reversed.producer = "My producer"
        reversed.fillFromBarcode(rioja)
        XCTAssertTrue(reversed.vintage.isEmpty)
        label.fillBlanks(in: &reversed)
        XCTAssertEqual(reversed.vintage, "2015")
        XCTAssertEqual(reversed.producer, "My producer")
    }
}

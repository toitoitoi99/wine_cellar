import ImageIO
import UIKit
import UniformTypeIdentifiers
import XCTest
@testable import WineCellar

final class LabelCaptureTests: XCTestCase {
    @MainActor
    func testRotatedLabelImportsAsUprightBoundedJPEGWithReadableText() async throws {
        // Simulate a phone photo: pixels stored sideways and rotated only by EXIF.
        let width: CGFloat = 2400, height: CGFloat = 1200
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard
        let sideways = UIGraphicsImageRenderer(size: CGSize(width: height, height: width), format: format).image { renderer in
            let cg = renderer.cgContext
            cg.setFillColor(UIColor.white.cgColor)
            cg.fill(CGRect(x: 0, y: 0, width: height, height: width))
            cg.translateBy(x: 0, y: width)
            cg.rotate(by: -.pi / 2)
            let attributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 138, weight: .bold), .foregroundColor: UIColor.black
            ]
            ("RED HILL" as NSString).draw(at: CGPoint(x: 180, y: 225), withAttributes: attributes)
            ("2018" as NSString).draw(at: CGPoint(x: 180, y: 715), withAttributes: attributes)
        }
        let bytes = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(bytes, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try XCTUnwrap(sideways.cgImage), [
            kCGImagePropertyOrientation: CGImagePropertyOrientation.right.rawValue
        ] as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(destination))

        let scan = try await LabelImageProcessor.shared.process(.photo(bytes as Data))
        let source = try XCTUnwrap(CGImageSourceCreateWithData(scan.jpeg as CFData, nil))
        XCTAssertEqual(CGImageSourceGetType(source) as String?, UTType.jpeg.identifier)
        let properties = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        let w = try XCTUnwrap(properties[kCGImagePropertyPixelWidth] as? Int)
        let h = try XCTUnwrap(properties[kCGImagePropertyPixelHeight] as? Int)
        XCTAssertLessThan(w, Int(width))
        XCTAssertLessThanOrEqual(abs(w - h * 2), 1)
        XCTAssertEqual(properties[kCGImagePropertyOrientation] as? Int ?? 1, 1)
        XCTAssertTrue(scan.text.uppercased().contains("RED HILL"), scan.text)
        XCTAssertTrue(scan.text.contains("2018"), scan.text)
        XCTAssertEqual(scan.suggestions.vintage, "2018")
    }

    private func readLabel(_ rows: String...) -> LabelSuggestions {
        LabelSuggestions(lines: rows.map { LabelSuggestions.Line(text: $0, height: 0.05, confidence: 1) })
    }

    @MainActor func testLabelYearSurvivesFinePrintAndBecomesTheLookupVintage() throws {
        for text in ["Rioja 2015 Bottled in 2018", "Annata: 2015 · 13.5% vol.", "Årgang\n2015",
                     "2 0 1 5", "2015 · Contains sulphites", "Since 1890 • Cosecha 2015"] {
            let fields = readLabel("Campo Viejo", "Reserva", text, "Est. 1899", "Bottled in 2018", "Lot 2021")
            var draft = BottleDraft()
            fields.fillBlanks(in: &draft)
            XCTAssertEqual(draft.vintage, "2015", text)
            let search = try XCTUnwrap(WineSearch(draft))
            XCTAssertEqual(search.vintage, "2015", text)
            XCTAssertEqual(search.query, "Campo Viejo 2015", text)
        }
    }

    func testConflictingOrFaintLabelYearsRequireReviewInsteadOfGuessing() {
        let fields = readLabel("Reserva", "2018", "2015", "2018", "Since 1898")
        XCTAssertNil(fields.vintage)
        XCTAssertEqual(fields.vintageCandidates, ["2018", "2015"])
        let faint = LabelSuggestions(lines: [.init(text: "2015", height: 0.1, confidence: 0.3)])
        XCTAssertNil(faint.vintage)
        XCTAssertEqual(faint.vintageCandidates, ["2015"])
        XCTAssertEqual(readLabel("2018", "Vintage: 2015").vintage, "2015")
        XCTAssertEqual(readLabel("Vintage: 2015", "2018").vintage, "2015")
        XCTAssertTrue(LabelVintage(text: "Since\n1890\nBottled in\n2018\nL2020\n12/09/2019\n2099").candidates.isEmpty)
    }

    func testSplitEstateAndCuveeWithInlineVintageAndAppellation() {
        let result = readLabel("CHÂTEAU", "de la Rivière", "Cuvée", "Étoile • 2018",
                               "Appellation Saint-Émilion Contrôlée", "Grand Cru", "France",
                               "Depuis 1890", "Mis en bouteille au château", "75 cl 13,5 % vol.")
        XCTAssertEqual(result.producer, "CHÂTEAU de la Rivière")
        XCTAssertEqual(result.name, "Cuvée Étoile")
        XCTAssertEqual(result.vintage, "2018")
        XCTAssertEqual(result.region, "Saint-Émilion")
    }

    func testGrapeBlendAcrossLinesDoesNotCompeteWithEstate() {
        let result = readLabel("Dom. Hatzimichalis", "Assyrtiko", "Sauvignon Blanc 2018 750ml",
                               "PRODUCT OF GREECE", "Contains sulfites")
        XCTAssertEqual(result.producer, "Dom. Hatzimichalis")
        XCTAssertEqual(result.name, "Assyrtiko Sauvignon Blanc")
        XCTAssertEqual(result.vintage, "2018")
    }

    func testUnmarkedHouseNamedBottlingAndGrape() {
        let result = readLabel("PENFOLDS", "GRANGE", "Shiraz", "2019", "South Australia")
        XCTAssertEqual(result.producer, "PENFOLDS")
        XCTAssertEqual(result.name, "GRANGE")
    }

    func testAppellationWineAndClassification() {
        let result = readLabel("Tenuta Rosa", "Barolo DOCG", "Riserva", "2017",
                               "Denominazione di Origine Controllata e Garantita")
        XCTAssertEqual(result.region, "Barolo")
        XCTAssertEqual(result.name, "Barolo Riserva")
        XCTAssertEqual(result.producer, "Tenuta Rosa")
    }

    func testInlineDesignationPreservesAccentsAndRejectsMedalDate() {
        let result = readLabel("Bodegas del Río", "Rioja Gran Reserva 2016", "Gold Medal 2021")
        XCTAssertEqual(result.producer, "Bodegas del Río")
        XCTAssertEqual(result.name, "Rioja Gran Reserva")
        XCTAssertEqual(result.region, "Rioja")
        XCTAssertEqual(result.vintage, "2016")
    }

    @MainActor func testMunicipalityAndImporterDontDisplaceEstateSignature() throws {
        let heading = ["LBEISA", "BAROLO", "Denominazione di Origine Controllata e Garantita",
                       "DEL COMUNE DI", "SERRALUNGA D'ALBA", "2021"]
        for finePrint in [[], ["Imbottigliato da / Bottled by", "Azienda Vinicola Palladino - Italia",
                               "Imported by:", "VINAROMA - Norway", "8", "018055", "119754"]] {
            let lines = (heading + finePrint + ["PALLADINO"]).map {
                LabelSuggestions.Line(text: $0, height: 0.05, confidence: 1)
            }
            let model = LabelIntelligence(name: "Del Comune di", producer: "Azienda Vinicola Palladino",
                                          region: nil, lines: lines)
            for suggestion in [LabelSuggestions(lines: lines), LabelSuggestions(lines: lines, intelligence: model)] {
                var bottle = BottleDraft()
                suggestion.fillBlanks(in: &bottle)
                XCTAssertEqual(bottle.vintage, "2021")
                XCTAssertEqual(bottle.region, "BAROLO, SERRALUNGA D'ALBA")
                XCTAssertEqual(try XCTUnwrap(WineSearch(bottle)).query, "BAROLO 2021")
            }
        }
        let other = readLabel("Barbaresco DOCG", "Del Comune di Neive", "2019", "Imported by:", "EXPORTS", "ROSSI")
        XCTAssertEqual(other.producer, "ROSSI")
        XCTAssertEqual(other.name, "Barbaresco")
        XCTAssertEqual(other.region, "Barbaresco, Neive")
    }

    func testSplitPrintedEANRequiresAlignedDigitsAndCheckDigit() {
        let start = ("8", CGRect(x: 0, y: 10, width: 4, height: 8))
        let left = ("018055", CGRect(x: 7, y: 9, width: 30, height: 8))
        let right = ("119754", CGRect(x: 42, y: 12, width: 28, height: 8))
        XCTAssertEqual(WineBarcode.printedCodes([right, start, left]), ["8018055119754"])
        XCTAssertTrue(WineBarcode.printedCodes([start, left, ("119753", right.1)]).isEmpty)
        XCTAssertTrue(WineBarcode.printedCodes([start, left, (right.0, right.1.offsetBy(dx: 0, dy: 15))]).isEmpty)
        XCTAssertTrue(WineBarcode.printedCodes([start, left, (right.0, right.1.offsetBy(dx: 30, dy: 0))]).isEmpty)
    }

    func testSmallPrintDoesNotDisplaceProminentGrape() {
        let result = LabelSuggestions(lines: [
            .init(text: "Family Collection", height: 0.01, confidence: 1),
            .init(text: "Chardonnay", height: 0.1, confidence: 1),
            .init(text: "2022", height: 0.04, confidence: 1)
        ])
        XCTAssertEqual(result.name, "Chardonnay")
        XCTAssertNil(result.producer)
    }

    func testNoiseFoundingYearsAndLowConfidenceAreNotIdentity() {
        var lines = ["Est. 1899", "Bottled in 2021", "LOT 2022", "Contains Sulphites",
                     "www.example.com", "0,75 L", "13.5% vol.", "20209999999"]
            .map { LabelSuggestions.Line(text: $0, height: 0.05, confidence: 1) }
        lines.append(.init(text: "Château Rouge 2019", height: 0.2, confidence: 0.3))
        let result = LabelSuggestions(lines: lines)
        XCTAssertNil(result.vintage)
        XCTAssertNil(result.name)
        XCTAssertNil(result.producer)
        XCTAssertNil(result.region)
    }

    func testNonWineAndAmbiguousHeadingsDoNotBecomeSearchTerms() {
        let whisky = readLabel("Highland Estate", "Scotch Whisky", "2012")
        XCTAssertNil(whisky.name)
        XCTAssertNil(whisky.producer)
        XCTAssertNil(whisky.vintage)
        let ambiguous = readLabel("Hilltop", "Moonrise", "2018")
        XCTAssertNil(ambiguous.name)
        XCTAssertNil(ambiguous.producer)
        XCTAssertNil(readLabel("Château Rouge", "Château Blanc", "2018").producer)
    }

    @MainActor
    func testNoScanOverwritesEditedBottleDetails() {
        var draft = BottleDraft()
        draft.name = "Entered title"
        draft.producer = "Entered house"
        draft.vintage = "2007"
        draft.region = "Entered region"
        readLabel("Domaine Argile", "Cuvée Blanc 2015", "Chablis").fillBlanks(in: &draft)
        XCTAssertEqual(draft.name, "Entered title")
        XCTAssertEqual(draft.producer, "Entered house")
        XCTAssertEqual(draft.vintage, "2007")
        XCTAssertEqual(draft.region, "Entered region")
    }

    func testBarcodePreservesZerosAndChecksEANAndUPC() {
        XCTAssertEqual(LabelSuggestions.barcode(in: "Château\n4 006381 333931\n2018"), "4006381333931")
        XCTAssertEqual(LabelSuggestions.barcode(in: "Barcode: 96385074"), "96385074")
        XCTAssertEqual(LabelSuggestions.barcode(in: "UPC: 036000291452"), "036000291452")
        XCTAssertEqual(LabelSuggestions.barcode(in: "036000291452\n0036000291452"), "0036000291452")
        XCTAssertEqual(WineBarcode.validated("04252614", compressedUPC: true), "042100005264")
        XCTAssertNil(WineBarcode.validated("04252615", compressedUPC: true))
    }

    func testBarcodeRejectsAmbiguityBadChecksumsAndUnrelatedDigits() {
        for text in ["4006381333932", "96385075", "036000291451", "0000000000000", "400638133393",
                     "4006381333931\n96385074", "Tel: 036000291452", "400638\n1333931", "2018 2021",
                     "https://shop.example/4006381333931", "40063813339O1"] {
            XCTAssertNil(LabelSuggestions.barcode(in: text), text)
        }
    }

    @MainActor
    func testSuggestionsPreserveTypedValuesAndAvoidAmbiguousYears() {
        let lines = ["Wine: Red Hill", "Producer: Alder Farm", "Region: Sonoma", "2018", "2020", "Since 1890"]
            .map { LabelSuggestions.Line(text: $0, height: 0.05, confidence: 1) }
        var draft = BottleDraft()
        draft.name = "My chosen name"
        LabelSuggestions(lines: lines).fillBlanks(in: &draft)
        XCTAssertEqual(draft.name, "My chosen name")
        XCTAssertEqual(draft.producer, "Alder Farm")
        XCTAssertEqual(draft.region, "Sonoma")
        XCTAssertEqual(draft.vintage, "")
    }
}

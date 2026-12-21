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

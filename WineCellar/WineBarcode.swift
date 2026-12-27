import Foundation
import Vision

/// UPC-A is also encoded as EAN-13 with a leading zero. Never parse the code as an integer.
enum WineBarcode {
    static let symbologies: [VNBarcodeSymbology] = [.ean8, .ean13, .upce]

    static func read(_ observation: VNBarcodeObservation) -> String? {
        guard let payload = observation.payloadStringValue else { return nil }
        return validated(payload, compressedUPC: observation.symbology == .upce)
    }

    /// Curved bottles can defeat stripe detection. Vision often reads the human-readable
    /// EAN-13 as three adjacent observations: one digit, six digits, six digits.
    static func printedCodes(_ digits: [(text: String, box: CGRect)]) -> Set<String> {
        var codes: Set<String> = []
        for first in digits where first.text.count == 1 {
            let row = digits.filter { value, bounds in
                value.count == 6 && bounds.midX > first.box.midX &&
                abs(bounds.midY - first.box.midY) <= max(bounds.height, first.box.height)
            }.sorted { $0.box.minX < $1.box.minX }
            guard row.count == 2 else { continue }
            let left = row[0], right = row[1]
            let gap = max(left.box.width, right.box.width) / 2
            guard (0...gap).contains(left.box.minX - first.box.maxX),
                  (0...gap).contains(right.box.minX - left.box.maxX),
                  min(left.box.width, right.box.width) >= gap,
                  let code = validated(first.text + left.text + right.text) else { continue }
            codes.insert(code)
        }
        return codes
    }

    static func validated(_ payload: String, compressedUPC: Bool = false) -> String? {
        guard [8, 12, 13].contains(payload.utf8.count), payload.utf8.allSatisfy({ (48...57).contains($0) }),
              payload.contains(where: { $0 != payload.first }) else { return nil }
        var digits = payload
        if compressedUPC, payload.utf8.count == 8 {
            // UPC-E's check digit covers the expanded UPC-A, not the eight printed digits.
            guard payload.first == "0" || payload.first == "1" else { return nil }
            let d = Array(payload)
            switch d[6] {
            case "0", "1", "2": digits = "\(d[0])\(d[1])\(d[2])\(d[6])0000\(d[3])\(d[4])\(d[5])\(d[7])"
            case "3": digits = "\(payload.prefix(4))00000\(d[4])\(d[5])\(d[7])"
            case "4": digits = "\(payload.prefix(5))00000\(d[5])\(d[7])"
            default: digits = "\(payload.prefix(6))0000\(d[6])\(d[7])"
            }
        }
        var sum = 0
        for (index, digit) in digits.utf8.reversed().enumerated() {
            sum += Int(digit - 48) * (index.isMultiple(of: 2) ? 1 : 3)
        }
        return sum.isMultiple(of: 10) ? digits : nil
    }
}

extension LabelSuggestions {
    /// Read only standalone codes or explicitly tagged rows. Never combine unrelated lines of OCR.
    static func barcode(in text: String) -> String? {
        var found: String?
        for row in text.split(whereSeparator: \.isNewline) {
            let line = row.trimmingCharacters(in: .whitespaces)
            guard let match = line.wholeMatch(of: #/(?i)(?:(?:ean(?:-?13|-?8)?|gtin|upc(?:-?a)?|barcode)\s*:?\s*)?([0-9]+(?:\s+[0-9]+)*)/#),
                  let code = WineBarcode.validated(String(match.1.filter { !$0.isWhitespace })),
                  // Two years or four groups of telephone digits can look like a valid EAN-8.
                  code.count != 8 || match.1.count == 8 else { continue }
            if let found, found != code {
                if found == "0" + code { continue }
                guard code == "0" + found else { return nil }
            }
            found = code
        }
        return found
    }
}

import Foundation
import ImageIO
import UIKit
import UniformTypeIdentifiers
import Vision

struct LabelScan: Sendable {
    let jpeg: Data
    let text: String
    let suggestions: LabelSuggestions
    let recognitionFailed: Bool
}

/// Serializes memory-intensive work, away from the UI actor, including camera image rendering.
actor LabelImageProcessor {
    static let shared = LabelImageProcessor()
    private static let maxDimension = 2048

    enum Input: Sendable {
        case photo(Data)
        case camera(UIImage)
    }

    enum ImageError: LocalizedError {
        case unreadable, encoding

        var errorDescription: String? {
            switch self {
            case .unreadable: return "This photo couldn’t be read. Try another label photo."
            case .encoding: return "This photo couldn’t be saved as a label. Try another photo."
            }
        }
    }

    func thumbnail(_ data: Data, maxDimension: Int) -> UIImage? {
        Self.decode(data, maxDimension: maxDimension).map { UIImage(cgImage: $0) }
    }

    func process(_ input: Input) throws -> LabelScan {
        try Task.checkCancellation()
        let image: CGImage?
        switch input {
        case .photo(let data):
            image = Self.decode(data, maxDimension: Self.maxDimension)
        case .camera(let photo):
            let size = photo.size
            guard size.width > 0, size.height > 0 else { throw ImageError.unreadable }
            let scale = min(photo.scale, CGFloat(Self.maxDimension) / max(size.width, size.height))
            let pixels = CGSize(width: max(1, (size.width * scale).rounded()),
                                height: max(1, (size.height * scale).rounded()))
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            format.opaque = true
            format.preferredRange = .standard
            // UIImage.draw applies the orientation, including mirrored camera orientations.
            image = UIGraphicsImageRenderer(size: pixels, format: format).image { context in
                let bounds = CGRect(origin: .zero, size: pixels)
                context.cgContext.setFillColor(CGColor(gray: 1, alpha: 1))
                context.fill(bounds)
                photo.draw(in: bounds)
            }.cgImage
        }
        guard let image else { throw ImageError.unreadable }
        try Task.checkCancellation()
        let encoded = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(encoded, UTType.jpeg.identifier as CFString, 1, nil)
        else { throw ImageError.encoding }
        // Create a new JPEG: do not retain the original's GPS or orientation metadata.
        CGImageDestinationAddImage(destination, image, [
            kCGImageDestinationLossyCompressionQuality: 0.85
        ] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw ImageError.encoding }
        try Task.checkCancellation()
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = true
        let lines: [LabelSuggestions.Line]
        var failed = false
        do {
            try VNImageRequestHandler(cgImage: image, orientation: .up).perform([request])
            lines = (request.results ?? []).compactMap { observation in
                guard let candidate = observation.topCandidates(1).first else { return nil }
                return .init(text: candidate.string, height: observation.boundingBox.height,
                             confidence: candidate.confidence)
            }
        } catch {
            // A valid photo is useful even when Vision cannot read it.
            failed = true
            lines = []
        }
        try Task.checkCancellation()
        return LabelScan(jpeg: encoded as Data, text: lines.map(\.text).joined(separator: "\n"),
                         suggestions: LabelSuggestions(lines: lines), recognitionFailed: failed)
    }

    private static func decode(_ data: Data, maxDimension: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary)
        else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, CGImageSourceGetPrimaryImageIndex(source), [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxDimension
        ] as CFDictionary)
    }
}

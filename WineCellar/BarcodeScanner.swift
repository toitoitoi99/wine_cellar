import SwiftUI
import VisionKit

@MainActor
struct BarcodeScanner: UIViewControllerRepresentable {
    enum Result { case code(String), unreadable, unavailable }
    let complete: (Result) -> Void

    static var available: Bool {
        DataScannerViewController.isSupported && DataScannerViewController.isAvailable
    }

    func makeCoordinator() -> Coordinator { Coordinator(complete: complete) }

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: WineBarcode.symbologies)],
            recognizesMultipleItems: false
        )
        scanner.delegate = context.coordinator
        // Defer until the view is attached; startup errors must not dismiss during a SwiftUI update.
        DispatchQueue.main.async { [weak scanner] in
            guard let scanner, let delegate = scanner.delegate as? Coordinator else { return }
            do { try scanner.startScanning() }
            catch { delegate.finish(scanner, .unavailable) }
        }
        return scanner
    }

    func updateUIViewController(_ scanner: DataScannerViewController, context: Context) {}

    static func dismantleUIViewController(_ scanner: DataScannerViewController, coordinator: Coordinator) {
        scanner.delegate = nil
        scanner.stopScanning()
    }

    @MainActor
    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        private var complete: ((Result) -> Void)?
        init(complete: @escaping (Result) -> Void) { self.complete = complete }

        func dataScanner(_ scanner: DataScannerViewController, didAdd addedItems: [RecognizedItem],
                         allItems: [RecognizedItem]) {
            for case .barcode(let item) in addedItems {
                let code = WineBarcode.read(item.observation)
                finish(scanner, code.map(Result.code) ?? .unreadable)
                return
            }
        }

        func dataScanner(_ scanner: DataScannerViewController,
                         becameUnavailableWithError error: DataScannerViewController.ScanningUnavailable) {
            finish(scanner, .unavailable)
        }

        func finish(_ scanner: DataScannerViewController, _ result: Result) {
            guard let complete else { return }
            self.complete = nil
            scanner.stopScanning()
            complete(result)
        }
    }
}

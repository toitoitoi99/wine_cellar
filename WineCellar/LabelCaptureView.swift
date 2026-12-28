import AVFoundation
import PhotosUI
import SwiftUI
import UIKit

@MainActor
struct LabelCaptureView: View {
    @Binding var destination: LabelDestination
    @Binding var draft: BottleDraft
    @Binding var isProcessing: Bool
    let onBarcode: (String) -> Void
    let barcodeProduct: BarcodeProduct?
    let onLabelRead: (BottleDraft, LabelSuggestions) -> Void
    @Environment(\.openURL) private var openURL
    @State private var selection: PhotosPickerItem?
    @State private var pending: Work?
    @State private var camera: CameraMode?
    @State private var capture: Capture?
    @State private var notice: Notice?
    @State private var thumbnail: UIImage?

    private enum CameraMode: Identifiable {
        case label, barcode
        var id: Self { self }
    }

    private enum Capture { case image(UIImage), barcode(String) }

    private struct Work: Identifiable {
        enum Source { case openCamera(CameraMode), camera(UIImage), library(PhotosPickerItem) }
        let id = UUID()
        let source: Source
    }

    private struct Notice {
        let text: String
        var offersSettings = false
    }

    init(destination: Binding<LabelDestination>, draft: Binding<BottleDraft>, isProcessing: Binding<Bool>,
         barcodeProduct: BarcodeProduct?, onBarcode: @escaping (String) -> Void,
         onLabelRead: @escaping (BottleDraft, LabelSuggestions) -> Void) {
        _destination = destination
        self.barcodeProduct = barcodeProduct
        _draft = draft
        _isProcessing = isProcessing
        self.onBarcode = onBarcode
        self.onLabelRead = onLabelRead
    }

    var body: some View {
        Section {
            if draft.labelImage != nil, let thumbnail {
                Image(uiImage: thumbnail)
                    .resizable().scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: 200)
                    .accessibilityLabel("Current wine label photo")
            }
            LabelDestinationPicker(destination: $destination)
                .disabled(isProcessing)
            captureButton
            PhotosPicker(selection: $selection, matching: .images, preferredItemEncoding: .current) {
                Label("Choose label photo", systemImage: "photo.on.rectangle")
            }
            .onChange(of: selection) { _, item in
                guard let item else { return }
                selection = nil // Allow choosing the same photo again, including after a failed import.
                begin(.library(item))
            }
            Button("Scan barcode", systemImage: "barcode.viewfinder") { begin(.openCamera(.barcode)) }
                .accessibilityIdentifier("label.barcode")
            if let pending {
                HStack {
                    ProgressView().accessibilityHidden(true)
                    Text(progressText(pending.source))
                }
                Button("Cancel", role: .cancel) {
                    finish()
                    report("Cancelled. Your bottle hasn’t changed.")
                }
                .accessibilityLabel("Cancel label capture")
            }
            if let notice {
                Text(notice.text).font(.subheadline).foregroundStyle(.secondary)
                if notice.offersSettings, let url = URL(string: UIApplication.openSettingsURLString) {
                    Button("Open Settings") { openURL(url) }
                }
            }
            if !draft.recognizedText.isEmpty {
                DisclosureGroup("Recognized label text") {
                    Text(verbatim: draft.recognizedText).textSelection(.enabled)
                }
            }
            if draft.labelImage != nil {
                Button("Remove label photo", role: .destructive) {
                    finish()
                    draft.labelImage = nil
                    draft.recognizedText = ""
                    report("Label removed. Your bottle details haven’t changed.")
                }
            }
        } header: {
            Text("Wine label")
        } footer: {
            if destination == .international {
                Text("Search international wines on this device, even offline. Review a match to fill in bottle details. Online search is optional.")
            } else {
                Text("Labels are read on this device. Review the search before opening Vinmonopolet, or choose International for other wines.")
            }
        }
    }

    // A Form distributes Section modifiers across its rows. Use one host for the picker and scan work.
    private var captureButton: some View {
        Button { begin(.openCamera(.label)) } label: {
            Label("Take label photo", systemImage: "camera")
        }
        .task(id: pending?.id) {
            if let pending { await perform(pending) }
        }
        .task(id: draft.labelImage) {
            guard let data = draft.labelImage else { thumbnail = nil; return }
            let preview = await LabelImageProcessor.shared.thumbnail(data, maxDimension: 640)
            if !Task.isCancelled { thumbnail = preview }
        }
        .fullScreenCover(item: $camera, onDismiss: {
            // The editor can present a lookup. Wait for the scanner to finish dismissing first.
            guard let result = capture else { return }
            capture = nil
            switch result {
            case .barcode(let code): onBarcode(code)
            case .image(let image): begin(.camera(image))
            }
        }) { mode in
            switch mode {
            case .label:
                LabelCamera { result in
                    camera = nil
                    switch result {
                    case .image(let image): capture = .image(image)
                    case .cancelled: break
                    case .failed: report("The camera didn’t return a photo. Try again or choose an existing photo.")
                    }
                }.ignoresSafeArea()
            case .barcode:
                NavigationStack {
                    BarcodeScanner { result in
                        guard camera == .barcode else { return }
                        camera = nil
                        switch result {
                        case .code(let code): capture = .barcode(code)
                        case .unreadable: report("Couldn’t verify that barcode. Try again or choose a label photo.")
                        case .unavailable: reportScannerUnavailable()
                        }
                    }
                    .navigationTitle("Scan barcode")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancel") { camera = nil }
                        }
                    }
                    .safeAreaInset(edge: .bottom) {
                        Text("Center the bottle’s EAN or UPC barcode in the frame.")
                            .padding().frame(maxWidth: .infinity).background(.regularMaterial)
                    }
                }
            }
        }
    }

    private func begin(_ source: Work.Source) {
        notice = nil
        isProcessing = true
        pending = Work(source: source)
    }

    private func progressText(_ source: Work.Source) -> String {
        if case .openCamera = source { return "Opening camera…" }
        return "Reading label…"
    }

    private func current(_ work: Work) -> Bool {
        !Task.isCancelled && pending?.id == work.id
    }

    private func finish() {
        pending = nil
        isProcessing = false
    }

    private func report(_ text: String, settings: Bool = false) {
        notice = Notice(text: text, offersSettings: settings)
        UIAccessibility.post(notification: .announcement, argument: text)
    }

    private func perform(_ work: Work) async {
        do {
            let input: LabelImageProcessor.Input
            switch work.source {
            case .openCamera(let mode):
                await openCamera(mode, for: work)
                return
            case .camera(let image):
                input = .camera(image)
            case .library(let item):
                guard let data = try await item.loadTransferable(type: Data.self) else {
                    throw LabelImageProcessor.ImageError.unreadable
                }
                input = .photo(data)
            }
            guard current(work) else { return }
            let scan = try await LabelImageProcessor.shared.process(input)
            guard current(work) else { return }
            // Read the live draft AFTER OCR, so typing while a scan is in flight is never lost.
            if let barcodeProduct, barcodeProduct.conflicts(name: scan.suggestions.name, producer: scan.suggestions.producer) {
                finish()
                report("This label doesn’t match the barcode result. Nothing changed. Check the bottle or stop using the barcode before scanning again.")
                return
            }
            var updated = draft
            scan.suggestions.fillBlanks(in: &updated)
            updated.labelImage = scan.jpeg
            updated.recognizedText = scan.text
            draft = updated
            finish()
            if scan.recognitionFailed {
                report("Photo attached, but the label couldn’t be read. Enter the details manually or try a clearer photo.")
            } else if scan.text.isEmpty {
                report("Photo attached. No label text was found; you can enter the details manually.")
            } else {
                if updated.name.isEmpty && updated.producer.isEmpty {
                    report("Couldn’t identify the wine. Scan the barcode or enter a name from the label.")
                } else {
                    report(scan.usedIntelligence ? "Read with Apple Intelligence. Review the details before saving." :
                           "Read from label text. Check the details or scan the barcode to fill gaps.")
                }
                onLabelRead(updated, scan.suggestions)
            }
        } catch {
            guard current(work) else { return }
            finish()
            report("Couldn’t import label. \(error.localizedDescription)")
        }
    }

    private func reportScannerUnavailable() {
        report("Barcode scanning isn’t available. Take or choose a photo of the barcode instead.")
    }

    private func openCamera(_ mode: CameraMode, for work: Work) async {
        var status = AVCaptureDevice.authorizationStatus(for: .video)
        if status == .notDetermined, UIImagePickerController.isSourceTypeAvailable(.camera) {
            _ = await AVCaptureDevice.requestAccess(for: .video)
            status = AVCaptureDevice.authorizationStatus(for: .video)
        }
        guard current(work) else { return }
        finish()
        switch status {
        case .denied:
            report("Camera access is off. Allow it in Settings or choose an existing label photo.", settings: true)
        case .restricted:
            report("Camera access is restricted on this device. Choose an existing label photo instead.")
        case .authorized where UIImagePickerController.isSourceTypeAvailable(.camera):
            if mode == .barcode && !BarcodeScanner.available {
                reportScannerUnavailable()
            } else {
                camera = mode
            }
        default:
            report("No camera is available. Choose an existing label photo instead.")
        }
    }
}

private struct LabelCamera: UIViewControllerRepresentable {
    enum Result { case image(UIImage), cancelled, failed }
    let complete: (Result) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(complete: complete) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.cameraCaptureMode = .photo
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ picker: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        private let complete: (Result) -> Void
        init(complete: @escaping (Result) -> Void) { self.complete = complete }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { complete(.cancelled) }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            guard let image = info[.originalImage] as? UIImage else { complete(.failed); return }
            complete(.image(image))
        }
    }
}

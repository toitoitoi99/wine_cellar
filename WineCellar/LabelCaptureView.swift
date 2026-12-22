import AVFoundation
import PhotosUI
import SwiftUI
import UIKit

@MainActor
struct LabelCaptureView: View {
    @Binding var draft: BottleDraft
    @Binding var isProcessing: Bool
    let onLabelRead: (BottleDraft) -> Void
    @Environment(\.openURL) private var openURL
    @State private var selection: PhotosPickerItem?
    @State private var pending: Work?
    @State private var cameraPresented = false
    @State private var notice: Notice?
    @State private var thumbnail: UIImage?

    private struct Work: Identifiable {
        enum Source { case openCamera, camera(UIImage), library(PhotosPickerItem) }
        let id = UUID()
        let source: Source
    }

    private struct Notice {
        let text: String
        var offersSettings = false
    }

    init(draft: Binding<BottleDraft>, isProcessing: Binding<Bool>, onLabelRead: @escaping (BottleDraft) -> Void) {
        _draft = draft
        _isProcessing = isProcessing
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
            Button { begin(.openCamera) } label: {
                Label("Take label photo", systemImage: "camera")
            }
            PhotosPicker(selection: $selection, matching: .images, preferredItemEncoding: .current) {
                Label("Choose label photo", systemImage: "photo.on.rectangle")
            }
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
            Text("Label text is read on this device. Suggestions fill only empty bottle details; you can edit them before saving.")
        }
        .onChange(of: selection) { _, item in
            guard let item else { return }
            selection = nil // Allow choosing the same photo again, including after a failed import.
            begin(.library(item))
        }
        .task(id: pending?.id) {
            if let pending { await perform(pending) }
        }
        .task(id: draft.labelImage) {
            guard let data = draft.labelImage else { thumbnail = nil; return }
            let preview = await LabelImageProcessor.shared.thumbnail(data, maxDimension: 640)
            if !Task.isCancelled { thumbnail = preview }
        }
        .fullScreenCover(isPresented: $cameraPresented) {
            LabelCamera { result in
                cameraPresented = false
                switch result {
                case .image(let image): begin(.camera(image))
                case .cancelled: break
                case .failed: report("The camera didn’t return a photo. Try again or choose an existing photo.")
                }
            }.ignoresSafeArea()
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
            case .openCamera:
                await openCamera(for: work)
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
                report("Label read. Review the bottle details before saving.")
                onLabelRead(updated)
            }
        } catch {
            guard current(work) else { return }
            finish()
            report("Couldn’t import label. \(error.localizedDescription)")
        }
    }

    private func openCamera(for work: Work) async {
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
            cameraPresented = true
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

import AppIntents
import OloKit
import Photos
import PhotosUI
import SwiftUI
import UIKit
import Vision

// Shake to fact-check, and Point and ask (10 December 2026).
//
// iOS does not let one app read another app's screen, so Olo checks what you can hand it: the
// latest screenshot (take one with the side button and volume up, then open Olo), any photo, or
// the camera. The text is read on this iPhone with Apple's Vision framework; only the text goes
// with the question, never the picture.

/// Reads the text in a picture on this iPhone.
enum TextReader {
    static func text(in image: UIImage) async -> String {
        guard let cg = image.cgImage else { return "" }
        let orientation = CGImagePropertyOrientation(image.imageOrientation)
        return await withCheckedContinuation { (c: CheckedContinuation<String, Never>) in
            DispatchQueue.global(qos: .userInitiated).async {
                // Performed synchronously and read afterwards, so the continuation resumes exactly once.
                let request = VNRecognizeTextRequest()
                request.recognitionLevel = .accurate
                request.usesLanguageCorrection = true
                let handler = VNImageRequestHandler(cgImage: cg, orientation: orientation, options: [:])
                guard (try? handler.perform([request])) != nil else { c.resume(returning: ""); return }
                let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
                c.resume(returning: FactCheck.joinLines(lines))
            }
        }
    }
}

extension CGImagePropertyOrientation {
    init(_ o: UIImage.Orientation) {
        switch o {
        case .up: self = .up
        case .down: self = .down
        case .left: self = .left
        case .right: self = .right
        case .upMirrored: self = .upMirrored
        case .downMirrored: self = .downMirrored
        case .leftMirrored: self = .leftMirrored
        case .rightMirrored: self = .rightMirrored
        @unknown default: self = .up
        }
    }
}

/// The newest picture in the Screenshots album, with the person's permission.
enum Screenshots {
    enum Failure: Error { case notAllowed, none }

    static func latest() async throws -> UIImage {
        let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        guard status == .authorized || status == .limited else { throw Failure.notAllowed }
        let albums = PHAssetCollection.fetchAssetCollections(with: .smartAlbum, subtype: .smartAlbumScreenshots, options: nil)
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        options.fetchLimit = 1
        let asset: PHAsset?
        if let album = albums.firstObject {
            asset = PHAsset.fetchAssets(in: album, options: options).firstObject
        } else {
            options.predicate = NSPredicate(format: "(mediaSubtypes & %d) != 0", PHAssetMediaSubtype.photoScreenshot.rawValue)
            asset = PHAsset.fetchAssets(with: .image, options: options).firstObject
        }
        guard let asset else { throw Failure.none }
        let request = PHImageRequestOptions()
        request.deliveryMode = .highQualityFormat
        request.isNetworkAccessAllowed = true
        request.isSynchronous = false
        return try await withCheckedThrowingContinuation { c in
            var done = false
            PHImageManager.default().requestImage(for: asset, targetSize: PHImageManagerMaximumSize, contentMode: .aspectFit, options: request) { image, info in
                // With highQualityFormat the handler is called once; guard anyway.
                guard !done else { return }
                done = true
                if let image { c.resume(returning: image) } else { c.resume(throwing: Failure.none) }
            }
        }
    }
}

/// The camera, for Point and ask.
struct CameraPicker: UIViewControllerRepresentable {
    let picked: (UIImage?) -> Void

    static var available: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }

    func makeCoordinator() -> Coordinator { Coordinator(picked: picked) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let c = UIImagePickerController()
        c.sourceType = .camera
        c.delegate = context.coordinator
        return c
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let picked: (UIImage?) -> Void
        init(picked: @escaping (UIImage?) -> Void) { self.picked = picked }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            picked(info[.originalImage] as? UIImage)
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { picked(nil) }
    }
}

/// What opened the Look and check sheet.
struct LookRequest: Identifiable, Equatable {
    enum Mode: Equatable { case factCheck, ask }
    enum Start: Equatable { case choose, latestScreenshot, camera }
    let id = UUID()
    var mode: Mode
    var start: Start = .choose
}

struct FactCheckScreenshotIntent: AppIntent {
    static var title: LocalizedStringResource = "Fact-check my latest screenshot"
    static var description = IntentDescription("Olo reads the text in your newest screenshot on this iPhone and checks its claims against sources.")
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        PendingScreen.shared.screen = .look(LookRequest(mode: .factCheck, start: .latestScreenshot))
        return .result()
    }
}

struct PointAndAskIntent: AppIntent {
    static var title: LocalizedStringResource = "Point and ask Olo"
    static var description = IntentDescription("Opens the camera. Take a photo of a label, a sign or a page and ask Olo about it.")
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        PendingScreen.shared.screen = .look(LookRequest(mode: .ask, start: .camera))
        return .result()
    }
}

/// Fact-check a screenshot or a photo, or point the camera and ask. Shows the text that was read,
/// which can be corrected, before anything is sent.
struct LookAndCheckView: View {
    let request: LookRequest
    var sent: () -> Void = {}
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var mode: LookRequest.Mode = .factCheck
    @State private var image: UIImage?
    @State private var text = ""
    @State private var question = ""
    @State private var reading = false
    @State private var problem: String?
    @State private var photo: PhotosPickerItem?
    @State private var camera = false
    @State private var source = "a screenshot"
    @State private var started = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("What to do", selection: $mode) {
                        Text("Fact-check").tag(LookRequest.Mode.factCheck)
                        Text("Ask about it").tag(LookRequest.Mode.ask)
                    }
                    .pickerStyle(.segmented)
                }
                Section {
                    Button { Task { await latestScreenshot() } } label: { Label("Use my latest screenshot", systemImage: "camera.viewfinder") }
                    PhotosPicker(selection: $photo, matching: .images) { Label("Choose a photo", systemImage: "photo") }
                    if CameraPicker.available {
                        Button { camera = true } label: { Label("Take a photo", systemImage: "camera") }
                    }
                } footer: {
                    Text("iOS does not let apps read other apps' screens. Take a screenshot (side button and volume up), then come here. The text is read on this iPhone and only the text is sent.")
                }
                if let image {
                    Section {
                        Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 180).frame(maxWidth: .infinity)
                    }
                }
                if reading {
                    Section { HStack { ProgressView(); Text("Reading the text").foregroundStyle(.secondary) } }
                }
                if let problem { Section { Text(problem).foregroundStyle(.red) } }
                if !text.isEmpty || image != nil {
                    Section {
                        TextField("Text", text: $text, axis: .vertical).lineLimit(3...12).font(.footnote)
                    } header: { Text("Text Olo read") } footer: {
                        Text(text.isEmpty ? "No text was found. Type what you want checked." : "Correct anything that was misread. This is what will be sent.")
                    }
                    if mode == .ask {
                        Section("Your question") {
                            TextField("What is this? Is it safe? What does it mean?", text: $question, axis: .vertical).lineLimit(1...4)
                        }
                    }
                    Section {
                        Button(mode == .factCheck ? "Fact-check it" : "Ask Olo") { send() }
                            .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    } footer: {
                        Text(mode == .factCheck ? "Turn on Private in the chat first if you do not want this kept." : "Olo answers from the text in the photo and its sources.")
                    }
                }
            }
            .navigationTitle(mode == .factCheck ? "Fact-check" : "Point and ask")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .onChange(of: photo) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self), let picked = UIImage(data: data) {
                        source = "a photo"
                        await read(picked)
                    } else {
                        problem = "That photo could not be opened."
                    }
                }
            }
            .fullScreenCover(isPresented: $camera) {
                CameraPicker { picked in
                    camera = false
                    if let picked { source = "a photo"; Task { await read(picked) } }
                }
                .ignoresSafeArea()
            }
            .onAppear {
                guard !started else { return }
                started = true
                mode = request.mode
                switch request.start {
                case .latestScreenshot: Task { await latestScreenshot() }
                case .camera: if CameraPicker.available { camera = true }
                case .choose: break
                }
            }
        }
    }

    private func latestScreenshot() async {
        problem = nil
        do {
            let shot = try await Screenshots.latest()
            source = "a screenshot"
            await read(shot)
        } catch Screenshots.Failure.notAllowed {
            problem = "Olo is not allowed to see your photos. Allow it in Settings, Olo, Photos, or choose a photo instead."
        } catch {
            problem = "There is no screenshot on this iPhone yet. Press the side button and volume up together, then try again."
        }
    }

    private func read(_ picked: UIImage) async {
        image = picked
        reading = true
        problem = nil
        text = await TextReader.text(in: picked)
        reading = false
        // Never sent straight away, even from the shortcut: the screenshot may hold something private,
        // so the person sees the text and presses Fact-check it.
    }

    private func send() {
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { return }
        let prompt = mode == .factCheck ? FactCheck.prompt(text: body, source: source) : FactCheck.askAbout(text: body, question: question)
        dismiss()
        sent()
        model.ask(prompt, shareCalendar: false)
    }
}

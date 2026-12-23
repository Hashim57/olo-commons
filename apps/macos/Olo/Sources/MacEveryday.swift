import AppKit
import AVFoundation
import OloKit
import SwiftUI
import Vision

// Everyday help on My Day for the Mac (23 December 2026), the same rules as the iPhone (OloKit
// Everyday.swift): check a medicine box from a photo, check a letter or a message for a scam, family
// messages in their own voices, the life story book, calm evenings and the carer's daily summary.
// Everything is read and kept on this Mac; a scam check goes to Olo and Zeus only when asked.

// MARK: - Storage and the log

extension MacCareStore {
    static var voices: URL {
        let v = folder.appendingPathComponent("voices", isDirectory: true)
        try? FileManager.default.createDirectory(at: v, withIntermediateDirectories: true)
        return v
    }

    func voiceURL(_ note: VoiceNote) -> URL? { note.file.map { Self.voices.appendingPathComponent($0) } }

    func storyImage(_ story: LifeStory) -> NSImage? {
        guard let name = story.photo, !MacScreenshotMode.on else { return nil }
        return NSImage(contentsOf: Self.photos.appendingPathComponent(name))
    }

    func log(_ event: CareGuide.LogEvent) {
        guard !MacScreenshotMode.on, profile.isSetUp else { return }
        saveQuietly(CareGuide.log(profile, event, at: Date()))
    }

    func played(_ note: VoiceNote) {
        guard !MacScreenshotMode.on else { return }
        saveQuietly(CareGuide.markPlayed(profile, note: note.id, at: Date()))
    }
}

// MARK: - Reading the words in a picture

enum MacTextReader {
    static func text(at url: URL) async -> String {
        guard let image = NSImage(contentsOf: url), let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return "" }
        return await withCheckedContinuation { (c: CheckedContinuation<String, Never>) in
            DispatchQueue.global(qos: .userInitiated).async {
                let request = VNRecognizeTextRequest()
                request.recognitionLevel = .accurate
                request.usesLanguageCorrection = true
                guard (try? VNImageRequestHandler(cgImage: cg, options: [:]).perform([request])) != nil else { c.resume(returning: ""); return }
                let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
                c.resume(returning: lines.joined(separator: "\n"))
            }
        }
    }

    @MainActor static func chooseImage() -> URL? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        return panel.runModal() == .OK ? panel.url : nil
    }
}

// MARK: - Check my medicine

struct MacMedicineCheck: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var guide = MacCareStore.shared
    @State private var result: MedicineCheck.Result?
    @State private var reading = false
    @State private var typed = ""

    var body: some View {
        VStack(spacing: 18) {
            Text("Check my medicine").font(.largeTitle.weight(.bold))
            if reading { ProgressView("Reading the box") }
            if let r = result {
                Image(systemName: icon(r.verdict)).font(.system(size: 64)).foregroundStyle(tint(r.verdict))
                if let m = r.medicine { Text(m.name).font(.title.weight(.bold)) }
                Text(r.spoken).font(.title2).multilineTextAlignment(.center).frame(maxWidth: 560)
                if r.verdict == .takeNow, let m = r.medicine {
                    Button("I've Taken It") { guide.taken(m); dismiss() }.buttonStyle(.borderedProminent).tint(.orange).controlSize(.large)
                }
            } else {
                OloCharacter(size: 110)
                Text("Choose a photo of the box or packet, with its name showing, or type the name on it.").font(.title3).multilineTextAlignment(.center)
            }
            HStack {
                Button("Choose a Photo...") { Task { await choose() } }.controlSize(.large)
                TextField("Name on the box", text: $typed).textFieldStyle(.roundedBorder).frame(width: 220).onSubmit { check(typed) }
                Button("Check") { check(typed) }.disabled(typed.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            Text("Read on this Mac and matched to your carer's list. Olo gives no medical advice.").font(.caption).foregroundStyle(.secondary)
            HStack { Spacer(); Button("Done") { model.voice.stop(); dismiss() }.keyboardShortcut(.cancelAction) }
        }
        .padding(28)
        .frame(minWidth: 640, minHeight: 460)
        .onAppear { if MacScreenshotMode.on { check("Donepezil 5 mg") } }
    }

    private func choose() async {
        guard let url = MacTextReader.chooseImage() else { return }
        reading = true
        let text = await MacTextReader.text(at: url)
        reading = false
        check(text.isEmpty ? " " : text)
    }

    private func check(_ text: String) {
        let r = MedicineCheck.check(text: text, profile: guide.profile, now: MacScreenshotMode.now ?? Date())
        result = r
        if !MacScreenshotMode.on { model.voice.toggle(turn: UUID(), text: r.spoken, api: model.api) }
    }

    private func icon(_ v: MedicineCheck.Verdict) -> String {
        switch v { case .takeNow: return "checkmark.circle.fill"; case .notYet: return "clock.fill"; case .alreadyTaken: return "hand.raised.fill"; case .unknown: return "questionmark.circle.fill" }
    }
    private func tint(_ v: MedicineCheck.Verdict) -> Color {
        switch v { case .takeNow: return .green; case .notYet: return .blue; case .alreadyTaken: return .orange; case .unknown: return .red }
    }
}

// MARK: - Is it a scam?

struct MacScamCheck: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var guide = MacCareStore.shared
    @State private var text = ""
    @State private var result: ScamCheck.Result?
    @State private var reading = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Is it a scam?").font(.largeTitle.weight(.bold))
            Text("Paste a message or an email, or choose a photo of a letter. It is read on this Mac.").foregroundStyle(.secondary)
            TextEditor(text: $text).font(.title3).frame(minHeight: 120).overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.primary.opacity(0.15)))
            HStack {
                Button("Choose a Photo...") { Task { await choose() } }
                Button("Paste") { text = NSPasteboard.general.string(forType: .string) ?? text }
                Spacer()
                if reading { ProgressView().controlSize(.small) }
                Button("Check It") { check() }.buttonStyle(.borderedProminent).controlSize(.large)
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            if let r = result {
                let tint: Color = r.level == .likelyScam ? .red : (r.level == .careful ? .orange : .green)
                VStack(alignment: .leading, spacing: 8) {
                    Label(r.level == .likelyScam ? "This looks like a scam" : (r.level == .careful ? "Be careful" : "No usual signs of a scam"),
                          systemImage: r.level == .noSigns ? "checkmark.shield.fill" : "exclamationmark.triangle.fill")
                        .font(.title.weight(.bold)).foregroundStyle(tint)
                    Text(r.spoken).font(.title3)
                    ForEach(r.reasons, id: \.self) { Text("\u{2022} \($0)") }
                    HStack {
                        if let phone = guide.profile.helpPhone, let url = URL(string: "tel:" + phone.filter { $0.isNumber || $0 == "+" }) {
                            Button("Call \(guide.profile.helpName ?? "for Help")") { NSWorkspace.shared.open(url) }.tint(.red).buttonStyle(.borderedProminent)
                        }
                        Button("Ask Olo and Zeus to Look Closer") {
                            let body = text
                            dismiss()
                            model.panel = nil
                            model.ask(ScamCheck.prompt(text: body), in: model.newConversation())
                        }
                    }
                }
                .padding(14).background(tint.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                Text("Olo looks for the signs scams share and can miss a new trick. When money or your details are asked for, always check with someone you trust.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            HStack { Spacer(); Button("Done") { model.voice.stop(); dismiss() }.keyboardShortcut(.cancelAction) }
        }
        .padding(28)
        .frame(minWidth: 680, minHeight: 520)
        .onAppear {
            if MacScreenshotMode.on {
                text = "Hi Mum, this is my new number, I dropped my phone. Can you send money for a bill today? It's urgent, don't tell Dad."
                result = ScamCheck.assess(text: text, profile: guide.profile)
            }
        }
    }

    private func choose() async {
        guard let url = MacTextReader.chooseImage() else { return }
        reading = true
        text = await MacTextReader.text(at: url)
        reading = false
        check()
    }

    private func check() {
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { return }
        let r = ScamCheck.assess(text: body, profile: guide.profile)
        result = r
        guide.log(.scamCheck(warned: r.level != .noSigns))
        model.voice.toggle(turn: UUID(), text: r.spoken, api: model.api)
    }
}

// MARK: - The life story book

struct MacLifeStory: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var guide = MacCareStore.shared
    @State private var page = 0
    private static let turn = UUID()

    var body: some View {
        let stories = guide.profile.stories
        VStack(spacing: 18) {
            if stories.indices.contains(page) {
                let s = stories[page]
                HStack(alignment: .top, spacing: 28) {
                    Group {
                        if let img = guide.storyImage(s) { Image(nsImage: img).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 18)) }
                        else { OloCharacter(size: 200) }
                    }
                    .frame(width: 340, height: 300)
                    VStack(alignment: .leading, spacing: 12) {
                        if let y = s.year, !y.isEmpty { Text(y).font(.title2.weight(.semibold)).foregroundStyle(.secondary) }
                        Text(s.title).font(.system(size: 40, weight: .bold, design: .rounded))
                        ScrollView { Text(s.text).font(.title2).frame(maxWidth: .infinity, alignment: .leading) }
                        Button {
                            model.voice.toggle(turn: Self.turn, text: [s.title + ".", s.year.map { "In \($0)." }, s.text].compactMap { $0 }.joined(separator: " "), api: model.api)
                        } label: {
                            Label(model.voice.speakingTurn == Self.turn ? "Stop" : "Read It to Me", systemImage: model.voice.speakingTurn == Self.turn ? "stop.circle.fill" : "speaker.wave.3.fill")
                                .font(.title3).padding(.horizontal, 10).padding(.vertical, 4)
                        }
                        .buttonStyle(.borderedProminent).controlSize(.large)
                    }
                }
            }
            HStack {
                Button { model.voice.stop(); page -= 1 } label: { Label("Back", systemImage: "chevron.left").font(.title3) }.disabled(page == 0)
                    .keyboardShortcut(.leftArrow, modifiers: [])
                Spacer()
                Text("\(min(page + 1, stories.count)) of \(stories.count)").font(.title3).foregroundStyle(.secondary)
                Spacer()
                Button { model.voice.stop(); page += 1 } label: { Label("Next", systemImage: "chevron.right").font(.title3) }.disabled(page + 1 >= stories.count)
                    .keyboardShortcut(.rightArrow, modifiers: [])
                Button("Done") { model.voice.stop(); dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(32)
        .frame(minWidth: 860, minHeight: 520)
    }
}

// MARK: - Family voices

@MainActor
final class MacFamilyAudio: NSObject, ObservableObject, AVAudioPlayerDelegate {
    static let shared = MacFamilyAudio()
    @Published private(set) var playing: UUID?
    @Published private(set) var recording: UUID?
    @Published private(set) var seconds = 0
    private var player: AVAudioPlayer?
    private var recorder: AVAudioRecorder?
    private var file: String?
    private var timer: Timer?

    func play(_ note: VoiceNote, from url: URL) {
        stop()
        guard let p = try? AVAudioPlayer(contentsOf: url) else { return }
        p.delegate = self
        p.play()
        player = p
        playing = note.id
    }

    func stop() { player?.stop(); player = nil; playing = nil }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in self.playing = nil }
    }

    func record(for id: UUID) async -> Bool {
        guard await AVCaptureDevice.requestAccess(for: .audio) else { return false }
        let name = UUID().uuidString + ".m4a"
        let settings: [String: Any] = [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 1]
        guard let r = try? AVAudioRecorder(url: MacCareStore.voices.appendingPathComponent(name), settings: settings) else { return false }
        r.record(forDuration: 120)
        recorder = r
        file = name
        recording = id
        seconds = 0
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in Task { @MainActor in self?.seconds += 1 } }
        return true
    }

    func finish() -> String? {
        recorder?.stop()
        timer?.invalidate()
        recording = nil
        defer { file = nil }
        return seconds > 0 ? file : nil
    }
}

// MARK: - Sending the daily summary

enum MacSummary {
    static func send(_ profile: CareProfile) {
        let text = CareGuide.carerSummary(profile, now: Date())
        let to = (profile.summaryPhone?.isEmpty == false ? profile.summaryPhone : profile.helpPhone) ?? ""
        if let service = NSSharingService(named: .composeMessage), service.canPerform(withItems: [text]) {
            if !to.isEmpty { service.recipients = [to] }
            service.perform(withItems: [text])
        } else {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        }
    }
}

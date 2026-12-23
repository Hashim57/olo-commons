import AppIntents
import AVFoundation
import MessageUI
import OloKit
import PhotosUI
import SwiftUI
import UIKit
import WidgetKit

// Everyday help on My Day (23 December 2026): check a medicine box with the camera, check a letter or
// a message for a scam, family messages in their own voices, the life story book, calm evenings, the
// daily summary for a carer, the Lock Screen and Apple Watch, and Siri. The rules are in OloKit
// (Everyday.swift); this file is the iPhone's side. Nothing here is sent to Helius Network except a
// scam check the person chooses to send to Olo and Zeus.

// MARK: - Storage, the log and sharing

extension CareStore {
    static var voices: URL {
        let v = folder.appendingPathComponent("voices", isDirectory: true)
        try? FileManager.default.createDirectory(at: v, withIntermediateDirectories: true)
        return v
    }

    func voiceURL(_ note: VoiceNote) -> URL? { note.file.map { Self.voices.appendingPathComponent($0) } }

    func storyImage(_ story: LifeStory) -> UIImage? {
        guard let name = story.photo, !ScreenshotMode.on else { return nil }
        return UIImage(contentsOfFile: Self.photos.appendingPathComponent(name).path)
    }

    /// Adds one event to today's counts (never the words of a question).
    func log(_ event: CareGuide.LogEvent) {
        guard !ScreenshotMode.on, profile.isSetUp else { return }
        saveQuietly(CareGuide.log(profile, event, at: Date()))
        // The carer's phone hears of Help, the way home and a scam warning (CarerLinkViews.swift).
        let share = CarerShare.shared
        switch event {
        case .help: share.event(.help(profile, at: Date()))
        case .home: share.event(.home(profile, at: Date()))
        case .scamCheck(let warned): if warned { share.event(.scam(profile, at: Date())) }
        case .question: break
        }
        share.state(profile)
    }

    func played(_ note: VoiceNote) {
        guard !ScreenshotMode.on else { return }
        saveQuietly(CareGuide.markPlayed(profile, note: note.id, at: Date()))
    }

    /// The share for the Lock Screen widget and the watch.
    func share(now: Date = Date()) -> MyDayShare? {
        guard profile.isSetUp else { return nil }
        let doses = CareGuide.doses(profile, now: now)
        let meds = profile.medicines.map { m -> MyDayShare.Med in
            let mine = doses.filter { $0.medicine.id == m.id }
            let taken = mine.contains { if case .taken = $0.state { return true } else { return false } }
            let due = mine.contains { $0.state == .due }
            let next = mine.first { $0.state == .later }?.time.shown
            return MyDayShare.Med(id: m.id.uuidString, name: m.name, dose: m.dose, dueNow: due, takenToday: taken, nextTime: next)
        }
        return MyDayShare(name: profile.callName,
                          steps: profile.routine.map { MyDayShare.Step(hour: $0.time.hour, minute: $0.time.minute, title: $0.title) },
                          meds: meds, helpName: profile.helpName, helpPhone: profile.helpPhone, updated: now)
    }

    /// Writes the share for the widget, sends it to the watch, and asks the widgets to redraw.
    func publish() {
        guard !ScreenshotMode.on else { return }
        let s = share()
        if let data = s?.data() { SharedStore.defaults.set(data, forKey: MyDayShare.key) } else { SharedStore.defaults.removeObject(forKey: MyDayShare.key) }
        WatchLink.shared.send(s)
        WidgetCenter.shared.reloadAllTimelines()
        CarerShare.shared.state(profile)
    }

    /// The evening reminder to send the carer the day's summary, when the person agreed to it.
    func summaryReminders() -> [CareGuide.DailyReminder] {
        guard profile.shareSummary, let to = DaySummary.recipient(profile) else { return [] }
        let who = profile.helpName ?? to
        return [CareGuide.DailyReminder(id: "olo.guide.summary", time: ClockTime(hour: 20, minute: 30),
                                        title: "Tell \(who) about your day",
                                        body: "Open My Day and tap Send to share today's summary with \(who).")]
    }
}

// MARK: - Family voices: recording and playing

/// Records a family message on this iPhone (m4a, protected like the rest of the guide).
@MainActor
final class FamilyRecorder: NSObject, ObservableObject, AVAudioRecorderDelegate {
    @Published private(set) var recording = false
    @Published private(set) var seconds = 0
    @Published var problem: String?
    private var recorder: AVAudioRecorder?
    private var timer: Timer?
    private var file: String?

    func start() async {
        problem = nil
        guard await AVAudioApplication.requestRecordPermission() else {
            problem = "Olo is not allowed to use the microphone. Allow it in Settings, Olo, Microphone."
            return
        }
        do {
            try AudioSession.record(mix: false)
            let name = UUID().uuidString + ".m4a"
            let url = CareStore.voices.appendingPathComponent(name)
            let settings: [String: Any] = [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 1,
                                           AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue]
            let r = try AVAudioRecorder(url: url, settings: settings)
            r.delegate = self
            r.record(forDuration: 120)
            recorder = r
            file = name
            recording = true
            seconds = 0
            timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                Task { @MainActor in self?.seconds += 1 }
            }
        } catch {
            problem = "The recording could not start."
        }
    }

    /// Stops and returns the file name, protected on disk.
    func stop() -> String? {
        recorder?.stop()
        timer?.invalidate()
        recording = false
        AudioSession.playback()
        guard let file else { return nil }
        let url = CareStore.voices.appendingPathComponent(file)
        try? FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: url.path)
        self.file = nil
        return seconds > 0 ? file : nil
    }

    nonisolated func audioRecorderDidFinishRecording(_ recorder: AVAudioRecorder, successfully flag: Bool) {
        Task { @MainActor in if self.recording { _ = self.stop() } }
    }
}

@MainActor
final class FamilyPlayer: NSObject, ObservableObject, AVAudioPlayerDelegate {
    static let shared = FamilyPlayer()
    @Published private(set) var playing: UUID?
    private var player: AVAudioPlayer?

    func play(_ note: VoiceNote, from url: URL) {
        stop()
        AudioSession.playback()
        guard let p = try? AVAudioPlayer(contentsOf: url) else { return }
        p.delegate = self
        p.play()
        player = p
        playing = note.id
    }

    func stop() {
        player?.stop()
        player = nil
        playing = nil
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in self.playing = nil }
    }
}

// MARK: - The medicine box check

struct MedicineCheckView: View {
    @EnvironmentObject var guide: CareStore
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var voice: Voice
    @Environment(\.dismiss) private var dismiss
    @State private var camera = false
    @State private var reading = false
    @State private var result: MedicineCheck.Result?
    @State private var problem: String?
    @State private var started = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    if reading {
                        ProgressView("Reading the box").font(.title3).padding(40)
                    } else if let result {
                        resultView(result)
                    } else {
                        OloFace(mood: .happy, size: 120)
                        Text("Hold the box or packet up to the camera, with its name showing.").font(.title2).multilineTextAlignment(.center)
                    }
                    if let problem { Text(problem).font(.title3).foregroundStyle(.red).multilineTextAlignment(.center) }
                    if CameraPicker.available {
                        Button { camera = true } label: {
                            Label(result == nil ? "Open the camera" : "Check another box", systemImage: "camera.fill")
                                .font(.title3.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 56)
                        }
                        .buttonStyle(.bordered)
                    }
                    Text("The box is read on this iPhone and matched to the list your carer made. Olo gives no medical advice.")
                        .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                .padding(24)
            }
            .navigationTitle("Check my medicine")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { voice.hush(); dismiss() } } }
            .fullScreenCover(isPresented: $camera) {
                CameraPicker { picked in
                    camera = false
                    if let picked { Task { await read(picked) } }
                }
                .ignoresSafeArea()
            }
            .onAppear {
                guard !started else { return }
                started = true
                if ScreenshotMode.on {
                    result = MedicineCheck.check(text: "Donepezil 5 mg tablets", profile: guide.profile, now: ScreenshotMode.now ?? Date())
                } else if CameraPicker.available {
                    camera = true
                } else {
                    problem = "This iPhone has no camera Olo can use."
                }
            }
        }
    }

    private func resultView(_ r: MedicineCheck.Result) -> some View {
        let (icon, tint): (String, Color) = {
            switch r.verdict {
            case .takeNow: return ("checkmark.circle.fill", .green)
            case .notYet: return ("clock.fill", .blue)
            case .alreadyTaken: return ("hand.raised.fill", .orange)
            case .unknown: return ("questionmark.circle.fill", .red)
            }
        }()
        return VStack(spacing: 18) {
            Image(systemName: icon).font(.system(size: 72)).foregroundStyle(tint)
            if let m = r.medicine { Text(m.name).font(.largeTitle.weight(.bold)).multilineTextAlignment(.center) }
            Text(r.spoken).font(.title2).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            if r.verdict == .takeNow, let m = r.medicine {
                Button {
                    guide.taken(m)
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    voice.read("Well done. I've noted that you took your \(m.name.lowercased()).", api: model.api)
                    dismiss()
                } label: {
                    Label("I've taken it", systemImage: "hand.thumbsup.fill").font(.title2.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 60)
                }
                .buttonStyle(.borderedProminent).tint(.orange)
            }
            if r.verdict != .takeNow, let phone = guide.profile.helpPhone, let url = DayGuideView.call(phone) {
                Button { UIApplication.shared.open(url) } label: {
                    Label("Call \(guide.profile.helpName ?? "for help")", systemImage: "phone.fill").font(.title2.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 60)
                }
                .buttonStyle(.borderedProminent).tint(.red)
            }
        }
    }

    private func read(_ image: UIImage) async {
        reading = true
        problem = nil
        let text = await TextReader.text(in: image)
        reading = false
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            problem = "I couldn't read any words. Turn the box so its name faces the camera, and try again."
            voice.read(problem!, api: model.api)
            return
        }
        let r = MedicineCheck.check(text: text, profile: guide.profile, now: Date())
        result = r
        voice.read(r.spoken, api: model.api)
    }
}

// MARK: - Is this a scam?

struct ScamCheckView: View {
    /// Sends the closer check to the chat, where Olo answers and Zeus checks the claims.
    var askOlo: (String) -> Void
    @EnvironmentObject var guide: CareStore
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var voice: Voice
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var camera = false
    @State private var photo: PhotosPickerItem?
    @State private var reading = false
    @State private var result: ScamCheck.Result?
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if CameraPicker.available {
                        Button { camera = true } label: { Label("Take a photo of a letter", systemImage: "camera.fill").font(.title3) }
                    }
                    Button { Task { await latestScreenshot() } } label: { Label("Use my latest screenshot", systemImage: "camera.viewfinder").font(.title3) }
                    PhotosPicker(selection: $photo, matching: .images) { Label("Choose a photo", systemImage: "photo").font(.title3) }
                    if UIPasteboard.general.hasStrings {
                        Button { text = UIPasteboard.general.string ?? ""; check() } label: { Label("Paste a message", systemImage: "doc.on.clipboard").font(.title3) }
                    }
                } header: { Text("A letter, a text or an email") } footer: {
                    Text("Read on this iPhone. Nothing is sent unless you ask Olo and Zeus to look closer.")
                }
                if reading { Section { HStack { ProgressView(); Text("Reading").foregroundStyle(.secondary) } } }
                if let problem { Section { Text(problem).foregroundStyle(.red) } }
                Section("The words") {
                    TextField("Or type it here", text: $text, axis: .vertical).lineLimit(3...10)
                    Button("Check it") { check() }.font(.title3.weight(.semibold))
                        .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                if let result { resultSection(result) }
            }
            .navigationTitle("Is this a scam?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { voice.hush(); dismiss() } } }
            .fullScreenCover(isPresented: $camera) {
                CameraPicker { picked in
                    camera = false
                    if let picked { Task { await read(picked) } }
                }
                .ignoresSafeArea()
            }
            .onChange(of: photo) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) { await read(image) }
                    else { problem = "That photo could not be opened." }
                }
            }
            .onAppear {
                if ScreenshotMode.on && result == nil {
                    text = "Hi Mum, this is my new number, I dropped my phone. Can you send money for a bill today? It's urgent, don't tell Dad."
                    result = ScamCheck.assess(text: text, profile: guide.profile)
                }
            }
        }
    }

    @ViewBuilder
    private func resultSection(_ r: ScamCheck.Result) -> some View {
        let tint: Color = r.level == .likelyScam ? .red : (r.level == .careful ? .orange : .green)
        Section {
            VStack(alignment: .leading, spacing: 10) {
                Label(r.level == .likelyScam ? "This looks like a scam" : (r.level == .careful ? "Be careful" : "No usual signs of a scam"),
                      systemImage: r.level == .noSigns ? "checkmark.shield.fill" : "exclamationmark.triangle.fill")
                    .font(.title2.weight(.bold)).foregroundStyle(tint)
                Text(r.spoken).font(.title3).fixedSize(horizontal: false, vertical: true)
                ForEach(r.reasons, id: \.self) { reason in
                    Label(reason, systemImage: "circle.fill").labelStyle(BulletLabel()).font(.body)
                }
            }
            .padding(.vertical, 6)
            if let phone = guide.profile.helpPhone, let url = DayGuideView.call(phone) {
                Button { UIApplication.shared.open(url) } label: {
                    Label("Call \(guide.profile.helpName ?? "for help") to check", systemImage: "phone.fill").font(.title3.weight(.semibold))
                }
            }
            if let person = r.mentions, let phone = person.phone, let url = DayGuideView.call(phone), person.phone != guide.profile.helpPhone {
                Button { UIApplication.shared.open(url) } label: {
                    Label("Call \(person.name) on the number you know", systemImage: "phone.arrow.up.right").font(.title3)
                }
            }
            Button {
                let body = text
                dismiss()
                askOlo(ScamCheck.prompt(text: body))
            } label: {
                Label("Ask Olo and Zeus to look closer", systemImage: "bolt.shield").font(.title3)
            }
        } footer: {
            Text("Olo looks for the signs scams share. It can miss a new trick, so when money or your details are asked for, always check with someone you trust.")
        }
    }

    private struct BulletLabel: LabelStyle {
        func makeBody(configuration: Configuration) -> some View {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                configuration.icon.font(.system(size: 6)).foregroundStyle(.secondary)
                configuration.title
            }
        }
    }

    private func check() {
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { return }
        let r = ScamCheck.assess(text: body, profile: guide.profile)
        result = r
        guide.log(.scamCheck(warned: r.level != .noSigns))
        if r.level != .noSigns { UINotificationFeedbackGenerator().notificationOccurred(.warning) }
        voice.read(r.spoken, api: model.api)
    }

    private func read(_ image: UIImage) async {
        reading = true
        problem = nil
        text = await TextReader.text(in: image)
        reading = false
        if text.isEmpty { problem = "No words were found. Type what it says instead." } else { check() }
    }

    private func latestScreenshot() async {
        do { await read(try await Screenshots.latest()) }
        catch Screenshots.Failure.notAllowed { problem = "Olo is not allowed to see your photos. Allow it in Settings, Olo, Photos." }
        catch { problem = "There is no screenshot yet. Press the side button and volume up together, then try again." }
    }
}

// MARK: - The life story book

struct LifeStoryView: View {
    @EnvironmentObject var guide: CareStore
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var voice: Voice
    @Environment(\.dismiss) private var dismiss
    @State private var page = 0

    var body: some View {
        let stories = guide.profile.stories
        NavigationStack {
            TabView(selection: $page) {
                ForEach(Array(stories.enumerated()), id: \.element.id) { i, story in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            if let image = guide.storyImage(story) {
                                Image(uiImage: image).resizable().scaledToFit().frame(maxWidth: .infinity, maxHeight: 320)
                                    .clipShape(RoundedRectangle(cornerRadius: 20))
                            } else {
                                HStack { Spacer(); OloFace(mood: .happy, size: 120); Spacer() }
                            }
                            if let year = story.year, !year.isEmpty { Text(year).font(.title3.weight(.semibold)).foregroundStyle(.secondary) }
                            Text(story.title).font(.system(size: 34, weight: .bold, design: .rounded))
                            Text(story.text).font(.title2).fixedSize(horizontal: false, vertical: true)
                            Button {
                                if voice.speaking { voice.hush() } else { voice.read(spoken(story), api: model.api) }
                            } label: {
                                Label(voice.speaking ? "Stop" : "Read it to me", systemImage: voice.speaking ? "stop.circle.fill" : "speaker.wave.3.fill")
                                    .font(.title3.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 56)
                            }
                            .buttonStyle(.borderedProminent)
                        }
                        .padding(24)
                        .padding(.bottom, 40)
                    }
                    .tag(i)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .always))
            .indexViewStyle(.page(backgroundDisplayMode: .always))
            .navigationTitle("My life story")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { voice.hush(); dismiss() } } }
            .onChange(of: page) { _, _ in voice.hush() }
        }
    }

    private func spoken(_ s: LifeStory) -> String {
        [s.title + ".", s.year.map { "In \($0)." }, s.text].compactMap { $0 }.joined(separator: " ")
    }
}

// MARK: - The daily summary for a carer

enum DaySummary {
    static func recipient(_ p: CareProfile) -> String? {
        let to = (p.summaryPhone?.isEmpty == false ? p.summaryPhone : p.helpPhone)?.filter { $0.isNumber || $0 == "+" }
        return (to?.isEmpty == false) ? to : nil
    }

    static let sentKey = "olo.guide.summarySent"
    static func sentToday() -> Bool { UserDefaults.standard.string(forKey: sentKey) == CareGuide.dayKey(Date()) }
    static func markSent() { UserDefaults.standard.set(CareGuide.dayKey(Date()), forKey: sentKey) }

    static func smsURL(to: String, body: String) -> URL? {
        var c = URLComponents()
        c.scheme = "sms"
        c.path = to
        c.queryItems = [URLQueryItem(name: "body", value: body)]
        return c.url
    }
}

/// Messages with the summary written in; the person (or carer) presses Send.
struct SummaryComposer: UIViewControllerRepresentable {
    let to: String
    let body: String
    var done: (Bool) -> Void

    static var canSend: Bool { MFMessageComposeViewController.canSendText() }

    func makeCoordinator() -> Coordinator { Coordinator(done: done) }

    func makeUIViewController(context: Context) -> MFMessageComposeViewController {
        let c = MFMessageComposeViewController()
        c.recipients = [to]
        c.body = body
        c.messageComposeDelegate = context.coordinator
        return c
    }

    func updateUIViewController(_ controller: MFMessageComposeViewController, context: Context) {}

    final class Coordinator: NSObject, MFMessageComposeViewControllerDelegate {
        let done: (Bool) -> Void
        init(done: @escaping (Bool) -> Void) { self.done = done }
        func messageComposeViewController(_ controller: MFMessageComposeViewController, didFinishWith result: MessageComposeResult) {
            done(result == .sent)
        }
    }
}

/// Opens Messages with today's summary, or the sms: link where Messages cannot be shown.
struct SendSummaryButton: View {
    @EnvironmentObject var guide: CareStore
    var title: String
    @State private var composing = false

    var body: some View {
        if let to = DaySummary.recipient(guide.profile) {
            Button {
                if SummaryComposer.canSend { composing = true }
                else if let url = DaySummary.smsURL(to: to, body: CareGuide.carerSummary(guide.profile, now: Date())) {
                    UIApplication.shared.open(url)
                    DaySummary.markSent()
                }
            } label: {
                Label(title, systemImage: "paperplane.fill").font(.title3.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 52)
            }
            .buttonStyle(.borderedProminent)
            .sheet(isPresented: $composing) {
                SummaryComposer(to: to, body: CareGuide.carerSummary(guide.profile, now: Date())) { sent in
                    if sent { DaySummary.markSent() }
                    composing = false
                }
                .ignoresSafeArea()
            }
        }
    }
}

// MARK: - Carer settings for the new parts

struct StoryEditor: View {
    @EnvironmentObject var guide: CareStore
    @Binding var story: LifeStory
    @State private var pick: PhotosPickerItem?

    var body: some View {
        Form {
            Section {
                TextField("Title: Our wedding", text: $story.title)
                TextField("When: 1972", text: optional($story.year))
                TextField("The memory, said to them: You married David at...", text: $story.text, axis: .vertical).lineLimit(4...12)
            } footer: { Text("Write it as you would tell them. Olo reads it aloud in its voice.") }
            Section("Photo") {
                if let image = guide.storyImage(story) {
                    Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 220).clipShape(RoundedRectangle(cornerRadius: 12))
                }
                PhotosPicker(story.photo == nil ? "Choose a photo" : "Choose another photo", selection: $pick, matching: .images)
                if story.photo != nil { Button("Remove the photo", role: .destructive) { story.photo = nil } }
            }
        }
        .navigationTitle(story.title.isEmpty ? "A memory" : story.title)
        .onChange(of: pick) { _, item in
            guard let item else { return }
            Task { if let data = try? await item.loadTransferable(type: Data.self), let name = guide.storePhoto(data) { story.photo = name } }
        }
    }
}

struct VoiceNoteEditor: View {
    @EnvironmentObject var guide: CareStore
    @Binding var note: VoiceNote
    @StateObject private var recorder = FamilyRecorder()
    @ObservedObject private var player = FamilyPlayer.shared

    var body: some View {
        Form {
            Section {
                TextField("From: Sarah", text: $note.fromName)
                TextField("What it is: Good morning, Mum", text: $note.title)
            }
            Section {
                if recorder.recording {
                    Button(role: .destructive) { if let f = recorder.stop() { note.file = f } } label: {
                        Label("Stop recording (\(recorder.seconds) s)", systemImage: "stop.circle.fill").font(.title3.weight(.semibold))
                    }
                } else {
                    Button { Task { await recorder.start() } } label: {
                        Label(note.file == nil ? "Record the message" : "Record it again", systemImage: "mic.circle.fill").font(.title3.weight(.semibold))
                    }
                    if let url = guide.voiceURL(note) {
                        Button { player.playing == note.id ? player.stop() : player.play(note, from: url) } label: {
                            Label(player.playing == note.id ? "Stop" : "Listen", systemImage: player.playing == note.id ? "stop.fill" : "play.fill")
                        }
                    }
                }
                if let p = recorder.problem { Text(p).foregroundStyle(.red) }
            } header: { Text("Your voice") } footer: { Text("Up to two minutes. Kept on this iPhone only.") }
            Section {
                Toggle("Play it at a time each day", isOn: Binding(get: { note.playAt != nil }, set: { note.playAt = $0 ? ClockTime(hour: 9, minute: 0) : nil }))
                if note.playAt != nil {
                    DatePicker("Time", selection: clockBinding(Binding(get: { note.playAt ?? ClockTime(hour: 9, minute: 0) }, set: { note.playAt = $0 })), displayedComponents: .hourAndMinute)
                }
            } footer: { Text("At that time a notification says who left a message, and My Day plays it when it opens. It is always there to tap, too.") }
        }
        .navigationTitle(note.fromName.isEmpty ? "A family message" : note.fromName)
        .onDisappear { if recorder.recording, let f = recorder.stop() { note.file = f } }
    }
}

struct SummaryPreview: View {
    @EnvironmentObject var guide: CareStore
    var body: some View {
        Form {
            Section("What would be sent today") {
                Text(CareGuide.carerSummary(guide.profile, now: Date())).font(.callout)
            }
            Section { SendSummaryButton(title: "Send it now") }
        }
        .navigationTitle("Daily summary")
    }
}

// MARK: - Siri: My Day questions

enum MyDayAsk: String, AppEnum {
    case whatDay, whatNow, tablets, family, home, name

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "My Day question"
    static var caseDisplayRepresentations: [MyDayAsk: DisplayRepresentation] = [
        .whatDay: "what day is it",
        .whatNow: "what do I do now",
        .tablets: "did I take my tablets",
        .family: "who is my family",
        .home: "where do I live",
        .name: "what is my name",
    ]

    var asked: String {
        switch self {
        case .whatDay: return "What day is it?"
        case .whatNow: return "What do I do now?"
        case .tablets: return "Did I take my tablets?"
        case .family: return "Who are my family?"
        case .home: return "Where do I live?"
        case .name: return "What is my name?"
        }
    }
}

/// Answers from My Day, said by Siri. Works only while the iPhone is unlocked, because the guide is
/// kept with complete file protection; and only when the carer left "Siri may answer" on.
struct AskMyDayIntent: AppIntent {
    static var title: LocalizedStringResource = "Ask My Day"
    static var description = IntentDescription("Olo answers from the day guide: the day, what to do now, medicines, family and home.")

    @Parameter(title: "Question", default: .whatDay)
    var question: MyDayAsk

    static var parameterSummary: some ParameterSummary { Summary("Ask My Day \(\.$question)") }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let now = Date()
        guard let profile = CareStore.savedProfile(), profile.isSetUp else {
            if question == .whatDay { return .result(dialog: IntentDialog(stringLiteral: CareGuide.dateAndTime(now))) }
            return .result(dialog: "Unlock your iPhone and open Olo, then ask me again.")
        }
        guard profile.siriAnswers else { return .result(dialog: "Open Olo and look at My Day.") }
        let answer = CareGuide.answer(question.asked, profile: profile, now: now) ?? "Open Olo and look at My Day."
        return .result(dialog: IntentDialog(stringLiteral: answer))
    }
}

struct WhatDayIsItIntent: AppIntent {
    static var title: LocalizedStringResource = "What day is it"
    static var description = IntentDescription("Olo says the day, the date and the time.")

    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: IntentDialog(stringLiteral: CareGuide.dateAndTime(Date(), language: OloLanguage.current())))
    }
}

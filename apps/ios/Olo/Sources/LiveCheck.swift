import OloKit
import SwiftUI
import UIKit

/// Live claim check (10 December 2026): Olo listens to a conversation, a talk or a video playing
/// nearby and checks what is said, a few sentences at a time, against its sources. A claim the
/// sources contradict makes the phone tap and turns Olo amber on the Lock Screen and in the
/// Dynamic Island, so you can glance down without stopping the conversation.
///
/// Speech is recognised on this iPhone where it can be. Only the recognised text of each piece is
/// sent, as a private question: never stored, used for training or added to the Olo brain. Nothing
/// is recorded. Listening stops when the screen is closed, and iOS shows its microphone dot throughout.
@MainActor
final class LiveCheckSession: ObservableObject {
    struct Finding: Identifiable, Equatable {
        let id = UUID()
        var said: String
        var flagged: [String]
        var answer: String
        var at: Date
    }

    @Published private(set) var listening = false
    @Published private(set) var heard = ""
    @Published private(set) var checking = 0
    @Published private(set) var checked = 0
    @Published private(set) var findings: [Finding] = []
    @Published private(set) var problem: String?

    var flaggedCount: Int { findings.reduce(0) { $0 + $1.flagged.count } }

    private weak var model: AppModel?
    private weak var voice: Voice?
    private weak var companion: Companion?
    private var chunker = ClaimChunker()
    private var lastTranscript = ""
    private var startedAt = Date()
    private var stopped = true
    private var reopen: Task<Void, Never>?
    /// At most this many pieces in flight, so a long talk cannot run up a queue of questions.
    static let maxInFlight = 2
    /// A forgotten phone stops listening after this long.
    static let maxMinutes: TimeInterval = 45

    func start(model: AppModel, voice: Voice, companion: Companion) {
        self.model = model; self.voice = voice; self.companion = companion
        stopped = false
        startedAt = Date()
        chunker = ClaimChunker()
        lastTranscript = ""
        problem = nil
        open()
    }

    private func open() {
        guard !stopped, let voice else { return }
        Task { [weak self] in
            let reason = await voice.start(owner: .liveCheck, onDeviceOnly: false, mix: true, onText: { [weak self] text, _ in
                self?.heardText(text)
            }, onEnd: { [weak self] _ in
                self?.sessionEnded()
            })
            guard let self else { return }
            if let reason { self.problem = reason; self.listening = false; self.stopped = true } else { self.listening = !self.stopped }
        }
    }

    private func heardText(_ text: String) {
        guard !stopped else { return }
        if text.count < lastTranscript.count / 2 { chunker.sessionRestarted() }
        lastTranscript = text
        heard = String(text.suffix(240))
        let now = Date().timeIntervalSince(startedAt)
        if checking < LiveCheckSession.maxInFlight, let piece = chunker.next(text, now: now) { check(piece) }
    }

    /// iOS ends a recognition session after about a minute or a silence: check what is left of it,
    /// then open a new one.
    private func sessionEnded() {
        let now = Date().timeIntervalSince(startedAt)
        if let piece = chunker.next(lastTranscript, now: now, final: true) { check(piece) }
        chunker.sessionRestarted()
        lastTranscript = ""
        guard !stopped else { return }
        if now > LiveCheckSession.maxMinutes * 60 { stop(); problem = "Stopped after \(Int(LiveCheckSession.maxMinutes)) minutes. Tap Start to carry on."; return }
        reopen?.cancel()
        reopen = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard !Task.isCancelled, let self, !self.stopped else { return }
            self.open()
        }
    }

    func stop() {
        stopped = true
        reopen?.cancel()
        listening = false
        let now = Date().timeIntervalSince(startedAt)
        if let piece = chunker.next(lastTranscript, now: now, final: true) { check(piece) }
        if voice?.isListening(.liveCheck) == true { voice?.stopListening() }
    }

    private func check(_ piece: String) {
        guard let model else { return }
        checking += 1
        Task { [weak self] in
            var outcome = StreamOutcome()
            do {
                try await model.ensureSession()
                var input = OloAPI.AskInput(conversationId: nil, content: FactCheck.prompt(text: piece, source: "what was said aloud in a conversation"),
                                            grounded: true, isPrivate: true)
                input.tier = "low"
                input.autoTier = false
                input.client = "ios"
                for try await event in model.api.ask(input) { outcome.apply(event) }
            } catch {
                self?.problem = OloAPI.isTransientNetworkError(error) ? "Olo could not be reached. Still listening." : error.localizedDescription
            }
            guard let self else { return }
            self.checking -= 1
            self.checked += 1
            let flagged = LiveFindings.flagged(answer: outcome.text, verification: outcome.verification)
            guard !outcome.text.isEmpty else { return }
            self.findings.insert(Finding(said: piece, flagged: flagged, answer: outcome.text, at: Date()), at: 0)
            if !flagged.isEmpty {
                UINotificationFeedbackGenerator().notificationOccurred(.warning)
                self.companion?.show(mood: .unsure, line: "Live check: \(self.flaggedCount) claim\(self.flaggedCount == 1 ? "" : "s") to look at", next: nil)
            }
        }
    }

    /// Everything found, as one note for the chat or the share sheet.
    var summary: String {
        var lines = ["Live check, \(Date().formatted(date: .abbreviated, time: .shortened)). \(checked) piece\(checked == 1 ? "" : "s") checked, \(flaggedCount) claim\(flaggedCount == 1 ? "" : "s") flagged."]
        for f in findings.reversed() where !f.flagged.isEmpty {
            lines.append("")
            lines.append("Said: \"\(f.said)\"")
            for c in f.flagged { lines.append("- \(c)") }
        }
        return lines.joined(separator: "\n")
    }
}

struct LiveCheckView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var voice: Voice
    @EnvironmentObject var companion: Companion
    @EnvironmentObject var hands: HandsFree
    @Environment(\.dismiss) private var dismiss
    @StateObject private var session = LiveCheckSession()
    @State private var sharing = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 14) {
                        OloFace(mood: session.flaggedCount > 0 ? .unsure : (session.listening ? .happy : .idle), size: 64, animated: session.listening)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(session.listening ? "Listening and checking" : "Stopped").font(.headline)
                            Text("\(session.checked) checked · \(session.flaggedCount) flagged\(session.checking > 0 ? " · checking" : "")")
                                .font(.subheadline).foregroundStyle(session.flaggedCount > 0 ? Color.orange : .secondary)
                        }
                    }
                    if !session.heard.isEmpty {
                        Text(session.heard).font(.footnote).foregroundStyle(.secondary).lineLimit(4)
                    }
                    if let problem = session.problem { Text(problem).font(.footnote).foregroundStyle(.red) }
                    Button(session.listening ? "Stop" : "Start") {
                        if session.listening { session.stop() } else { session.start(model: model, voice: voice, companion: companion) }
                    }
                } footer: {
                    Text("Olo checks what is said every few sentences. Only the words are sent, as private questions that are never kept. Nothing is recorded. Tell the people you are talking with that Olo is listening.")
                }
                ForEach(session.findings) { f in
                    Section {
                        Text("\"\(f.said)\"").font(.footnote).foregroundStyle(.secondary).lineLimit(3)
                        if f.flagged.isEmpty {
                            Label("Nothing contradicted", systemImage: "checkmark.seal").foregroundStyle(.green)
                        } else {
                            ForEach(f.flagged, id: \.self) { c in
                                Label(c, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange).font(.subheadline)
                            }
                        }
                        DisclosureGroup("What Olo found") { Text(f.answer).font(.footnote) }
                    } header: { Text(f.at.formatted(date: .omitted, time: .shortened)) }
                }
            }
            .navigationTitle("Live check")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { close() } }
                ToolbarItem(placement: .primaryAction) {
                    Button { sharing = true } label: { Image(systemName: "square.and.arrow.up") }
                        .disabled(session.findings.isEmpty).accessibilityLabel("Share what was found")
                }
            }
            .sheet(isPresented: $sharing) { ActivityView(items: [session.summary]) }
            .onAppear { session.start(model: model, voice: voice, companion: companion) }
            .onDisappear { session.stop() }
        }
    }

    private func close() {
        session.stop()
        dismiss()
    }
}

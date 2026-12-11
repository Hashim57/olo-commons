import OloKit
import SwiftUI

/// The conversation: the same Olo as the Mac and the web. One reading column, the answer checked
/// sentence by sentence, the switches under the composer.
struct ChatView: View {
    @EnvironmentObject var model: AppModel
    /// Switches to the Settings tab from the keyboard's toolbar.
    var showSettings: () -> Void = {}
    @EnvironmentObject var voice: Voice
    @EnvironmentObject var hands: HandsFree
    @State private var draft = ""
    @State private var heyOloNote: String?
    @State private var showHistory = false
    @State private var pickingFiles = false
    @FocusState private var focused: Bool

    private let starters = ["Build something", "Check it against sources", "Work through a decision"]
    private let starterPrompts = ["Help me build a simple budget for this month.", "Is it true that the Great Wall of China is visible from space? Check it against sources.", "Help me think through whether to take a new job offer."]

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if let banner = model.banner {
                    Text(banner).font(.footnote).padding(10).frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.orange.opacity(0.18))
                        .onTapGesture { model.banner = nil }
                }
                if let quota = model.quotaBanner {
                    HStack(alignment: .top, spacing: 10) {
                        Text(quota).font(.footnote).frame(maxWidth: .infinity, alignment: .leading)
                        Button(model.isSubscribed ? "Manage" : "Subscribe") { model.showPlans = true }.font(.footnote.weight(.semibold)).buttonStyle(.borderedProminent).controlSize(.small)
                    }
                    .padding(10).background(Color.accentColor.opacity(0.12))
                }
                TogetherBar()
                if model.items.isEmpty { empty } else { thread }
                composer
            }
            .navigationTitle(model.isPrivate ? "Private chat" : "Olo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showHistory = true } label: { Image(systemName: "sidebar.left") }.accessibilityLabel("Conversations")
                }
                ToolbarItem(placement: .topBarLeading) { heyOloButton }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { hands.tap(); hands.openTalk(conversationId: model.isPrivate ? nil : model.conversationId) } label: { Image(systemName: "waveform") }
                        .accessibilityLabel("Talk to Olo")
                }
                ToolbarItem(placement: .topBarTrailing) { ExportMenu() }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { model.newConversation() } label: { Image(systemName: "square.and.pencil") }.accessibilityLabel("New conversation")
                }
                // Above the keyboard: put it away (the tabs come back), or go straight to Settings.
                ToolbarItemGroup(placement: .keyboard) {
                    Button { focused = false; showSettings() } label: { Label("Settings", systemImage: "gearshape") }
                    Spacer()
                    Button { focused = false } label: { Label("Hide keyboard", systemImage: "keyboard.chevron.compact.down") }
                }
            }
            .sheet(isPresented: $showHistory) { HistoryView() }
            .alert("Hey Olo", isPresented: Binding(get: { heyOloNote != nil }, set: { if !$0 { heyOloNote = nil } })) {
                Button("Turn off", role: .destructive) { hands.heyOlo = false }
                Button("OK", role: .cancel) {}
            } message: { Text(heyOloNote ?? "") }
        }
    }

    /// Hey Olo, always findable: outlined when off (tap to turn on), a green dot while listening
    /// (tap to turn off), red when it is on but cannot listen (tap to see why).
    private var heyOloButton: some View {
        Button {
            hands.tap()
            if case .unavailable(let reason) = hands.wakeState, hands.heyOlo { heyOloNote = reason }
            else { hands.heyOlo.toggle() }
        } label: {
            ZStack(alignment: .topTrailing) {
                Image(systemName: hands.heyOlo ? "ear.fill" : "ear")
                Circle().fill(heyOloColour).frame(width: 7, height: 7).offset(x: 3, y: -2)
            }
        }
        .accessibilityLabel(heyOloLabel)
    }

    private var heyOloColour: Color {
        guard hands.heyOlo else { return .clear }
        switch hands.wakeState {
        case .listening, .heard: return .green
        case .unavailable: return .red
        case .off, .starting: return .gray
        }
    }

    private var heyOloLabel: String {
        guard hands.heyOlo else { return "Hey Olo is off. Tap to listen for Hey Olo." }
        switch hands.wakeState {
        case .listening, .heard: return "Hey Olo is listening. Tap to turn off."
        case .unavailable: return "Hey Olo cannot listen. Tap to see why."
        case .off, .starting: return "Hey Olo is on. Tap to turn off."
        }
    }

    private var empty: some View {
        ScrollView {
            VStack(spacing: 14) {
                OloFace(mood: model.mood, size: 150).padding(.top, 30)
                Text("Ask Olo").font(.largeTitle.bold())
                Text("Answers from sources you can open, with every sentence checked. Olo says so when something cannot be verified.")
                    .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center).padding(.horizontal, 28)
                // The fastest ways in, said where people first look (Settings, Ask Olo in a second, has the steps).
                Label("Shake your iPhone to ask, or set the Action Button to Ask Olo", systemImage: "iphone.radiowaves.left.and.right")
                    .font(.footnote.weight(.medium)).foregroundStyle(Color.accentColor).multilineTextAlignment(.center).padding(.horizontal, 28)
                // New on 10 December 2026: the + button checks what other apps show you, and what is said around you.
                Label("Tap + to fact-check a screenshot, point the camera and ask, or live check a conversation", systemImage: "checkmark.seal")
                    .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center).padding(.horizontal, 28)
                VStack(spacing: 8) {
                    ForEach(0..<starters.count, id: \.self) { i in
                        Button { model.ask(starterPrompts[i]) } label: {
                            Text(starters[i]).font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, alignment: .leading)
                                .padding(14).background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 20).padding(.top, 8)
            }
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private var thread: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    ForEach(model.items) { item in
                        MessageView(item: item).id(item.id)
                    }
                    Text("Olo is AI and can make mistakes. Check anything that matters against its sources.")
                        .font(.caption2).foregroundStyle(.tertiary).frame(maxWidth: .infinity).padding(.top, 6)
                    Color.clear.frame(height: 1).id("end")
                }
                .padding(16)
            }
            .scrollDismissesKeyboard(.immediately)
            // A tap on the conversation puts the keyboard away too (links and buttons still work).
            .simultaneousGesture(TapGesture().onEnded { focused = false })
            .onChange(of: model.items.last?.text) { _, _ in proxy.scrollTo("end", anchor: .bottom) }
            .onChange(of: model.items.count) { _, _ in withAnimation { proxy.scrollTo("end", anchor: .bottom) } }
        }
    }

    private var composer: some View {
        VStack(spacing: 8) {
            if voice.isListening(.dictation) {
                Label("Listening. Your words go into the box; tap the microphone to stop.", systemImage: "waveform")
                    .font(.footnote).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 6)
            }
            if case .heard(let question) = hands.wakeState {
                Label(question.isEmpty ? "Hey Olo heard you. Go ahead." : question, systemImage: "ear.fill")
                    .font(.footnote).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 6)
            }
            if let problem = voice.problem { Text(problem).font(.caption).foregroundStyle(.red).frame(maxWidth: .infinity, alignment: .leading) }
            AttachmentBar(picking: $pickingFiles)
            HStack(alignment: .bottom, spacing: 8) {
                Menu {
                    Button { focused = false; pickingFiles = true } label: { Label("Attach a file", systemImage: "paperclip") }
                    Divider()
                    Button { focused = false; hands.look = LookRequest(mode: .factCheck, start: .latestScreenshot) } label: {
                        Label("Fact-check my latest screenshot", systemImage: "camera.viewfinder")
                    }
                    Button { focused = false; hands.look = LookRequest(mode: .factCheck) } label: { Label("Fact-check a photo", systemImage: "photo") }
                    Button { focused = false; hands.look = LookRequest(mode: .ask, start: .camera) } label: { Label("Point and ask", systemImage: "camera") }
                    Button { focused = false; hands.liveCheck = true } label: { Label("Live check a conversation", systemImage: "checkmark.bubble") }
                } label: {
                    Image(systemName: "plus.circle").font(.system(size: 32))
                }
                .accessibilityLabel("Attach, fact-check or live check")
                TextField("Ask Olo", text: $draft, axis: .vertical).lineLimit(1...5).focused($focused)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 18))
                Button { dictate() } label: {
                    Image(systemName: voice.isListening(.dictation) ? "waveform.circle.fill" : "mic.circle").font(.system(size: 32))
                }
                .accessibilityLabel(voice.isListening(.dictation) ? "Stop dictating" : "Dictate")
                Button {
                    // Sending puts the keyboard away, so the answer has the whole screen and the tabs show.
                    if model.sending { model.stop() } else { let q = draft; draft = ""; focused = false; model.ask(q) }
                } label: {
                    Image(systemName: model.sending ? "stop.circle.fill" : "arrow.up.circle.fill").font(.system(size: 32))
                }
                .disabled(!model.sending && draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && model.attachments.isEmpty)
                .accessibilityLabel(model.sending ? "Stop" : "Send")
            }
            Picker("Depth", selection: $model.tier) {
                Text("Auto").tag("auto"); Text("Swift").tag("low"); Text("Standard").tag("medium"); Text("Deep").tag("high")
            }
            .pickerStyle(.segmented)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Chip(title: "Sources", icon: "magnifyingglass", on: $model.grounded)
                    Chip(title: "Olo brain", icon: "sparkles", on: $model.brain).disabled(model.isPrivate)
                    Chip(title: "Private", icon: "lock", on: $model.isPrivate)
                    Chip(title: "Challenge me", icon: "figure.fencing", on: $model.challenge)
                    Chip(title: "Read aloud", icon: "speaker.wave.2", on: $model.speakAnswers)
                }
            }
        }
        .padding(.horizontal, 12).padding(.top, 8).padding(.bottom, 8)
        .background(.bar)
    }
}

extension ChatView {
    /// Dictation: the words land in the composer as they are recognised, after whatever was typed,
    /// so the sentence can be read and corrected before it is sent.
    @MainActor func dictate() {
        hands.tap()
        if voice.isListening(.dictation) { voice.stopListening(); return }
        focused = false
        voice.problem = nil
        let typed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            let reason = await voice.start(owner: .dictation, onText: { text, _ in
                draft = typed.isEmpty ? text : typed + " " + text
            })
            if let reason { voice.problem = reason }
        }
    }
}

struct Chip: View {
    let title: String
    let icon: String
    @Binding var on: Bool
    var body: some View {
        Button { on.toggle() } label: {
            Label(title, systemImage: icon).font(.caption.weight(.medium))
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(on ? Color.accentColor : Color(.secondarySystemBackground), in: Capsule())
                .foregroundStyle(on ? Color.white : Color.primary)
        }
        .buttonStyle(.plain)
    }
}

struct MessageView: View {
    @EnvironmentObject var model: AppModel
    let item: ChatItem
    @State private var showClaims = false

    private func rich(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(text)
    }

    var body: some View {
        if item.role == "user", let author = item.author {
            // Someone else in a shared conversation: on the left, under their name.
            VStack(alignment: .leading, spacing: 4) {
                Text(author).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Text(item.text).padding(.horizontal, 14).padding(.vertical, 10)
                    .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 16))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else if item.role == "user" {
            VStack(alignment: .trailing, spacing: 4) {
                Text(item.text).padding(.horizontal, 14).padding(.vertical, 10)
                    .background(Color.accentColor.opacity(0.16), in: RoundedRectangle(cornerRadius: 16))
                if !item.attached.isEmpty {
                    Label(item.attached.joined(separator: ", "), systemImage: "paperclip").font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        } else {
            VStack(alignment: .leading, spacing: 10) {
                if !item.text.isEmpty { Text(rich(item.text)).textSelection(.enabled) }
                if let status = item.status, item.streaming {
                    HStack(spacing: 8) { ProgressView().controlSize(.small); Text(status).font(.footnote).foregroundStyle(.secondary) }
                }
                ForEach(item.notices, id: \.self) { Text($0).font(.footnote).foregroundStyle(.secondary) }
                ForEach(item.artifacts) { artifact in ArtifactCard(artifact: artifact) }
                if let jobId = item.buildJobId {
                    BuildJobCard(jobId: jobId, showsResult: true, finished: { job in
                        if let whole = job.finishedAnswer { model.finishAnswer(item.id, with: whole) }
                    })
                        .padding(12).background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
                }
                if let v = item.verification, !item.streaming { verdicts(v) }
                if !item.sources.isEmpty && !item.streaming { sources }
                if !item.followUps.isEmpty && !item.streaming {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(item.followUps, id: \.self) { q in
                            Button { model.ask(q) } label: {
                                Text(q).font(.footnote).multilineTextAlignment(.leading).padding(.horizontal, 10).padding(.vertical, 7)
                                    .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                if !item.streaming && !item.text.isEmpty { AnswerActions(text: item.text, verification: item.verification, sources: item.sources, question: model.question(before: item.id)) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func verdicts(_ v: AnswerVerification) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { withAnimation { showClaims.toggle() } } label: {
                HStack(spacing: 6) {
                    Text("Zeus").font(.footnote.bold())
                    Text("\(v.supported) supported · \(v.flaggedCount) unverified").font(.footnote).foregroundStyle(.secondary)
                    Image(systemName: showClaims ? "chevron.up" : "chevron.down").font(.caption2).foregroundStyle(.secondary)
                }
            }
            .buttonStyle(.plain)
            if showClaims {
                ForEach(Array(v.claims.enumerated()), id: \.offset) { _, c in
                    HStack(alignment: .top, spacing: 8) {
                        Text(c.verdict == "supported" ? "SUPPORTED" : c.verdict == "contradicted" ? "CONTRADICTED" : "UNVERIFIED")
                            .font(.system(size: 9, weight: .heavy)).padding(.horizontal, 7).padding(.vertical, 4)
                            .background(c.verdict == "supported" ? Color.green : c.verdict == "contradicted" ? Color.red : Color(.systemGray3), in: Capsule())
                            .foregroundStyle(c.verdict == "unsupported" ? Color.primary : Color.white)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(c.claim).font(.footnote)
                            if !c.rationale.isEmpty { Text(c.rationale).font(.caption).foregroundStyle(.secondary) }
                        }
                    }
                    .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
                }
            }
            Text("Answered by Olo, checked by Zeus").font(.caption).foregroundStyle(.secondary)
        }
    }

    private var sources: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(item.sources, id: \.self) { s in
                    if let url = URL(string: s.url) {
                        Link(destination: url) {
                            Text("\(s.index)  \(s.title)").font(.caption).lineLimit(1).frame(maxWidth: 200)
                                .padding(.horizontal, 10).padding(.vertical, 6)
                                .overlay(Capsule().stroke(Color(.separator)))
                        }
                        .foregroundStyle(.primary)
                    }
                }
            }
        }
    }
}

struct HistoryView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            List {
                if model.conversations.isEmpty {
                    Text("Your conversations will appear here.").foregroundStyle(.secondary)
                }
                if !model.sharedWithMe.isEmpty {
                    Section("Shared with you") {
                        ForEach(model.sharedWithMe) { s in
                            Button {
                                Task { await model.openShared(s); dismiss() }
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(s.title).lineLimit(2).foregroundStyle(.primary)
                                    Text("With \(s.ownerLabel)").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
                ForEach(model.conversations) { c in
                    Button {
                        Task { await model.open(c); dismiss() }
                    } label: {
                        Text(c.title).lineLimit(2).foregroundStyle(.primary)
                    }
                }
            }
            .navigationTitle("Conversations")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
            .task { await model.loadConversations(); await model.loadSharedWithMe() }
        }
    }
}

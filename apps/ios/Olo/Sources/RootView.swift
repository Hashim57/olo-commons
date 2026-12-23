import OloKit
import SwiftUI

enum AppTab: Hashable { case guide, olo, today, library, settings }

struct RootView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var calendar: CalendarBridge
    @EnvironmentObject var voice: Voice
    @EnvironmentObject var companion: Companion
    @EnvironmentObject var hands: HandsFree
    @EnvironmentObject var places: PrivatePlaces
    @EnvironmentObject var guide: CareStore
    @ObservedObject private var pending = PendingAsk.shared
    @ObservedObject private var screens = PendingScreen.shared
    @ObservedObject private var entries = PendingEntry.shared
    @ObservedObject private var carers = CarerFollow.shared
    @Environment(\.scenePhase) private var phase
    @State private var tab: AppTab = .olo

    var body: some View {
        ZStack {
            TabView(selection: $tab) {
                DayGuideView(askOlo: { question in tab = .olo; model.ask(question) })
                    .tabItem { Label("My Day", systemImage: "sun.horizon.fill") }.tag(AppTab.guide)
                ChatView(showSettings: { tab = .settings }, showLibrary: { tab = .library }).tabItem { Label("Olo", systemImage: "bubble.left.and.text.bubble.right") }.tag(AppTab.olo)
                TodayView(tab: $tab).tabItem { Label("Today", systemImage: "calendar") }.tag(AppTab.today)
                LibraryView().tabItem { Label("Library", systemImage: "books.vertical") }.tag(AppTab.library)
                SettingsView().tabItem { Label("Settings", systemImage: "gearshape") }.tag(AppTab.settings)
            }
            // On My Day the page already has Olo at the top; a second, floating one would only distract.
            if tab != .guide { FloatingOlo(tab: $tab) }
        }
        .sheet(isPresented: $model.showSignIn) { SignInView() }
        .onChange(of: model.showOloTab) { _, go in if go { tab = .olo; model.showOloTab = false } }
        .sheet(isPresented: $carers.showing) { NavigationStack { CarerHomeView().toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { carers.showing = false } } } } }
        // The screenshot run opens these two directly (ScreenshotMode, Debug builds only).
        .sheet(isPresented: .constant(ScreenshotMode.screen == "braille")) { NavigationStack { BraillePadView() } }
        .sheet(isPresented: .constant(ScreenshotMode.screen == "speak")) { NavigationStack { SpeakForMeView() } }
        .sheet(isPresented: $model.showPlans) { PlansView(store: model.purchases) }
        .sheet(item: $hands.quickAsk) { request in QuickAskView(request: request).id(request.id) }
        .fullScreenCover(item: $hands.talk) { request in TalkToOloView(request: request).id(request.id) }
        .sheet(item: $hands.look) { request in LookAndCheckView(request: request, sent: { tab = .olo }).id(request.id) }
        .fullScreenCover(isPresented: $hands.liveCheck) { LiveCheckView() }
        .onOpenURL { url in
            // A carer invite: https://helius-olo.io/carer#v1... opened in Olo, or olo://carer#v1...
            if url.host == "carer" || url.path.hasPrefix("/carer"), let s = CarerSecret.parse(url.absoluteString) {
                CarerFollow.shared.follow(s)
                carers.showing = true
                return
            }
            // olo://guide, from the My Day widget on the Lock Screen.
            if url.scheme == "olo", url.host == "guide" { tab = .guide; return }
            // olo://ask?listen=1 and olo://talk are voice; every other olo:// link is as before.
            if let entry = VoiceEntry.parse(url) { hands.handle(entry); return }
            // An invite to a circle or a shared conversation (olo://join?circle=CODE or ?together=CODE).
            if let invite = JoinInvite.parse(url) { Task { model.banner = await model.accept(invite) }; return }
            if case .some(.ask) = LinkPolicy.parse(url) { tab = .olo }
            model.handle(url: url)
        }
        .fullScreenCover(isPresented: .constant(model.needsTerms)) { TermsGate() }
        .task {
            // Speak for me speaks in Olo's voice through the same account.
            SpeakForMe.shared.api = model.api
            if let screen = ScreenshotMode.screen {
                model.termsAccepted = Legal.termsVersion
                switch screen {
                case "guide", "guide-more", "medicine", "scam", "story": tab = .guide
                case "today": tab = .today
                case "settings", "braille", "speak": tab = .settings
                default: tab = .olo
                }
            } else if guide.profile.isSetUp && guide.profile.openOnGuide {
                // Set up by a carer for someone who needs it: Olo opens on their day.
                tab = .guide
            }
            model.onAnswer = { text in if model.speakAnswers { voice.read(text, api: model.api) } }
            // A question about your own day carries the calendar on this iPhone and Google's (AppModel.dayAttachment).
            let bridge = calendar
            model.deviceDay = { [weak bridge] in bridge?.deviceDay() }
            model.dayWithheld = { [weak bridge] in bridge?.withheldReason() }
            hands.attach(model: model, voice: voice)
            takeEntry()
            await model.refreshProfile()
            await model.loadConversations()
            await model.bootstrapBilling()
            await calendar.reload()
            // Whether Google Calendar is connected, so a question about the day knows to ask it (quietly).
            if model.api.token != nil, let l = try? await model.connect.status() {
                UserDefaults.standard.set(l.google != nil && l.google?.brokenReason == nil, forKey: AppModel.googleLinkedKey)
            }
            refreshCompanion()
            takeScreen()
            await dayHelpers()
            await places.apply(to: model)
            await model.checkWatchedClaims()
        }
        .onChange(of: screens.screen) { _, _ in takeScreen() }
        .onChange(of: pending.question) { _, question in
            guard let question, !question.isEmpty else { return }
            pending.question = nil
            tab = .olo
            model.ask(question)
        }
        .onChange(of: phase) { _, now in
            hands.sceneChanged(active: now == .active)
            if now == .active {
                // The Ask Olo control and shortcut leave a note for the app to open Quick Ask.
                if QuickAskSignal.take() { hands.openQuickAsk() }
                Task {
                    await calendar.reload(); refreshCompanion()
                    await dayHelpers()
                    await places.apply(to: model)
                }
            }
        }
        .onChange(of: entries.entry) { _, _ in takeEntry() }
        .onChange(of: hands.showChat) { _, _ in tab = .olo }
        .onChange(of: model.chatTabRequests) { _, _ in tab = .olo }
        .onChange(of: model.mood) { _, _ in refreshCompanion() }
    }

    /// A shortcut asked for Silent Ask, Live check, or Fact-check and Point and ask.
    private func takeScreen() {
        guard let screen = screens.screen, !model.needsTerms else { return }
        screens.screen = nil
        switch screen {
        case .silentAsk: hands.openQuickAsk(listen: false, silent: true)
        case .liveCheck: hands.quickAsk = nil; hands.talk = nil; hands.liveCheck = true
        case .look(let request): hands.look = request
        }
    }

    /// Rewrites the pre-meeting briefs and tonight's replay from the calendar as it stands.
    private func dayHelpers() async {
        await companion.scheduleMeetingBriefs(upcoming: calendar.upcoming)
        if UserDefaults.standard.bool(forKey: Companion.replayKey) {
            let open = await calendar.openReminderTitles()
            let done = await calendar.completedToday()
            let text = DayAssist.replay(day: Date(), events: calendar.upcoming, openTasks: open, doneTasks: done, tomorrow: calendar.upcoming)
            await companion.scheduleReplay(text: text)
        }
    }

    /// A home-screen action or the Talk to Olo shortcut asked for a voice screen.
    private func takeEntry() {
        guard let entry = entries.entry else { return }
        entries.entry = nil
        hands.handle(entry)
    }

    /// Keeps the Lock Screen, the Dynamic Island and the widget in step with the app.
    private func refreshCompanion() {
        let next = DayPlan.next(calendar.upcoming, after: Date())
        let line: String
        switch model.mood {
        case .thinking: line = "Olo is working on your question."
        case .happy: line = "Your answer is ready."
        case .unsure: line = "Your answer is ready. Some of it could not be verified."
        case .idle: line = next == nil ? "Nothing else in your calendar today." : "Next in your day"
        }
        companion.show(mood: model.mood, line: line, next: next)
    }
}

/// The small Olo that floats over every screen of the app. Drag it anywhere; tap it for a
/// suggestion that fits the screen you are on.
struct FloatingOlo: View {
    @EnvironmentObject var model: AppModel
    @Binding var tab: AppTab
    @State private var offset = CGSize(width: 0, height: 0)
    @State private var drag = CGSize.zero
    @State private var open = false
    @State private var turn = 0

    private var prompts: [(String, String)] {
        switch tab {
        case .olo: return [("Ask me anything. I will show you what I could verify.", "What should I check before signing a tenancy agreement?"),
                           ("Try a question with a date in it. I check those hardest.", "When was the Internet Archive founded, and by whom?")]
        case .today: return [("I can plan the day around what is in your calendar.", "Help me plan today around my calendar."),
                             ("Short of time? Ask me what can wait.", "Looking at a busy day, how do I decide what can wait?")]
        case .library: return [("Everything I remember is here, and you approve each one.", "What do you remember about me?"),
                               ("Connect Google under Mail and calendar and I can read your mail when you ask.", "Summarise my unread email from the last two days."),
                               ("Open Build with Olo and tell me what to make.", "What can you build for me on this phone?")]
        case .settings: return [("Your private chats are never stored. Ask me how that works.", "How do private chats work in Olo?")]
        case .guide: return [("I can help with everyday things too.", "What is a gentle way to remember where I put my keys?")]
        }
    }

    var body: some View {
        GeometryReader { geo in
            let item = prompts[turn % prompts.count]
            VStack(alignment: .trailing, spacing: 8) {
                if open {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(item.0).font(.footnote.weight(.medium)).foregroundStyle(.white)
                        Button {
                            open = false; tab = .olo; model.ask(item.1)
                        } label: {
                            Text(item.1).font(.caption.weight(.semibold)).multilineTextAlignment(.leading)
                                .padding(.horizontal, 10).padding(.vertical, 6)
                                .background(Color.white, in: RoundedRectangle(cornerRadius: 12)).foregroundStyle(.black)
                        }
                    }
                    .padding(12)
                    .frame(maxWidth: 250, alignment: .leading)
                    .background(Color.black, in: RoundedRectangle(cornerRadius: 16))
                    .transition(.opacity)
                }
                OloFace(mood: model.mood, size: 64, animated: true,
                        look: CGSize(width: max(-1, min(1, drag.width / 60)), height: max(-1, min(1, drag.height / 60))))
                    .shadow(color: .black.opacity(0.18), radius: 8, y: 4)
                    .onTapGesture { withAnimation(.easeOut(duration: 0.2)) { if !open { turn += 1 }; open.toggle() } }
                    // Measured on the screen, not on Olo itself: Olo moves while it is dragged, and a translation taken
                    // in its own coordinates changes under the finger, which made it jump about.
                    .gesture(DragGesture(minimumDistance: 6, coordinateSpace: .global)
                        .onChanged { drag = $0.translation }
                        .onEnded { value in
                            var next = CGSize(width: offset.width + value.translation.width, height: offset.height + value.translation.height)
                            next.width = max(-(geo.size.width - 100), min(0, next.width))
                            next.height = max(-(geo.size.height - 260), min(30, next.height))
                            withAnimation(.easeOut(duration: 0.25)) { offset = next; drag = .zero }
                        })
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            .padding(.trailing, 14)
            .padding(.bottom, 96)
            .offset(x: offset.width + drag.width, y: offset.height + drag.height)
        }
        .ignoresSafeArea(.keyboard)
    }
}

/// Shown before the first conversation, and again when the terms change.
struct TermsGate: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    OloFace(mood: .happy, size: 96).frame(maxWidth: .infinity)
                    Text("Before you start").font(.largeTitle.bold())
                    ForEach(Array(Legal.summary.enumerated()), id: \.offset) { _, point in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(point.title).font(.headline)
                            Text(point.text).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    HStack(spacing: 16) {
                        Link("Terms of Use", destination: Legal.termsURL)
                        Link("Privacy Policy", destination: Legal.privacyURL)
                    }
                    .font(.subheadline)
                }
                .padding(20)
            }
            .safeAreaInset(edge: .bottom) {
                Button {
                    model.termsAccepted = Legal.termsVersion
                } label: {
                    Text("I agree").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 14)
                }
                .buttonStyle(.borderedProminent)
                .padding(20)
                .background(.bar)
            }
        }
        .interactiveDismissDisabled()
    }
}

/// Sign in with a code sent by email, as on the web and the Mac.
struct SignInView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var email = ""
    @State private var code = ""
    @State private var sent = false
    @State private var busy = false
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Email", text: $email)
                        .textContentType(.emailAddress).keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    if sent {
                        TextField("Code from the email", text: $code)
                            .textContentType(.oneTimeCode).keyboardType(.numberPad)
                    }
                } footer: {
                    Text(sent ? "Enter the code we sent. It works once and expires soon." : "We send a code to this address. The same account works on the web, the Mac and the iPhone.")
                }
                if let problem { Section { Text(problem).foregroundStyle(.red) } }
                Section {
                    Button(sent ? "Sign in" : "Send me a code") {
                        Task {
                            busy = true; problem = nil
                            if sent { problem = await model.verify(email: email, code: code) }
                            else { problem = await model.requestCode(email); if problem == nil { sent = true } }
                            busy = false
                        }
                    }
                    .disabled(busy || email.isEmpty || (sent && code.isEmpty))
                }
            }
            .navigationTitle("Sign in to Olo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
    }
}

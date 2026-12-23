import OloKit
import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var calendar: CalendarBridge
    @EnvironmentObject var hands: HandsFree
    /// The language Talk to Olo, Quick Ask and dictation listen for; "auto" follows the phone's language.
    @AppStorage(VoiceLanguage.preferenceKey) private var voiceLanguage: String = VoiceLanguage.auto
    @AppStorage(OloLanguage.preferenceKey) private var oloLanguage: String = OloLanguage.auto
    @AppStorage(RecognitionHints.vocabularyKey) private var vocabulary: String = ""
    /// "Use my calendar when I ask about my day" (CalendarBridge.inChatKey). On unless turned off.
    @AppStorage("olo.calendarInChat") private var calendarInChat: Bool = true
    /// Pocket mode: answer Olo's yes or no questions in Talk to Olo with a nod or a head shake (AirPods).
    @AppStorage(HeadNod.preferenceKey) private var answerWithNod: Bool = false
    @EnvironmentObject var places: PrivatePlaces
    /// What Olo calls the person (OloKit PersonName): greetings, safety checks, and answers where it fits.
    @AppStorage(PersonName.key) private var personName: String = ""

    private var version: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""
        return "\(v) (\(b))"
    }

    private var handsFreeNote: String {
        var lines = ["Hey Olo: while Olo is open on screen, say \"Hey Olo\" and then your question. Speech is recognised on this iPhone and the audio never leaves it. The ear button at the top of the chat turns it on and off too. Listening stops when you leave the app; iOS lets only its own assistant listen in the background or on the Lock Screen."]
        if hands.heyOlo {
            lines.append("Keep listening on the Home Screen: while Olo is still running in the background, say Hey Olo or shake the phone. Olo says \"Go ahead, I'm listening.\", then reads the answer aloud. iOS shows the orange microphone dot the whole time and it uses more battery. It stops if you close Olo from the app switcher or iOS closes it.")
        }
        return lines.joined(separator: "\n\n")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("What should Olo call you?", text: $personName).textContentType(.givenName)
                } header: { Text("Your name") } footer: {
                    Text("Olo greets you by name and uses it in answers where it fits. It stays on this iPhone and goes with a question only so the answer can use it, never with a private chat.")
                }
                Section("Account") {
                    if let email = model.email {
                        LabeledContent("Signed in", value: email)
                        Button("Sign out", role: .destructive) { model.signOut() }
                    } else {
                        Text("You are using Olo without an account, with free questions every day.").font(.subheadline).foregroundStyle(.secondary)
                        Button("Sign in") { model.showSignIn = true }
                    }
                }
                Section {
                    LabeledContent("Plan", value: model.planName)
                    if let e = model.entitlement, e.subscribed {
                        Text("\(e.messagesRemaining) of \(e.messageLimit) messages left this month.").font(.footnote).foregroundStyle(.secondary)
                    }
                    if model.entitlement?.viaCircle == true {
                        Text("Shared with you through a circle.").font(.footnote).foregroundStyle(.secondary)
                    }
                    Button(model.isSubscribed ? "Manage plan" : "See plans") { model.showPlans = true }
                    Button("Restore Purchases") { Task { await model.purchases.restore() } }.disabled(!model.signedIn)
                } header: { Text("Plan") } footer: {
                    Text(model.isSubscribed ? "A plan bought here, on the web or on the Mac works everywhere you sign in." : BillingText.freePlan + " A plan bought on the web or the Mac works here too.")
                }
                Section {
                    NavigationLink { EveryoneView() } label: { Label("Olo for everyone", systemImage: "figure.and.child.holdinghands") }
                    NavigationLink { CarerHomeView() } label: { Label("People I look after", systemImage: "heart.text.square") }
                    NavigationLink { PairView() } label: { Label("Olo pair mode", systemImage: "person.2.circle") }
                    NavigationLink { MacTasksView() } label: { Label("Your Mac", systemImage: "laptopcomputer") }
                    NavigationLink { LanguageSettingsView() } label: {
                        LabeledContent { Text(VoiceLanguage.label(OloLanguage.resolve(preference: oloLanguage))) } label: { Label("Language", systemImage: "globe") }
                    }
                    Toggle(isOn: Binding(get: { model.tipsOn }, set: { model.tipsOn = $0 })) { Label("Feature tips", systemImage: "lightbulb") }
                } footer: {
                    Text("Olo is designed to improve human lives: in your language, by voice, by touch and in braille. Tips suggest something new every couple of days.")
                }
                Section {
                    NavigationLink { CircleView() } label: { Label("Share your plan", systemImage: "person.3") }
                    NavigationLink { JoinConversationView() } label: { Label("Build together", systemImage: "person.2.wave.2") }
                    ImpactLine()
                } header: { Text("Share and build together") } footer: {
                    Text("Growth subscribers can share their plan's messages with up to 4 people. Invite anyone into a conversation to build it together.")
                }
                Section {
                    NavigationLink { ConnectorsView() } label: { Label("Google Calendar", systemImage: "calendar.badge.plus") }
                } header: { Text("Connectors") } footer: {
                    Text("Connect Google Calendar and Olo reads that day's times and titles when you ask about your day. Read only.")
                }
                Section {
                    Toggle("Read answers aloud", isOn: $model.speakAnswers)
                    Picker("Listening in", selection: $voiceLanguage) {
                        Text("Automatic (\(VoiceLanguage.label(VoiceLanguage.automaticTag())))").tag(VoiceLanguage.auto)
                        ForEach(VoiceLanguage.options) { option in Text(option.label).tag(option.code) }
                    }
                    TextField("Words Olo should know (names, places, terms)", text: $vocabulary, axis: .vertical)
                        .lineLimit(1...4)
                        .textInputAutocapitalization(.never)
                    Button("Talk to Olo") { hands.openTalk() }
                    Button("Quick Ask") { hands.openQuickAsk() }
                } header: { Text("Voice") } footer: {
                    Text("Answers are read in Olo's own voice when you are signed in, and in this iPhone's voice otherwise. A speech recogniser has to be told which language to listen for: Automatic follows Olo's language. Olo answers in the language you speak. Words you add here, separated by commas, and the names in recent answers help Olo hear them right. Audio is not recorded or kept.")
                }
                Section {
                    NavigationLink { AskInASecondView() } label: {
                        Label("Ask Olo in a second", systemImage: "bolt.fill")
                    }
                    Toggle("Shake to ask", isOn: $hands.shakeToAsk)
                } header: { Text("Ask Olo in a second") } footer: {
                    Text("Shake your iPhone while Olo is open and Olo says \"Go ahead, I'm listening.\" Or set the Action Button to Ask Olo and press it from anywhere, even the Lock Screen.")
                }
                Section {
                    Toggle("Listen for Hey Olo", isOn: $hands.heyOlo)
                    if hands.heyOlo {
                        Toggle("Keep listening on the Home Screen", isOn: $hands.heyOloBackground)
                    }
                    if case .unavailable(let reason) = hands.wakeState, hands.heyOlo {
                        Text(reason).font(.footnote).foregroundStyle(.red)
                    }
                    Toggle("Haptics", isOn: $hands.haptics)
                    Toggle("Answer with a nod (AirPods)", isOn: $answerWithNod)
                } header: { Text("Hands free") } footer: {
                    Text(handsFreeNote + "\n\nAnswer with a nod: when Olo asks you a yes or no question in Talk to Olo, nod for yes or shake your head for no, with AirPods Pro, AirPods Max or AirPods (3rd generation) in. Head motion is read on this iPhone only while Olo waits for your answer.")
                }
                Section {
                    LabeledContent("Calendar", value: calendar.eventsAllowed ? "Allowed" : "Not allowed")
                    LabeledContent("Reminders", value: calendar.remindersAllowed ? "Allowed" : "Not allowed")
                    Toggle("Use my calendar when I ask about my day", isOn: $calendarInChat)
                        .disabled(!calendar.eventsAllowed)
                    if let url = URL(string: UIApplication.openSettingsURLString) { Link("Change in Settings", destination: url) }
                } header: { Text("What Olo can see") } footer: {
                    Text(calendarInChat
                         ? "Your calendar and reminders are read on this iPhone. When you ask about your own day or week (\"what's in my calendar today?\", \"when am I free tomorrow?\"), the times and titles for that day go with the question, and the question shows that your calendar was used. Nothing else is sent: no notes, places or people. Plan my day shows you the text first."
                         : "Your calendar and reminders are read on this iPhone. They are sent to Olo only when you press Plan my day and confirm what is shared.")
                }
                Section {
                    NavigationLink { WhatOloKnowsView() } label: { Label("What Olo knows about me", systemImage: "person.text.rectangle") }
                    Toggle(isOn: $model.brain) { Label(BrainText.toggle, systemImage: "sparkles") }
                    NavigationLink { PrivatePlacesView() } label: {
                        LabeledContent { Text(places.places.isEmpty ? "None" : "\(places.places.count)") } label: { Label("Private places", systemImage: "location.slash") }
                    }
                } header: { Text("Your data") } footer: {
                    Text("Everything Olo can see, has been sent and keeps, with a way to take each back. Private places turn Private on by themselves where you choose. Add to Olo brain shares your questions, scrubbed of personal details, with the public Olo brain, on every device signed in to this account; private chats never.")
                }
                Section("Privacy and terms") {
                    Link("Privacy Policy", destination: Legal.privacyURL)
                    Link("Terms of Use", destination: Legal.termsURL)
                    Link("Apple's standard EULA", destination: Legal.eulaURL)
                    Text("Private chats are never stored, used for training or added to the Olo brain.").font(.footnote).foregroundStyle(.secondary)
                }
                Section("About") {
                    LabeledContent("Version", value: version)
                    Text("Answered by Olo, checked by Zeus. Olo is AI and can make mistakes.").font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Settings")
        }
    }
}

/// How to reach Olo in a second, from anywhere: the Action Button, shake to ask, Control Center and the
/// Lock Screen, Siri, and Hey Olo. iOS lets an app set none of these itself, so the steps are spelled out.
struct AskInASecondView: View {
    @EnvironmentObject var hands: HandsFree

    var body: some View {
        List {
            Section {
                Text("Press the Action Button and Olo is listening, from any app or the Lock Screen. Takes ten seconds to set up.")
                    .font(.subheadline).foregroundStyle(.secondary)
                step(1, "Open the Settings app and tap Action Button.")
                step(2, "Swipe to Shortcut, then tap Choose a Shortcut.")
                step(3, "Pick Olo, then Quick Ask (Olo listens at once) or Ask Olo (type or speak).")
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    Link("Open Settings", destination: url)
                }
            } header: { Label("Action Button", systemImage: "button.horizontal.top.press") } footer: {
                Text("On iPhone 15 Pro and later. On other iPhones, Back Tap does the same: Settings, Accessibility, Touch, Back Tap, then Double Tap and the Quick Ask shortcut.")
            }
            Section {
                Toggle("Shake to ask", isOn: $hands.shakeToAsk)
                Text("Shake your iPhone while Olo is open. You feel a tap, Olo says \"Go ahead, I'm listening.\" and your question goes as soon as you pause. No button, no typing.")
                    .font(.subheadline).foregroundStyle(.secondary)
            } header: { Label("Shake to ask", systemImage: "iphone.radiowaves.left.and.right") } footer: {
                Text(hands.heyOlo && hands.heyOloBackground ? "With Keep listening on the Home Screen on, a shake works while Olo is still running in the background too." : "iOS does not let apps feel a shake when they are closed. Turn on Hey Olo and Keep listening on the Home Screen to shake while Olo runs in the background.")
            }
            Section {
                Text("Say \"Hey Olo\" and then your question while Olo is open. Speech is recognised on this iPhone and the audio never leaves it.")
                    .font(.subheadline).foregroundStyle(.secondary)
                Toggle("Listen for Hey Olo", isOn: $hands.heyOlo)
            } header: { Label("Hey Olo", systemImage: "ear") }
            Section {
                Text("For a meeting or a train: set the Action Button (or Back Tap) to Olo's Silent Ask shortcut. Olo opens with the keyboard up and the answer stays on screen, never read aloud.")
                    .font(.subheadline).foregroundStyle(.secondary)
            } header: { Label("Silent Ask", systemImage: "keyboard") } footer: {
                Text("iOS cannot tell a held Action Button from a press, so Silent Ask is its own shortcut. Other Olo shortcuts for the Action Button: Fact-check my latest screenshot, Point and ask, and Live check.")
            }
            Section {
                Text("Control Center and the Lock Screen: add the Ask Olo control (iOS 18). Siri: say \"Ask Olo\" or \"Olo my day\".")
                    .font(.subheadline).foregroundStyle(.secondary)
            } header: { Label("Everywhere else", systemImage: "square.grid.2x2") }
        }
        .navigationTitle("Ask Olo in a second")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func step(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("\(n)").font(.subheadline.weight(.bold)).frame(width: 22, height: 22).background(Color.accentColor.opacity(0.18), in: Circle())
            Text(text)
        }
    }
}

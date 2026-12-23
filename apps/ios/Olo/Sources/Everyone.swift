import AVFoundation
import OloKit
import SwiftUI

/// The one-time question: may Olo add your questions to the Olo brain? The answer is kept with the
/// account, so the web and the Mac follow it too. Closes only through one of its two buttons.
struct BrainChoiceSheet: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(BrainText.cardTitle, systemImage: "brain.head.profile").font(.title3.weight(.semibold))
            Text(BrainText.cardBody).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Text("Every question you add helps keep human knowledge open and checked, in every language. Private chats are never added.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Link(BrainText.viewBrain, destination: BrainLinks.view).font(.callout)
            HStack {
                Button(BrainText.keepPrivate) { model.chooseBrain(false) }.buttonStyle(.bordered)
                Spacer()
                Button(BrainText.share) { model.chooseBrain(true) }.buttonStyle(.borderedProminent)
            }
            .padding(.top, 4)
        }
        .padding(24)
        .presentationDetents([.medium])
        .interactiveDismissDisabled()
    }
}

/// Says text aloud for people who cannot speak (Speak for me), and for reading back a message or a braille
/// letter. In Olo's own voice when the person chose it and is signed in: the words go to helius-olo.io,
/// which has them spoken by ElevenLabs (the key is on the server, never in the app) and sends back the
/// sound. Otherwise, or when that fails, the iPhone's own voice speaks them, in the text's language.
@MainActor
final class SpeakForMe: NSObject, ObservableObject, AVAudioPlayerDelegate {
    static let shared = SpeakForMe()
    static let oloVoiceKey = "olo.speakForMeOloVoice"
    /// Set by the app at launch, so Speak for me can reach Olo's voice.
    var api: OloAPI?
    private let synth = AVSpeechSynthesizer()
    private var player: AVAudioPlayer?
    private var fetching: Task<Void, Never>?
    @Published private(set) var speaking = false
    @Published var rate: Float = UserDefaults.standard.object(forKey: "olo.speakForMeRate") as? Float ?? AVSpeechUtteranceDefaultSpeechRate {
        didSet { UserDefaults.standard.set(rate, forKey: "olo.speakForMeRate") }
    }
    /// Olo's voice (ElevenLabs, through the server) rather than the iPhone's. On unless turned off.
    @Published var oloVoice: Bool = UserDefaults.standard.object(forKey: SpeakForMe.oloVoiceKey) as? Bool ?? true {
        didSet { UserDefaults.standard.set(oloVoice, forKey: Self.oloVoiceKey) }
    }

    /// Whether the next phrase will be said in Olo's voice.
    var usesOloVoice: Bool { oloVoice && api?.token != nil }

    func say(_ text: String) {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { return }
        stop()
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        // A single letter from the braille pad is said at once by the phone: a round trip would lag the finger.
        guard usesOloVoice, words.count > 1, let api else { phone(words); return }
        speaking = true
        fetching = Task { [weak self] in
            let data = await api.speak(words)
            guard let self, !Task.isCancelled else { return }
            if let data, let p = try? AVAudioPlayer(data: data) {
                self.player = p
                p.delegate = self
                p.play()
            } else {
                self.phone(words)
            }
        }
    }

    private func phone(_ words: String) {
        let utterance = AVSpeechUtterance(string: words)
        // The text's own language when it shows one, otherwise the language Olo works in.
        let language = VoiceLanguage.languageOf(words) ?? OloLanguage.current()
        utterance.voice = AVSpeechSynthesisVoice(language: language) ?? AVSpeechSynthesisVoice(language: OloLanguage.base(language))
        utterance.rate = rate
        speaking = false
        synth.speak(utterance)
    }

    func stop() {
        fetching?.cancel(); fetching = nil
        player?.stop(); player = nil
        if synth.isSpeaking { synth.stopSpeaking(at: .immediate) }
        speaking = false
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in self.speaking = false }
    }
}

/// Speak for me: type, or tap a saved phrase, and Olo says it aloud in your language. For people who
/// cannot speak, or cannot speak right now. The words stay on this iPhone.
struct SpeakForMeView: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject private var speaker = SpeakForMe.shared
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @AppStorage("olo.speakForMePhrases") private var savedPhrases = "Yes\nNo\nThank you\nPlease wait a moment\nI use this app to speak\nCan you write it down for me?"
    @FocusState private var focused: Bool

    private var phrases: [String] { savedPhrases.split(separator: "\n").map(String.init).filter { !$0.isEmpty } }

    var body: some View {
        Form {
            Section {
                TextField("Type what you want to say", text: $text, axis: .vertical)
                    .lineLimit(3...8).font(.title3).focused($focused)
                    .accessibilityLabel("What to say")
                Button { speaker.say(text) } label: { Label("Say it", systemImage: "speaker.wave.3.fill").font(.headline).frame(maxWidth: .infinity) }
                    .buttonStyle(.borderedProminent).controlSize(.large)
                    .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
                HStack {
                    Button("Clear") { text = ""; focused = true }
                    Spacer()
                    Button("Save as a phrase") { savedPhrases = ([text] + phrases).joined(separator: "\n") }
                        .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                .font(.callout)
            } footer: {
                Text(speaker.usesOloVoice
                     ? "Said in Olo's voice. The words go to Helius Network to be spoken by ElevenLabs, then played here."
                     : "Said with this iPhone's voice, in your language. Nothing is sent.")
            }
            Section {
                Toggle("Speak in Olo's voice", isOn: $speaker.oloVoice)
            } footer: {
                Text(model.signedIn
                     ? "Olo's natural voice, by ElevenLabs. Off: this iPhone's own voice, which works offline and sends nothing."
                     : "Sign in to use Olo's natural voice. Until then this iPhone's own voice speaks.")
            }
            Section {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    ForEach(phrases, id: \.self) { phrase in
                        Button { speaker.say(phrase) } label: {
                            Text(phrase).font(.title3.weight(.semibold)).multilineTextAlignment(.center)
                                .frame(maxWidth: .infinity, minHeight: 76).padding(.horizontal, 6)
                                .background(OloFace.blue.opacity(0.3), in: RoundedRectangle(cornerRadius: 14))
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Says it aloud")
                        .contextMenu {
                            Button("Remove", role: .destructive) { savedPhrases = phrases.filter { $0 != phrase }.joined(separator: "\n") }
                        }
                    }
                }
                .padding(.vertical, 4)
            } header: { Text("Phrases") } footer: { Text("Tap to say it. Press and hold to remove.") }
            Section("Speed") {
                Slider(value: $speaker.rate, in: AVSpeechUtteranceMinimumSpeechRate...AVSpeechUtteranceMaximumSpeechRate) { Text("Speaking speed") }
            }
        }
        .navigationTitle("Speak for me")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } } }
        .onAppear {
            // The screenshot run shows a phrase typed and the keyboard away (ScreenshotMode, Debug builds only).
            if ScreenshotMode.on { text = "Could I have a cup of tea, please?" } else { focused = true }
        }
    }
}

/// Olo for everyone: what Olo is for, and the settings that help people who are blind or have low
/// vision, who are deaf or hard of hearing, and who cannot speak.
struct EveryoneView: View {
    @EnvironmentObject var model: AppModel
    @AppStorage(AppModel.answerHapticKey) private var answerHaptic = false
    @State private var speaking = false

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Olo is designed to improve human lives").font(.headline)
                    Text("Olo is here to make AI useful in everyday life, for everyone: whatever language you speak, wherever you live, and however you see, hear, speak or move.")
                    Text("It is built to keep human knowledge alive across every language, region and society, favouring what is verified, historic and credible. Every answer is checked against its sources by Zeus, and what Olo learns goes into Olo Commons, an open library that belongs to everyone.")
                }
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, 4)
            }
            Section {
                Toggle("Read every answer aloud", isOn: $model.speakAnswers)
                NavigationLink { BraillePadView() } label: { Label("Braille pad", systemImage: "circle.grid.2x3.fill") }
                Text("Olo works with VoiceOver and with larger text. Every button is labelled, and answers are written as plain sentences that read well aloud.")
                    .font(.footnote).foregroundStyle(.secondary)
            } header: { Text("Blind or low vision") }
            Section {
                Toggle("Tap when an answer is ready", isOn: $answerHaptic)
                Text("Everything Olo says is also written: Talk to Olo shows your words and Olo's as they are spoken, and every spoken answer is in the chat.")
                    .font(.footnote).foregroundStyle(.secondary)
            } header: { Text("Deaf or hard of hearing") }
            Section {
                Text("My Day, the first tab, is a day guide for someone living with dementia or memory loss. Olo greets them by name and tells them the date, who they are, who loves them, what to do today, their routine and medicines, the way home, and calls for help with one tap, all read aloud. A carer sets it up behind Face ID, and it stays on this iPhone.")
                    .font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            } header: { Text("Memory loss or dementia") }
            Section {
                Button { speaking = true } label: { Label("Speak for me", systemImage: "person.wave.2") }
                Text("Type, or tap a saved phrase, and Olo says it aloud for you in your language. You can also ask Olo anything by typing or with the braille pad. Press and hold any message to have it said aloud.")
                    .font(.footnote).foregroundStyle(.secondary)
            } header: { Text("If you cannot speak") }
            Section {
                NavigationLink { LanguageSettingsView() } label: {
                    LabeledContent("Olo's language", value: VoiceLanguage.label(OloLanguage.current()))
                }
            } header: { Text("Your language") } footer: {
                Text("Ask in any language, by voice or in writing, and Olo answers in it.")
            }
        }
        .navigationTitle("Olo for everyone")
        .sheet(isPresented: $speaking) { NavigationStack { SpeakForMeView() } }
    }
}

/// The language Olo works in: Automatic follows the iPhone's language and region (Settings, General,
/// Language and Region), or one chosen here. Olo listens, answers and speaks in it.
struct LanguageSettingsView: View {
    @AppStorage(OloLanguage.preferenceKey) private var language = OloLanguage.auto
    @AppStorage(VoiceLanguage.preferenceKey) private var listening = VoiceLanguage.auto

    var body: some View {
        Form {
            Section {
                Picker("Olo's language", selection: $language) {
                    Text("Automatic (\(VoiceLanguage.label(OloLanguage.resolve(preference: OloLanguage.auto))))").tag(OloLanguage.auto)
                    ForEach(OloLanguage.options) { option in Text(option.label).tag(option.code) }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } footer: {
                Text("Olo answers in the language you write or speak in. This is the language it listens for, speaks, and answers in when a message does not show its language. Automatic follows your iPhone's language and region.")
            }
            if listening != VoiceLanguage.auto {
                Section {
                    Button("Listen in Olo's language too") { listening = VoiceLanguage.auto }
                } footer: {
                    Text("Voice is set to listen for \(VoiceLanguage.label(VoiceLanguage.normalise(listening))) in Settings, Voice.")
                }
            }
        }
        .navigationTitle("Language")
    }
}

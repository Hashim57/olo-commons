import AVFoundation
import OloKit
import SwiftUI

/// Settings, Language and Access: the language Olo works in, the words it should hear right, feature
/// tips, and Olo for everyone (what Olo is for, Speak for me, and the settings that help people who are
/// blind, deaf or cannot speak).
struct EveryoneSettings: View {
    @AppStorage(OloLanguage.preferenceKey) private var language = OloLanguage.auto
    @AppStorage(VoiceLanguage.preferenceKey) private var listening = VoiceLanguage.auto
    @AppStorage(RecognitionHints.vocabularyKey) private var vocabulary = ""
    @AppStorage(MacTips.offKey) private var tipsOff = false
    @State private var sayThis = ""
    /// What Olo calls the person (OloKit PersonName).
    @AppStorage(PersonName.key) private var personName = ""

    var body: some View {
        Form {
            Section("Your name") {
                TextField("What should Olo call you?", text: $personName)
                Text("Olo greets you by name and uses it in answers where it fits. It stays on this Mac and goes with a question only so the answer can use it, never with a private chat.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Section("Language") {
                Picker("Olo's language", selection: $language) {
                    Text("Automatic (\(VoiceLanguage.label(OloLanguage.resolve(preference: OloLanguage.auto))))").tag(OloLanguage.auto)
                    ForEach(OloLanguage.options) { option in Text(option.label).tag(option.code) }
                }
                Text("Olo answers in the language you write or speak in. This is the language it listens for and speaks, and answers in when a message does not show its language. Automatic follows the Mac's language and region in System Settings.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if listening != VoiceLanguage.auto {
                    Button("Listen in Olo's language (voice is set to \(VoiceLanguage.label(VoiceLanguage.normalise(listening))))") { listening = VoiceLanguage.auto }
                }
                TextField("Words Olo should hear right", text: $vocabulary, prompt: Text("Names, places, terms, separated by commas"))
                Text("These, and the names in recent answers, are given to the speech recogniser so it hears them as themselves.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Olo for everyone") {
                Text("Olo is designed to improve human lives and make AI useful in everyday life, for everyone: whatever language you speak, and however you see, hear or speak. It is built to keep human knowledge alive across every language, region and society, favouring what is verified, historic and credible, with every answer checked by Zeus against its sources.")
                    .fixedSize(horizontal: false, vertical: true)
                Text("Blind or low vision: Olo works with VoiceOver; every answer can be read aloud in Olo's voice (the speaker under it). Deaf or hard of hearing: everything spoken in Talk to Olo is also written. Cannot speak: type below and Olo says it aloud for you. Right click any message you sent to have it said aloud.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack {
                    TextField("Speak for me", text: $sayThis, prompt: Text("Type what you want to say"))
                        .onSubmit { MacSpeakForMe.shared.say(sayThis) }
                    Button("Say It") { MacSpeakForMe.shared.say(sayThis) }.disabled(sayThis.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                Text("Said with this Mac's voice in your language. Nothing is sent or kept.").font(.caption).foregroundStyle(.secondary)
            }
            Section("Feature tips") {
                Toggle("Suggest something new every couple of days", isOn: Binding(get: { !tipsOff }, set: { tipsOff = !$0 }))
            }
        }
        .formStyle(.grouped)
    }
}

/// Says text aloud for Speak for me. In Olo's own voice when it is turned on and the person is signed in:
/// the words go to helius-olo.io, which has ElevenLabs speak them (the key stays on the server) and sends
/// back the sound. Otherwise, or when that fails, this Mac's voice says them, in the text's language.
@MainActor
final class MacSpeakForMe {
    static let shared = MacSpeakForMe()
    static let oloVoiceKey = "olo.speakForMeOloVoice"
    private let synth = AVSpeechSynthesizer()
    private var player: AVAudioPlayer?
    private var fetching: Task<Void, Never>?

    var oloVoice: Bool { UserDefaults.standard.object(forKey: Self.oloVoiceKey) as? Bool ?? true }

    func say(_ text: String, api: OloAPI? = nil) {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { return }
        stop()
        guard oloVoice, let api, api.token != nil, words.count > 1 else { mac(words); return }
        fetching = Task { [weak self] in
            let data = await api.speak(words)
            guard let self, !Task.isCancelled else { return }
            if let data, let p = try? AVAudioPlayer(data: data) { self.player = p; p.play() } else { self.mac(words) }
        }
    }

    private func mac(_ words: String) {
        let utterance = AVSpeechUtterance(string: words)
        let language = VoiceLanguage.languageOf(words) ?? OloLanguage.current()
        utterance.voice = AVSpeechSynthesisVoice(language: language) ?? AVSpeechSynthesisVoice(language: OloLanguage.base(language))
        synth.speak(utterance)
    }

    func stop() {
        fetching?.cancel(); fetching = nil
        player?.stop(); player = nil
        if synth.isSpeaking { synth.stopSpeaking(at: .immediate) }
    }
}

/// Feature tips on the Mac (OloKit FeatureTips): the state is kept by OloKit; `offKey` mirrors its switch
/// so Settings can bind to it.
@MainActor
enum MacTips {
    static let offKey = "olo.tipsOff"
    /// Counted once per launch of the app, however many chat views appear.
    private static var started = false
    private static var current: FeatureTips.Tip?

    /// Counts this opening of Olo (once per launch) and returns the tip due now, if any.
    static func start() -> FeatureTips.Tip? {
        if started { return UserDefaults.standard.bool(forKey: offKey) ? nil : current }
        started = true
        var state = FeatureTips.visited(FeatureTips.load())
        state.off = UserDefaults.standard.bool(forKey: offKey)
        var tip: FeatureTips.Tip?
        if let next = FeatureTips.next(state, now: Date(), platform: .mac) {
            state = FeatureTips.shown(next, state, now: Date())
            tip = next
        }
        FeatureTips.save(state)
        current = tip
        return tip
    }

    static func finish(_ tip: FeatureTips.Tip) {
        current = nil
        FeatureTips.save(FeatureTips.finished(tip, FeatureTips.load()))
    }
}

/// The tip card above the Mac's composer.
struct MacTipCard: View {
    let tip: FeatureTips.Tip
    let tryIt: () -> Void
    let dismiss: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "lightbulb").foregroundStyle(Color.accentColor).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(tip.title).font(.callout.weight(.semibold))
                Text(tip.body).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Button("Try It", action: tryIt)
            Button(action: dismiss) { Image(systemName: "xmark") }.buttonStyle(.borderless).help("Dismiss the tip").accessibilityLabel("Dismiss the tip")
        }
        .padding(10)
        .background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
    }
}

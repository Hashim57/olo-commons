import Foundation

/// Words the speech recogniser is told to expect (SFSpeechRecognitionRequest.contextualStrings), so it
/// hears "Olo" rather than "hello", and the names in the conversation (a person, a town, a medicine Olo
/// just mentioned) rather than the nearest common word. Three lists, in this order of priority:
/// Olo's own names, the words the person added in Settings, Voice ("Words Olo should know"), and the
/// names from recent answers. Apple reads at most about a hundred, so the list is cut there.
public enum RecognitionHints {
    public static let vocabularyKey = "olo.vocabulary"
    public static let recentKey = "olo.recentNames"
    public static let limit = 100
    public static let recentLimit = 40

    public static let base = ["Olo", "Hey Olo", "Zeus", "Olo Commons", "Talk to Olo", "Helius"]

    /// The person's own words: one per line or separated by commas.
    public static func vocabulary(_ text: String) -> [String] {
        text.split(whereSeparator: { $0 == "," || $0 == "\n" || $0 == ";" })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && $0.count <= 60 }
    }

    /// Names in a text: runs of capitalised words that do not merely start a sentence ("New York",
    /// "Jensen Huang", "Ibuprofen" mid-sentence), and words with capitals inside ("iPhone", "McDonald").
    public static func names(in text: String) -> [String] {
        var out: [String] = []
        var seen = Set<String>()
        for sentence in Sentences.split(text.replacingOccurrences(of: "\n", with: ". ")) {
            let words = sentence.split(separator: " ").map { $0.trimmingCharacters(in: .punctuationCharacters) }
            var run: [String] = []
            func endRun() {
                if !run.isEmpty {
                    let name = run.joined(separator: " ")
                    if name.count >= 3, !seen.contains(name.lowercased()) { seen.insert(name.lowercased()); out.append(name) }
                }
                run = []
            }
            for (i, w) in words.enumerated() {
                guard let first = w.first, w.count >= 2 else { endRun(); continue }
                let innerCapital = w.dropFirst().contains(where: \.isUppercase) && w.contains(where: \.isLowercase)
                // A capital that only starts the sentence is not a name, unless the next word is capitalised too.
                let nextCapital = i + 1 < words.count && (words[i + 1].first?.isUppercase ?? false)
                if (first.isUppercase && w.dropFirst().allSatisfy({ !$0.isNumber }) && (i > 0 || nextCapital)) || innerCapital {
                    run.append(w)
                } else {
                    endRun()
                }
            }
            endRun()
        }
        return out
    }

    /// The whole list for the recogniser.
    public static func words(vocabulary: String, recent: [String]) -> [String] {
        var out: [String] = []
        var seen = Set<String>()
        for w in base + RecognitionHints.vocabulary(vocabulary) + recent where !seen.contains(w.lowercased()) {
            seen.insert(w.lowercased())
            out.append(w)
            if out.count == limit { break }
        }
        return out
    }

    /// The list as it stands on this device.
    public static func current(_ defaults: UserDefaults = .standard) -> [String] {
        words(vocabulary: defaults.string(forKey: vocabularyKey) ?? "", recent: defaults.stringArray(forKey: recentKey) ?? [])
    }

    /// Keeps the names from an answer, newest first, up to `recentLimit`. Private chats are not passed in.
    public static func remember(from text: String, _ defaults: UserDefaults = .standard) {
        let fresh = names(in: text)
        guard !fresh.isEmpty else { return }
        let old = defaults.stringArray(forKey: recentKey) ?? []
        var merged: [String] = []
        var seen = Set<String>()
        for n in fresh + old where !seen.contains(n.lowercased()) {
            seen.insert(n.lowercased()); merged.append(n)
        }
        defaults.set(Array(merged.prefix(recentLimit)), forKey: recentKey)
    }
}

import Foundation

/// The language Olo works in: the one it listens for, answers in when a message does not show its own
/// language, speaks, and shows its own words in where they are translated (OloStrings).
///
/// Automatic follows the person's device. It reads `Locale.preferredLanguages`, the device's own list in
/// the person's order, and not `Locale.current`: an app that ships only English resources gets an English
/// `Locale.current` on a German iPhone ("en_DE"), and until 15 December 2026 that is what "Automatic"
/// listened in, so German speech was recognised as English words before Olo ever saw it. The device's
/// region still decides between variants of the same language (de-AT, pt-BR, en-IN).
public enum OloLanguage {
    public static let auto = "auto"
    public static let preferenceKey = "oloLanguage"

    /// The choices offered: the same list the voice picker offers, which the Apple recogniser carries.
    public static var options: [VoiceLanguage.Option] { VoiceLanguage.options }

    /// The device's language as a BCP-47 tag: the first preferred language, given the device region when
    /// the preferred entry carries none ("de" in Austria is "de-AT").
    public static func deviceTag(preferred: [String] = Locale.preferredLanguages, region: String? = Locale.current.region?.identifier) -> String {
        guard let first = preferred.first(where: { !$0.isEmpty }) else { return "en-GB" }
        let cleaned = first.replacingOccurrences(of: "_", with: "-")
        let parts = cleaned.split(separator: "-").map(String.init)
        let hasRegion = parts.dropFirst().contains { $0.count == 2 && $0.allSatisfy(\.isLetter) }
        if !hasRegion, let region, region.count == 2, parts.first?.lowercased() != "zh" {
            return VoiceLanguage.normalise("\(cleaned)-\(region)")
        }
        return VoiceLanguage.normalise(cleaned)
    }

    /// The person's choice, or the device's language on Automatic.
    public static func resolve(preference: String?, preferred: [String] = Locale.preferredLanguages, region: String? = Locale.current.region?.identifier) -> String {
        if let preference, !preference.isEmpty, preference != auto { return VoiceLanguage.normalise(preference) }
        return deviceTag(preferred: preferred, region: region)
    }

    /// The person's choice from UserDefaults ("auto" when unset).
    public static func preference(_ defaults: UserDefaults = .standard) -> String {
        defaults.string(forKey: preferenceKey) ?? auto
    }

    /// The language Olo works in right now.
    public static func current(_ defaults: UserDefaults = .standard) -> String {
        resolve(preference: preference(defaults))
    }

    /// The language code alone ("de" for "de-AT").
    public static func base(_ tag: String) -> String {
        tag.split(separator: "-").first.map { $0.lowercased() } ?? tag.lowercased()
    }

    public static func isEnglish(_ tag: String) -> Bool { base(tag) == "en" }

    /// Right-to-left scripts, for laying out Olo's own words.
    public static func isRightToLeft(_ tag: String) -> Bool { ["ar", "he", "fa", "ur", "yi", "ps", "sd", "ug"].contains(base(tag)) }
}

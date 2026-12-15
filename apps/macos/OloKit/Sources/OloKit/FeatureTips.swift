import Foundation

/// One tip at a time about something Olo can do that the person may not have tried, shown at intervals
/// so it reads as a suggestion and not as a list of instructions. The same rules as the web
/// (client/src/lib/featureTips.ts, olo-web v93): nothing before the third time Olo is opened, at most
/// one tip every 48 hours, never one the person tried or dismissed, in turn. Turned off in Settings.
public enum FeatureTips {
    public enum Platform: String, Codable, Sendable { case iphone, mac }

    /// What "Try it" does. The apps map each to the screen or switch it names.
    public enum Action: String, Codable, Sendable {
        case talk, heyOlo, deep, sources, build, memory, privateChat, projects, export, circles, language, accessibility, braille, speakForMe, organise
    }

    public struct Tip: Identifiable, Equatable, Sendable {
        public let id: String
        public let title: String
        public let body: String
        public let action: Action
        public let platforms: Set<Platform>
    }

    public static let all: [Tip] = [
        Tip(id: "talk", title: "Talk it through", body: "Talk to Olo is a whole conversation by voice: Olo answers aloud and listens again. Say \"stop\" when you are done.", action: .talk, platforms: [.iphone, .mac]),
        Tip(id: "language", title: "Olo speaks your language", body: "Ask in German, Spanish, Arabic, Japanese or any other language, by voice or in writing, and Olo answers in it. Choose the language in Settings.", action: .language, platforms: [.iphone, .mac]),
        Tip(id: "deep", title: "Deep for real research", body: "Deep searches several times from different angles and checks every claim with Zeus. Good for plans, comparisons and anything you will act on.", action: .deep, platforms: [.iphone, .mac]),
        Tip(id: "sources", title: "See where it came from", body: "Turn on Sources and every answer shows what it was built from, with each claim checked against them.", action: .sources, platforms: [.iphone, .mac]),
        Tip(id: "heyOlo", title: "Hands free", body: "Turn on Hey Olo, then ask without touching the phone: \"Hey Olo, what's on today?\"", action: .heyOlo, platforms: [.iphone]),
        Tip(id: "organise", title: "Keep your chats in order", body: "Pin the conversations you come back to, put others in groups, and delete what you no longer need. Press and hold a chat to start.", action: .organise, platforms: [.iphone, .mac]),
        Tip(id: "build", title: "Build with Olo", body: "Say what you need, a page, a document or a small app, and Olo writes the file for you to preview, edit and export.", action: .build, platforms: [.iphone, .mac]),
        Tip(id: "memory", title: "Olo can remember", body: "Tell Olo what matters to you once and it keeps it in Memory, only after you approve it. You can forget anything there.", action: .memory, platforms: [.iphone, .mac]),
        Tip(id: "private", title: "Private chats", body: "A private chat stays on this device, is never stored on the server and never trains anything.", action: .privateChat, platforms: [.iphone, .mac]),
        Tip(id: "projects", title: "Projects keep context", body: "Put instructions and files in a project and every question in it uses them.", action: .projects, platforms: [.iphone, .mac]),
        Tip(id: "export", title: "Take it with you", body: "Any answer or file exports as PDF, Word, Markdown or CSV.", action: .export, platforms: [.iphone, .mac]),
        Tip(id: "speakForMe", title: "Speak for me", body: "Type what you want to say and Olo says it aloud for you, in your language. Nothing is sent anywhere.", action: .speakForMe, platforms: [.iphone, .mac]),
        Tip(id: "braille", title: "The braille pad", body: "Write to Olo in braille on the screen and feel answers dot by dot. Settings, Olo for everyone.", action: .braille, platforms: [.iphone]),
        Tip(id: "accessibility", title: "Olo is for everyone", body: "Answers read aloud, everything spoken also written, Speak for me and more for people who are blind, deaf or cannot speak.", action: .accessibility, platforms: [.iphone, .mac]),
        Tip(id: "circles", title: "Share your plan", body: "On Growth you can share Olo with up to four people, each with their own conversations.", action: .circles, platforms: [.iphone, .mac]),
    ]

    public static let minimumVisits = 3
    public static let interval: TimeInterval = 48 * 3600
    public static let storageKey = "olo.tips"

    public struct State: Codable, Equatable, Sendable {
        public var visits: Int = 0
        public var lastShown: Date?
        /// Tips tried or dismissed: never shown again.
        public var done: Set<String> = []
        /// The id shown last, so the next one is the one after it.
        public var lastId: String?
        public var off: Bool = false
        public init() {}
    }

    /// The tip to show now, or nil.
    public static func next(_ state: State, now: Date, platform: Platform) -> Tip? {
        guard !state.off, state.visits >= minimumVisits else { return nil }
        if let last = state.lastShown, now.timeIntervalSince(last) < interval { return nil }
        let mine = all.filter { $0.platforms.contains(platform) && !state.done.contains($0.id) }
        guard !mine.isEmpty else { return nil }
        guard let lastId = state.lastId, let at = all.firstIndex(where: { $0.id == lastId }) else { return mine.first }
        let after = all[(at + 1)...].first { mine.contains($0) }
        return after ?? mine.first
    }

    /// Olo was opened once more.
    public static func visited(_ state: State) -> State { var s = state; s.visits += 1; return s }

    /// The tip was put on screen.
    public static func shown(_ tip: Tip, _ state: State, now: Date) -> State {
        var s = state; s.lastShown = now; s.lastId = tip.id; return s
    }

    /// The tip was tried or dismissed.
    public static func finished(_ tip: Tip, _ state: State) -> State { var s = state; s.done.insert(tip.id); return s }

    public static func load(_ defaults: UserDefaults = .standard) -> State {
        guard let data = defaults.data(forKey: storageKey), let s = try? JSONDecoder().decode(State.self, from: data) else { return State() }
        return s
    }

    public static func save(_ state: State, _ defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(state) { defaults.set(data, forKey: storageKey) }
    }
}

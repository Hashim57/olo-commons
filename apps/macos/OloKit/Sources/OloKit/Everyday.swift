import Foundation

// Everyday help for the person and their carer (23 December 2026): the medicine box check, the
// scam check, family voices, the life story book, calm evenings, the carer's daily summary and the
// hour told in taps. Everything here runs on the device; nothing in this file talks to a server.

// MARK: - New parts of the profile

/// One page of the life story book.
public struct LifeStory: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var title: String
    /// "1972", "the summer of 1985": as the family remembers it.
    public var year: String?
    public var text: String
    /// A photo file kept beside the profile.
    public var photo: String?

    public init(id: UUID = UUID(), title: String, year: String? = nil, text: String, photo: String? = nil) {
        self.id = id; self.title = title; self.year = year; self.text = text; self.photo = photo
    }
}

/// A message recorded by someone in the family, in their own voice.
public struct VoiceNote: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    /// Who recorded it: "Sarah".
    public var fromName: String
    public var title: String
    /// Played by itself at this time each day; nil means only when the person taps it.
    public var playAt: ClockTime?
    /// The audio file kept beside the profile (m4a).
    public var file: String?
    /// Days (CareGuide.dayKey) it was played at its time, so it plays once a day.
    public var playedOn: [String]

    public init(id: UUID = UUID(), fromName: String, title: String, playAt: ClockTime? = nil, file: String? = nil, playedOn: [String] = []) {
        self.id = id; self.fromName = fromName; self.title = title; self.playAt = playAt; self.file = file; self.playedOn = playedOn
    }
}

/// What happened on one day, as counts only. Never the words of a question.
public struct DayLog: Codable, Equatable, Sendable {
    /// Questions asked on My Day, by topic: "day", "time", "family", "medicine", "now", "home", "name", "other".
    public var questions: [String: Int]
    public var helpPressed: Int
    public var homePressed: Int
    public var scamChecks: Int
    public var scamWarnings: Int

    public init(questions: [String: Int] = [:], helpPressed: Int = 0, homePressed: Int = 0, scamChecks: Int = 0, scamWarnings: Int = 0) {
        self.questions = questions; self.helpPressed = helpPressed; self.homePressed = homePressed
        self.scamChecks = scamChecks; self.scamWarnings = scamWarnings
    }

    public var questionCount: Int { questions.values.reduce(0, +) }
}

// MARK: - Shared helpers

enum Words {
    static func normal(_ text: String) -> String {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        let replaced = folded.replacingOccurrences(of: "\u{2019}", with: "'")
        var out = ""
        var lastSpace = true
        for ch in replaced {
            if ch.isLetter || ch.isNumber || ch == "'" || ch == "." || ch == "/" || ch == ":" || ch == "+" || ch == "@" || ch == "%" || ch == "$" || ch == "\u{00A3}" || ch == "\u{20AC}" {
                out.append(ch); lastSpace = false
            } else if !lastSpace {
                out.append(" "); lastSpace = true
            }
        }
        return " " + out.trimmingCharacters(in: .whitespaces) + " "
    }

    /// True when the padded, normalised text holds the phrase as whole words.
    static func has(_ padded: String, _ phrase: String) -> Bool {
        let p = normal(phrase).trimmingCharacters(in: .whitespaces)
        guard !p.isEmpty else { return false }
        return padded.contains(" \(p) ") || padded.contains(" \(p). ") || padded.contains(" \(p)'s ")
    }
}

// MARK: - The medicine box check

/// The person points the camera at a box or packet; the text read on the device is matched to the
/// medicines the carer listed. When nothing matches, Olo says so plainly and sends them to the carer:
/// it never guesses that a medicine is safe to take.
public enum MedicineCheck {
    public enum Verdict: Equatable, Sendable {
        /// On the list and due now (or overdue).
        case takeNow
        /// On the list, already taken for every time so far today.
        case alreadyTaken
        /// On the list, but not due yet.
        case notYet
        /// Not on the list.
        case unknown
    }

    public struct Result: Equatable, Sendable {
        public var medicine: GuideMedicine?
        public var verdict: Verdict
        public var spoken: String
    }

    /// Generic words that say nothing about which medicine a box holds.
    static let generic: Set<String> = ["tablet", "tablets", "pill", "pills", "capsule", "capsules", "medicine", "medicines",
                                       "morning", "evening", "night", "bedtime", "lunch", "daily", "my", "the", "and", "with",
                                       "mg", "ml", "one", "two", "spoonful", "drops", "cream", "inhaler", "box", "blue", "white"]

    /// The words a medicine is recognised by: the carer's box words first, then any telling word of its name.
    static func terms(_ m: GuideMedicine) -> [String] {
        var out: [String] = []
        for w in m.boxWords {
            let n = Words.normal(w).trimmingCharacters(in: .whitespaces)
            if n.count >= 3 { out.append(n) }
        }
        for part in Words.normal(m.name).split(separator: " ").map(String.init) where part.count >= 5 && !generic.contains(part) {
            out.append(part)
        }
        return out
    }

    public static func check(text: String, profile: CareProfile, now: Date, calendar: Calendar = .current) -> Result {
        let padded = Words.normal(text)
        let who = profile.helpName?.isEmpty == false ? profile.helpName! : "the person who helps you"
        var best: (GuideMedicine, Int)?
        for m in profile.medicines {
            let hits = terms(m).filter { Words.has(padded, $0) }.count
            if hits > 0, hits > (best?.1 ?? 0) { best = (m, hits) }
        }
        guard let med = best?.0 else {
            return Result(medicine: nil, verdict: .unknown,
                          spoken: "I can't find this on your list of medicines. Please don't take it until you have checked with \(who).")
        }
        let name = med.name.lowercasedFirst
        let many = name.hasSuffix("s")
        let these = many ? "These are" : "This is", them = many ? "them" : "it", they = many ? "They are" : "It is"
        let doses = CareGuide.doses(profile, now: now, calendar: calendar).filter { $0.medicine.id == med.id }
        let taken = doses.compactMap { d -> Date? in if case .taken(let at) = d.state { return at } else { return nil } }
        let how = med.dose.map { " Take \($0)." } ?? ""
        if doses.contains(where: { $0.state == .due }) {
            return Result(medicine: med, verdict: .takeNow,
                          spoken: "\(these) your \(name). It is time for \(them) now.\(how) When you have taken \(them), tap \"I've taken it\".")
        }
        if let next = doses.first(where: { $0.state == .later }) {
            let before = taken.last.map { " You took \(them) at \(ClockTime.of($0, calendar: calendar).spoken)." } ?? ""
            return Result(medicine: med, verdict: .notYet,
                          spoken: "\(these) your \(name).\(before) \(they) not due until \(next.time.spoken), so please wait.")
        }
        if let last = taken.last {
            return Result(medicine: med, verdict: .alreadyTaken,
                          spoken: "\(these) your \(name). You already took \(them) today, at \(ClockTime.of(last, calendar: calendar).spoken). Please don't take \(them) again.")
        }
        return Result(medicine: med, verdict: .notYet, spoken: "\(these) your \(name). \(they) not on today's list, so please check with \(who) first.")
    }
}

// MARK: - The scam check

/// Reads a letter, a text or an email (typed, pasted or photographed and read on the device) for the
/// signs scams share. It warns; it never says something is certainly safe.
public enum ScamCheck {
    public enum Level: Int, Comparable, Sendable {
        case noSigns = 0, careful = 1, likelyScam = 2
        public static func < (a: Level, b: Level) -> Bool { a.rawValue < b.rawValue }
    }

    public struct Result: Equatable, Sendable {
        public var level: Level
        /// Plain reasons, one per sign found: "It asks you to pay by gift card."
        public var reasons: [String]
        /// A loved one the message says it is from, if any.
        public var mentions: LovedOne?
        public var spoken: String
    }

    struct Sign { let weight: Int; let reason: String; let phrases: [String] }

    static let signs: [Sign] = [
        Sign(weight: 3, reason: "It asks to be paid with gift cards, vouchers or crypto. Real companies never ask for that.",
             phrases: ["gift card", "gift cards", "itunes", "google play card", "amazon voucher", "steam card", "bitcoin", "crypto", "cryptocurrency", "voucher code"]),
        Sign(weight: 3, reason: "It asks for a password, PIN or security code. Banks and real companies never ask for these.",
             phrases: ["pin", "password", "passcode", "security code", "one time code", "one-time code", "verification code", "card number", "cvv", "login details", "sort code and account number"]),
        Sign(weight: 3, reason: "It says it is family writing from a new number. This is one of the most common scams.",
             phrases: ["new number", "my new phone", "lost my phone", "broke my phone", "this is my new", "dropped my phone", "phone is broken"]),
        Sign(weight: 2, reason: "It asks you to send money or pay a fee.",
             phrases: ["bank transfer", "transfer the money", "send money", "pay now", "pay a fee", "release fee", "delivery fee", "customs fee", "outstanding payment", "western union", "moneygram", "safe account", "make a payment", "pay the"]),
        Sign(weight: 2, reason: "It rushes you, or threatens that something bad will happen.",
             phrases: ["urgent", "urgently", "immediately", "within 24 hours", "within 48 hours", "final notice", "final warning", "act now", "today only", "suspended", "will be closed", "locked", "arrest", "warrant", "court action", "bailiff"]),
        Sign(weight: 2, reason: "It asks you to keep it secret.",
             phrases: ["don't tell", "do not tell", "keep this between", "keep it secret", "keep this secret", "between us"]),
        Sign(weight: 2, reason: "It says you have won money or a prize you did not enter for.",
             phrases: ["you have won", "you've won", "lottery", "prize", "winner", "inheritance", "claim your reward", "unclaimed"]),
        Sign(weight: 1, reason: "It claims to be from a bank, HMRC, the police or a delivery company. Scammers often pretend to be them.",
             phrases: ["hmrc", "tax refund", "irs", "your bank", "fraud team", "fraud department", "police", "royal mail", "parcel", "evri", "dpd", "dhl", "amazon", "microsoft", "apple support", "tv licence", "dvla", "nhs"]),
        Sign(weight: 1, reason: "It has a link to tap. Scam links lead to fake websites.",
             phrases: ["http", "https", "www", "bit.ly", "click here", "tap here", "click the link", "tap the link", "follow the link"]),
        Sign(weight: 1, reason: "It asks you to call or reply to a number it gives.",
             phrases: ["call this number", "call us on", "ring this number", "reply yes", "text back", "whatsapp me"]),
    ]

    public static func assess(text: String, profile: CareProfile) -> Result {
        let padded = Words.normal(text)
        var score = 0
        var reasons: [String] = []
        for sign in signs where sign.phrases.contains(where: { Words.has(padded, $0) || (($0 == "http" || $0 == "https" || $0 == "www") && padded.contains($0)) }) {
            score += sign.weight
            reasons.append(sign.reason)
        }
        // "Hi Mum" with a new number or money is the family impersonation scam.
        let familyWords = ["hi mum", "hello mum", "hi mom", "hi dad", "hello dad", "hi gran", "hi nan", "hi grandma", "hi grandad", "hi grandpa"]
        if familyWords.contains(where: { Words.has(padded, $0) }), score > 0 {
            score += 2
            reasons.append("It starts like family, then asks for something. Call them on the number you already have to check.")
        }
        let mentions = profile.lovedOnes.first { p in
            let n = Words.normal(p.name).trimmingCharacters(in: .whitespaces)
            return !n.isEmpty && Words.has(padded, n)
        }
        let level: Level = score >= 3 ? .likelyScam : (score >= 1 ? .careful : .noSigns)
        let name = profile.callName
        let you = name.isEmpty ? "" : "\(name), "
        let who = profile.helpName?.isEmpty == false ? profile.helpName! : "someone you trust"
        let spoken: String
        switch level {
        case .likelyScam:
            spoken = "\(you)this looks like a scam. Please don't pay, don't tap any link and don't reply. Show it to \(who) first."
        case .careful:
            spoken = "\(you)be careful with this. \(reasons.first ?? "") Check with \(who) before you do anything it asks."
        case .noSigns:
            spoken = "I didn't find the usual signs of a scam. If it asks for money or your details, check with \(who) first."
        }
        return Result(level: level, reasons: reasons, mentions: mentions, spoken: spoken.replacingOccurrences(of: "  ", with: " "))
    }

    /// The question for Olo and Zeus when the person wants a closer check.
    public static func prompt(text: String) -> String {
        "Is this message a scam? Check each claim in it, say plainly whether it is likely a scam, and what I should do. Do not tell me to tap any link in it.\n\n\(text)"
    }
}

// MARK: - Calm evenings

public enum CalmMode {
    /// From the carer's chosen time until five in the morning.
    public static func isCalm(_ profile: CareProfile, now: Date, calendar: Calendar = .current) -> Bool {
        guard profile.calmEvenings else { return false }
        let m = ClockTime.of(now, calendar: calendar).minutes
        return m >= profile.calmFrom.minutes || m < 5 * 60
    }

    /// How fast the device voice reads in calm mode, as a fraction of normal.
    public static let slowerSpeech: Double = 0.8
}

// MARK: - Family voices

extension CareGuide {
    /// A family message whose time is now (within the last hour) and that has not played today.
    public static func voiceNoteDue(_ profile: CareProfile, now: Date, calendar: Calendar = .current) -> VoiceNote? {
        let m = ClockTime.of(now, calendar: calendar).minutes
        let key = dayKey(now, calendar: calendar)
        return profile.voiceNotes
            .filter { $0.file != nil && !$0.playedOn.contains(key) }
            .filter { n in guard let t = n.playAt else { return false }; return m >= t.minutes && m < t.minutes + 60 }
            .sorted { ($0.playAt ?? ClockTime(hour: 0, minute: 0)) < ($1.playAt ?? ClockTime(hour: 0, minute: 0)) }
            .first
    }

    public static func markPlayed(_ profile: CareProfile, note id: UUID, at now: Date, calendar: Calendar = .current) -> CareProfile {
        var p = profile
        let key = dayKey(now, calendar: calendar)
        if let i = p.voiceNotes.firstIndex(where: { $0.id == id }), !p.voiceNotes[i].playedOn.contains(key) {
            p.voiceNotes[i].playedOn = Array((p.voiceNotes[i].playedOn + [key]).suffix(14))
        }
        return p
    }

    /// "Sarah left you a message" reminders, one per timed note with a recording.
    public static func voiceReminders(_ profile: CareProfile) -> [DailyReminder] {
        profile.voiceNotes.compactMap { n in
            guard let t = n.playAt, n.file != nil else { return nil }
            return DailyReminder(id: "olo.guide.voice.\(n.id.uuidString)", time: t,
                                 title: "\(n.fromName) left you a message",
                                 body: "Open Olo to hear \(n.title.lowercasedFirst).")
        }
    }
}

// MARK: - The day log and the carer summary

extension CareGuide {
    /// The topic of a My Day question, for the counts in the carer summary.
    public static func topic(of question: String) -> String {
        let q = Words.normal(question)
        func any(_ list: [String]) -> Bool { list.contains { Words.has(q, $0) } }
        if any(["what day", "the date", "which day", "what date", "what year", "what month", "today's date"]) { return "day" }
        if any(["what time", "the time"]) { return "time" }
        if any(["medicine", "medicines", "tablet", "tablets", "pill", "pills", "medication"]) { return "medicine" }
        if any(["family", "loved ones", "daughter", "son", "husband", "wife", "who loves me", "children", "grandchildren"]) { return "family" }
        if any(["what do i do", "what now", "what's next", "what is next", "routine", "what should i do"]) { return "now" }
        if any(["where do i live", "home", "address", "where am i"]) { return "home" }
        if any(["my name", "who am i"]) { return "name" }
        return "other"
    }

    public enum LogEvent: Sendable { case question(String), help, home, scamCheck(warned: Bool) }

    /// Adds one event to today's counts and keeps 14 days.
    public static func log(_ profile: CareProfile, _ event: LogEvent, at now: Date, calendar: Calendar = .current) -> CareProfile {
        var p = profile
        let key = dayKey(now, calendar: calendar)
        var day = p.log[key] ?? DayLog()
        switch event {
        case .question(let q): day.questions[topic(of: q), default: 0] += 1
        case .help: day.helpPressed += 1
        case .home: day.homePressed += 1
        case .scamCheck(let warned): day.scamChecks += 1; if warned { day.scamWarnings += 1 }
        }
        p.log[key] = day
        let keep = Set((0..<14).compactMap { calendar.date(byAdding: .day, value: -$0, to: now) }.map { dayKey($0, calendar: calendar) })
        p.log = p.log.filter { keep.contains($0.key) }
        return p
    }

    static let topicWords: [String: String] = [
        "day": "what day it is", "time": "the time", "medicine": "their medicines", "family": "their family",
        "now": "what to do next", "home": "home and where they are", "name": "their name", "other": "other things",
    ]

    /// The daily summary a carer receives, in plain sentences. Counts and ticks only.
    public static func carerSummary(_ profile: CareProfile, now: Date, calendar: Calendar = .current) -> String {
        let name = profile.callName.isEmpty ? "Your person" : profile.callName
        var lines = ["\(name)'s day with Olo, \(longDate(now, calendar: calendar)):"]
        for d in doses(profile, now: now, calendar: calendar) {
            switch d.state {
            case .taken(let at): lines.append("Took \(d.medicine.name.lowercasedFirst) at \(ClockTime.of(at, calendar: calendar).shown).")
            case .due: lines.append("Has not taken \(d.medicine.name.lowercasedFirst) (due \(d.time.shown)).")
            case .later: lines.append("\(d.medicine.name) is still to come at \(d.time.shown).")
            }
        }
        let todo = tasks(profile, on: now, calendar: calendar)
        if !todo.isEmpty {
            let done = todo.filter { isDone($0, on: now, calendar: calendar) }.count
            lines.append("Ticked \(done) of \(todo.count) things to do.")
        }
        let day = profile.log[dayKey(now, calendar: calendar)] ?? DayLog()
        if day.questionCount > 0 {
            var s = "Asked Olo \(day.questionCount) question\(day.questionCount == 1 ? "" : "s")"
            if let top = day.questions.max(by: { $0.value == $1.value ? $0.key > $1.key : $0.value < $1.value }), top.value > 1 {
                s += ", most often about \(topicWords[top.key] ?? top.key) (\(top.value) times)"
            }
            lines.append(s + ".")
        } else {
            lines.append("Did not ask Olo anything today.")
        }
        if day.helpPressed > 0 { lines.append("Pressed Help \(times(day.helpPressed)).") }
        if day.homePressed > 0 { lines.append("Asked for the way home \(times(day.homePressed)).") }
        if day.scamWarnings > 0 { lines.append("Olo warned about a possible scam \(times(day.scamWarnings)). Worth a chat.") }
        lines.append("Sent from Olo on \(name)'s phone, with their agreement.")
        return lines.joined(separator: "\n")
    }

    static func times(_ n: Int) -> String { n == 1 ? "once" : (n == 2 ? "twice" : "\(n) times") }
}

// MARK: - The hour in taps (Apple Watch)

/// The time told as taps on the wrist: one long tap per hour (1 to 12), then one short tap per
/// quarter hour gone.
public enum TimeTaps {
    public static func pattern(_ now: Date, calendar: Calendar = .current) -> (hours: Int, quarters: Int) {
        let t = ClockTime.of(now, calendar: calendar)
        let h = t.hour % 12 == 0 ? 12 : t.hour % 12
        return (h, t.minute / 15)
    }
}

// MARK: - The Lock Screen, the watch and Siri

/// The little My Day shows outside the app: the Lock Screen widget, the watch and Siri's answers.
public struct GuideGlance: Codable, Equatable, Sendable {
    public var name: String
    public var nowTitle: String?
    public var nextTitle: String?
    public var nextTime: ClockTime?
    /// Medicines due now, by name.
    public var dueMedicines: [String]
    public var helpName: String?
    public var helpPhone: String?
    public var updated: Date

    public init(name: String, nowTitle: String? = nil, nextTitle: String? = nil, nextTime: ClockTime? = nil, dueMedicines: [String] = [],
                helpName: String? = nil, helpPhone: String? = nil, updated: Date) {
        self.name = name; self.nowTitle = nowTitle; self.nextTitle = nextTitle; self.nextTime = nextTime
        self.dueMedicines = dueMedicines; self.helpName = helpName; self.helpPhone = helpPhone; self.updated = updated
    }

    public static func of(_ profile: CareProfile, now: Date, calendar: Calendar = .current) -> GuideGlance {
        let pos = CareGuide.routinePosition(profile, now: now, calendar: calendar)
        let due = CareGuide.doses(profile, now: now, calendar: calendar).filter { $0.state == .due }.map(\.medicine.name)
        return GuideGlance(name: profile.callName, nowTitle: pos.now?.title, nextTitle: pos.next?.title, nextTime: pos.next?.time,
                           dueMedicines: due, helpName: profile.helpName, helpPhone: profile.helpPhone, updated: now)
    }

    /// One line for the Lock Screen: "Now: Breakfast. Next: Walk at 10:30".
    public var line: String {
        var parts: [String] = []
        if let n = nowTitle { parts.append("Now: \(n)") }
        if let n = nextTitle, let t = nextTime { parts.append("Next: \(n) at \(t.shown)") }
        return parts.isEmpty ? "Open Olo for your day" : parts.joined(separator: ". ")
    }
}

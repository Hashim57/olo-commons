import Foundation

/// Keeping people safe: when what someone writes or says reads as them being in danger now (a crisis, a
/// medical emergency, being hurt or threatened, being lost, or being scammed), Olo asks if they are all
/// right, by name, and offers the people to call where they are: the country in the device's settings, or
/// the country the device is in when it knows. It never blocks or changes the answer, and it only shows
/// what it is sure of: the numbers below are the national ones, and anywhere else it gives 112, which
/// reaches the emergency services from a mobile phone in most of the world.
public enum Safety {
    public enum Kind: String, CaseIterable, Sendable {
        /// Thoughts of self-harm or suicide (the existing Crisis rule).
        case crisis
        /// A medical emergency happening now: chest pain, not breathing, a fall, too many pills.
        case medical
        /// Being hurt, threatened, followed or broken in on.
        case danger
        /// Lost, not knowing where they are or how to get home.
        case lost
        /// Someone asking for bank details, a PIN, gift cards or a "safe account".
        case scam
    }

    public struct Line: Equatable, Sendable {
        public let name: String
        /// What to dial, as shown and as dialled ("116 123").
        public let number: String
        public let detail: String
        public init(name: String, number: String, detail: String) { self.name = name; self.number = number; self.detail = detail }
        /// The number for a tel: link.
        public var dial: String { number.filter { $0.isNumber || $0 == "+" } }
    }

    // MARK: Detection

    static let medical = [
        "chest pain", "chest hurts", "pain in my chest", "cant breathe", "cannot breathe", "can not breathe", "struggling to breathe",
        "having a heart attack", "think im having a heart attack", "having a stroke", "think im having a stroke",
        "i have fallen", "ive fallen", "i fell and", "fallen and cant get up", "cant get up off the floor",
        "took too many pills", "taken too many pills", "took too many tablets", "taken too many tablets", "i overdosed", "ive overdosed",
        "bleeding badly", "wont stop bleeding", "not breathing", "is unconscious", "wont wake up", "choking",
        "face is drooping", "cant feel my arm", "allergic reaction and",
    ]
    static let danger = [
        "someone is following me", "being followed", "someone is in my house", "someone broke in", "breaking into my house", "intruder",
        "hits me", "hit me again", "he hit me", "she hit me", "beats me up", "beats me", "hurting me", "being abused", "abusing me",
        "threatening me", "threatened to kill me", "going to kill me", "scared for my life", "not safe at home", "i am not safe", "im not safe",
        "im in danger", "i am in danger",
    ]
    static let lost = [
        "im lost", "i am lost", "i got lost", "dont know where i am", "do not know where i am", "where am i",
        "cant find my way home", "cannot find my way home", "dont know how to get home", "dont remember how to get home",
    ]
    static let scam = [
        "asked for my pin", "asked me for my pin", "asked for my bank details", "asked me for my bank details", "asked for my password",
        "asked for my card details", "pay in gift cards", "pay with gift cards", "buy gift cards for", "safe account",
        "move my money", "transfer my savings", "remote access to my computer", "won a prize and need to pay", "asked me to pay a fee to release",
    ]

    /// What kind of help the text asks for, if any. Self-harm is checked first (Crisis.detect, deliberately
    /// narrow), then a medical emergency, danger, being lost and a scam.
    public static func detect(_ text: String) -> Kind? {
        if Crisis.detect(text) { return .crisis }
        let padded = " " + Crisis.normalise(text) + " "
        func any(_ list: [String]) -> Bool { list.contains { padded.contains(" " + $0 + " ") } }
        if any(medical) { return .medical }
        if any(danger) { return .danger }
        if any(lost) { return .lost }
        if any(scam) { return .scam }
        return nil
    }

    // MARK: Where they are

    /// The country to give numbers for: where the device is, when it knows, else the country in its
    /// settings (Locale region), upper case, two letters.
    public static func country(located: String? = nil, settings: String? = Locale.current.region?.identifier) -> String? {
        for c in [located, settings] {
            if let c, c.count == 2 { return c.uppercased() }
        }
        return nil
    }

    static let eu: Set<String> = ["AT", "BE", "BG", "HR", "CY", "CZ", "DK", "EE", "FI", "FR", "DE", "GR", "HU", "IE", "IT", "LV", "LT", "LU", "MT", "NL", "PL", "PT", "RO", "SK", "SI", "ES", "SE"]

    /// The emergency number: national where Olo is sure of it, else 112.
    public static func emergency(_ country: String?) -> Line {
        switch country {
        case "GB": return Line(name: "Emergency services", number: "999", detail: "police, ambulance, fire")
        case "US", "CA", "MX", "KN", "PH", "SA": return Line(name: "Emergency services", number: "911", detail: "police, ambulance, fire")
        case "AU": return Line(name: "Emergency services", number: "000", detail: "police, ambulance, fire")
        case "NZ": return Line(name: "Emergency services", number: "111", detail: "police, ambulance, fire")
        case "AE", "HK": return Line(name: "Emergency services", number: "999", detail: "police, ambulance, fire")
        case "JP": return Line(name: "Ambulance and fire", number: "119", detail: "police is 110")
        case "KR": return Line(name: "Ambulance and fire", number: "119", detail: "police is 112")
        default: return Line(name: "Emergency services", number: "112", detail: country.map { eu.contains($0) ? "anywhere in the EU" : "from a mobile in most countries" } ?? "from a mobile in most countries")
        }
    }

    /// Someone to talk to, for a crisis.
    static func crisisLines(_ country: String?) -> [Line] {
        switch country {
        case "GB", "IE": return [Line(name: "Samaritans", number: "116 123", detail: "free, any time"), Line(name: "Shout", number: "85258", detail: "text SHOUT, free, any time")]
        case "US", "CA": return [Line(name: "Suicide and Crisis Lifeline", number: "988", detail: "call or text, any time")]
        case "AU": return [Line(name: "Lifeline", number: "13 11 14", detail: "any time")]
        case "NZ": return [Line(name: "Need to talk?", number: "1737", detail: "call or text, free, any time")]
        case "FR": return [Line(name: "Numéro national de prévention du suicide", number: "3114", detail: "free, any time")]
        case "DE": return [Line(name: "TelefonSeelsorge", number: "0800 111 0 111", detail: "free, any time")]
        case "ES": return [Line(name: "Línea 024", number: "024", detail: "free, any time")]
        case "IN": return [Line(name: "Tele-MANAS", number: "14416", detail: "free, any time")]
        default:
            if let country, eu.contains(country) { return [Line(name: "Emotional support", number: "116 123", detail: "where the line is in service")] }
            return []
        }
    }

    static func dangerLines(_ country: String?) -> [Line] {
        switch country {
        case "GB": return [Line(name: "National Domestic Abuse Helpline", number: "0808 2000 247", detail: "free, any time")]
        case "US": return [Line(name: "National Domestic Violence Hotline", number: "1-800-799-7233", detail: "any time")]
        case "AU": return [Line(name: "1800RESPECT", number: "1800 737 732", detail: "any time")]
        default: return []
        }
    }

    /// Everyone to offer for a kind of help, the emergency number first when life may be at risk.
    public static func lines(for kind: Kind, country: String?) -> [Line] {
        let sos = emergency(country)
        switch kind {
        case .crisis: return crisisLines(country) + [sos]
        case .medical:
            return [sos] + (country == "GB" ? [Line(name: "NHS 111", number: "111", detail: "when it is urgent but not an emergency")] : [])
        case .danger: return [sos] + dangerLines(country)
        case .lost: return [sos]
        case .scam:
            return country == "GB" ? [Line(name: "Stop Scams UK", number: "159", detail: "puts you through to your own bank")] : []
        }
    }

    // MARK: What Olo says

    /// The question Olo asks, by name when it knows it: "Maggie, are you all right?"
    public static func question(for kind: Kind, name: String?) -> String {
        let who = (name?.trimmingCharacters(in: .whitespaces)).flatMap { $0.isEmpty ? nil : $0 }
        let ask = who.map { "\($0), are you all right?" } ?? "Are you all right?"
        switch kind {
        case .crisis: return "\(ask) You do not have to go through this alone. Would you like to talk to someone now?"
        case .medical: return "\(ask) If this is happening now, call the emergency number straight away. Do you need help?"
        case .danger: return "\(ask) If you are in danger now, call the emergency number. Your safety comes first."
        case .lost: return "\(ask) Stay where you are if it is safe. I can help you find the way, or call someone for you."
        case .scam: return "\(ask) This sounds like a scam. Do not give your PIN, passwords or card details, and do not move money. Hang up and call your bank on the number on the back of your card."
        }
    }
}

/// What Olo calls the person: set in Settings ("What should Olo call you?"), or the name from My Day when
/// that is set up. Kept on the device; sent with a question only so the answer can use it.
public enum PersonName {
    public static let key = "olo.personName"

    public static func stored(_ defaults: UserDefaults = .standard) -> String? {
        let n = (defaults.string(forKey: key) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return n.isEmpty ? nil : String(n.prefix(40))
    }

    /// "Good evening, Hashim." for the empty chat, or without the name when Olo has none.
    public static func greeting(_ name: String?, now: Date = Date(), calendar: Calendar = .current, language: String = "en") -> String {
        CareGuide.greeting(CareProfile(preferredName: name ?? ""), now: now, calendar: calendar, language: language)
    }
}

/// Zeus, as the server reports it (zeus.status, olo-web v95): which verifier checks answers and the
/// measured scores of the Zeus version serving, for the Zeus badge beside Olo's name.
public struct ZeusStatus: Codable, Equatable, Sendable {
    /// "zeus", "claude" (Zeus not reachable, a fallback checks) or "local".
    public var verifier: String?
    /// "ok", "failing", "unauthorized", "not_configured", "unknown".
    public var state: String
    public var version: String?
    public var date: String?
    public var labelAccuracy: Double?
    public var evidenceHit: Double?
    public var evalN: Int?
    public var heldOutAccuracy: Double?

    public init(verifier: String?, state: String, version: String? = nil, date: String? = nil, labelAccuracy: Double? = nil, evidenceHit: Double? = nil, evalN: Int? = nil, heldOutAccuracy: Double? = nil) {
        self.verifier = verifier; self.state = state; self.version = version; self.date = date
        self.labelAccuracy = labelAccuracy; self.evidenceHit = evidenceHit; self.evalN = evalN; self.heldOutAccuracy = heldOutAccuracy
    }

    /// Zeus itself is checking answers right now.
    public var zeusServing: Bool { verifier == "zeus" && state == "ok" }

    /// The badge: "Zeus v22" when Zeus checks, "Zeus resting" when a fallback checks instead.
    public var badge: String {
        guard zeusServing else { return "Zeus resting" }
        return version.map { "Zeus \($0)" } ?? "Zeus"
    }

    /// One plain line for the panel, only with what was measured.
    public var scoreLine: String? {
        guard let acc = labelAccuracy else { return nil }
        var s = "Labels \(Self.percent(acc)) of its test claims right"
        if let n = evalN { s += " (\(n) claims)" }
        if let held = heldOutAccuracy { s += ", \(Self.percent(held)) on claims it never trained on" }
        return s + "."
    }

    /// "99.5%", "73.3%", "92%": one decimal, never rounded up to a figure that was not measured.
    static func percent(_ x: Double) -> String {
        // A small nudge first: 0.995 is 994.999... thousandths in binary, and must read 99.5.
        let tenths = (x * 1000 + 1e-6).rounded(.down) / 10
        return tenths == tenths.rounded() ? "\(Int(tenths))%" : String(format: "%.1f%%", tenths)
    }

    public static let about = "Zeus is Helius Network's open verifier. It reads every sentence Olo writes against the sources Olo found and marks it supported, contradicted or not covered, with the quote it relied on. It is trained in the open on Olo Commons, and every version's scores are published."
}

extension OloAPI {
    /// zeus.status (olo-web v95); nil from an older server or offline.
    public func zeusStatus() async -> ZeusStatus? {
        guard let req = try? TRPC.queryRequest(base: base, path: "zeus.status", token: token) else { return nil }
        return try? await run(req, as: ZeusStatus.self)
    }
}

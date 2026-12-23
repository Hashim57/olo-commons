import Foundation

// MARK: - The person's day guide
//
// Olo as a gentle guide for someone living with dementia or memory loss: who they are, the people who
// love them, what today holds, their routine, their medicines, where home is and who to call. A carer
// or family member fills it in (behind Face ID or Touch ID in the apps); the person opens Olo and is
// greeted by name and walked through the day, on screen and aloud.
//
// Everything here stays on the device. Nothing in a CareProfile is sent to Helius Network: the guide is
// written by the functions below, on the device, and the questions it answers ("what day is it?", "who is
// Sarah?", "did I take my tablets?") are answered here too, never by the server.

/// A time of day, without a date: 08:30.
public struct ClockTime: Codable, Equatable, Hashable, Comparable, Sendable {
    public var hour: Int
    public var minute: Int
    public init(hour: Int, minute: Int) {
        self.hour = max(0, min(23, hour)); self.minute = max(0, min(59, minute))
    }

    public var minutes: Int { hour * 60 + minute }
    public static func < (a: ClockTime, b: ClockTime) -> Bool { a.minutes < b.minutes }

    /// "8:30", "12:00", "6:05" in the 12-hour way people say times aloud, with no am or pm.
    public var spoken: String {
        let h = hour % 12 == 0 ? 12 : hour % 12
        return minute == 0 ? "\(h) o'clock" : String(format: "%d:%02d", h, minute)
    }

    /// "08:30" for showing.
    public var shown: String { String(format: "%02d:%02d", hour, minute) }

    /// This time on `day`.
    public func on(_ day: Date, calendar: Calendar = .current) -> Date {
        calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day) ?? day
    }

    public static func of(_ date: Date, calendar: Calendar = .current) -> ClockTime {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        return ClockTime(hour: c.hour ?? 0, minute: c.minute ?? 0)
    }
}

/// Someone who loves the person: a name, how they are related, a way to call them.
public struct LovedOne: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    /// "your daughter", "your husband", "your friend from church". Written as it should be said.
    public var relation: String
    public var phone: String?
    /// A line to remember them by: "She visits on Sundays and brings the grandchildren."
    public var note: String?
    /// A photo kept on the device beside the profile, by file name.
    public var photo: String?

    public init(id: UUID = UUID(), name: String, relation: String, phone: String? = nil, note: String? = nil, photo: String? = nil) {
        self.id = id; self.name = name; self.relation = relation; self.phone = phone; self.note = note; self.photo = photo
    }
}

/// A step of the daily routine: "8:00, breakfast", "14:00, a walk to the park".
public struct RoutineStep: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var time: ClockTime
    public var title: String
    public var detail: String?
    /// A gentle notification at this time, every day.
    public var remind: Bool

    public init(id: UUID = UUID(), time: ClockTime, title: String, detail: String? = nil, remind: Bool = true) {
        self.id = id; self.time = time; self.title = title; self.detail = detail; self.remind = remind
    }
}

/// A task for the day, ticked off with one tap. A daily task comes back every day; a one-off task is
/// for one date only.
public struct GuideTask: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var title: String
    public var time: ClockTime?
    public var daily: Bool
    /// The day a one-off task belongs to, "yyyy-MM-dd".
    public var date: String?
    /// The days it was done, "yyyy-MM-dd".
    public var doneOn: [String]

    public init(id: UUID = UUID(), title: String, time: ClockTime? = nil, daily: Bool = true, date: String? = nil, doneOn: [String] = []) {
        self.id = id; self.title = title; self.time = time; self.daily = daily; self.date = date; self.doneOn = doneOn
    }
}

/// A medicine and the times it is taken. Olo reminds and keeps a record of "taken" taps; it gives no
/// medical advice and never decides a dose.
public struct GuideMedicine: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    /// "two tablets", "one spoonful", as the carer writes it.
    public var dose: String?
    public var times: [ClockTime]
    public var note: String?
    /// When "I've taken it" was tapped. Kept for 14 days.
    public var takenAt: [Date]
    /// Words printed on the box or packet ("Donepezil", "Amlodipine 5 mg"), so the camera can recognise it.
    public var boxWords: [String]

    public init(id: UUID = UUID(), name: String, dose: String? = nil, times: [ClockTime], note: String? = nil, takenAt: [Date] = [], boxWords: [String] = []) {
        self.id = id; self.name = name; self.dose = dose; self.times = times.sorted(); self.note = note; self.takenAt = takenAt; self.boxWords = boxWords
    }

    enum CodingKeys: String, CodingKey { case id, name, dose, times, note, takenAt, boxWords }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        dose = try c.decodeIfPresent(String.self, forKey: .dose)
        times = (try c.decodeIfPresent([ClockTime].self, forKey: .times) ?? []).sorted()
        note = try c.decodeIfPresent(String.self, forKey: .note)
        takenAt = try c.decodeIfPresent([Date].self, forKey: .takenAt) ?? []
        boxWords = try c.decodeIfPresent([String].self, forKey: .boxWords) ?? []
    }
}

/// Everything the guide knows about the person, set up by a carer.
public struct CareProfile: Codable, Equatable, Sendable {
    public var fullName: String
    /// What they like to be called: "Maggie".
    public var preferredName: String
    /// Short facts in the second person: "You were a nurse for thirty years.", "You live in Leeds."
    public var aboutMe: [String]
    public var homeAddress: String?
    /// Who to call when something is wrong.
    public var helpName: String?
    public var helpPhone: String?
    public var lovedOnes: [LovedOne]
    public var routine: [RoutineStep]
    public var tasks: [GuideTask]
    public var medicines: [GuideMedicine]
    /// Face ID (Touch ID on the Mac) before the guide opens. Changing the profile always asks.
    public var lockGuide: Bool
    /// Open Olo on the guide rather than the chat.
    public var openOnGuide: Bool
    /// Read the guide aloud when it opens.
    public var readAloudOnOpen: Bool
    /// The life story book: memories with a photo, read aloud one page at a time.
    public var stories: [LifeStory]
    /// Messages recorded by the family in their own voices, played at a time of day or any time.
    public var voiceNotes: [VoiceNote]
    /// Softer colours, a slower voice and fewer buttons from `calmFrom` until morning.
    public var calmEvenings: Bool
    public var calmFrom: ClockTime
    /// The person (or their attorney) agreed that a daily summary may go to `summaryPhone`.
    public var shareSummary: Bool
    /// Who gets the daily summary; empty means the person to call for help.
    public var summaryPhone: String?
    /// Siri may answer "what day is it" and the other day guide questions.
    public var siriAnswers: Bool
    /// Counts of what happened each day (questions by topic, Help pressed), for the carer summary.
    /// Never the words of a question. Kept for 14 days.
    public var log: [String: DayLog]

    public init(fullName: String = "", preferredName: String = "", aboutMe: [String] = [], homeAddress: String? = nil,
                helpName: String? = nil, helpPhone: String? = nil, lovedOnes: [LovedOne] = [], routine: [RoutineStep] = [],
                tasks: [GuideTask] = [], medicines: [GuideMedicine] = [], lockGuide: Bool = true, openOnGuide: Bool = true,
                readAloudOnOpen: Bool = true, stories: [LifeStory] = [], voiceNotes: [VoiceNote] = [], calmEvenings: Bool = true,
                calmFrom: ClockTime = ClockTime(hour: 16, minute: 0), shareSummary: Bool = false, summaryPhone: String? = nil,
                siriAnswers: Bool = true, log: [String: DayLog] = [:]) {
        self.fullName = fullName; self.preferredName = preferredName; self.aboutMe = aboutMe; self.homeAddress = homeAddress
        self.helpName = helpName; self.helpPhone = helpPhone; self.lovedOnes = lovedOnes; self.routine = routine
        self.tasks = tasks; self.medicines = medicines; self.lockGuide = lockGuide; self.openOnGuide = openOnGuide
        self.readAloudOnOpen = readAloudOnOpen; self.stories = stories; self.voiceNotes = voiceNotes
        self.calmEvenings = calmEvenings; self.calmFrom = calmFrom; self.shareSummary = shareSummary
        self.summaryPhone = summaryPhone; self.siriAnswers = siriAnswers; self.log = log
    }

    /// The name to greet them by.
    public var callName: String {
        let p = preferredName.trimmingCharacters(in: .whitespaces)
        if !p.isEmpty { return p }
        return fullName.split(separator: " ").first.map(String.init) ?? ""
    }

    /// Set up enough to greet someone.
    public var isSetUp: Bool { !callName.isEmpty }

    /// Fields added later decode with their defaults, so a profile saved by an older build still opens.
    enum CodingKeys: String, CodingKey {
        case fullName, preferredName, aboutMe, homeAddress, helpName, helpPhone, lovedOnes, routine, tasks, medicines, lockGuide, openOnGuide, readAloudOnOpen
        case stories, voiceNotes, calmEvenings, calmFrom, shareSummary, summaryPhone, siriAnswers, log
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        fullName = try c.decodeIfPresent(String.self, forKey: .fullName) ?? ""
        preferredName = try c.decodeIfPresent(String.self, forKey: .preferredName) ?? ""
        aboutMe = try c.decodeIfPresent([String].self, forKey: .aboutMe) ?? []
        homeAddress = try c.decodeIfPresent(String.self, forKey: .homeAddress)
        helpName = try c.decodeIfPresent(String.self, forKey: .helpName)
        helpPhone = try c.decodeIfPresent(String.self, forKey: .helpPhone)
        lovedOnes = try c.decodeIfPresent([LovedOne].self, forKey: .lovedOnes) ?? []
        routine = try c.decodeIfPresent([RoutineStep].self, forKey: .routine) ?? []
        tasks = try c.decodeIfPresent([GuideTask].self, forKey: .tasks) ?? []
        medicines = try c.decodeIfPresent([GuideMedicine].self, forKey: .medicines) ?? []
        lockGuide = try c.decodeIfPresent(Bool.self, forKey: .lockGuide) ?? true
        openOnGuide = try c.decodeIfPresent(Bool.self, forKey: .openOnGuide) ?? true
        readAloudOnOpen = try c.decodeIfPresent(Bool.self, forKey: .readAloudOnOpen) ?? true
        stories = try c.decodeIfPresent([LifeStory].self, forKey: .stories) ?? []
        voiceNotes = try c.decodeIfPresent([VoiceNote].self, forKey: .voiceNotes) ?? []
        calmEvenings = try c.decodeIfPresent(Bool.self, forKey: .calmEvenings) ?? true
        calmFrom = try c.decodeIfPresent(ClockTime.self, forKey: .calmFrom) ?? ClockTime(hour: 16, minute: 0)
        shareSummary = try c.decodeIfPresent(Bool.self, forKey: .shareSummary) ?? false
        summaryPhone = try c.decodeIfPresent(String.self, forKey: .summaryPhone)
        siriAnswers = try c.decodeIfPresent(Bool.self, forKey: .siriAnswers) ?? true
        log = try c.decodeIfPresent([String: DayLog].self, forKey: .log) ?? [:]
    }

    public func encoded() -> Data? {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.sortedKeys]
        return try? e.encode(self)
    }

    public static func decoded(_ data: Data) -> CareProfile? {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return try? d.decode(CareProfile.self, from: data)
    }

    /// A filled-in example, for the screenshots and for a carer to see what the guide can hold.
    public static func example(today: Date = Date(), calendar: Calendar = .current) -> CareProfile {
        let breakfast = ClockTime(hour: 8, minute: 0)
        return CareProfile(
            fullName: "Margaret Ellis", preferredName: "Maggie",
            aboutMe: ["You live in Headingley, Leeds, in the house with the blue door.", "You were a nurse at Leeds General Infirmary for thirty years.", "You love gardening and Ella Fitzgerald."],
            homeAddress: "14 Ash Grove, Headingley, Leeds LS6 2AA",
            helpName: "Sarah", helpPhone: "+44 7700 900123",
            lovedOnes: [
                LovedOne(name: "Sarah", relation: "your daughter", phone: "+44 7700 900123", note: "She visits every Sunday afternoon."),
                LovedOne(name: "David", relation: "your husband", note: "You married in 1972. He is in the garden most mornings."),
                LovedOne(name: "Ellie", relation: "your granddaughter", phone: "+44 7700 900456", note: "She is studying music in Manchester."),
            ],
            routine: [
                RoutineStep(time: breakfast, title: "Breakfast", detail: "Porridge and a cup of tea."),
                RoutineStep(time: ClockTime(hour: 10, minute: 30), title: "Walk to the park with David"),
                RoutineStep(time: ClockTime(hour: 12, minute: 30), title: "Lunch"),
                RoutineStep(time: ClockTime(hour: 15, minute: 0), title: "Water the tomatoes"),
                RoutineStep(time: ClockTime(hour: 18, minute: 0), title: "Dinner"),
                RoutineStep(time: ClockTime(hour: 21, minute: 30), title: "Get ready for bed"),
            ],
            tasks: [
                GuideTask(title: "Drink a glass of water", time: ClockTime(hour: 11, minute: 0)),
                GuideTask(title: "Call Sarah", time: ClockTime(hour: 17, minute: 0), daily: false, date: CareGuide.dayKey(today, calendar: calendar)),
                GuideTask(title: "Feed the cat, Biscuit"),
            ],
            medicines: [
                GuideMedicine(name: "Morning tablets", dose: "two white tablets with water", times: [ClockTime(hour: 8, minute: 15)], note: "In the blue box by the kettle.", boxWords: ["Donepezil"]),
                GuideMedicine(name: "Evening tablet", dose: "one tablet", times: [ClockTime(hour: 20, minute: 0)], boxWords: ["Amlodipine"]),
            ],
            stories: [
                LifeStory(title: "Our wedding", year: "1972", text: "You married David at St Michael's in Headingley on a sunny day in June. You wore your mother's lace veil, and everyone danced to Ella Fitzgerald."),
                LifeStory(title: "Nursing at the LGI", year: "1975 to 2005", text: "You were a nurse at Leeds General Infirmary for thirty years. You looked after the children's ward, and many families still remember you."),
                LifeStory(title: "Sarah is born", year: "1978", text: "Your daughter Sarah was born in the spring. David planted the apple tree in the garden that week."),
            ],
            voiceNotes: [
                VoiceNote(fromName: "Sarah", title: "Good morning, Mum", playAt: ClockTime(hour: 9, minute: 0)),
            ])
    }
}

/// What a medicine needs now.
public enum DoseState: Equatable, Sendable {
    /// Taken for this time: when.
    case taken(Date)
    /// The time has come and it has not been taken.
    case due
    /// Later today.
    case later
}

/// One dose of one medicine today.
public struct DoseToday: Equatable, Sendable {
    public var medicine: GuideMedicine
    public var time: ClockTime
    public var state: DoseState
}

/// The guide's own words in the person's language: the device's language (OloLanguage), or the one chosen
/// in Settings. English, Spanish, French, German, Portuguese and Italian; any other language gets English,
/// and Olo's voice still reads it. What the carer typed (names, facts, the routine) is said as written.
public struct GuideWords: Sendable {
    public let code: String
    let morning, afternoon, evening, night: String
    let intro: String
    /// (long date, clock, part of the day) -> the date and time sentence.
    let dateTime: @Sendable (String, String, String) -> String
    let partNames: [String: String]
    let yourName: @Sendable (String) -> String
    let yourNameCalled: @Sendable (String, String) -> String
    let people: @Sendable (String) -> String
    let and: String
    let calendar: @Sendable (String) -> String
    let calendarItem: @Sendable (String, String) -> String
    let todo: @Sendable (String) -> String
    let todoItem: @Sendable (String, String) -> String
    let allDone: String
    let nowStep: @Sendable (String) -> String
    let afterStep: @Sendable (String, String) -> String
    let nextStep: @Sendable (String, String) -> String
    let medicine: @Sendable (String) -> String
    let home: @Sendable (String) -> String
    let help: @Sendable (String) -> String
    let remindStep: @Sendable (String) -> String
    let remindMedicine: @Sendable (String) -> String
    let remindTask: @Sendable (String) -> String
    /// English lower-cases a step's first letter mid-sentence ("time for breakfast"); German keeps its nouns.
    let lowerSteps: Bool

    /// The words for a BCP-47 tag ("es-MX", "de", "pt-BR"); English for any language not listed.
    public static func forLanguage(_ tag: String) -> GuideWords {
        switch tag.lowercased().split(whereSeparator: { $0 == "-" || $0 == "_" }).first.map(String.init) ?? "en" {
        case "es": return spanish
        case "fr": return french
        case "de": return german
        case "pt": return portuguese
        case "it": return italian
        default: return english
        }
    }

    public static let english = GuideWords(
        code: "en", morning: "Good morning", afternoon: "Good afternoon", evening: "Good evening", night: "Hello",
        intro: "I am Olo, and I am here to guide you through your day.",
        dateTime: { date, clock, part in "Today is \(date). It is \(clock) \(part)." },
        partNames: ["morning": "in the morning", "afternoon": "in the afternoon", "evening": "in the evening", "night": "at night"],
        yourName: { "Your name is \($0)." }, yourNameCalled: { "Your name is \($0), and people call you \($1)." },
        people: { "The people who love you are \($0)." }, and: "and",
        calendar: { "On your calendar today: \($0)." }, calendarItem: { "at \($0), \($1)" },
        todo: { "Things to do today: \($0)." }, todoItem: { "\($0), at \($1)" },
        allDone: "You have done everything on your list for today. Well done.",
        nowStep: { "Right now it is time for \($0)." }, afterStep: { "After that, at \($0), \($1)." }, nextStep: { "Next on your routine, at \($0): \($1)." },
        medicine: { "It is time for your medicine: \($0). Tap \"I've taken it\" when you have." },
        home: { "Your home is \($0)." }, help: { "If you need help, tap the big help button and I will call \($0)." },
        remindStep: { "it is time for \($0)." }, remindMedicine: { "it is time for your medicine: \($0)." }, remindTask: { "a reminder: \($0)." },
        lowerSteps: true)

    static let spanish = GuideWords(
        code: "es", morning: "Buenos días", afternoon: "Buenas tardes", evening: "Buenas tardes", night: "Hola",
        intro: "Soy Olo, y estoy aquí para acompañarte durante el día.",
        dateTime: { date, clock, _ in "Hoy es \(date). Son las \(clock)." }, partNames: [:],
        yourName: { "Te llamas \($0)." }, yourNameCalled: { "Te llamas \($0), y te llaman \($1)." },
        people: { "Las personas que te quieren son \($0)." }, and: "y",
        calendar: { "En tu calendario hoy: \($0)." }, calendarItem: { "a las \($0), \($1)" },
        todo: { "Cosas que hacer hoy: \($0)." }, todoItem: { "\($0), a las \($1)" },
        allDone: "Has hecho todo lo de tu lista de hoy. Muy bien.",
        nowStep: { "Ahora toca: \($0)." }, afterStep: { "Después, a las \($0): \($1)." }, nextStep: { "Lo siguiente, a las \($0): \($1)." },
        medicine: { "Es la hora de tu medicina: \($0). Pulsa el botón cuando la hayas tomado." },
        home: { "Tu casa está en \($0)." }, help: { "Si necesitas ayuda, pulsa el botón grande de ayuda y llamaré a \($0)." },
        remindStep: { "es la hora de: \($0)." }, remindMedicine: { "es la hora de tu medicina: \($0)." }, remindTask: { "un recordatorio: \($0)." },
        lowerSteps: false)

    static let french = GuideWords(
        code: "fr", morning: "Bonjour", afternoon: "Bonjour", evening: "Bonsoir", night: "Bonsoir",
        intro: "Je suis Olo, et je suis là pour vous accompagner tout au long de la journée.",
        dateTime: { date, clock, _ in "Nous sommes le \(date). Il est \(clock)." }, partNames: [:],
        yourName: { "Vous vous appelez \($0)." }, yourNameCalled: { "Vous vous appelez \($0), et on vous appelle \($1)." },
        people: { "Les personnes qui vous aiment sont \($0)." }, and: "et",
        calendar: { "Dans votre agenda aujourd'hui : \($0)." }, calendarItem: { "à \($0), \($1)" },
        todo: { "À faire aujourd'hui : \($0)." }, todoItem: { "\($0), à \($1)" },
        allDone: "Vous avez fait tout ce qui était prévu aujourd'hui. Bravo.",
        nowStep: { "C'est le moment de : \($0)." }, afterStep: { "Ensuite, à \($0) : \($1)." }, nextStep: { "Prochaine étape, à \($0) : \($1)." },
        medicine: { "C'est l'heure de votre médicament : \($0). Appuyez sur le bouton quand vous l'avez pris." },
        home: { "Votre domicile : \($0)." }, help: { "Si vous avez besoin d'aide, appuyez sur le grand bouton d'aide et j'appellerai \($0)." },
        remindStep: { "c'est le moment de : \($0)." }, remindMedicine: { "c'est l'heure de votre médicament : \($0)." }, remindTask: { "un rappel : \($0)." },
        lowerSteps: false)

    static let german = GuideWords(
        code: "de", morning: "Guten Morgen", afternoon: "Guten Tag", evening: "Guten Abend", night: "Hallo",
        intro: "Ich bin Olo und begleite Sie durch Ihren Tag.",
        dateTime: { date, clock, _ in "Heute ist \(date). Es ist \(clock) Uhr." }, partNames: [:],
        yourName: { "Sie heißen \($0)." }, yourNameCalled: { "Sie heißen \($0), und man nennt Sie \($1)." },
        people: { "Die Menschen, die Sie lieben, sind \($0)." }, and: "und",
        calendar: { "Heute in Ihrem Kalender: \($0)." }, calendarItem: { "um \($0) Uhr, \($1)" },
        todo: { "Heute zu erledigen: \($0)." }, todoItem: { "\($0), um \($1) Uhr" },
        allDone: "Sie haben heute alles auf Ihrer Liste erledigt. Sehr gut.",
        nowStep: { "Jetzt ist Zeit für: \($0)." }, afterStep: { "Danach, um \($0) Uhr: \($1)." }, nextStep: { "Als Nächstes, um \($0) Uhr: \($1)." },
        medicine: { "Es ist Zeit für Ihr Medikament: \($0). Tippen Sie auf die Taste, wenn Sie es genommen haben." },
        home: { "Ihr Zuhause ist \($0)." }, help: { "Wenn Sie Hilfe brauchen, tippen Sie auf die große Hilfe-Taste, und ich rufe \($0) an." },
        remindStep: { "es ist Zeit für: \($0)." }, remindMedicine: { "es ist Zeit für Ihr Medikament: \($0)." }, remindTask: { "eine Erinnerung: \($0)." },
        lowerSteps: false)

    static let portuguese = GuideWords(
        code: "pt", morning: "Bom dia", afternoon: "Boa tarde", evening: "Boa noite", night: "Olá",
        intro: "Eu sou o Olo, e estou aqui para acompanhar você durante o dia.",
        dateTime: { date, clock, _ in "Hoje é \(date). Agora são \(clock)." }, partNames: [:],
        yourName: { "Seu nome é \($0)." }, yourNameCalled: { "Seu nome é \($0), e chamam você de \($1)." },
        people: { "As pessoas que amam você são \($0)." }, and: "e",
        calendar: { "Na sua agenda hoje: \($0)." }, calendarItem: { "às \($0), \($1)" },
        todo: { "Para fazer hoje: \($0)." }, todoItem: { "\($0), às \($1)" },
        allDone: "Você fez tudo da sua lista de hoje. Muito bem.",
        nowStep: { "Agora é hora de: \($0)." }, afterStep: { "Depois, às \($0): \($1)." }, nextStep: { "Próximo na sua rotina, às \($0): \($1)." },
        medicine: { "É hora do seu remédio: \($0). Toque no botão quando tiver tomado." },
        home: { "Sua casa fica em \($0)." }, help: { "Se precisar de ajuda, toque no botão grande de ajuda e eu ligo para \($0)." },
        remindStep: { "é hora de: \($0)." }, remindMedicine: { "é hora do seu remédio: \($0)." }, remindTask: { "um lembrete: \($0)." },
        lowerSteps: false)

    static let italian = GuideWords(
        code: "it", morning: "Buongiorno", afternoon: "Buongiorno", evening: "Buonasera", night: "Ciao",
        intro: "Sono Olo, e sono qui per accompagnarla durante la giornata.",
        dateTime: { date, clock, _ in "Oggi è \(date). Sono le \(clock)." }, partNames: [:],
        yourName: { "Lei si chiama \($0)." }, yourNameCalled: { "Lei si chiama \($0), e la chiamano \($1)." },
        people: { "Le persone che le vogliono bene sono \($0)." }, and: "e",
        calendar: { "Oggi nel suo calendario: \($0)." }, calendarItem: { "alle \($0), \($1)" },
        todo: { "Da fare oggi: \($0)." }, todoItem: { "\($0), alle \($1)" },
        allDone: "Ha fatto tutto quello che c'era in lista oggi. Ottimo lavoro.",
        nowStep: { "Ora è il momento di: \($0)." }, afterStep: { "Poi, alle \($0): \($1)." }, nextStep: { "Il prossimo passo, alle \($0): \($1)." },
        medicine: { "È ora della sua medicina: \($0). Tocchi il pulsante quando l'ha presa." },
        home: { "La sua casa è in \($0)." }, help: { "Se ha bisogno di aiuto, tocchi il grande pulsante di aiuto e chiamerò \($0)." },
        remindStep: { "è il momento di: \($0)." }, remindMedicine: { "è ora della sua medicina: \($0)." }, remindTask: { "un promemoria: \($0)." },
        lowerSteps: false)

    /// The clock as said in this language: "9:41" / "9 o'clock" in English, the 24-hour "21:30" elsewhere.
    func clock(_ t: ClockTime) -> String {
        code == "en" ? t.spoken : String(format: "%d:%02d", t.hour, t.minute)
    }

    /// A step's title as it sits mid-sentence.
    func step(_ title: String) -> String { lowerSteps ? title.lowercasedFirst : title }

    /// "Sarah, your daughter; David, your husband; and Ellie" with this language's "and".
    func list(_ parts: [String]) -> String {
        switch parts.count {
        case 0: return ""
        case 1: return parts[0]
        default: return parts.dropLast().joined(separator: "; ") + "; \(and) " + parts.last!
        }
    }
}

/// The guide, written on the device from a CareProfile.
public enum CareGuide {
    // MARK: Dates and times

    static func formatter(_ format: String, _ calendar: Calendar) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_GB")
        f.calendar = calendar; f.timeZone = calendar.timeZone
        f.dateFormat = format
        return f
    }

    /// "2026-12-22", the key tasks are ticked under.
    public static func dayKey(_ date: Date, calendar: Calendar = .current) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.calendar = Calendar(identifier: .gregorian); f.timeZone = calendar.timeZone
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    /// "1st", "2nd", "3rd", "4th", "11th", "22nd".
    public static func ordinal(_ n: Int) -> String {
        let tens = n % 100
        if (11...13).contains(tens) { return "\(n)th" }
        switch n % 10 {
        case 1: return "\(n)st"
        case 2: return "\(n)nd"
        case 3: return "\(n)rd"
        default: return "\(n)th"
        }
    }

    /// Morning before 12, afternoon before 17, evening before 22, otherwise night.
    public static func partOfDay(_ date: Date, calendar: Calendar = .current) -> String {
        let h = calendar.component(.hour, from: date)
        switch h {
        case 5..<12: return "morning"
        case 12..<17: return "afternoon"
        case 17..<22: return "evening"
        default: return "night"
        }
    }

    /// "Good morning, Maggie." At night: "Hello, Maggie." (no one is wished a good night on waking).
    public static func greeting(_ profile: CareProfile, now: Date, calendar: Calendar = .current, language: String = "en") -> String {
        let w = GuideWords.forLanguage(language)
        let name = profile.callName
        let opener: String
        switch partOfDay(now, calendar: calendar) {
        case "morning": opener = w.morning
        case "afternoon": opener = w.afternoon
        case "evening": opener = w.evening
        default: opener = w.night
        }
        return name.isEmpty ? "\(opener)." : "\(opener), \(name)."
    }

    /// "Tuesday the 22nd of December, 2026"; in another language the system's full date in that language
    /// ("martes, 22 de diciembre de 2026").
    public static func longDate(_ date: Date, calendar: Calendar = .current, language: String) -> String {
        let w = GuideWords.forLanguage(language)
        guard w.code != "en" else { return longDate(date, calendar: calendar) }
        let f = DateFormatter()
        f.locale = Locale(identifier: language.replacingOccurrences(of: "_", with: "-"))
        f.calendar = calendar; f.timeZone = calendar.timeZone
        f.dateStyle = .full
        f.timeStyle = .none
        return f.string(from: date)
    }

    /// "Tuesday the 22nd of December, 2026"
    public static func longDate(_ date: Date, calendar: Calendar = .current) -> String {
        let day = calendar.component(.day, from: date)
        let weekday = formatter("EEEE", calendar).string(from: date)
        let month = formatter("MMMM", calendar).string(from: date)
        let year = calendar.component(.year, from: date)
        return "\(weekday) the \(ordinal(day)) of \(month), \(year)"
    }

    /// "Today is Tuesday the 22nd of December, 2026. It is 10:40 in the evening."
    public static func dateAndTime(_ now: Date, calendar: Calendar = .current, language: String = "en") -> String {
        let w = GuideWords.forLanguage(language)
        let t = ClockTime.of(now, calendar: calendar)
        let part = partOfDay(now, calendar: calendar)
        let clock: String
        if w.code == "en" {
            clock = t.minute == 0 ? (t.hour % 12 == 0 ? "12 o'clock" : "\(t.hour % 12) o'clock") : String(format: "%d:%02d", t.hour % 12 == 0 ? 12 : t.hour % 12, t.minute)
        } else {
            clock = w.clock(t)
        }
        return w.dateTime(longDate(now, calendar: calendar, language: language), clock, w.partNames[part] ?? "")
    }

    // MARK: Routine, tasks, medicines

    /// The routine in time order, with what is happening now (the last step that has started, within
    /// three hours) and what is next.
    public static func routinePosition(_ profile: CareProfile, now: Date, calendar: Calendar = .current) -> (now: RoutineStep?, next: RoutineStep?) {
        let steps = profile.routine.sorted { $0.time < $1.time }
        let minute = ClockTime.of(now, calendar: calendar).minutes
        let started = steps.last { $0.time.minutes <= minute && minute - $0.time.minutes < 180 }
        let next = steps.first { $0.time.minutes > minute }
        return (started, next)
    }

    /// Today's tasks: daily ones and the one-off tasks for today, in time order (untimed last).
    public static func tasks(_ profile: CareProfile, on day: Date, calendar: Calendar = .current) -> [GuideTask] {
        let key = dayKey(day, calendar: calendar)
        return profile.tasks
            .filter { $0.daily || $0.date == key }
            .sorted { a, b in
                switch (a.time, b.time) {
                case let (x?, y?): return x < y
                case (.some, nil): return true
                case (nil, .some): return false
                case (nil, nil): return a.title < b.title
                }
            }
    }

    public static func isDone(_ task: GuideTask, on day: Date, calendar: Calendar = .current) -> Bool {
        task.doneOn.contains(dayKey(day, calendar: calendar))
    }

    /// The profile with a task ticked (or unticked) for `day`. Ticks older than 30 days are dropped.
    public static func setDone(_ profile: CareProfile, task id: UUID, done: Bool, on day: Date, calendar: Calendar = .current) -> CareProfile {
        var p = profile
        let key = dayKey(day, calendar: calendar)
        let oldest = dayKey(calendar.date(byAdding: .day, value: -30, to: day) ?? day, calendar: calendar)
        for i in p.tasks.indices where p.tasks[i].id == id {
            var days = Set(p.tasks[i].doneOn.filter { $0 >= oldest })
            if done { days.insert(key) } else { days.remove(key) }
            p.tasks[i].doneOn = days.sorted()
        }
        return p
    }

    /// A tap on "I've taken it" counts for the dose time it is nearest to, from 90 minutes before that
    /// time onwards, on the same day.
    public static let earlyWindowMinutes = 90

    /// Every dose of every medicine today, and whether it was taken, is due, or is later.
    public static func doses(_ profile: CareProfile, now: Date, calendar: Calendar = .current) -> [DoseToday] {
        var out: [DoseToday] = []
        let minuteNow = ClockTime.of(now, calendar: calendar).minutes
        for med in profile.medicines {
            let times = med.times.sorted()
            let today = med.takenAt.filter { calendar.isDate($0, inSameDayAs: now) && $0 <= now }.sorted()
            var used = Set<Date>()
            for (i, t) in times.enumerated() {
                let from = t.minutes - earlyWindowMinutes
                let until = i + 1 < times.count ? times[i + 1].minutes - earlyWindowMinutes : 24 * 60
                let tap = today.first { candidate in
                    let m = ClockTime.of(candidate, calendar: calendar).minutes
                    return m >= from && m < until && !used.contains(candidate)
                }
                if let tap {
                    used.insert(tap)
                    out.append(DoseToday(medicine: med, time: t, state: .taken(tap)))
                } else {
                    out.append(DoseToday(medicine: med, time: t, state: t.minutes <= minuteNow ? .due : .later))
                }
            }
        }
        return out.sorted { $0.time < $1.time }
    }

    /// The profile with "I've taken it" recorded for a medicine now. Records older than 14 days go.
    public static func markTaken(_ profile: CareProfile, medicine id: UUID, at now: Date, calendar: Calendar = .current) -> CareProfile {
        var p = profile
        let oldest = calendar.date(byAdding: .day, value: -14, to: now) ?? now
        for i in p.medicines.indices where p.medicines[i].id == id {
            p.medicines[i].takenAt = (p.medicines[i].takenAt.filter { $0 >= oldest } + [now]).sorted()
        }
        return p
    }

    // MARK: The guide, as words

    /// "Sarah, your daughter; David, your husband; and Ellie, your granddaughter"
    public static func peopleList(_ people: [LovedOne]) -> String {
        let parts = people.map { $0.relation.isEmpty ? $0.name : "\($0.name), \($0.relation)" }
        switch parts.count {
        case 0: return ""
        case 1: return parts[0]
        default: return parts.dropLast().joined(separator: "; ") + "; and " + parts.last!
        }
    }

    static func sentence(_ s: String) -> String {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let last = t.last else { return t }
        return ".!?".contains(last) ? t : t + "."
    }

    /// The guide as paragraphs, in the order Olo says them: the greeting and who Olo is, the date and
    /// time, who the person is, the people who love them, today's calendar and tasks, the routine, the
    /// medicines due, and where home is. Every paragraph is short, so it can be read one at a time.
    public static func guide(_ profile: CareProfile, now: Date, events: [PlanEvent] = [], calendar: Calendar = .current, language: String = "en") -> [String] {
        let w = GuideWords.forLanguage(language)
        var out: [String] = []
        out.append("\(greeting(profile, now: now, calendar: calendar, language: language)) \(w.intro)")
        out.append(dateAndTime(now, calendar: calendar, language: language))

        var me: [String] = []
        if !profile.fullName.trimmingCharacters(in: .whitespaces).isEmpty {
            let full = profile.fullName.trimmingCharacters(in: .whitespaces)
            let call = profile.callName
            let firstName = full.split(separator: " ").first.map(String.init) ?? ""
            me.append(call.isEmpty || call == firstName ? w.yourName(full) : w.yourNameCalled(full, call))
        }
        me += profile.aboutMe.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.map(sentence)
        if !me.isEmpty { out.append(me.joined(separator: " ")) }

        if !profile.lovedOnes.isEmpty {
            out.append(w.people(w.list(profile.lovedOnes.map { $0.relation.isEmpty ? $0.name : "\($0.name), \($0.relation)" })))
        }

        let today = DayPlan.agenda(events, on: now, calendar: calendar).filter { $0.allDay || $0.end > now }
        if !today.isEmpty {
            let items = today.prefix(4).map { e in e.allDay ? e.title : w.calendarItem(w.clock(ClockTime.of(e.start, calendar: calendar)), e.title) }
            out.append(w.calendar(items.joined(separator: "; ")))
        }

        let open = tasks(profile, on: now, calendar: calendar).filter { !isDone($0, on: now, calendar: calendar) }
        if !open.isEmpty {
            let items = open.prefix(5).map { t in t.time.map { w.todoItem(t.title, w.clock($0)) } ?? t.title }
            out.append(w.todo(items.joined(separator: "; ")))
        } else if !profile.tasks.isEmpty {
            out.append(w.allDone)
        }

        let pos = routinePosition(profile, now: now, calendar: calendar)
        if let current = pos.now {
            var s = w.nowStep(w.step(current.title))
            if let d = current.detail, !d.isEmpty { s += " " + sentence(d) }
            if let next = pos.next { s += " " + w.afterStep(w.clock(next.time), w.step(next.title)) }
            out.append(s)
        } else if let next = pos.next {
            out.append(w.nextStep(w.clock(next.time), w.step(next.title)))
        }

        let due = doses(profile, now: now, calendar: calendar).filter { $0.state == .due }
        if !due.isEmpty {
            let items = due.map { d in [d.medicine.name, d.medicine.dose].compactMap { $0 }.joined(separator: ", ") }
            out.append(w.medicine(items.joined(separator: "; ")))
        }

        if let home = profile.homeAddress, !home.isEmpty { out.append(w.home(home)) }
        if let name = profile.helpName, !name.isEmpty { out.append(w.help(name)) }
        return out
    }

    // MARK: Questions the guide answers on the device

    static func normal(_ s: String) -> String {
        s.lowercased()
            .replacingOccurrences(of: "\u{2019}", with: "'")
            .replacingOccurrences(of: #"[^a-z0-9' ]"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }

    static func has(_ q: String, _ phrases: [String]) -> Bool {
        let padded = " \(q) "
        return phrases.contains { padded.contains(" \($0) ") }
    }

    /// An answer to a question about the person's own life and day, from the profile, on the device;
    /// nil when the question is about something else (it then goes to Olo as usual).
    public static func answer(_ question: String, profile: CareProfile, now: Date, events: [PlanEvent] = [], calendar: Calendar = .current) -> String? {
        let q = normal(question)
        guard !q.isEmpty else { return nil }

        // A loved one by name: "who is sarah", "where is david", "call ellie".
        for person in profile.lovedOnes {
            let name = normal(person.name)
            guard !name.isEmpty, has(q, [name]) else { continue }
            var s = person.relation.isEmpty ? "\(person.name) is someone who loves you." : "\(person.name) is \(person.relation)."
            if let note = person.note, !note.isEmpty { s += " " + sentence(note) }
            if person.phone?.isEmpty == false { s += " Tap their picture to call them." }
            return s
        }
        // A relation: "who is my daughter", "my husband".
        for person in profile.lovedOnes {
            let rel = normal(person.relation).replacingOccurrences(of: "your ", with: "")
            guard !rel.isEmpty, has(q, ["my \(rel)"]) else { continue }
            var s = "Your \(rel) is \(person.name)."
            if let note = person.note, !note.isEmpty { s += " " + sentence(note) }
            return s
        }

        if has(q, ["what day", "what's the date", "what is the date", "which day", "what date", "today's date", "what year", "what month"]) {
            return "Today is \(longDate(now, calendar: calendar))."
        }
        if has(q, ["what time", "what's the time", "the time"]) {
            return dateAndTime(now, calendar: calendar)
        }
        if has(q, ["my name", "who am i", "what am i called"]) {
            guard profile.isSetUp else { return nil }
            let full = profile.fullName.isEmpty ? profile.callName : profile.fullName
            var s = "Your name is \(full)."
            if let first = profile.aboutMe.first { s += " " + sentence(first) }
            return s
        }
        if has(q, ["family", "loved ones", "my people", "who loves me", "my children", "my kids", "who are my"]) {
            guard !profile.lovedOnes.isEmpty else { return nil }
            return "The people who love you are \(peopleList(profile.lovedOnes))."
        }
        if has(q, ["medicine", "medicines", "medication", "tablet", "tablets", "pill", "pills"]) {
            let ds = doses(profile, now: now, calendar: calendar)
            guard !ds.isEmpty else { return nil }
            var lines: [String] = []
            for d in ds {
                switch d.state {
                case .taken(let at):
                    lines.append("You took your \(d.medicine.name.lowercasedFirst) at \(ClockTime.of(at, calendar: calendar).spoken).")
                case .due:
                    lines.append("You have not taken your \(d.medicine.name.lowercasedFirst) yet. It was for \(d.time.spoken).")
                case .later:
                    lines.append("Your \(d.medicine.name.lowercasedFirst) is later, at \(d.time.spoken).")
                }
            }
            return lines.joined(separator: " ")
        }
        if has(q, ["what's next", "what is next", "what do i do", "what should i do", "what now", "routine", "what am i doing", "what's happening", "what happens next"]) {
            let pos = routinePosition(profile, now: now, calendar: calendar)
            let open = tasks(profile, on: now, calendar: calendar).filter { !isDone($0, on: now, calendar: calendar) }
            var parts: [String] = []
            if let c = pos.now { parts.append("Now it is time for \(c.title.lowercasedFirst).") }
            if let n = pos.next { parts.append("Next, at \(n.time.spoken), \(n.title.lowercasedFirst).") }
            if let t = open.first { parts.append("Still to do today: \(t.title.lowercasedFirst).") }
            return parts.isEmpty ? nil : parts.joined(separator: " ")
        }
        if has(q, ["where do i live", "my address", "where's home", "where is home", "my home", "go home", "take me home"]) {
            guard let home = profile.homeAddress, !home.isEmpty else { return nil }
            return "Your home is \(home). Tap \"Take me home\" and I will show you the way."
        }
        if has(q, ["help", "i'm lost", "i am lost", "scared", "frightened", "confused", "emergency"]) {
            guard let name = profile.helpName, !name.isEmpty else { return nil }
            return "You are safe. I can call \(name) for you now: tap the big help button."
        }
        return nil
    }

    // MARK: Reminders

    /// A reminder Olo schedules every day: an id stable across saves, the time and the words.
    public struct DailyReminder: Equatable, Sendable {
        public var id: String
        public var time: ClockTime
        public var title: String
        public var body: String

        public init(id: String, time: ClockTime, title: String, body: String) {
            self.id = id; self.time = time; self.title = title; self.body = body
        }
    }

    /// The daily notifications the profile asks for: each routine step marked to remind, each dose time,
    /// and each timed daily task. The words are short and kind, with the name.
    public static func reminders(_ profile: CareProfile, language: String = "en") -> [DailyReminder] {
        let w = GuideWords.forLanguage(language)
        let name = profile.callName
        let hello = name.isEmpty ? "" : "\(name), "
        // Without a name the sentence starts the notification: its first letter is a capital.
        func open(_ s: String) -> String { hello.isEmpty ? s.prefix(1).uppercased() + s.dropFirst() : hello + s }
        var out: [DailyReminder] = []
        for step in profile.routine where step.remind {
            let body = [open(w.remindStep(w.step(step.title))), step.detail.map(sentence)].compactMap { $0 }.joined(separator: " ")
            out.append(DailyReminder(id: "olo.guide.routine.\(step.id.uuidString)", time: step.time, title: step.title, body: body))
        }
        for med in profile.medicines {
            for t in med.times {
                let what = [med.name, med.dose].compactMap { $0 }.joined(separator: ", ")
                var body = open(w.remindMedicine(what))
                if let note = med.note, !note.isEmpty { body += " " + sentence(note) }
                out.append(DailyReminder(id: "olo.guide.medicine.\(med.id.uuidString).\(t.shown)", time: t, title: "Medicine: \(med.name)", body: body))
            }
        }
        for task in profile.tasks where task.daily {
            guard let t = task.time else { continue }
            out.append(DailyReminder(id: "olo.guide.task.\(task.id.uuidString)", time: t, title: task.title, body: open(w.remindTask(w.step(task.title)))))
        }
        return out.sorted { $0.time < $1.time }
    }
}

extension String {
    /// "Breakfast" -> "breakfast", but "David's walk" and "TV" stay as they are.
    var lowercasedFirst: String {
        guard let first = first, first.isUppercase else { return self }
        let words = split(separator: " ")
        // A name or an acronym keeps its capital: the first word is all capitals, or a name the carer wrote.
        if let w = words.first, w.count > 1, w.allSatisfy({ $0.isUppercase }) { return self }
        if let w = words.first, w.hasSuffix("'s") { return self }
        return first.lowercased() + dropFirst()
    }
}

// MARK: - Feeling braille dots under a finger

/// The shape of a braille cell under a finger, for the braille pad's haptics: where the six dots sit in
/// a cell drawn `width` by `height`, and how a dot feels at a point. A real braille dot is a small dome
/// about 1.5 mm across; the finger feels its rim first, crisp, then a rounder top. Here the feel at a
/// point is an intensity (how strong) and a sharpness (how crisp) from 0 to 1, so the apps can drive a
/// continuous haptic (Core Haptics on the iPhone) that rises over each raised dot and falls to nothing
/// between them, rather than one tap per dot.
public enum BrailleTouch {
    /// The dot's diameter, as the pad draws it: the largest that fits two across and three down.
    public static func dotSize(width: Double, height: Double) -> Double { min(width / 2.6, height / 3.8) }
    /// Gaps between dots, as fractions of the dot's diameter.
    public static let columnGap = 0.45
    public static let rowGap = 0.35

    /// The centre of dot 1 to 6 in a cell whose top left is (0, 0).
    public static func centre(of dot: Int, width: Double, height: Double) -> (x: Double, y: Double) {
        let d = dotSize(width: width, height: height)
        let col = dot <= 3 ? -1.0 : 1.0
        let row = Double((dot - 1) % 3) - 1.0
        return (width / 2 + col * (d / 2 + d * columnGap / 2), height / 2 + row * (d + d * rowGap))
    }

    public struct Feel: Equatable, Sendable {
        /// 0 between dots, rising to 1 at the top of a raised dot.
        public var intensity: Double
        /// High at a dot's rim, lower over its rounded top.
        public var sharpness: Double
        /// The dot under the finger, raised or not (nil between dots).
        public var dot: Int?
        public static let nothing = Feel(intensity: 0, sharpness: 0, dot: nil)
    }

    /// The rim is felt a little beyond the drawn dot, as a finger feels a dome's edge before its top.
    public static let rimReach = 1.25

    /// How the point (x, y) inside the cell feels.
    public static func feel(x: Double, y: Double, width: Double, height: Double, cell: Braille.Cell) -> Feel {
        let r = dotSize(width: width, height: height) / 2
        guard r > 0 else { return .nothing }
        var best: (dot: Int, dist: Double)? = nil
        for dot in 1...6 {
            let c = centre(of: dot, width: width, height: height)
            let dist = ((x - c.x) * (x - c.x) + (y - c.y) * (y - c.y)).squareRoot() / r
            if best == nil || dist < best!.dist { best = (dot, dist) }
        }
        guard let nearest = best, nearest.dist <= rimReach else { return .nothing }
        let dot = nearest.dot, dist = nearest.dist
        guard cell.has(dot) else { return Feel(intensity: 0, sharpness: 0, dot: dot) }
        if dist <= 1 {
            // The dome: full at the top, falling off towards the rim like a sphere's height.
            let height = (1 - dist * dist).squareRoot()
            return Feel(intensity: 0.45 + 0.55 * height, sharpness: 0.35 + 0.55 * (1 - height), dot: dot)
        }
        // Just outside the dome: the rim, faint and crisp.
        let edge = 1 - (dist - 1) / (rimReach - 1)
        return Feel(intensity: 0.25 * edge, sharpness: 1.0, dot: dot)
    }
}

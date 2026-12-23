import AppKit
import AVFoundation
import EventKit
import LocalAuthentication
import OloKit
import SwiftUI
import UniformTypeIdentifiers
import UserNotifications

// MARK: - Screenshot mode

/// `-OloScreenshot myday|braille|speak` (Debug builds only): opens that panel with the example profile, the
/// terms accepted and no Touch ID, so the screenshot workflow can take the App Store pictures. Nothing is saved.
enum MacScreenshotMode {
    static var screen: String? {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-OloScreenshot"), i + 1 < args.count { return args[i + 1] }
        #endif
        return nil
    }
    static var on: Bool { screen != nil }
    /// The pictures show 09:41 today, whatever the runner's clock says.
    static var now: Date? { on ? Calendar.current.date(bySettingHour: 9, minute: 41, second: 0, of: Date()) : nil }

    @MainActor static func apply(to model: AppModel) {
        guard let screen else { return }
        model.showTerms = false
        model.showBrainChoice = false
        switch screen {
        case "braille": model.panel = .braille
        case "speak": model.panel = .speakForMe
        default: model.panel = .myDay
        }
    }
}

// MARK: - The profile, kept on this Mac

/// The day guide (OloKit CareGuide) on the Mac: the same profile and wording as the iPhone, kept in Olo's
/// own folder in Application Support. Nothing is sent to Helius Network.
@MainActor
final class MacCareStore: ObservableObject {
    static let shared = MacCareStore()
    @Published private(set) var profile: CareProfile
    /// Touch ID passed for this visit; cleared when Olo is hidden or another app comes to the front.
    @Published var unlocked = false

    static var folder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Olo", isDirectory: true).appendingPathComponent("Guide", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }
    private static var file: URL { folder.appendingPathComponent("profile.json") }
    static var photos: URL {
        let p = folder.appendingPathComponent("photos", isDirectory: true)
        try? FileManager.default.createDirectory(at: p, withIntermediateDirectories: true)
        return p
    }

    private init() {
        if MacScreenshotMode.on {
            profile = CareProfile.example()
            unlocked = true
        } else if let data = try? Data(contentsOf: Self.file), let p = CareProfile.decoded(data) {
            profile = p
        } else {
            profile = CareProfile()
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in if !MacScreenshotMode.on { MacCareStore.shared.unlocked = false } }
        }
    }

    func save(_ p: CareProfile) {
        profile = p
        guard !MacScreenshotMode.on else { return }
        if PersonName.stored() == nil, p.isSetUp { UserDefaults.standard.set(p.callName, forKey: PersonName.key) }
        if let data = p.encoded() { try? data.write(to: Self.file, options: .atomic) }
        Task { await scheduleReminders() }
    }

    /// Writes without rescheduling the reminders, for the day's counts and "played" marks.
    func saveQuietly(_ p: CareProfile) {
        profile = p
        guard !MacScreenshotMode.on, let data = p.encoded() else { return }
        try? data.write(to: Self.file, options: .atomic)
    }

    func erase() {
        profile = CareProfile()
        try? FileManager.default.removeItem(at: Self.folder)
        Task { await scheduleReminders() }
    }

    func tick(_ task: GuideTask, done: Bool) { save(CareGuide.setDone(profile, task: task.id, done: done, on: Date())) }
    func taken(_ medicine: GuideMedicine) { save(CareGuide.markTaken(profile, medicine: medicine.id, at: Date())) }

    func image(for person: LovedOne) -> NSImage? {
        guard let name = person.photo, !MacScreenshotMode.on else { return nil }
        return NSImage(contentsOf: Self.photos.appendingPathComponent(name))
    }

    /// Copies a chosen picture into Olo's folder, smaller, and returns its file name.
    func storePhoto(from url: URL) -> String? {
        guard let image = NSImage(contentsOf: url), let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) else { return nil }
        let side = 600.0
        let scale = min(1, side / max(Double(rep.pixelsWide), Double(rep.pixelsHigh)))
        let size = NSSize(width: Double(rep.pixelsWide) * scale, height: Double(rep.pixelsHigh) * scale)
        let small = NSImage(size: size)
        small.lockFocus()
        image.draw(in: NSRect(origin: .zero, size: size))
        small.unlockFocus()
        guard let t = small.tiffRepresentation, let r = NSBitmapImageRep(data: t),
              let jpeg = r.representation(using: .jpeg, properties: [.compressionFactor: 0.8]) else { return nil }
        let name = UUID().uuidString + ".jpg"
        try? jpeg.write(to: Self.photos.appendingPathComponent(name), options: .atomic)
        return name
    }

    func scheduleReminders() async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix("olo.guide.") }
        center.removePendingNotificationRequests(withIdentifiers: pending)
        let reminders = CareGuide.reminders(profile, language: OloLanguage.current()) + CareGuide.voiceReminders(profile)
        guard !reminders.isEmpty else { return }
        guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return }
        for r in reminders.prefix(40) {
            let content = UNMutableNotificationContent()
            content.title = r.title
            content.body = r.body
            content.sound = .default
            var when = DateComponents()
            when.hour = r.time.hour; when.minute = r.time.minute
            try? await center.add(UNNotificationRequest(identifier: r.id, content: content, trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: true)))
        }
    }

    /// Today's events from the calendars on this Mac, when Olo may read them.
    static func todayEvents() -> [PlanEvent] {
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else { return [] }
        let store = EKEventStore()
        let start = Calendar.current.startOfDay(for: Date())
        guard let end = Calendar.current.date(byAdding: .day, value: 1, to: start) else { return [] }
        return store.events(matching: store.predicateForEvents(withStart: start, end: end, calendars: nil)).map {
            PlanEvent(title: $0.title ?? "Busy", start: $0.startDate, end: $0.endDate, allDay: $0.isAllDay, location: $0.location)
        }
    }
}

/// Touch ID, or the Mac's password when Touch ID is not there.
enum MacGuideLock {
    static func check(_ reason: String) async -> Bool {
        if MacScreenshotMode.on { return true }
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else { return true }
        return (try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) ?? false
    }

    static var name: String {
        let context = LAContext()
        _ = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        return context.biometryType == .touchID ? "Touch ID" : "your Mac's password"
    }
}

// MARK: - My Day

struct MyDayView: View {
    @Environment(AppModel.self) private var model
    @ObservedObject private var guide = MacCareStore.shared
    @State private var editing = false
    @State private var reply: String?
    @State private var question = ""
    @State private var events: [PlanEvent] = []
    @State private var readOnce = false
    @State private var checkingMedicine = MacScreenshotMode.screen == "medicine"
    @State private var checkingScam = MacScreenshotMode.screen == "scam"
    @State private var readingStory = MacScreenshotMode.screen == "story"
    @ObservedObject private var family = MacFamilyAudio.shared
    /// The guide is read aloud as one "turn" of Olo's voice, so the button can stop it.
    private static let turn = UUID()

    private var profile: CareProfile { guide.profile }

    var body: some View {
        Group {
            if !profile.isSetUp {
                welcome
            } else if profile.lockGuide && !guide.unlocked {
                locked
            } else {
                TimelineView(.periodic(from: .now, by: 30)) { context in content(now: MacScreenshotMode.now ?? context.date) }
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { Task { if await MacGuideLock.check("change the day guide") { editing = true } } } label: {
                    Label("For Carers", systemImage: "person.badge.key")
                }
                .help("Asks for \(MacGuideLock.name), then lets a carer change the guide")
            }
        }
        .sheet(isPresented: $editing) { MacCareEditor() }
        .sheet(isPresented: $checkingMedicine) { MacMedicineCheck() }
        .sheet(isPresented: $checkingScam) { MacScamCheck() }
        .sheet(isPresented: $readingStory) { MacLifeStory() }
        .task { events = MacCareStore.todayEvents() }
    }

    private var welcome: some View {
        VStack(spacing: 18) {
            OloCharacter(size: 150)
            Text("A day guide for someone you care for").font(.largeTitle.weight(.semibold))
            Text("For a person living with dementia or memory loss. Olo greets them by name, tells them the day and the time, who they are and who loves them, what they have to do today, their routine and medicines, the way home, and calls for help with one click, all read aloud in Olo's voice.")
                .multilineTextAlignment(.center).foregroundStyle(.secondary).frame(maxWidth: 620)
            Text("A carer sets it up. Changing it always asks for \(MacGuideLock.name). Everything stays on this Mac.")
                .font(.callout).foregroundStyle(.secondary)
            Button { Task { if await MacGuideLock.check("set up the day guide") { editing = true } } } label: {
                Label("Set It Up", systemImage: "heart.text.square").font(.title3).padding(.horizontal, 12).padding(.vertical, 4)
            }
            .buttonStyle(.borderedProminent).controlSize(.large)
        }
        .padding(40).frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var locked: some View {
        VStack(spacing: 22) {
            OloCharacter(size: 170)
            Text("Hello\(profile.callName.isEmpty ? "" : ", \(profile.callName)").").font(.system(size: 46, weight: .bold, design: .rounded))
            Button { Task { if await MacGuideLock.check("open your day with Olo") { guide.unlocked = true } } } label: {
                Label("Open My Day", systemImage: "touchid").font(.title2).padding(.horizontal, 16).padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent).controlSize(.large)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func content(now: Date) -> some View {
        let paragraphs = CareGuide.guide(profile, now: now, events: events, language: OloLanguage.current())
        let calm = CalmMode.isCalm(profile, now: now)
        return ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(alignment: .center, spacing: 22) {
                    OloCharacter(size: 120)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(CareGuide.greeting(profile, now: now, language: OloLanguage.current())).font(.system(size: 44, weight: .bold, design: .rounded))
                        Text("I am here to guide you through your day.").font(.title2).foregroundStyle(.secondary)
                        Text(CareGuide.longDate(now, language: OloLanguage.current())).font(.title.weight(.semibold))
                        Text(now, format: .dateTime.hour().minute()).font(.system(size: 52, weight: .semibold, design: .rounded)).monospacedDigit()
                    }
                    Spacer()
                    VStack(spacing: 10) {
                        Button {
                            model.voice.toggle(turn: Self.turn, text: paragraphs.joined(separator: " "), api: model.api)
                        } label: {
                            Label(model.voice.speakingTurn == Self.turn ? "Stop Reading" : "Read My Day to Me",
                                  systemImage: model.voice.speakingTurn == Self.turn ? "stop.circle.fill" : "speaker.wave.3.fill")
                                .font(.title3).frame(width: 230, height: 40)
                        }
                        .buttonStyle(.borderedProminent)
                        if let phone = profile.helpPhone, let url = URL(string: "tel:" + phone.filter { $0.isNumber || $0 == "+" }) {
                            Button { guide.log(.help); NSWorkspace.shared.open(url) } label: {
                                Label(profile.helpName.map { "Help: Call \($0)" } ?? "Help", systemImage: "phone.fill").font(.title3).frame(width: 230, height: 40)
                            }
                            .buttonStyle(.borderedProminent).tint(.red)
                        }
                        if let home = profile.homeAddress, !home.isEmpty,
                           let q = home.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
                           let url = URL(string: "http://maps.apple.com/?daddr=\(q)&dirflg=w") {
                            Button { guide.log(.home); NSWorkspace.shared.open(url) } label: {
                                Label("Take Me Home", systemImage: "house.fill").font(.title3).frame(width: 230, height: 40)
                            }
                            .buttonStyle(.borderedProminent).tint(.green)
                        }
                    }
                }

                if calm {
                    card { Label("It's evening now. Take your time, there's no rush.", systemImage: "moon.stars.fill").font(.title2) }
                }
                HStack(spacing: 12) {
                    if !profile.medicines.isEmpty && !calm { toolButton("Check My Medicine", icon: "pills.fill", tint: .orange) { checkingMedicine = true } }
                    if !calm { toolButton("Is It a Scam?", icon: "exclamationmark.shield.fill", tint: .purple) { checkingScam = true } }
                    if !profile.stories.isEmpty { toolButton("My Life Story", icon: "book.fill", tint: .teal) { readingStory = true } }
                    if profile.shareSummary && ClockTime.of(now).minutes >= 20 * 60 {
                        toolButton("Send Today's Summary", icon: "paperplane.fill", tint: .blue) { MacSummary.send(profile) }
                    }
                }
                if profile.voiceNotes.contains(where: { $0.file != nil }) { familyCard }

                askBox

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 16, alignment: .top), GridItem(.flexible(), spacing: 16, alignment: .top)], spacing: 16) {
                    if !profile.lovedOnes.isEmpty { peopleCard }
                    if !calm { todayCard(now: now) }
                    if !profile.routine.isEmpty { routineCard(now: now) }
                    if !profile.medicines.isEmpty { medicinesCard(now: now) }
                    if !profile.aboutMe.isEmpty { aboutCard }
                }
            }
            .padding(28)
        }
        .background(calm ? Color(red: 0.97, green: 0.94, blue: 0.89).opacity(0.5) : Color.clear)
        .task(id: guide.unlocked) {
            guard profile.readAloudOnOpen, !readOnce, !MacScreenshotMode.on else { return }
            readOnce = true
            model.voice.toggle(turn: Self.turn, text: paragraphs.joined(separator: " "), api: model.api)
        }
        .task(id: ClockTime.of(now).minutes / 10) {
            // A family message whose time has come plays once, after the day has been read aloud.
            guard (try? await Task.sleep(for: .seconds(2))) != nil else { return }
            while model.voice.speakingTurn != nil { guard (try? await Task.sleep(for: .seconds(1))) != nil else { return } }
            guard !MacScreenshotMode.on, family.playing == nil, let note = CareGuide.voiceNoteDue(profile, now: Date()), let url = guide.voiceURL(note) else { return }
            guide.played(note)
            family.play(note, from: url)
        }
    }

    private func toolButton(_ title: String, icon: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon).font(.title3.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 48)
        }
        .buttonStyle(.borderedProminent).tint(tint).controlSize(.large)
    }

    private var familyCard: some View {
        card {
            VStack(alignment: .leading, spacing: 10) {
                Label("Messages from Your Family", systemImage: "waveform.circle.fill").font(.title2.weight(.bold))
                ForEach(profile.voiceNotes.filter { $0.file != nil }) { note in
                    let on = family.playing == note.id
                    Button {
                        if on { family.stop() } else if let url = guide.voiceURL(note) { model.voice.stop(); family.play(note, from: url); guide.played(note) }
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: on ? "stop.circle.fill" : "play.circle.fill").font(.system(size: 36)).foregroundStyle(.blue)
                            Text(note.fromName).font(.title2.weight(.semibold))
                            Text(note.title).font(.title3).foregroundStyle(.secondary)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var askBox: some View {
        card {
            VStack(alignment: .leading, spacing: 10) {
                Text("Ask me").font(.title2.weight(.bold))
                HStack {
                    ForEach(["What day is it?", "Who are my family?", "What do I do now?", "Did I take my tablets?", "Where do I live?"], id: \.self) { q in
                        Button(q) { answer(q) }.controlSize(.large)
                    }
                }
                HStack {
                    TextField("Ask Olo anything", text: $question).textFieldStyle(.roundedBorder).font(.title3).onSubmit { answer(question) }
                    Button("Ask") { answer(question) }.controlSize(.large).disabled(question.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                if let reply { Text(reply).font(.title2).fixedSize(horizontal: false, vertical: true) }
            }
        }
    }

    private func answer(_ q: String) {
        let text = q.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        question = ""
        guide.log(.question(text))
        if let local = CareGuide.answer(text, profile: profile, now: Date(), events: events) {
            reply = local
            model.voice.toggle(turn: UUID(), text: local, api: model.api)
        } else {
            reply = nil
            model.panel = nil
            model.ask(text, in: model.newConversation())
        }
    }

    private var aboutCard: some View {
        card {
            VStack(alignment: .leading, spacing: 8) {
                Label("About You", systemImage: "person.fill").font(.title2.weight(.bold))
                if !profile.fullName.isEmpty { Text("Your name is \(profile.fullName).").font(.title3.weight(.semibold)) }
                ForEach(profile.aboutMe, id: \.self) { Text($0).font(.title3) }
            }
        }
    }

    private var peopleCard: some View {
        card {
            VStack(alignment: .leading, spacing: 12) {
                Label("The People Who Love You", systemImage: "heart.fill").font(.title2.weight(.bold))
                ForEach(profile.lovedOnes) { person in
                    HStack(spacing: 14) {
                        Group {
                            if let img = guide.image(for: person) { Image(nsImage: img).resizable().scaledToFill() }
                            else { ZStack { Circle().fill(Color(red: 0.56, green: 0.82, blue: 1.0).opacity(0.4)); Text(String(person.name.prefix(1))).font(.system(size: 28, weight: .bold, design: .rounded)) } }
                        }
                        .frame(width: 64, height: 64).clipShape(Circle())
                        VStack(alignment: .leading, spacing: 2) {
                            Text(person.name).font(.title2.weight(.semibold))
                            Text(person.relation.prefix(1).uppercased() + person.relation.dropFirst()).font(.title3).foregroundStyle(.secondary)
                            if let note = person.note, !note.isEmpty { Text(note).font(.callout).foregroundStyle(.secondary) }
                        }
                        Spacer()
                        if let phone = person.phone, let url = URL(string: "tel:" + phone.filter { $0.isNumber || $0 == "+" }) {
                            Button { NSWorkspace.shared.open(url) } label: { Image(systemName: "phone.circle.fill").font(.system(size: 34)).foregroundStyle(.green) }
                                .buttonStyle(.plain).help("Call \(person.name)")
                        }
                    }
                }
            }
        }
    }

    private func todayCard(now: Date) -> some View {
        let todays = DayPlan.agenda(events, on: now)
        let tasks = CareGuide.tasks(profile, on: now)
        return card {
            VStack(alignment: .leading, spacing: 10) {
                Label("Today", systemImage: "checklist").font(.title2.weight(.bold))
                ForEach(todays, id: \.start) { e in
                    HStack { Text(e.allDay ? "All day" : ClockTime.of(e.start).shown).font(.title3.monospacedDigit()).frame(width: 80, alignment: .leading); Text(e.title).font(.title3) }
                }
                ForEach(tasks) { task in
                    let done = CareGuide.isDone(task, on: now)
                    Button { guide.tick(task, done: !done) } label: {
                        HStack(spacing: 12) {
                            Image(systemName: done ? "checkmark.circle.fill" : "circle").font(.system(size: 28)).foregroundStyle(done ? .green : .secondary)
                            Text(task.title).font(.title3).strikethrough(done)
                            if let t = task.time { Text(t.shown).font(.callout).foregroundStyle(.secondary) }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func routineCard(now: Date) -> some View {
        let pos = CareGuide.routinePosition(profile, now: now)
        return card {
            VStack(alignment: .leading, spacing: 8) {
                Label("Your Routine", systemImage: "sun.max.fill").font(.title2.weight(.bold))
                ForEach(profile.routine.sorted { $0.time < $1.time }) { step in
                    let isNow = step.id == pos.now?.id
                    HStack {
                        Text(step.time.shown).font(.title3.monospacedDigit()).frame(width: 70, alignment: .leading)
                        Text(step.title).font(isNow ? .title3.weight(.bold) : .title3)
                        Spacer()
                        if isNow { Text("Now").font(.headline).padding(.horizontal, 10).padding(.vertical, 3).background(Capsule().fill(Color(red: 0.56, green: 0.82, blue: 1.0).opacity(0.6))) }
                    }
                }
            }
        }
    }

    private func medicinesCard(now: Date) -> some View {
        let doses = CareGuide.doses(profile, now: now)
        return card {
            VStack(alignment: .leading, spacing: 10) {
                Label("Your Medicines", systemImage: "pills.fill").font(.title2.weight(.bold))
                ForEach(Array(doses.enumerated()), id: \.offset) { _, dose in
                    HStack(alignment: .firstTextBaseline) {
                        Text(dose.time.shown).font(.title3.monospacedDigit()).frame(width: 70, alignment: .leading)
                        VStack(alignment: .leading) {
                            Text(dose.medicine.name).font(.title3.weight(.semibold))
                            if let d = dose.medicine.dose { Text(d).font(.callout).foregroundStyle(.secondary) }
                        }
                        Spacer()
                        switch dose.state {
                        case .taken(let at): Label("Taken at \(ClockTime.of(at).shown)", systemImage: "checkmark.seal.fill").foregroundStyle(.green)
                        case .due: Button("I've Taken It") { guide.taken(dose.medicine) }.buttonStyle(.borderedProminent).tint(.orange).controlSize(.large)
                        case .later: Text("Later today").foregroundStyle(.secondary)
                        }
                    }
                }
                Text("Olo reminds you and remembers when you clicked. It gives no medical advice.").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content().frame(maxWidth: .infinity, alignment: .leading).padding(18)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.primary.opacity(0.08)))
    }
}

/// Olo, the light blue character from the iPhone app and the app icon, drawn in SwiftUI.
/// The same friendly face as the iPhone: bright open eyes with a sparkle, rosy cheeks and an open smile.
struct OloCharacter: View {
    var size: CGFloat = 120
    static let blue = Color(red: 0.56, green: 0.82, blue: 1.0)
    static let cheek = Color(red: 1.0, green: 0.56, blue: 0.66).opacity(0.55)
    static let tongue = Color(red: 1.0, green: 0.45, blue: 0.52)

    var body: some View {
        let s = size
        let b = s * 0.58
        let w = b * 0.2, h = b * 0.25
        ZStack {
            Ellipse().stroke(Color.primary.opacity(0.35), lineWidth: max(1, s * 0.016))
                .frame(width: s * 0.98, height: s * 0.36).rotationEffect(.degrees(38))
            Ellipse().stroke(Color.primary, lineWidth: max(1, s * 0.02))
                .frame(width: s * 0.98, height: s * 0.36).rotationEffect(.degrees(-24))
            Circle().fill(Self.blue)
                .overlay(Circle().stroke(Color.primary, lineWidth: max(1.2, s * 0.028)))
                .frame(width: b, height: b)
            HStack(spacing: b * 0.44) {
                ForEach(0..<2, id: \.self) { _ in Ellipse().fill(Self.cheek).frame(width: b * 0.15, height: b * 0.09) }
            }
            .offset(y: b * 0.1)
            HStack(spacing: b * 0.17) {
                ForEach(0..<2, id: \.self) { _ in
                    ZStack {
                        Ellipse().fill(.white).overlay(Ellipse().stroke(.black, lineWidth: max(1, b * 0.025)))
                        ZStack {
                            Ellipse().fill(.black)
                            Circle().fill(.white).frame(width: w * 0.62 * 0.36).offset(x: -w * 0.62 * 0.16, y: -h * 0.62 * 0.18)
                        }
                        .frame(width: w * 0.62, height: h * 0.62)
                    }
                    .frame(width: w, height: h)
                }
            }
            .offset(y: -b * 0.09)
            ZStack {
                OloOpenSmile().fill(.black)
                Ellipse().fill(Self.tongue).frame(width: b * 0.16, height: b * 0.09).offset(y: b * 0.055)
            }
            .frame(width: b * 0.32, height: b * 0.15)
            .clipShape(OloOpenSmile())
            .offset(y: b * 0.22)
        }
        .frame(width: s, height: s)
        .accessibilityLabel("Olo")
    }
}

/// A wide open smile: gently curved across the top, round underneath.
struct OloOpenSmile: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY), control: CGPoint(x: r.midX, y: r.minY + r.height * 0.2))
        p.addCurve(to: CGPoint(x: r.minX, y: r.minY),
                   control1: CGPoint(x: r.maxX - r.width * 0.05, y: r.maxY + r.height * 0.3),
                   control2: CGPoint(x: r.minX + r.width * 0.05, y: r.maxY + r.height * 0.3))
        p.closeSubpath()
        return p
    }
}

// MARK: - For carers

struct MacCareEditor: View {
    @ObservedObject private var guide = MacCareStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var draft = CareProfile()
    @State private var confirmErase = false
    @ObservedObject private var family = MacFamilyAudio.shared

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section("The person") {
                    TextField("Full name", text: $draft.fullName)
                    TextField("What they like to be called", text: $draft.preferredName)
                    TextField("About them, one fact per line", text: Binding(
                        get: { draft.aboutMe.joined(separator: "\n") },
                        set: { draft.aboutMe = $0.components(separatedBy: "\n") }), axis: .vertical)
                        .lineLimit(3...8)
                }
                Section("Home and help") {
                    TextField("Home address", text: macOptional($draft.homeAddress))
                    TextField("Who to call for help", text: macOptional($draft.helpName))
                    TextField("Their phone number", text: macOptional($draft.helpPhone))
                }
                Section("The people who love them") {
                    ForEach($draft.lovedOnes) { $person in
                        HStack {
                            TextField("Name", text: $person.name).frame(width: 120)
                            TextField("your daughter", text: $person.relation).frame(width: 140)
                            TextField("Phone", text: macOptional($person.phone)).frame(width: 130)
                            TextField("Something to remember them by", text: macOptional($person.note))
                            Button(person.photo == nil ? "Photo..." : "Change Photo...") { choosePhoto(for: $person) }
                            Button(role: .destructive) { draft.lovedOnes.removeAll { $0.id == person.id } } label: { Image(systemName: "minus.circle") }.buttonStyle(.borderless)
                        }
                    }
                    Button("Add Someone") { draft.lovedOnes.append(LovedOne(name: "", relation: "")) }
                }
                Section("Daily routine") {
                    ForEach($draft.routine) { $step in
                        HStack {
                            DatePicker("", selection: macClock($step.time), displayedComponents: .hourAndMinute).labelsHidden().frame(width: 90)
                            TextField("Breakfast", text: $step.title)
                            TextField("Detail", text: macOptional($step.detail))
                            Toggle("Remind", isOn: $step.remind)
                            Button(role: .destructive) { draft.routine.removeAll { $0.id == step.id } } label: { Image(systemName: "minus.circle") }.buttonStyle(.borderless)
                        }
                    }
                    Button("Add a Step") { draft.routine.append(RoutineStep(time: ClockTime(hour: 9, minute: 0), title: "")) }
                }
                Section("Things to do every day") {
                    ForEach($draft.tasks) { $task in
                        HStack {
                            TextField("Feed the cat", text: $task.title)
                            Toggle("Every day", isOn: $task.daily)
                            Button(role: .destructive) { draft.tasks.removeAll { $0.id == task.id } } label: { Image(systemName: "minus.circle") }.buttonStyle(.borderless)
                        }
                    }
                    Button("Add a Task") { draft.tasks.append(GuideTask(title: "")) }
                }
                Section {
                    ForEach($draft.medicines) { $med in
                        HStack {
                            TextField("Morning tablets", text: $med.name)
                            TextField("Dose, as on the box", text: macOptional($med.dose))
                            TextField("Name on the box", text: Binding(
                                get: { med.boxWords.joined(separator: ", ") },
                                set: { med.boxWords = $0.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }))
                                .frame(width: 140)
                            DatePicker("", selection: macClock(Binding(get: { med.times.first ?? ClockTime(hour: 8, minute: 0) }, set: { med.times = [$0] + med.times.dropFirst() })), displayedComponents: .hourAndMinute).labelsHidden().frame(width: 90)
                            Button(role: .destructive) { draft.medicines.removeAll { $0.id == med.id } } label: { Image(systemName: "minus.circle") }.buttonStyle(.borderless)
                        }
                    }
                    Button("Add a Medicine") { draft.medicines.append(GuideMedicine(name: "", times: [ClockTime(hour: 8, minute: 0)])) }
                } header: { Text("Medicines") } footer: { Text("Olo reminds at the time and keeps a record of \"I've taken it\". It gives no medical advice. A medicine taken more than once a day is set up on the iPhone, or added again here with its other time.") }
                Section {
                    ForEach($draft.stories) { $story in
                        VStack(alignment: .leading) {
                            HStack {
                                TextField("Title: Our wedding", text: $story.title)
                                TextField("When: 1972", text: macOptional($story.year)).frame(width: 120)
                                Button(story.photo == nil ? "Photo..." : "Change Photo...") {
                                    if let url = MacTextReader.chooseImage(), let name = guide.storePhoto(from: url) { story.photo = name }
                                }
                                Button(role: .destructive) { draft.stories.removeAll { $0.id == story.id } } label: { Image(systemName: "minus.circle") }.buttonStyle(.borderless)
                            }
                            TextField("The memory, said to them", text: $story.text, axis: .vertical).lineLimit(2...6)
                        }
                    }
                    Button("Add a Memory") { draft.stories.append(LifeStory(title: "", text: "")) }
                } header: { Text("Life story") } footer: { Text("Memories with a photo, read aloud one page at a time.") }
                Section {
                    ForEach($draft.voiceNotes) { $note in
                        HStack {
                            TextField("From: Sarah", text: $note.fromName).frame(width: 110)
                            TextField("Good morning, Mum", text: $note.title)
                            if family.recording == note.id {
                                Button("Stop (\(family.seconds) s)") { if let f = family.finish() { note.file = f } }.tint(.red)
                            } else {
                                Button(note.file == nil ? "Record" : "Record Again") { Task { _ = await family.record(for: note.id) } }
                                    .disabled(family.recording != nil)
                                if let url = guide.voiceURL(note) { Button("Listen") { family.play(note, from: url) } }
                            }
                            Toggle("At", isOn: Binding(get: { note.playAt != nil }, set: { note.playAt = $0 ? ClockTime(hour: 9, minute: 0) : nil }))
                            if note.playAt != nil {
                                DatePicker("", selection: macClock(Binding(get: { note.playAt ?? ClockTime(hour: 9, minute: 0) }, set: { note.playAt = $0 })), displayedComponents: .hourAndMinute).labelsHidden().frame(width: 90)
                            }
                            Button(role: .destructive) { draft.voiceNotes.removeAll { $0.id == note.id } } label: { Image(systemName: "minus.circle") }.buttonStyle(.borderless)
                        }
                    }
                    Button("Add a Message") { draft.voiceNotes.append(VoiceNote(fromName: draft.helpName ?? "", title: "")) }
                } header: { Text("Messages in your own voice") } footer: { Text("Recorded on this Mac, up to two minutes, and played at its time once a day.") }
                Section {
                    Toggle("Calm evenings", isOn: $draft.calmEvenings)
                    if draft.calmEvenings { DatePicker("From", selection: macClock($draft.calmFrom), displayedComponents: .hourAndMinute) }
                } header: { Text("Evenings") } footer: { Text("Softer colours and fewer buttons until the morning.") }
                Section {
                    Toggle("Send a daily summary (with the person's agreement)", isOn: $draft.shareSummary)
                    if draft.shareSummary { TextField("To this number (empty: the help number)", text: macOptional($draft.summaryPhone)) }
                } header: { Text("Daily summary for a carer") } footer: { Text("From 8 in the evening My Day shows Send Today's Summary, which opens Messages with it written in. Counts and ticks only, never the words of a question.") }
                Section("How the guide opens") {
                    Toggle("Ask for \(MacGuideLock.name) to open it", isOn: $draft.lockGuide)
                    Toggle("Read the day aloud when it opens", isOn: $draft.readAloudOnOpen)
                }
                Section {
                    HStack {
                        if !draft.isSetUp { Button("Start from an Example") { draft = CareProfile.example() } }
                        Spacer()
                        Button("Remove the Guide from This Mac...", role: .destructive) { confirmErase = true }
                    }
                } footer: { Text("Everything here stays on this Mac. Nothing is sent to Helius Network.") }
            }
            .formStyle(.grouped)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") { guide.save(cleaned(draft)); guide.unlocked = true; dismiss() }
                    .keyboardShortcut(.defaultAction).disabled(draft.callName.isEmpty)
            }
            .padding()
        }
        .frame(minWidth: 820, minHeight: 640)
        .confirmationDialog("Remove the day guide, its photos and its reminders from this Mac?", isPresented: $confirmErase) {
            Button("Remove", role: .destructive) { guide.erase(); dismiss() }
        }
        .onAppear { draft = guide.profile }
    }

    private func choosePhoto(for person: Binding<LovedOne>) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url, let name = guide.storePhoto(from: url) { person.wrappedValue.photo = name }
    }

    private func cleaned(_ p: CareProfile) -> CareProfile {
        var c = p
        c.aboutMe = c.aboutMe.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        c.lovedOnes = c.lovedOnes.filter { !$0.name.trimmingCharacters(in: .whitespaces).isEmpty }
        c.routine = c.routine.filter { !$0.title.trimmingCharacters(in: .whitespaces).isEmpty }
        c.tasks = c.tasks.filter { !$0.title.trimmingCharacters(in: .whitespaces).isEmpty }
        c.medicines = c.medicines.filter { !$0.name.trimmingCharacters(in: .whitespaces).isEmpty }
        c.stories = c.stories.filter { !$0.title.trimmingCharacters(in: .whitespaces).isEmpty || !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }
        c.voiceNotes = c.voiceNotes.filter { $0.file != nil || !$0.title.trimmingCharacters(in: .whitespaces).isEmpty }
        if c.summaryPhone?.trimmingCharacters(in: .whitespaces).isEmpty == true { c.summaryPhone = nil }
        return c
    }
}

func macOptional(_ b: Binding<String?>) -> Binding<String> {
    Binding(get: { b.wrappedValue ?? "" }, set: { b.wrappedValue = $0.isEmpty ? nil : $0 })
}

func macClock(_ b: Binding<ClockTime>) -> Binding<Date> {
    Binding(get: { b.wrappedValue.on(Date()) }, set: { b.wrappedValue = ClockTime.of($0) })
}

// MARK: - Braille pad

/// The braille pad on the Mac. Write as on a Perkins brailler: hold F, D, S (dots 1, 2, 3) and J, K, L
/// (dots 4, 5, 6) together and let go to make a letter; Space for a space, Delete to take one back, Return
/// to ask Olo. Read by moving across the cells on a Force Touch trackpad: each raised dot gives a click
/// under the finger (and a lighter one at each new cell), as close to a dot as a trackpad can make it.
struct MacBraillePad: View {
    @Environment(AppModel.self) private var model
    @ObservedObject private var guide = MacCareStore.shared
    @State private var reading = MacScreenshotMode.screen == "braille"
    @State private var held: Set<Int> = []
    @State private var chord: Set<Int> = []
    @State private var cells: [UInt8] = []
    @State private var lastCell: Int?
    @State private var lastDot: Int?
    @State private var page = 0
    @FocusState private var focused: Bool

    private static let keys: [Character: Int] = ["f": 1, "d": 2, "s": 3, "j": 4, "k": 5, "l": 6]
    private static let perRow = 10, rows = 4

    private var text: String {
        if guide.profile.isSetUp, MacScreenshotMode.on || model.selection == nil {
            return CareGuide.guide(guide.profile, now: MacScreenshotMode.now ?? Date(), events: [], language: OloLanguage.current()).joined(separator: " ")
        }
        return model.conversation(model.selection)?.turns.last(where: { $0.role == .assistant })?.text ?? "No answer yet. Write a question and press Return."
    }

    var body: some View {
        VStack(spacing: 16) {
            Picker("", selection: $reading) { Text("Write").tag(false); Text("Read").tag(true) }
                .pickerStyle(.segmented).frame(width: 260)
            if reading { reader } else { writer }
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var writer: some View {
        VStack(spacing: 18) {
            Text(String((cells + [Braille.mask(Array(chord))]).map { Braille.Cell(dots: $0, source: nil).unicode }))
                .font(.system(size: 44)).lineLimit(2)
            Text(Braille.text(cells).isEmpty ? "Hold F D S and J K L together for a letter, then let go." : Braille.text(cells))
                .font(.title2)
            HStack(spacing: 40) {
                VStack(spacing: 14) { ForEach([1, 2, 3], id: \.self) { dot($0) } }
                VStack(spacing: 14) { ForEach([4, 5, 6], id: \.self) { dot($0) } }
            }
            HStack {
                Button("Space") { cells.append(0) }
                Button("Delete") { if !cells.isEmpty { cells.removeLast() } }
                Button("Ask Olo") { ask() }.buttonStyle(.borderedProminent).disabled(Braille.text(cells).trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .controlSize(.large)
        }
        .focusable()
        .focused($focused)
        .onAppear { focused = true }
        .onKeyPress(phases: [.down, .up]) { press in
            if press.key == .space, press.phase == .down { cells.append(0); return .handled }
            if press.key == .delete, press.phase == .down { if !cells.isEmpty { cells.removeLast() }; return .handled }
            if press.key == .return, press.phase == .down { ask(); return .handled }
            guard let ch = press.characters.lowercased().first, let n = Self.keys[ch] else { return .ignored }
            if press.phase == .down {
                held.insert(n); chord.insert(n)
                NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
            } else {
                held.remove(n)
                // All keys up: the chord is the letter.
                if held.isEmpty, !chord.isEmpty {
                    cells.append(Braille.mask(Array(chord)))
                    chord = []
                }
            }
            return .handled
        }
    }

    private func dot(_ n: Int) -> some View {
        let on = chord.contains(n)
        return Button {
            if on { chord.remove(n) } else { chord.insert(n) }
        } label: {
            ZStack {
                Circle().fill(on ? Color.accentColor : Color.secondary.opacity(0.2)).frame(width: 70, height: 70)
                VStack(spacing: 0) {
                    Text("\(n)").font(.title2.weight(.bold))
                    Text(Self.keys.first { $0.value == n }.map { String($0.key).uppercased() } ?? "").font(.caption)
                }
                .foregroundStyle(on ? .white : .secondary)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Dot \(n)")
        .accessibilityValue(on ? "raised" : "flat")
    }

    private func ask() {
        if !chord.isEmpty { cells.append(Braille.mask(Array(chord))); chord = [] }
        let q = Braille.text(cells).trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return }
        model.panel = nil
        model.ask(q, in: model.newConversation())
        cells = []
    }

    private var reader: some View {
        let all = Braille.cells(text)
        let per = Self.perRow * Self.rows
        let pages = max(1, (all.count + per - 1) / per)
        let start = min(page * per, all.count)
        let shown = Array(all[start..<min(start + per, all.count)])
        return VStack(spacing: 12) {
            GeometryReader { geo in
                let w = geo.size.width / CGFloat(Self.perRow), h = geo.size.height / CGFloat(Self.rows)
                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: 14).fill(Color(nsColor: .controlBackgroundColor))
                    ForEach(Array(shown.enumerated()), id: \.offset) { i, cell in
                        cellView(cell, w: w, h: h).position(x: w * (CGFloat(i % Self.perRow) + 0.5), y: h * (CGFloat(i / Self.perRow) + 0.5))
                    }
                }
                .onContinuousHover { phase in
                    guard case .active(let p) = phase else { lastCell = nil; lastDot = nil; return }
                    let col = Int(p.x / w), row = Int(p.y / h), i = row * Self.perRow + col
                    guard col >= 0, col < Self.perRow, row >= 0, i < shown.count else { return }
                    if i != lastCell { lastCell = i; lastDot = nil; NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
                    let f = BrailleTouch.feel(x: Double(p.x - CGFloat(col) * w), y: Double(p.y - CGFloat(row) * h), width: Double(w), height: Double(h), cell: shown[i])
                    let raised = f.dot.map { shown[i].has($0) } ?? false
                    if raised, f.dot != lastDot { NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now) }
                    lastDot = raised ? f.dot : nil
                }
            }
            .frame(minHeight: 360)
            HStack {
                Button { page = max(0, page - 1) } label: { Image(systemName: "chevron.left") }.disabled(page == 0)
                Text("\(page + 1) / \(pages)").monospacedDigit()
                Button { page = min(pages - 1, page + 1) } label: { Image(systemName: "chevron.right") }.disabled(page >= pages - 1)
            }
            .controlSize(.large)
            Text("Move across the dots on a Force Touch trackpad and feel a click at each raised dot. Reading: \(guide.profile.isSetUp && model.selection == nil ? "My Day" : "Olo's last answer").")
                .font(.callout).foregroundStyle(.secondary)
        }
    }

    private func cellView(_ cell: Braille.Cell, w: CGFloat, h: CGFloat) -> some View {
        let d = CGFloat(BrailleTouch.dotSize(width: Double(w), height: Double(h)))
        return VStack(spacing: d * CGFloat(BrailleTouch.rowGap)) {
            ForEach(0..<3, id: \.self) { r in
                HStack(spacing: d * CGFloat(BrailleTouch.columnGap)) {
                    Circle().fill(cell.has(r + 1) ? Color.primary : Color.primary.opacity(0.08)).frame(width: d, height: d)
                    Circle().fill(cell.has(r + 4) ? Color.primary : Color.primary.opacity(0.08)).frame(width: d, height: d)
                }
            }
        }
    }
}

// MARK: - Speak for me

/// Speak for me on the Mac: type, or click a phrase, and Olo says it aloud in its own voice (ElevenLabs,
/// through helius-olo.io; the key stays on the server), or this Mac's voice when signed out, offline or
/// turned off.
struct SpeakForMePanel: View {
    @Environment(AppModel.self) private var model
    @State private var text = ""
    @AppStorage("olo.speakForMePhrases") private var saved = "Yes\nNo\nThank you\nPlease wait a moment\nI use this app to speak\nCan you write it down for me?"
    @AppStorage(MacSpeakForMe.oloVoiceKey) private var oloVoice = true

    private var phrases: [String] { saved.split(separator: "\n").map(String.init).filter { !$0.isEmpty } }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Speak for Me").font(.largeTitle.weight(.semibold))
            TextField("Type what you want to say", text: $text, axis: .vertical).font(.title2).lineLimit(2...6)
                .textFieldStyle(.roundedBorder).onSubmit { MacSpeakForMe.shared.say(text, api: model.api) }
            HStack {
                Button { MacSpeakForMe.shared.say(text, api: model.api) } label: { Label("Say It", systemImage: "speaker.wave.3.fill").font(.title3) }
                    .buttonStyle(.borderedProminent).controlSize(.large).disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
                Button("Save as a Phrase") { saved = ([text] + phrases).joined(separator: "\n") }.disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
                Spacer()
                Toggle("Speak in Olo's voice", isOn: $oloVoice)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 12) {
                ForEach(phrases, id: \.self) { phrase in
                    Button { MacSpeakForMe.shared.say(phrase, api: model.api) } label: {
                        Text(phrase).font(.title3.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 70)
                            .background(OloCharacter.blue.opacity(0.3), in: RoundedRectangle(cornerRadius: 14))
                    }
                    .buttonStyle(.plain)
                    .contextMenu { Button("Remove", role: .destructive) { saved = phrases.filter { $0 != phrase }.joined(separator: "\n") } }
                }
            }
            Text(oloVoice && model.api.token != nil
                 ? "Said in Olo's voice. The words go to Helius Network to be spoken by ElevenLabs, then played here."
                 : "Said with this Mac's own voice. Nothing is sent.")
                .font(.callout).foregroundStyle(.secondary)
            Spacer()
        }
        .padding(28)
    }
}

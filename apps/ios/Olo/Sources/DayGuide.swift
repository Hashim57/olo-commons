import CoreLocation
import LocalAuthentication
import OloKit
import PhotosUI
import SwiftUI
import UIKit
import UserNotifications

// MARK: - Screenshot mode

/// `-OloScreenshot guide|braille|speak|chat|today` (Debug builds only): opens on that screen with the
/// example profile, the terms already accepted and no Face ID, so the screenshot workflow can take the
/// App Store pictures on the simulator. Nothing is saved in this mode.
enum ScreenshotMode {
    static var screen: String? {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-OloScreenshot"), i + 1 < args.count { return args[i + 1] }
        #endif
        return nil
    }
    static var on: Bool { screen != nil }
    /// The pictures show 09:41 today, the time Apple's own screenshots show, whatever the runner's clock says.
    static var now: Date? { on ? Calendar.current.date(bySettingHour: 9, minute: 41, second: 0, of: Date()) : nil }
}

// MARK: - The profile, kept on this iPhone

/// The person's day guide (OloKit CareGuide), kept in a file in the app's own storage with complete file
/// protection, so it can only be read while the iPhone is unlocked. Photos of loved ones sit beside it.
/// Nothing here is sent to Helius Network.
@MainActor
final class CareStore: ObservableObject {
    @Published private(set) var profile: CareProfile
    /// Face ID passed for this visit to the guide; cleared when Olo goes to the background.
    @Published var unlocked = false

    private static var folder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Guide", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }
    private static var file: URL { folder.appendingPathComponent("profile.json") }
    static var photos: URL {
        let p = folder.appendingPathComponent("photos", isDirectory: true)
        try? FileManager.default.createDirectory(at: p, withIntermediateDirectories: true)
        return p
    }

    init() {
        if ScreenshotMode.on {
            profile = CareProfile.example()
            unlocked = true
        } else if let data = try? Data(contentsOf: Self.file), let p = CareProfile.decoded(data) {
            profile = p
        } else {
            profile = CareProfile()
        }
    }

    /// Saves the profile and rewrites the daily reminders to match it.
    func save(_ p: CareProfile) {
        profile = p
        guard !ScreenshotMode.on else { return }
        // The guide belongs to this iPhone's owner: Olo calls them by its name unless they chose another.
        if PersonName.stored() == nil, p.isSetUp { UserDefaults.standard.set(p.callName, forKey: PersonName.key) }
        if let data = p.encoded() {
            try? data.write(to: Self.file, options: [.atomic, .completeFileProtection])
        }
        Task { await scheduleReminders() }
    }

    /// Removes the guide and its photos from this iPhone.
    func erase() {
        profile = CareProfile()
        try? FileManager.default.removeItem(at: Self.folder)
        Task { await scheduleReminders() }
    }

    func tick(_ task: GuideTask, done: Bool) { save(CareGuide.setDone(profile, task: task.id, done: done, on: Date())) }
    func taken(_ medicine: GuideMedicine) { save(CareGuide.markTaken(profile, medicine: medicine.id, at: Date())) }

    func image(for person: LovedOne) -> UIImage? {
        guard let name = person.photo else { return nil }
        if ScreenshotMode.on { return nil }
        return UIImage(contentsOfFile: Self.photos.appendingPathComponent(name).path)
    }

    /// Keeps a chosen photo on this iPhone, smaller, and returns its file name.
    func storePhoto(_ data: Data) -> String? {
        guard let image = UIImage(data: data) else { return nil }
        let side: CGFloat = 600
        let scale = min(1, side / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let small = UIGraphicsImageRenderer(size: size).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        guard let jpeg = small.jpegData(compressionQuality: 0.8) else { return nil }
        let name = UUID().uuidString + ".jpg"
        try? jpeg.write(to: Self.photos.appendingPathComponent(name), options: [.atomic, .completeFileProtection])
        return name
    }

    /// The daily notifications (CareGuide.reminders): routine steps, medicines and timed daily tasks.
    func scheduleReminders() async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix("olo.guide.") }
        center.removePendingNotificationRequests(withIdentifiers: pending)
        let reminders = CareGuide.reminders(profile, language: OloLanguage.current())
        guard !reminders.isEmpty else { return }
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        guard granted else { return }
        // iOS keeps at most 64 pending notifications for an app; the guide takes no more than 40.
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
}

/// Face ID, or the iPhone's passcode when Face ID is not set up or fails.
enum GuideLock {
    static func check(_ reason: String) async -> Bool {
        if ScreenshotMode.on { return true }
        let context = LAContext()
        context.localizedCancelTitle = "Not now"
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            // No passcode on this iPhone at all: nothing to check against.
            return true
        }
        return (try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) ?? false
    }

    static var biometryName: String {
        let context = LAContext()
        _ = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        switch context.biometryType {
        case .faceID: return "Face ID"
        case .touchID: return "Touch ID"
        case .opticID: return "Optic ID"
        default: return "your passcode"
        }
    }
}

// MARK: - The guide

/// My Day: Olo greets the person by name and guides them through the day. Big type, big buttons, and
/// everything readable aloud in Olo's voice.
struct DayGuideView: View {
    @EnvironmentObject var guide: CareStore
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var voice: Voice
    @EnvironmentObject var calendar: CalendarBridge
    @Environment(\.scenePhase) private var phase
    /// Opens the chat with a question the guide cannot answer itself.
    var askOlo: (String) -> Void = { _ in }

    @State private var editing = false
    @State private var reply: String?
    @State private var question = ""
    @State private var whereNote: String?
    @State private var readOnce = false

    private var profile: CareProfile { guide.profile }

    var body: some View {
        NavigationStack {
            Group {
                if !profile.isSetUp {
                    welcome
                } else if profile.lockGuide && !guide.unlocked {
                    locked
                } else {
                    TimelineView(.periodic(from: .now, by: 30)) { context in
                        content(now: ScreenshotMode.now ?? context.date)
                    }
                }
            }
            .navigationTitle("My Day")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { Task { if await GuideLock.check("Change the day guide") { editing = true } } } label: {
                        Label("For carers", systemImage: "person.badge.key")
                    }
                    .accessibilityHint("Asks for \(GuideLock.biometryName), then lets a carer change the guide")
                }
            }
            .sheet(isPresented: $editing) { CareProfileEditor() }
        }
        // A solid tab bar: big type scrolling behind see-through tab icons was hard to read.
        .toolbarBackground(.visible, for: .tabBar)
        .onChange(of: phase) { _, now in
            if now == .background { guide.unlocked = false; readOnce = false; voice.hush() }
        }
    }

    // MARK: Not set up, locked

    private var welcome: some View {
        ScrollView {
            VStack(spacing: 20) {
                OloFace(mood: .happy, size: 140)
                Text("A day guide for someone you care for").font(.title2.weight(.semibold)).multilineTextAlignment(.center)
                Text("For a person living with dementia or memory loss. Olo greets them by name, tells them the day and the time, who they are and who loves them, what they have to do today, their routine and their medicines, how to get home, and calls for help with one tap. It reads it all aloud in Olo's voice.")
                    .multilineTextAlignment(.center).foregroundStyle(.secondary)
                Text("A carer or family member sets it up. Changing it always asks for \(GuideLock.biometryName). Everything stays on this iPhone.")
                    .font(.callout).multilineTextAlignment(.center).foregroundStyle(.secondary)
                Button { Task { if await GuideLock.check("Set up the day guide") { editing = true } } } label: {
                    Label("Set it up", systemImage: "heart.text.square").font(.title3.weight(.semibold)).frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).controlSize(.large)
            }
            .padding(24)
        }
    }

    private var locked: some View {
        VStack(spacing: 24) {
            Spacer()
            OloFace(mood: .idle, size: 160)
            Text("Hello\(profile.callName.isEmpty ? "" : ", \(profile.callName)").").font(.system(size: 40, weight: .bold, design: .rounded))
            Text("Look at your iPhone to open your day.").font(.title2).multilineTextAlignment(.center)
            Button { Task { await unlock() } } label: {
                Label("Open my day", systemImage: "faceid").font(.title2.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 64)
            }
            .buttonStyle(.borderedProminent).padding(.horizontal, 32)
            Spacer()
        }
        .padding()
        .task { await unlock() }
    }

    private func unlock() async {
        if await GuideLock.check("Open your day with Olo") { guide.unlocked = true }
    }

    // MARK: The day

    private func content(now: Date) -> some View {
        let paragraphs = CareGuide.guide(profile, now: now, events: calendar.today, language: OloLanguage.current())
        return ScrollViewReader { reader in ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header(now: now, paragraphs: paragraphs)
                helpButtons
                if let whereNote { card { Text(whereNote).font(.title3) } }
                askBox
                if !profile.aboutMe.isEmpty || !profile.fullName.isEmpty { aboutCard }
                if !profile.lovedOnes.isEmpty { peopleCard.id("people") }
                todayCard(now: now)
                if !profile.routine.isEmpty { routineCard(now: now) }
                if !profile.medicines.isEmpty { medicinesCard(now: now) }
            }
            .padding()
        }
        .onAppear { if ScreenshotMode.screen == "guide-more" { reader.scrollTo("people", anchor: .top) } }
        }
        .background(Color(.systemGroupedBackground))
        .task(id: guide.unlocked) {
            guard profile.readAloudOnOpen, !readOnce, !ScreenshotMode.on else { return }
            readOnce = true
            voice.read(paragraphs.joined(separator: " "), api: model.api)
        }
    }

    private func header(now: Date, paragraphs: [String]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 14) {
                OloFace(mood: .happy, size: 92)
                VStack(alignment: .leading, spacing: 4) {
                    Text(CareGuide.greeting(profile, now: now, language: OloLanguage.current())).font(.system(size: 34, weight: .bold, design: .rounded))
                        .minimumScaleFactor(0.6).lineLimit(2)
                    Text("I am here to guide you through your day.").font(.title3).foregroundStyle(.secondary)
                }
            }
            Text(CareGuide.longDate(now, language: OloLanguage.current())).font(.title2.weight(.semibold))
            Text(now, format: .dateTime.hour().minute()).font(.system(size: 54, weight: .semibold, design: .rounded)).monospacedDigit()
                .accessibilityLabel(CareGuide.dateAndTime(now, language: OloLanguage.current()))
            Button {
                if voice.speaking { voice.hush() } else { voice.read(paragraphs.joined(separator: " "), api: model.api) }
            } label: {
                Label(voice.speaking ? "Stop reading" : "Read my day to me", systemImage: voice.speaking ? "stop.circle.fill" : "speaker.wave.3.fill")
                    .font(.title3.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 56)
            }
            .buttonStyle(.borderedProminent)
        }
    }

    private var helpButtons: some View {
        HStack(spacing: 12) {
            if let phone = profile.helpPhone, let url = Self.call(phone) {
                bigButton("Help", detail: profile.helpName.map { "Call \($0)" } ?? "Call", icon: "phone.fill", tint: .red) { UIApplication.shared.open(url) }
            }
            if let home = profile.homeAddress, !home.isEmpty, let url = Self.directions(to: home) {
                bigButton("Take me home", detail: "Walking directions", icon: "house.fill", tint: .green) { UIApplication.shared.open(url) }
            }
            bigButton("Where am I?", detail: "Olo looks", icon: "location.fill", tint: .blue) { Task { await whereAmI() } }
        }
    }

    private func bigButton(_ title: String, detail: String, icon: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 30, weight: .semibold))
                Text(title).font(.headline).multilineTextAlignment(.center)
                Text(detail).font(.caption).opacity(0.85).lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity, minHeight: 104)
            .foregroundStyle(.white)
            .background(tint.gradient, in: RoundedRectangle(cornerRadius: 18))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title). \(detail)")
    }

    private var askBox: some View {
        card {
            VStack(alignment: .leading, spacing: 10) {
                Text("Ask me").font(.title3.weight(.semibold))
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        ForEach(["What day is it?", "Who are my family?", "What do I do now?", "Did I take my tablets?", "Where do I live?"], id: \.self) { q in
                            Button(q) { answer(q) }.buttonStyle(.bordered).controlSize(.large)
                        }
                    }
                }
                HStack {
                    TextField("Ask Olo anything", text: $question).font(.title3).textFieldStyle(.roundedBorder)
                        .onSubmit { answer(question) }
                    Button { answer(question) } label: { Image(systemName: "arrow.up.circle.fill").font(.largeTitle) }
                        .disabled(question.trimmingCharacters(in: .whitespaces).isEmpty)
                        .accessibilityLabel("Ask")
                }
                if let reply { Text(reply).font(.title3).fixedSize(horizontal: false, vertical: true) }
            }
        }
    }

    /// Questions about the person's own life are answered here, on the iPhone; anything else goes to Olo.
    private func answer(_ q: String) {
        let text = q.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        question = ""
        if let local = CareGuide.answer(text, profile: profile, now: Date(), events: calendar.today) {
            reply = local
            voice.read(local, api: model.api)
        } else {
            reply = nil
            askOlo(text)
        }
    }

    private var aboutCard: some View {
        card {
            VStack(alignment: .leading, spacing: 8) {
                section("About you", icon: "person.fill")
                if !profile.fullName.isEmpty { Text("Your name is \(profile.fullName).").font(.title3.weight(.semibold)) }
                ForEach(profile.aboutMe, id: \.self) { Text($0).font(.title3).fixedSize(horizontal: false, vertical: true) }
            }
        }
    }

    private var peopleCard: some View {
        card {
            VStack(alignment: .leading, spacing: 12) {
                section("The people who love you", icon: "heart.fill")
                ForEach(profile.lovedOnes) { person in
                    HStack(spacing: 14) {
                        portrait(person)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(person.name).font(.title2.weight(.semibold))
                            Text(person.relation.prefix(1).uppercased() + person.relation.dropFirst()).font(.title3).foregroundStyle(.secondary)
                            if let note = person.note, !note.isEmpty { Text(note).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
                        }
                        Spacer(minLength: 0)
                        if let phone = person.phone, let url = Self.call(phone) {
                            Button { UIApplication.shared.open(url) } label: {
                                Image(systemName: "phone.circle.fill").font(.system(size: 44)).foregroundStyle(.green)
                            }
                            .accessibilityLabel("Call \(person.name)")
                        }
                    }
                }
            }
        }
    }

    private func portrait(_ person: LovedOne) -> some View {
        Group {
            if let image = guide.image(for: person) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                ZStack {
                    Circle().fill(OloFace.blue.opacity(0.35))
                    Text(String(person.name.prefix(1))).font(.system(size: 30, weight: .bold, design: .rounded))
                }
            }
        }
        .frame(width: 72, height: 72)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }

    private func todayCard(now: Date) -> some View {
        let events = DayPlan.agenda(calendar.today, on: now)
        let tasks = CareGuide.tasks(profile, on: now)
        return card {
            VStack(alignment: .leading, spacing: 12) {
                section("Today", icon: "checklist")
                ForEach(events, id: \.start) { e in
                    HStack(alignment: .firstTextBaseline) {
                        Text(e.allDay ? "All day" : ClockTime.of(e.start).shown).font(.title3.monospacedDigit()).frame(width: 84, alignment: .leading)
                        Text(e.title).font(.title3)
                    }
                }
                ForEach(tasks) { task in
                    let done = CareGuide.isDone(task, on: now)
                    Button {
                        guide.tick(task, done: !done)
                        if !done { UINotificationFeedbackGenerator().notificationOccurred(.success) }
                    } label: {
                        HStack(spacing: 14) {
                            Image(systemName: done ? "checkmark.circle.fill" : "circle").font(.system(size: 36)).foregroundStyle(done ? .green : .secondary)
                            VStack(alignment: .leading) {
                                Text(task.title).font(.title3).strikethrough(done).foregroundStyle(.primary)
                                if let t = task.time { Text(t.shown).font(.callout).foregroundStyle(.secondary) }
                            }
                            Spacer()
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(task.title)
                    .accessibilityValue(done ? "done" : "not done yet")
                }
                if events.isEmpty && tasks.isEmpty { Text("Nothing planned today. A good day to rest.").font(.title3).foregroundStyle(.secondary) }
            }
        }
    }

    private func routineCard(now: Date) -> some View {
        let pos = CareGuide.routinePosition(profile, now: now)
        return card {
            VStack(alignment: .leading, spacing: 10) {
                section("Your routine", icon: "sun.max.fill")
                ForEach(profile.routine.sorted { $0.time < $1.time }) { step in
                    let isNow = step.id == pos.now?.id
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(step.time.shown).font(.title3.monospacedDigit()).frame(width: 70, alignment: .leading)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(step.title).font(isNow ? .title3.weight(.bold) : .title3)
                            if let d = step.detail, !d.isEmpty { Text(d).font(.callout).foregroundStyle(.secondary) }
                        }
                        Spacer()
                        if isNow { Text("Now").font(.headline).padding(.horizontal, 10).padding(.vertical, 4).background(Capsule().fill(OloFace.blue.opacity(0.5))) }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
    }

    private func medicinesCard(now: Date) -> some View {
        let doses = CareGuide.doses(profile, now: now)
        return card {
            VStack(alignment: .leading, spacing: 12) {
                section("Your medicines", icon: "pills.fill")
                ForEach(Array(doses.enumerated()), id: \.offset) { _, dose in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(dose.time.shown).font(.title3.monospacedDigit()).frame(width: 70, alignment: .leading)
                            VStack(alignment: .leading) {
                                Text(dose.medicine.name).font(.title3.weight(.semibold))
                                if let d = dose.medicine.dose { Text(d).font(.callout).foregroundStyle(.secondary) }
                                if let n = dose.medicine.note, !n.isEmpty { Text(n).font(.callout).foregroundStyle(.secondary) }
                            }
                        }
                        switch dose.state {
                        case .taken(let at):
                            Label("Taken at \(ClockTime.of(at).shown)", systemImage: "checkmark.seal.fill").font(.title3).foregroundStyle(.green)
                        case .due:
                            Button { guide.taken(dose.medicine); UINotificationFeedbackGenerator().notificationOccurred(.success) } label: {
                                Label("I've taken it", systemImage: "hand.thumbsup.fill").font(.title3.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 52)
                            }
                            .buttonStyle(.borderedProminent).tint(.orange)
                        case .later:
                            Text("Later today").font(.callout).foregroundStyle(.secondary)
                        }
                    }
                }
                Text("Olo reminds you and remembers when you tapped. It gives no medical advice.").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func section(_ title: String, icon: String) -> some View {
        Label(title, systemImage: icon).font(.title2.weight(.bold)).foregroundStyle(.primary)
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
    }

    // MARK: Where am I

    private func whereAmI() async {
        let locator = LocationOnce()
        guard let here = await locator.current() else {
            whereNote = "I cannot see where you are. Location is off for Olo in Settings."
            return
        }
        var said = "I could not find the name of this place."
        if let place = try? await CLGeocoder().reverseGeocodeLocation(here).first {
            let street = [place.subThoroughfare, place.thoroughfare].compactMap { $0 }.joined(separator: " ")
            let area = [place.subLocality, place.locality].compactMap { $0 }.joined(separator: ", ")
            said = "You are near \([street, area].filter { !$0.isEmpty }.joined(separator: ", "))."
        }
        if let home = profile.homeAddress, !home.isEmpty,
           let spot = try? await CLGeocoder().geocodeAddressString(home).first?.location {
            let metres = here.distance(from: spot)
            if metres < 120 {
                said = "You are at home, \(home)."
            } else {
                let walk = Int((metres / 80).rounded()) // about 80 metres a minute
                said += walk <= 60 ? " Home is about \(max(1, walk)) minutes' walk away." : " Home is a long way from here. Tap Help and I will call \(profile.helpName ?? "someone") for you."
            }
        }
        whereNote = said
        voice.read(said, api: model.api)
    }

    static func call(_ phone: String) -> URL? {
        let digits = phone.filter { $0.isNumber || $0 == "+" }
        return digits.isEmpty ? nil : URL(string: "tel://\(digits)")
    }

    static func directions(to address: String) -> URL? {
        guard let q = address.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else { return nil }
        return URL(string: "http://maps.apple.com/?daddr=\(q)&dirflg=w")
    }
}

// MARK: - For carers

/// Where a carer sets the guide up. Opened only after Face ID or the passcode.
struct CareProfileEditor: View {
    @EnvironmentObject var guide: CareStore
    @Environment(\.dismiss) private var dismiss
    @State private var draft = CareProfile()
    @State private var confirmErase = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Full name", text: $draft.fullName).textContentType(.name)
                    TextField("What they like to be called", text: $draft.preferredName)
                } header: { Text("The person") } footer: { Text("Olo greets them as \"\(draft.callName.isEmpty ? "..." : draft.callName)\".") }

                Section {
                    ForEach(draft.aboutMe.indices, id: \.self) { i in
                        TextField("You live in ...", text: $draft.aboutMe[i], axis: .vertical)
                    }
                    .onDelete { draft.aboutMe.remove(atOffsets: $0) }
                    Button("Add a line") { draft.aboutMe.append("") }
                } header: { Text("About them") } footer: { Text("Short sentences, said to them: \"You were a nurse for thirty years.\"") }

                Section("Home and help") {
                    TextField("Home address", text: optional($draft.homeAddress), axis: .vertical).textContentType(.fullStreetAddress)
                    TextField("Who to call for help", text: optional($draft.helpName))
                    TextField("Their phone number", text: optional($draft.helpPhone)).keyboardType(.phonePad).textContentType(.telephoneNumber)
                }

                Section("The people who love them") {
                    ForEach($draft.lovedOnes) { $person in
                        NavigationLink { LovedOneEditor(person: $person) } label: {
                            LabeledContent(person.name.isEmpty ? "New person" : person.name, value: person.relation)
                        }
                    }
                    .onDelete { draft.lovedOnes.remove(atOffsets: $0) }
                    Button("Add someone") { draft.lovedOnes.append(LovedOne(name: "", relation: "")) }
                }

                Section {
                    ForEach($draft.routine) { $step in
                        NavigationLink { RoutineStepEditor(step: $step) } label: {
                            LabeledContent(step.title.isEmpty ? "New step" : step.title, value: step.time.shown)
                        }
                    }
                    .onDelete { draft.routine.remove(atOffsets: $0) }
                    Button("Add a step") { draft.routine.append(RoutineStep(time: ClockTime(hour: 9, minute: 0), title: "")) }
                } header: { Text("Daily routine") } footer: { Text("A gentle notification at each time, unless turned off for that step.") }

                Section("Things to do") {
                    ForEach($draft.tasks) { $task in
                        NavigationLink { TaskEditor(task: $task) } label: {
                            LabeledContent(task.title.isEmpty ? "New task" : task.title, value: task.daily ? "Every day" : (task.date ?? ""))
                        }
                    }
                    .onDelete { draft.tasks.remove(atOffsets: $0) }
                    Button("Add a task") { draft.tasks.append(GuideTask(title: "")) }
                }

                Section {
                    ForEach($draft.medicines) { $med in
                        NavigationLink { MedicineEditor(medicine: $med) } label: {
                            LabeledContent(med.name.isEmpty ? "New medicine" : med.name, value: med.times.map(\.shown).joined(separator: ", "))
                        }
                    }
                    .onDelete { draft.medicines.remove(atOffsets: $0) }
                    Button("Add a medicine") { draft.medicines.append(GuideMedicine(name: "", times: [ClockTime(hour: 8, minute: 0)])) }
                } header: { Text("Medicines") } footer: { Text("Olo reminds at each time and keeps a record of \"I've taken it\". Doses are as you write them; Olo gives no medical advice.") }

                Section("How the guide opens") {
                    Toggle("Ask for \(GuideLock.biometryName) to open it", isOn: $draft.lockGuide)
                    Toggle("Open Olo on My Day", isOn: $draft.openOnGuide)
                    Toggle("Read the day aloud when it opens", isOn: $draft.readAloudOnOpen)
                }

                Section {
                    if !draft.isSetUp { Button("Start from an example") { draft = CareProfile.example() } }
                    Button("Remove the guide from this iPhone", role: .destructive) { confirmErase = true }
                } footer: {
                    Text("Everything here stays on this iPhone, in Olo's own storage. Nothing is sent to Helius Network.")
                }
            }
            .navigationTitle("Day guide")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { guide.save(cleaned(draft)); guide.unlocked = true; dismiss() }.disabled(draft.callName.isEmpty)
                }
            }
            .confirmationDialog("Remove the day guide, its photos and its reminders from this iPhone?", isPresented: $confirmErase, titleVisibility: .visible) {
                Button("Remove", role: .destructive) { guide.erase(); dismiss() }
            }
            .onAppear { draft = guide.profile }
        }
    }

    /// Drops empty lines and unnamed entries.
    private func cleaned(_ p: CareProfile) -> CareProfile {
        var c = p
        c.aboutMe = c.aboutMe.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        c.lovedOnes = c.lovedOnes.filter { !$0.name.trimmingCharacters(in: .whitespaces).isEmpty }
        c.routine = c.routine.filter { !$0.title.trimmingCharacters(in: .whitespaces).isEmpty }
        c.tasks = c.tasks.filter { !$0.title.trimmingCharacters(in: .whitespaces).isEmpty }
        c.medicines = c.medicines.filter { !$0.name.trimmingCharacters(in: .whitespaces).isEmpty && !$0.times.isEmpty }
        for key in [\CareProfile.homeAddress, \.helpName, \.helpPhone] where c[keyPath: key]?.trimmingCharacters(in: .whitespaces).isEmpty == true {
            c[keyPath: key] = nil
        }
        return c
    }
}

/// A binding to an optional string that shows nil as empty.
func optional(_ b: Binding<String?>) -> Binding<String> {
    Binding(get: { b.wrappedValue ?? "" }, set: { b.wrappedValue = $0.isEmpty ? nil : $0 })
}

/// A clock time as a Date for the time picker.
func clockBinding(_ b: Binding<ClockTime>) -> Binding<Date> {
    Binding(get: { b.wrappedValue.on(Date()) }, set: { b.wrappedValue = ClockTime.of($0) })
}

struct LovedOneEditor: View {
    @EnvironmentObject var guide: CareStore
    @Binding var person: LovedOne
    @State private var pick: PhotosPickerItem?

    var body: some View {
        Form {
            Section {
                TextField("Name", text: $person.name)
                TextField("Relation, as said to them: your daughter", text: $person.relation)
                TextField("Phone number", text: optional($person.phone)).keyboardType(.phonePad)
                TextField("Something to remember them by", text: optional($person.note), axis: .vertical)
            }
            Section("Photo") {
                if let image = guide.image(for: person) {
                    Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 200).clipShape(RoundedRectangle(cornerRadius: 12))
                }
                PhotosPicker(person.photo == nil ? "Choose a photo" : "Choose another photo", selection: $pick, matching: .images)
                if person.photo != nil { Button("Remove the photo", role: .destructive) { person.photo = nil } }
            }
        }
        .navigationTitle(person.name.isEmpty ? "Someone who loves them" : person.name)
        .onChange(of: pick) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self), let name = guide.storePhoto(data) { person.photo = name }
            }
        }
    }
}

struct RoutineStepEditor: View {
    @Binding var step: RoutineStep
    var body: some View {
        Form {
            DatePicker("Time", selection: clockBinding($step.time), displayedComponents: .hourAndMinute)
            TextField("What happens: Breakfast", text: $step.title)
            TextField("More detail (optional)", text: optional($step.detail), axis: .vertical)
            Toggle("Remind them at this time", isOn: $step.remind)
        }
        .navigationTitle(step.title.isEmpty ? "Routine" : step.title)
    }
}

struct TaskEditor: View {
    @Binding var task: GuideTask
    var body: some View {
        Form {
            TextField("What to do", text: $task.title)
            Toggle("Every day", isOn: $task.daily)
            if !task.daily {
                DatePicker("On", selection: Binding(
                    get: { task.date.flatMap { Self.dayFormatter.date(from: $0) } ?? Date() },
                    set: { task.date = CareGuide.dayKey($0) }), displayedComponents: .date)
                .onAppear { if task.date == nil { task.date = CareGuide.dayKey(Date()) } }
            }
            Toggle("At a set time", isOn: Binding(get: { task.time != nil }, set: { task.time = $0 ? ClockTime(hour: 12, minute: 0) : nil }))
            if task.time != nil {
                DatePicker("Time", selection: clockBinding(Binding(get: { task.time ?? ClockTime(hour: 12, minute: 0) }, set: { task.time = $0 })), displayedComponents: .hourAndMinute)
            }
        }
        .navigationTitle(task.title.isEmpty ? "Task" : task.title)
    }

    static let dayFormatter: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"; return f
    }()
}

struct MedicineEditor: View {
    @Binding var medicine: GuideMedicine
    var body: some View {
        Form {
            Section {
                TextField("Name: Morning tablets", text: $medicine.name)
                TextField("Dose, as written on the box", text: optional($medicine.dose))
                TextField("Where it is kept, or a note", text: optional($medicine.note), axis: .vertical)
            }
            Section("Times") {
                ForEach(medicine.times.indices, id: \.self) { i in
                    DatePicker("Time \(i + 1)", selection: clockBinding($medicine.times[i]), displayedComponents: .hourAndMinute)
                }
                .onDelete { medicine.times.remove(atOffsets: $0) }
                Button("Add a time") { medicine.times.append(ClockTime(hour: 20, minute: 0)) }
            }
        }
        .navigationTitle(medicine.name.isEmpty ? "Medicine" : medicine.name)
        .onDisappear { medicine.times.sort() }
    }
}

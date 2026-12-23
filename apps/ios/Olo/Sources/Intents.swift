import AppIntents
import EventKit
import Foundation
import OloKit

/// A question handed over by Siri or Shortcuts, picked up by the chat when the app opens.
@MainActor
final class PendingAsk: ObservableObject {
    static let shared = PendingAsk()
    @Published var question: String?
}

/// A screen a shortcut asked for (Silent Ask, Live check, Fact-check my latest screenshot, Point and
/// ask), opened by RootView when the app comes up.
@MainActor
final class PendingScreen: ObservableObject {
    enum Screen: Equatable { case silentAsk, liveCheck, look(LookRequest) }
    static let shared = PendingScreen()
    @Published var screen: Screen?
}

/// Silent Ask, for the Action Button in a meeting or on a train: Olo opens with the keyboard up, the
/// answer stays on screen and nothing is read aloud. iOS cannot tell a held Action Button from a
/// press, so this is its own shortcut: set the Action Button to it, or add it to Back Tap.
struct SilentAskIntent: AppIntent {
    static var title: LocalizedStringResource = "Silent Ask"
    static var description = IntentDescription("Type a question to Olo. The answer stays on screen and is never read aloud.")
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        PendingScreen.shared.screen = .silentAsk
        return .result()
    }
}

struct LiveCheckIntent: AppIntent {
    static var title: LocalizedStringResource = "Live check"
    static var description = IntentDescription("Olo listens to a conversation or a talk and checks what is said against its sources, a few sentences at a time.")
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        PendingScreen.shared.screen = .liveCheck
        return .result()
    }
}

struct AskOloIntent: AppIntent {
    static var title: LocalizedStringResource = "Ask Olo"
    static var description = IntentDescription("Ask Olo a question. The answer is checked against its sources.")
    static var openAppWhenRun: Bool = true

    @Parameter(title: "Question")
    var question: String

    @MainActor
    func perform() async throws -> some IntentResult {
        PendingAsk.shared.question = question
        return .result()
    }
}

struct MyDayIntent: AppIntent {
    static var title: LocalizedStringResource = "What is my day like"
    static var description = IntentDescription("Olo reads today's calendar on this device and sums it up.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else {
            return .result(dialog: "Open Olo and allow the calendar first, then ask me again.")
        }
        let store = EKEventStore()
        let cal = Calendar.current
        let start = cal.startOfDay(for: Date())
        let end = cal.date(byAdding: .day, value: 1, to: start) ?? Date()
        let events = store.events(matching: store.predicateForEvents(withStart: start, end: end, calendars: nil)).map { e in
            PlanEvent(title: e.title ?? "Busy", start: e.startDate, end: e.endDate, allDay: e.isAllDay)
        }
        return .result(dialog: IntentDialog(stringLiteral: DayPlan.brief(for: Date(), events: events, calendar: cal)))
    }
}

struct OloShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: AskOloIntent(), phrases: ["Ask \(.applicationName)", "Ask \(.applicationName) a question"], shortTitle: "Ask Olo", systemImageName: "bubble.left")
        AppShortcut(intent: MyDayIntent(), phrases: ["What is my day like in \(.applicationName)", "\(.applicationName) my day"], shortTitle: "My day", systemImageName: "calendar")
        AppShortcut(intent: OpenQuickAskIntent(), phrases: ["Quick ask \(.applicationName)", "\(.applicationName) quick ask"], shortTitle: "Quick Ask", systemImageName: "mic")
        AppShortcut(intent: TalkToOloIntent(), phrases: ["Talk to \(.applicationName)", "Start a conversation with \(.applicationName)"], shortTitle: "Talk to Olo", systemImageName: "waveform")
        AppShortcut(intent: FactCheckScreenshotIntent(), phrases: ["Fact-check my screenshot with \(.applicationName)", "\(.applicationName) fact-check"], shortTitle: "Fact-check screenshot", systemImageName: "camera.viewfinder")
        AppShortcut(intent: PointAndAskIntent(), phrases: ["Point and ask \(.applicationName)", "\(.applicationName) what is this"], shortTitle: "Point and ask", systemImageName: "camera")
        AppShortcut(intent: SilentAskIntent(), phrases: ["Silent ask \(.applicationName)", "\(.applicationName) silent ask"], shortTitle: "Silent Ask", systemImageName: "keyboard")
        AppShortcut(intent: LiveCheckIntent(), phrases: ["Live check with \(.applicationName)", "\(.applicationName) live check"], shortTitle: "Live check", systemImageName: "checkmark.bubble")
        // My Day, for someone who cannot find their way around an app: "Hey Siri, Olo what day is it".
        AppShortcut(intent: WhatDayIsItIntent(), phrases: ["\(.applicationName) what day is it", "What day is it in \(.applicationName)", "Ask \(.applicationName) what day it is"], shortTitle: "What day is it", systemImageName: "calendar.circle")
        AppShortcut(intent: AskMyDayIntent(), phrases: ["Ask My Day in \(.applicationName) \(\.$question)", "\(.applicationName) my day \(\.$question)", "\(.applicationName) \(\.$question)"], shortTitle: "Ask My Day", systemImageName: "sun.horizon")
    }
}

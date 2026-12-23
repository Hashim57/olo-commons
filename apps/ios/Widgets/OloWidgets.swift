import AppIntents
import ActivityKit
import SwiftUI
import WidgetKit

@main
struct OloWidgetBundle: WidgetBundle {
    var body: some Widget {
        NextUpWidget()
        MyDayWidget()
        OloLiveActivity()
        if #available(iOS 18.0, *) {
            AskOloControl()
        }
    }
}

// MARK: Ask Olo control (iOS 18): one button that opens Quick Ask with the microphone listening.
// Add it in Control Center, put it on the Lock Screen, or choose it for the Action Button.

@available(iOS 18.0, *)
struct AskOloControl: ControlWidget {
    static let kind = "com.helius.olo.AskOloControl"

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: AskOloControl.kind) {
            ControlWidgetButton(action: OpenQuickAskIntent()) {
                Label("Ask Olo", systemImage: "waveform")
            }
        }
        .displayName("Ask Olo")
        .description("Opens Quick Ask, listening for your question.")
    }
}

// MARK: Home Screen widget: what is next, with Olo

struct NextUpEntry: TimelineEntry {
    let date: Date
    let snapshot: OloSnapshot?
}

struct NextUpProvider: TimelineProvider {
    func placeholder(in context: Context) -> NextUpEntry {
        NextUpEntry(date: Date(), snapshot: OloSnapshot(line: "Your day, at a glance.", nextTitle: "Next in your day", nextStart: Date().addingTimeInterval(1800), updated: Date()))
    }
    func getSnapshot(in context: Context, completion: @escaping (NextUpEntry) -> Void) {
        completion(NextUpEntry(date: Date(), snapshot: SharedStore.read()))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<NextUpEntry>) -> Void) {
        let snap = SharedStore.read()
        // Look again when the next event starts, or in an hour.
        let again = snap?.nextStart.flatMap { $0 > Date() ? $0 : nil } ?? Date().addingTimeInterval(3600)
        completion(Timeline(entries: [NextUpEntry(date: Date(), snapshot: snap)], policy: .after(again)))
    }
}

struct NextUpView: View {
    let entry: NextUpEntry
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            OloFace(mood: .idle, size: 44, animated: false)
            Spacer(minLength: 0)
            if let s = entry.snapshot, let title = s.nextTitle, let start = s.nextStart, start > entry.date {
                Text(title).font(.headline).lineLimit(2)
                Text(start, style: .time).font(.subheadline).foregroundStyle(.secondary)
            } else {
                Text(entry.snapshot?.line ?? "Open Olo to see your day.").font(.subheadline).lineLimit(3)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .containerBackground(.fill.tertiary, for: .widget)
    }
}

struct NextUpWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "OloNextUp", provider: NextUpProvider()) { entry in
            NextUpView(entry: entry)
        }
        .configurationDisplayName("Next up")
        .description("The next thing in your day, with Olo.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

// MARK: Live Activity: Olo on the Lock Screen and in the Dynamic Island

struct OloLockView: View {
    let state: OloActivityAttributes.ContentState
    var body: some View {
        HStack(spacing: 12) {
            OloFace(mood: state.mood, size: 52, animated: false)
            VStack(alignment: .leading, spacing: 3) {
                Text(state.line).font(.subheadline.weight(.semibold)).lineLimit(2)
                if let title = state.nextTitle, let start = state.nextStart {
                    HStack(spacing: 4) {
                        Text(title).lineLimit(1)
                        Text(start, style: .relative).monospacedDigit()
                    }
                    .font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(14)
    }
}

struct OloLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: OloActivityAttributes.self) { context in
            OloLockView(state: context.state)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    OloFace(mood: context.state.mood, size: 46, animated: false)
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(context.state.line).font(.subheadline.weight(.semibold)).lineLimit(2)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if let title = context.state.nextTitle, let start = context.state.nextStart {
                        HStack {
                            Text(title).lineLimit(1)
                            Spacer()
                            Text(start, style: .relative).monospacedDigit()
                        }
                        .font(.caption)
                    }
                }
            } compactLeading: {
                OloFace(mood: context.state.mood, size: 22, animated: false)
            } compactTrailing: {
                if let start = context.state.nextStart, start > Date() {
                    Text(start, style: .timer).monospacedDigit().frame(maxWidth: 50)
                } else {
                    Text("Olo").font(.caption2.weight(.semibold))
                }
            } minimal: {
                OloFace(mood: context.state.mood, size: 20, animated: false)
            }
        }
    }
}

// MARK: My Day on the Lock Screen and the Home Screen (23 December 2026)
// What is happening now and what is next in the routine a carer set up, from MyDayShare in the app
// group. Titles and times only.

struct MyDayEntry: TimelineEntry {
    let date: Date
    let share: MyDayShare?
}

struct MyDayProvider: TimelineProvider {
    static let example = MyDayShare(name: "Maggie", steps: [.init(hour: 8, minute: 0, title: "Breakfast"), .init(hour: 10, minute: 30, title: "Walk to the park")],
                                    meds: [], helpName: "Sarah", helpPhone: nil, updated: Date())

    func placeholder(in context: Context) -> MyDayEntry { MyDayEntry(date: Date(), share: Self.example) }
    func getSnapshot(in context: Context, completion: @escaping (MyDayEntry) -> Void) {
        completion(MyDayEntry(date: Date(), share: read() ?? (context.isPreview ? Self.example : nil)))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<MyDayEntry>) -> Void) {
        let share = read()
        let now = Date()
        let cal = Calendar.current
        var dates = [now]
        if let s = share {
            let tomorrow = cal.date(byAdding: .day, value: 1, to: now) ?? now
            dates += (s.changes(on: now) + s.changes(on: tomorrow)).filter { $0 > now }.prefix(24)
        }
        let entries = dates.map { MyDayEntry(date: $0, share: share) }
        completion(Timeline(entries: entries, policy: .after(cal.date(byAdding: .hour, value: 6, to: now) ?? now)))
    }
    private func read() -> MyDayShare? { MyDayShare.from(SharedStore.defaults.data(forKey: MyDayShare.key)) }
}

struct MyDayWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: MyDayEntry

    var body: some View {
        let pos = entry.share?.position(at: entry.date)
        switch family {
        case .accessoryInline:
            if let n = pos?.now { Text("Now: \(n.title)") } else if let n = pos?.next { Text("Next: \(n.title) \(n.shown)") } else { Text("My Day") }
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 0) {
                    Image(systemName: "sun.horizon.fill").font(.caption)
                    Text(pos?.next?.shown ?? "Olo").font(.caption2.weight(.semibold)).minimumScaleFactor(0.6)
                }
            }
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                if let n = pos?.now { Text("Now: \(n.title)").font(.headline).lineLimit(1) }
                if let n = pos?.next { Text("Next: \(n.title)").lineLimit(1); Text(n.shown).foregroundStyle(.secondary) }
                if pos?.now == nil && pos?.next == nil { Text(entry.share == nil ? "Open Olo for My Day" : "Nothing more today").font(.headline) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        default:
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    OloFace(mood: .happy, size: 40, animated: false)
                    if let name = entry.share?.name, !name.isEmpty { Text(name).font(.headline) }
                }
                Spacer(minLength: 0)
                if let n = pos?.now {
                    Text("Now").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Text(n.title).font(.title3.weight(.bold)).lineLimit(2).minimumScaleFactor(0.7)
                }
                if let n = pos?.next {
                    Text("Next at \(n.shown)").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Text(n.title).font(.headline).lineLimit(2)
                }
                if pos?.now == nil && pos?.next == nil { Text(entry.share == nil ? "Open Olo for My Day." : "Nothing more today. Rest well.").font(.headline) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }
}

struct MyDayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "OloMyDay", provider: MyDayProvider()) { entry in
            MyDayWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
                .widgetURL(URL(string: "olo://guide"))
        }
        .configurationDisplayName("My Day")
        .description("What is happening now and what is next, from the day guide.")
        .supportedFamilies([.accessoryRectangular, .accessoryInline, .accessoryCircular, .systemSmall])
    }
}

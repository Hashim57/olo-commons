import Foundation

/// The little of My Day that may be shown outside the app: on the Lock Screen widget and on the
/// Apple Watch. The routine's times and titles, the medicines' names and whether each is due or
/// taken, the person's name and who to call. Written by the app (CareStore) into the app group and
/// sent to the watch; never the profile, photos, notes or the log.
struct MyDayShare: Codable, Equatable {
    struct Step: Codable, Equatable, Hashable {
        var hour: Int
        var minute: Int
        var title: String
        var minutes: Int { hour * 60 + minute }
        var shown: String { String(format: "%02d:%02d", hour, minute) }
    }
    struct Med: Codable, Equatable, Identifiable, Hashable {
        var id: String
        var name: String
        var dose: String?
        var dueNow: Bool
        var takenToday: Bool
        /// "20:00", the next time today it is due, if any.
        var nextTime: String?
    }
    var name: String
    var steps: [Step]
    var meds: [Med]
    var helpName: String?
    var helpPhone: String?
    var updated: Date

    static let key = "olo.myday.v1"

    func data() -> Data? { try? JSONEncoder().encode(self) }
    static func from(_ data: Data?) -> MyDayShare? { data.flatMap { try? JSONDecoder().decode(MyDayShare.self, from: $0) } }

    /// The step happening now (started within the last three hours) and the next one, as My Day says it.
    func position(at date: Date, calendar: Calendar = .current) -> (now: Step?, next: Step?) {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        let m = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        let sorted = steps.sorted { $0.minutes < $1.minutes }
        let current = sorted.last { $0.minutes <= m && m - $0.minutes < 180 }
        let next = sorted.first { $0.minutes > m }
        return (current, next)
    }

    /// The times in a day at which what the widget shows changes.
    func changes(on day: Date, calendar: Calendar = .current) -> [Date] {
        let start = calendar.startOfDay(for: day)
        var out: [Date] = []
        for s in steps {
            if let d = calendar.date(byAdding: .minute, value: s.minutes, to: start) { out.append(d) }
            if let d = calendar.date(byAdding: .minute, value: s.minutes + 180, to: start) { out.append(d) }
        }
        return out.sorted()
    }
}

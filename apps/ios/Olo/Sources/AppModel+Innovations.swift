import Foundation
import OloKit

/// One time the calendar went with a question, kept on this iPhone for What Olo knows about me.
struct CalendarShare: Codable, Equatable, Identifiable {
    var id = UUID()
    var at: Date
    var question: String
}

extension AppModel {
    // MARK: The calendar share log

    static let calendarSharesKey = "olo.calendarShares"

    /// The last 30 times the calendar went with a question, newest first. Kept only on this iPhone.
    var calendarShares: [CalendarShare] {
        guard let data = UserDefaults.standard.data(forKey: AppModel.calendarSharesKey),
              let list = try? JSONDecoder().decode([CalendarShare].self, from: data) else { return [] }
        return list
    }

    func recordCalendarShare(_ question: String) {
        // A private question is logged without its words: the log is on this iPhone, but private means private.
        let label = isPrivate ? "A private question" : String(question.trimmingCharacters(in: .whitespacesAndNewlines).prefix(120))
        let list = [CalendarShare(at: Date(), question: label)] + calendarShares
        if let data = try? JSONEncoder().encode(Array(list.prefix(30))) { UserDefaults.standard.set(data, forKey: AppModel.calendarSharesKey) }
        objectWillChange.send()
    }

    func clearCalendarShares() {
        UserDefaults.standard.removeObject(forKey: AppModel.calendarSharesKey)
        objectWillChange.send()
    }

    // MARK: Prove it

    /// The question an answer replied to: the user bubble just before it.
    func question(before id: UUID) -> String? {
        guard let i = items.firstIndex(where: { $0.id == id }), i > 0, items[i - 1].role == "user" else { return nil }
        return items[i - 1].text
    }

    // MARK: Watched claims

    /// When Olo opens: if the evidence moved for a claim being watched, say so at the top of the chat.
    func checkWatchedClaims() async {
        guard signedIn, let monitors = try? await api.listMonitors() else { return }
        let changed = monitors.filter { $0.active && $0.hasChanged }
        guard !changed.isEmpty else { return }
        let first = changed[0]
        let note = first.changeNote.map { " " + $0 } ?? ""
        banner = changed.count == 1
            ? "The evidence changed for a claim you watch: \"\(first.claim)\".\(note) See Settings, What Olo knows about me."
            : "The evidence changed for \(changed.count) claims you watch, starting with \"\(first.claim)\". See Settings, What Olo knows about me."
    }
}

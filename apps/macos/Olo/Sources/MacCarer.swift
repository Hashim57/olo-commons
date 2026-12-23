import OloKit
import SwiftUI

/// People I Look After on the Mac: the carer's side of the carer link (OloKit CarerLink.swift). Paste
/// the invite from the person's iPhone; updates are fetched from helius-olo.io and opened here with the
/// key, which stays in this Mac's Keychain. Refreshed every minute while the panel is open.
@MainActor
final class MacCarerFollow: ObservableObject {
    static let shared = MacCarerFollow()
    private static let account = "olo.carer.following"
    struct Person: Codable, Identifiable, Equatable { var secret: CarerSecret; var name: String?; var id: String { secret.token } }
    struct Item: Identifiable { let id: Int; let event: CarerEvent; let alert: Bool }
    @Published private(set) var people: [Person] = []
    @Published private(set) var states: [String: CarerState] = [:]
    @Published private(set) var events: [String: [Item]] = [:]
    private let api = OloAPI()

    init() {
        if let raw = Keychain.read(Self.account), let data = raw.data(using: .utf8),
           let list = try? JSONDecoder().decode([Person].self, from: data) { people = list }
    }

    private func store() {
        if let data = try? JSONEncoder().encode(people) { Keychain.write(Self.account, String(decoding: data, as: UTF8.self)) }
    }

    func follow(_ s: CarerSecret) {
        if !people.contains(where: { $0.secret == s }) { people.append(Person(secret: s)); store() }
        Task { await refresh() }
    }

    func unfollow(_ p: Person) {
        people.removeAll { $0.id == p.id }
        store()
    }

    func refresh() async {
        for p in people {
            guard let r = try? await api.carerRead(p.secret) else { continue }
            if let box = r.state, let st = CarerSeal.open(box, key: p.secret.key, as: CarerState.self) {
                states[p.id] = st
                if let i = people.firstIndex(where: { $0.id == p.id }), people[i].name != st.name { people[i].name = st.name; store() }
            }
            events[p.id] = r.events.reversed().compactMap { item in
                CarerSeal.open(item.box, key: p.secret.key, as: CarerEvent.self).map { Item(id: item.id, event: $0, alert: item.kind == "alert") }
            }
        }
    }
}

struct MacCarerPanel: View {
    @ObservedObject private var follow = MacCarerFollow.shared
    @State private var paste = ""
    @State private var problem: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 16) {
                    OloCharacter(size: 90)
                    VStack(alignment: .leading) {
                        Text("People I Look After").font(.largeTitle.weight(.bold))
                        Text("Their day with Olo, shared from their iPhone. Locked on their phone and opened only here.").foregroundStyle(.secondary)
                    }
                }
                ForEach(follow.people) { p in person(p) }
                VStack(alignment: .leading, spacing: 8) {
                    Text(follow.people.isEmpty ? "Follow Someone's Day" : "Add Someone Else").font(.title2.weight(.bold))
                    Text("On their iPhone: My Day, For carers, Share with a carer. Paste the link it sends here.").foregroundStyle(.secondary)
                    HStack {
                        TextField("https://helius-olo.io/carer#v1...", text: $paste).textFieldStyle(.roundedBorder)
                        Button("Add") {
                            if let s = CarerSecret.parse(paste) { follow.follow(s); paste = ""; problem = nil }
                            else { problem = "That is not a carer invite. It starts with https://helius-olo.io/carer#v1." }
                        }
                        .disabled(paste.isEmpty)
                    }
                    if let problem { Text(problem).foregroundStyle(.red) }
                }
                .padding(18).background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 16))
            }
            .padding(28)
        }
        .task {
            while !Task.isCancelled {
                await follow.refresh()
                guard (try? await Task.sleep(for: .seconds(60))) != nil else { return }
            }
        }
    }

    private func person(_ p: MacCarerFollow.Person) -> some View {
        let s = follow.states[p.id]
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(s?.name ?? p.name ?? "Someone You Look After", systemImage: "heart.fill").font(.title.weight(.bold))
                Spacer()
                Button("Stop Following", role: .destructive) { follow.unfollow(p) }
            }
            if let s {
                if let n = s.now { Text("Now: \(n)").font(.title3.weight(.semibold)) }
                if let n = s.next { Text("Next: \(n.title) at \(n.time)").font(.title3) }
                if s.tasksTotal > 0 { Text("Ticked \(s.tasksDone) of \(s.tasksTotal) things to do") }
                Text("Asked Olo \(s.questions) question\(s.questions == 1 ? "" : "s") today\(s.topTopic.map { ", mostly about \($0)" } ?? "")")
                if s.help > 0 { Text("Pressed Help \(s.help == 1 ? "once" : "\(s.help) times")").foregroundStyle(.red).bold() }
                if s.scamWarnings > 0 { Text("Olo warned about a possible scam").foregroundStyle(.orange).bold() }
                ForEach(Array(s.doses.enumerated()), id: \.offset) { _, d in
                    Label("\(d.name) at \(d.time): \(d.state == "taken" ? "taken at \(d.at ?? "")" : (d.state == "due" ? "not taken yet" : "later"))",
                          systemImage: d.state == "taken" ? "checkmark.circle.fill" : (d.state == "due" ? "exclamationmark.triangle.fill" : "clock"))
                        .foregroundStyle(d.state == "taken" ? .green : (d.state == "due" ? .orange : .secondary))
                }
            } else {
                Text("Nothing shared yet. Updates arrive while My Day is open on their phone.").foregroundStyle(.secondary)
            }
            ForEach(Array((follow.events[p.id] ?? []).prefix(15))) { item in
                Text(item.event.text).fontWeight(item.alert ? .semibold : .regular).foregroundStyle(item.alert ? .red : .primary)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 16))
    }
}

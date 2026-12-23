import CoreLocation
import OloKit
import SwiftUI
import UIKit

/// What Olo calls the person: the name set in Settings, else the name on My Day.
@MainActor
enum PersonNaming {
    static func current(_ guide: CareStore?) -> String? {
        PersonName.stored() ?? guide.flatMap { $0.profile.isSetUp ? $0.profile.callName : nil }
    }
}

/// Under a message that reads as the person being in danger now (OloKit Safety): Olo asks if they are all
/// right, by name, and offers the people to call in the country the iPhone is in (when location is already
/// allowed, read once on the iPhone and never sent) or the country in its settings. The answer is never
/// blocked or changed.
struct SafetyCard: View {
    @EnvironmentObject var guide: CareStore
    let kind: Safety.Kind
    @State private var located: String?

    private var country: String? { Safety.country(located: located) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(Safety.question(for: kind, name: PersonNaming.current(guide)), systemImage: "heart.circle.fill")
                .font(.callout.weight(.semibold)).foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
            // Someone with a day guide who is lost: their carer first.
            if kind == .lost, let name = guide.profile.helpName, let phone = guide.profile.helpPhone, let url = DayGuideView.call(phone) {
                callButton(title: "Call \(name)", detail: "from My Day", url: url, tint: .green)
            }
            ForEach(Safety.lines(for: kind, country: country), id: \.number) { line in
                if let url = URL(string: "tel://\(line.dial)") {
                    callButton(title: "\(line.name): \(line.number)", detail: line.detail, url: url, tint: line == Safety.emergency(country) ? .red : .accentColor)
                }
            }
            if kind == .scam && Safety.lines(for: .scam, country: country).isEmpty {
                Text("Call your bank on the number on the back of your card, from another phone if you can.").font(.footnote).foregroundStyle(.secondary)
            }
            Text(country.map { "Numbers for \(Locale.current.localizedString(forRegionCode: $0) ?? $0)." } ?? "112 reaches the emergency services from a mobile in most countries.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.pink.opacity(0.1), in: RoundedRectangle(cornerRadius: 14))
        .task {
            // Only when location is already allowed: a person in trouble is never stopped by a permission prompt.
            let locator = LocationOnce()
            guard locator.allowed, let here = await locator.current(),
                  let code = try? await CLGeocoder().reverseGeocodeLocation(here).first?.isoCountryCode else { return }
            located = code
        }
    }

    private func callButton(title: String, detail: String, url: URL, tint: Color) -> some View {
        Button { UIApplication.shared.open(url) } label: {
            HStack {
                Image(systemName: "phone.fill")
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.subheadline.weight(.semibold))
                    Text(detail).font(.caption).opacity(0.85)
                }
                Spacer()
            }
            .padding(.horizontal, 12).padding(.vertical, 9)
            .foregroundStyle(.white)
            .background(tint, in: RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
    }
}

/// Zeus beside Olo's name at the top of the chat, as a model sits beside an assistant's name: the version
/// checking answers now, and a tap for what Zeus is and how it measures. Helius's own way of showing it:
/// Olo answers, Zeus checks.
struct ZeusBadge: View {
    @EnvironmentObject var model: AppModel
    @State private var status: ZeusStatus?
    @State private var open = false

    var body: some View {
        Button { open = true } label: {
            HStack(spacing: 6) {
                Text(model.isPrivate ? "Private chat" : "Olo").font(.headline)
                HStack(spacing: 3) {
                    Image(systemName: "bolt.fill").font(.caption2)
                    Text(status?.badge ?? "Zeus").font(.caption.weight(.semibold))
                }
                .padding(.horizontal, 7).padding(.vertical, 3)
                .foregroundStyle(status?.zeusServing == false ? Color.secondary : Color.black)
                .background(Capsule().fill(status?.zeusServing == false ? Color(.tertiarySystemFill) : Color(red: 0.98, green: 0.82, blue: 0.3)))
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Olo, checked by \(status?.badge ?? "Zeus")")
        .accessibilityHint("Shows what Zeus is and how it is measured")
        .task { status = await model.api.zeusStatus() }
        .sheet(isPresented: $open) { ZeusPanel(status: status) }
    }
}

struct ZeusPanel: View {
    let status: ZeusStatus?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 14) {
                        ZStack {
                            Circle().fill(Color(red: 0.98, green: 0.82, blue: 0.3)).frame(width: 56, height: 56)
                            Image(systemName: "bolt.fill").font(.title2).foregroundStyle(.black)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(status?.badge ?? "Zeus").font(.title2.weight(.bold))
                            Text(status?.zeusServing == true ? "Checking every answer now" : "Resting: another checker reads answers until Zeus is back")
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 6)
                }
                Section("What Zeus does") {
                    Text(ZeusStatus.about).fixedSize(horizontal: false, vertical: true)
                    Label("Supported: a source says it", systemImage: "checkmark.seal.fill").foregroundStyle(.green)
                    Label("Contradicted: a source says otherwise", systemImage: "xmark.seal.fill").foregroundStyle(.red)
                    Label("Not covered: no source says it either way", systemImage: "questionmark.circle").foregroundStyle(.orange)
                }
                if let s = status, s.zeusServing {
                    Section("This version, as measured") {
                        if let line = s.scoreLine { Text(line) }
                        if let date = s.date { LabeledContent("Trained", value: date) }
                        Text("Measured on claims kept apart from its training. New versions are trained every day and only take over when they measure at least as well.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                Section {
                    Link("Every version's scores", destination: URL(string: "https://github.com/Hashim57/olo-commons/blob/main/zeus/STATUS.md")!)
                    Link("Olo Commons, what Zeus learns from", destination: URL(string: "https://heliusnetwork.app/olo")!)
                }
            }
            .navigationTitle("Zeus")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}

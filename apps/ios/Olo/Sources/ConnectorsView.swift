import OloKit
import SwiftUI
import UIKit

/// Connected accounts, the same as the Mac: Google Calendar, read only, through the olo-connect function on
/// Olo's own Supabase project (OloKit CalendarConnect). Connect opens Google's consent page in the browser; Google sends the
/// browser back to olo://connected, and this screen checks the status until the account appears. Tokens
/// never reach the phone. When a question is about your day, the app asks for that day's events (times and
/// titles only) and sends them with the question, alongside the calendar on this iPhone.
struct ConnectorsView: View {
    @EnvironmentObject var model: AppModel
    @State private var list: ConnectorList?
    @State private var loading = false
    @State private var problem: String?
    @State private var note: String?
    @State private var waiting = false

    var body: some View {
        List {
            Section {
                Text("Accounts Olo may read on your behalf when you ask about them. Read only. Nothing is read until a question about your day calls for it, and the question shows that your calendar was used.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            if let problem { Section { Text(problem).foregroundStyle(.secondary) } }
            if let l = list {
                Section("Google") { google(l) }
                if l.google != nil && l.google?.brokenReason == nil {
                    Section("Try asking") {
                        ForEach(ConnectorsView.examples, id: \.self) { q in
                            Button(q) { model.ask(q); note = "Asked. Open the Olo tab for the answer." }
                        }
                    }
                }
            }
            Section {
                if waiting { Label("Waiting for Google to finish in your browser", systemImage: "hourglass").font(.footnote).foregroundStyle(.secondary) }
                if let note { Text(note).font(.footnote).foregroundStyle(.secondary) }
                Button("Refresh") { Task { await load() } }.disabled(loading)
            } footer: {
                Text("Olo never sends email. A draft it writes opens in Mail for you to read and send yourself.")
            }
        }
        .navigationTitle("Connectors")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await load() }
        .task { await load() }
        .onChange(of: model.connectorReturns) { _, _ in Task { await load() } }
    }

    static let examples = ["What is in my calendar today?", "When am I free tomorrow?", "How busy is my week?"]

    @ViewBuilder private func google(_ l: ConnectorList) -> some View {
        if let g = l.google {
            VStack(alignment: .leading, spacing: 3) {
                Text(g.account)
                Text(g.scopesLine).font(.caption).foregroundStyle(.secondary)
                if let broken = g.brokenReason { Text("Needs reconnecting: \(broken)").font(.caption).foregroundStyle(.orange) }
            }
            if g.brokenReason != nil { Button("Reconnect") { Task { await connect() } }.disabled(waiting) }
            Button("Disconnect", role: .destructive) { Task { await disconnect() } }
        } else {
            Text("Google Calendar, read only. Only times and titles are read: no descriptions, places or guests.").font(.subheadline).foregroundStyle(.secondary)
            Button("Connect Google") { Task { await connect() } }
                .disabled(!l.available || !l.googleConfigured || waiting)
            if !l.available {
                Text("Connectors are not switched on on the server yet.").font(.caption).foregroundStyle(.secondary)
            } else if !l.googleConfigured {
                Text("Google is not set up on this server yet.").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func load() async {
        guard model.api.token != nil else { problem = "Sign in to manage connectors."; return }
        loading = true
        defer { loading = false }
        do {
            let fresh = try await model.connect.status()
            list = fresh
            remember(fresh)
            problem = nil
        } catch let e as CalendarConnect.Failure where e.isMissing {
            problem = "Google Calendar is not switched on on the server yet."
        } catch {
            problem = error.localizedDescription
        }
    }

    /// Opens the consent page in the browser and checks for the connection for up to three minutes.
    private func connect() async {
        guard model.signedIn else { note = "Sign in first, so the account is tied to yours."; model.showSignIn = true; return }
        do {
            let url = try await model.connect.start()
            guard LinkPolicy.isSafeExternal(url) else { return }
            _ = await UIApplication.shared.open(url)
            waiting = true
            defer { waiting = false }
            let before = list?.google?.account
            for _ in 0..<60 {
                try await Task.sleep(nanoseconds: 3_000_000_000)
                if let fresh = try? await model.connect.status() {
                    list = fresh
                    remember(fresh)
                    if let g = fresh.google, g.brokenReason == nil, g.account != before || before == nil {
                        note = "Google Calendar connected. Ask about your day."
                        return
                    }
                }
            }
            note = "Google did not finish. Try again, and complete the consent page in your browser."
        } catch {
            note = "Could not start: \(error.localizedDescription)"
        }
    }

    /// A question about the day asks Google only when a working connection is known.
    private func remember(_ l: ConnectorList) {
        UserDefaults.standard.set(l.google != nil && l.google?.brokenReason == nil, forKey: AppModel.googleLinkedKey)
    }

    private func disconnect() async {
        do {
            try await model.connect.disconnect()
            UserDefaults.standard.set(false, forKey: AppModel.googleLinkedKey)
            await load()
            note = "Disconnected. Olo can no longer read that calendar, and Google has been told to forget the access."
        } catch {
            note = "Could not disconnect: \(error.localizedDescription)"
        }
    }
}

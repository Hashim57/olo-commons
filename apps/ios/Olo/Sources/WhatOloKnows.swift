import AVFoundation
import CoreLocation
import CoreMotion
import EventKit
import OloKit
import Photos
import Speech
import SwiftUI

/// What Olo knows about me (10 December 2026): everything Olo can see on this iPhone, everything it
/// has been sent and kept, and a way to take each one back, on one screen. Permissions, the times the
/// calendar went with a question, memories, watched claims, Google Calendar and private places.
struct WhatOloKnowsView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var calendar: CalendarBridge
    @EnvironmentObject var places: PrivatePlaces
    @State private var memories: [Memory] = []
    @State private var memoryEnabled = true
    @State private var monitors: [Monitor] = []
    @State private var google: Connection?
    @State private var loaded = false
    @State private var problem: String?

    var body: some View {
        List {
            Section {
                row("Calendar", calendar.eventsAllowed, "Read on this iPhone. Times and titles go with a question about your day.")
                row("Reminders", calendar.remindersAllowed, "Read on this iPhone. Today's go with a question about your day.")
                row("Microphone and speech", AVAudioApplication.shared.recordPermission == .granted && SFSpeechRecognizer.authorizationStatus() == .authorized,
                    "Only while Olo shows it is listening. Audio is never recorded or kept.")
                row("Photos", [.authorized, .limited].contains(PHPhotoLibrary.authorizationStatus(for: .readWrite)),
                    "Only the screenshot or photo you pick, read on this iPhone. Only its text is sent.")
                row("Camera", AVCaptureDevice.authorizationStatus(for: .video) == .authorized, "Only for Point and ask. The photo stays on this iPhone.")
                row("Location", [.authorizedWhenInUse, .authorizedAlways].contains(CLLocationManager().authorizationStatus),
                    "Only for private places, checked on this iPhone, never sent.")
                row("Head motion (AirPods)", CMHeadphoneMotionManager.authorizationStatus() == .authorized, "Only for answering with a nod, read on this iPhone.")
                if let url = URL(string: UIApplication.openSettingsURLString) { Link("Change in Settings", destination: url) }
            } header: { Text("What Olo can see on this iPhone") }

            Section {
                let shares = model.calendarShares
                if shares.isEmpty { Text("Your calendar has not been sent with a question yet.").foregroundStyle(.secondary) }
                ForEach(shares) { s in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(s.question).lineLimit(2)
                        Text(s.at.formatted(date: .abbreviated, time: .shortened)).font(.footnote).foregroundStyle(.secondary)
                    }
                }
                if !shares.isEmpty { Button("Clear this list", role: .destructive) { model.clearCalendarShares() } }
            } header: { Text("When your calendar was sent") } footer: {
                Text("The last 30 times, kept only on this iPhone. Turn off Use my calendar in Settings to stop it.")
            }

            Section {
                if !model.signedIn {
                    Text("Sign in to see what Olo remembers and watches for you.").foregroundStyle(.secondary)
                } else if !loaded {
                    ProgressView()
                } else {
                    if memories.isEmpty { Text(memoryEnabled ? "Olo has not remembered anything about you." : "Memory is off.").foregroundStyle(.secondary) }
                    ForEach(memories) { m in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(m.content)
                            Text(m.status == "approved" ? m.category.capitalized : "\(m.category.capitalized), waiting for your approval").font(.footnote).foregroundStyle(.secondary)
                        }
                        .swipeActions { Button("Forget", role: .destructive) { forget(m) } }
                    }
                }
            } header: { Text("What Olo remembers") } footer: {
                Text("Swipe left to forget one. Private chats never add anything here.")
            }

            if model.signedIn && loaded {
                Section {
                    if monitors.isEmpty { Text("You are not watching any claims. Choose Watch these claims under an answer.").foregroundStyle(.secondary) }
                    ForEach(monitors) { m in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(m.claim).lineLimit(3)
                            Text(m.hasChanged ? "Evidence changed. \(m.changeNote ?? "")" : "Checked \(m.intervalLine)").font(.footnote)
                                .foregroundStyle(m.hasChanged ? Color.orange : .secondary)
                        }
                        .swipeActions { Button("Stop", role: .destructive) { unwatch(m) } }
                    }
                } header: { Text("Claims Olo watches for you") } footer: {
                    Text("Zeus rechecks each one and tells you here and in the chat when the evidence changes. Swipe left to stop.")
                }
            }

            Section {
                if let google {
                    LabeledContent("Google Calendar", value: google.account)
                    Button("Disconnect Google Calendar", role: .destructive) { disconnect() }
                } else {
                    Text("No accounts connected.").foregroundStyle(.secondary)
                }
            } header: { Text("Connected accounts") }

            Section {
                NavigationLink { PrivatePlacesView() } label: {
                    LabeledContent("Private places", value: places.places.isEmpty ? "None" : "\(places.places.count)")
                }
            } footer: { Text("Places where every chat is private by itself.") }

            if let problem { Section { Text(problem).font(.footnote).foregroundStyle(.red) } }
        }
        .navigationTitle("What Olo knows")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .refreshable { await load() }
    }

    private func row(_ title: String, _ on: Bool, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title)
                Spacer()
                Text(on ? "Allowed" : "Off").foregroundStyle(on ? Color.green : .secondary)
            }
            Text(detail).font(.footnote).foregroundStyle(.secondary)
        }
    }

    private func load() async {
        calendar.refreshStatus()
        guard model.signedIn else { loaded = true; return }
        problem = nil
        if let list = try? await model.api.listMemories() { memories = list.memories; memoryEnabled = list.enabled }
        if let list = try? await model.api.listMonitors() { monitors = list.filter(\.active) }
        if let status = try? await model.connect.status() { google = status.google } else { google = nil }
        loaded = true
    }

    private func forget(_ m: Memory) {
        Task {
            do { try await model.api.deleteMemory(id: m.id); memories.removeAll { $0.id == m.id } } catch { problem = "That memory could not be forgotten just now." }
        }
    }

    private func unwatch(_ m: Monitor) {
        Task {
            do { try await model.api.unwatch(monitorId: m.id); monitors.removeAll { $0.id == m.id } } catch { problem = "Olo could not stop watching that claim just now." }
        }
    }

    private func disconnect() {
        Task {
            do {
                try await model.connect.disconnect()
                google = nil
                UserDefaults.standard.set(false, forKey: AppModel.googleLinkedKey)
            } catch { problem = "Google Calendar could not be disconnected just now." }
        }
    }
}

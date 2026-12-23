import AppKit
import OloKit
import PDFKit
import SwiftUI
import UserNotifications

// Tasks from your iPhone (23 December 2026): the iPhone (or helius-olo.io/mac) asks Olo to do something on
// this Mac. Nothing happens until "Let my iPhone send tasks" is on here, and then nothing happens until the
// person presses Allow on each task. Olo works only inside the folders chosen here (kept as security-scoped
// bookmarks: the app is sandboxed), and a task is one of five kinds (OloKit DeviceTask), never a command.

@MainActor
final class MacTaskRunner: ObservableObject {
    static let shared = MacTaskRunner()
    private static let enabledKey = "olo.macTasks.enabled"
    private static let foldersKey = "olo.macTasks.folders"

    @Published var enabled: Bool { didSet { UserDefaults.standard.set(enabled, forKey: Self.enabledKey); if enabled { poke() } } }
    @Published private(set) var folders: [URL] = []
    @Published private(set) var waiting: [DeviceTask] = []
    @Published private(set) var recent: [DeviceTask] = []
    @Published private(set) var working: Int?
    private var api: () -> OloAPI = { OloAPI() }
    private var loop: Task<Void, Never>?
    private var told: Set<Int> = []

    init() {
        enabled = UserDefaults.standard.bool(forKey: Self.enabledKey)
        folders = (UserDefaults.standard.array(forKey: Self.foldersKey) as? [Data] ?? []).compactMap { data in
            var stale = false
            return try? URL(resolvingBookmarkData: data, options: .withSecurityScope, relativeTo: nil, bookmarkDataIsStale: &stale)
        }
    }

    /// Starts looking for tasks every 20 seconds while Olo runs.
    func start(api: @escaping () -> OloAPI) {
        self.api = api
        guard loop == nil else { return }
        loop = Task { [weak self] in
            while !Task.isCancelled {
                await self?.collect()
                guard (try? await Task.sleep(for: .seconds(20))) != nil else { return }
            }
        }
    }

    func poke() { Task { await collect() } }

    private var device: String { Host.current().localizedName ?? "Mac" }

    func collect() async {
        let client = api()
        guard enabled, client.token != nil else { waiting = []; return }
        if let list = try? await client.collectTasks(device: device) {
            waiting = list
            for t in list where !told.contains(t.id) {
                told.insert(t.id)
                let c = UNMutableNotificationContent()
                c.title = "Your iPhone asks Olo"
                c.body = t.description + " Open Olo to allow it."
                try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "olo.task.\(t.id)", content: c, trigger: nil))
            }
        }
        if let all = try? await client.tasks() { recent = Array(all.filter { !$0.isOpen }.prefix(10)) }
    }

    func addFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Let Olo Use This Folder"
        guard panel.runModal() == .OK, let url = panel.url,
              let data = try? url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil) else { return }
        var saved = UserDefaults.standard.array(forKey: Self.foldersKey) as? [Data] ?? []
        saved.append(data)
        UserDefaults.standard.set(saved, forKey: Self.foldersKey)
        folders.append(url)
    }

    func removeFolder(_ url: URL) {
        guard let i = folders.firstIndex(of: url) else { return }
        folders.remove(at: i)
        var saved = UserDefaults.standard.array(forKey: Self.foldersKey) as? [Data] ?? []
        if i < saved.count { saved.remove(at: i) }
        UserDefaults.standard.set(saved, forKey: Self.foldersKey)
    }

    func decline(_ t: DeviceTask) async {
        try? await api().reportTask(t.id, state: "declined")
        waiting.removeAll { $0.id == t.id }
        await collect()
    }

    func allow(_ t: DeviceTask) async {
        let client = api()
        working = t.id
        defer { working = nil }
        try? await client.reportTask(t.id, state: "running")
        do {
            let result = try await perform(t, client: client)
            try? await client.reportTask(t.id, state: "done", result: result)
        } catch {
            try? await client.reportTask(t.id, state: "failed", result: error.localizedDescription)
        }
        waiting.removeAll { $0.id == t.id }
        await collect()
    }

    // MARK: Doing it

    private struct Problem: LocalizedError { let errorDescription: String? }

    private func perform(_ t: DeviceTask, client: OloAPI) async throws -> String {
        switch t.kind {
        case .open:
            guard let url = MacTaskWork.safeURL(t.request) else { throw Problem(errorDescription: "Only web addresses open on the Mac.") }
            NSWorkspace.shared.open(url)
            return "Opened \(url.absoluteString) on \(device)."
        case .write:
            guard let folder = folders.first else { throw Problem(errorDescription: "Choose a folder for Olo on the Mac first.") }
            let text = try await client.answerOnce(MacTaskWork.writePrompt(t.request))
            let name = MacTaskWork.fileName(for: t.request)
            try withAccess(folder) {
                let dir = folder.appendingPathComponent("Olo", isDirectory: true)
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                try text.write(to: dir.appendingPathComponent(name), atomically: true, encoding: .utf8)
            }
            return "Saved \"\(name)\" in \(folder.lastPathComponent)/Olo on \(device).\n\n\(text.prefix(1500))"
        case .find:
            let hits = matches(for: t.request, limit: 15)
            guard !hits.isEmpty else { return "No files about \"\(t.request)\" in the folders Olo may use." }
            return "Found \(hits.count) file\(hits.count == 1 ? "" : "s") on \(device):\n" + hits.map { "\u{2022} \($0.name), in \($0.folder)" }.joined(separator: "\n")
        case .summarise:
            guard let best = matches(for: t.request, limit: 1, needText: true).first, let text = best.text else {
                throw Problem(errorDescription: "No readable file like \"\(t.request)\" in the folders Olo may use.")
            }
            return "\(best.name):\n\n" + (try await client.answerOnce(MacTaskWork.summarisePrompt(name: best.name, text: text)))
        case .ask:
            let files = matches(for: t.request, limit: 4, needText: true).compactMap { m in m.text.map { (name: m.name, text: String($0.prefix(8000))) } }
            guard !files.isEmpty else { throw Problem(errorDescription: "No files in the folders Olo may use seem to answer that.") }
            return try await client.answerOnce(MacTaskWork.askPrompt(question: t.request, files: files))
        }
    }

    private func withAccess<T>(_ url: URL, _ body: () throws -> T) rethrows -> T {
        let ok = url.startAccessingSecurityScopedResource()
        defer { if ok { url.stopAccessingSecurityScopedResource() } }
        return try body()
    }

    private struct Match { let name: String; let folder: String; let score: Int; let text: String? }

    /// Files in the chosen folders that match the words, best first. Names count most; small readable
    /// files are read too. At most 4,000 files are looked at.
    private func matches(for request: String, limit: Int, needText: Bool = false) -> [Match] {
        let terms = MacTaskWork.terms(request)
        guard !terms.isEmpty else { return [] }
        var out: [Match] = []
        var seen = 0
        for folder in folders {
            withAccess(folder) {
                guard let e = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey], options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return }
                for case let url as URL in e {
                    seen += 1
                    if seen > 4000 { break }
                    guard (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { continue }
                    let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                    let text = size < 3_000_000 ? Self.readText(url) : nil
                    let score = MacTaskWork.score(name: url.lastPathComponent, text: text.map { String($0.prefix(20000)) }, terms: terms)
                    if score > 0, !needText || text != nil {
                        out.append(Match(name: url.lastPathComponent, folder: url.deletingLastPathComponent().lastPathComponent, score: score, text: text.map { String($0.prefix(30000)) }))
                    }
                }
            }
        }
        return Array(out.sorted { $0.score > $1.score }.prefix(limit))
    }

    static func readText(_ url: URL) -> String? {
        let ext = url.pathExtension.lowercased()
        if ["txt", "md", "markdown", "csv", "json", "swift", "py", "js", "ts", "html", "xml", "yml", "yaml", "log"].contains(ext) {
            return try? String(contentsOf: url, encoding: .utf8)
        }
        if ["rtf", "rtfd", "doc", "docx", "odt"].contains(ext) {
            return (try? NSAttributedString(url: url, options: [:], documentAttributes: nil))?.string
        }
        if ext == "pdf" { return PDFDocument(url: url)?.string }
        return nil
    }
}

struct MacTasksPanel: View {
    @ObservedObject private var runner = MacTaskRunner.shared

    var body: some View {
        Form {
            Section {
                Toggle("Let my iPhone send tasks", isOn: $runner.enabled)
            } footer: {
                Text("From Olo on your iPhone (Settings, Your Mac) or helius-olo.io/mac, signed in to this account. Each task waits here until you press Allow.")
            }
            Section {
                ForEach(runner.folders, id: \.self) { url in
                    HStack {
                        Label(url.lastPathComponent, systemImage: "folder")
                        Spacer()
                        Button("Remove") { runner.removeFolder(url) }.buttonStyle(.borderless)
                    }
                }
                Button("Add a Folder...") { runner.addFolder() }
            } header: { Text("Folders Olo may use") } footer: {
                Text("Olo finds and reads files only in these folders, and saves documents it writes in an Olo folder inside the first one.")
            }
            if !runner.waiting.isEmpty {
                Section("Waiting for you") {
                    ForEach(runner.waiting) { t in
                        VStack(alignment: .leading, spacing: 8) {
                            Label(t.description, systemImage: t.kind.symbol).font(.headline)
                            HStack {
                                Button("Allow") { Task { await runner.allow(t) } }.buttonStyle(.borderedProminent).disabled(runner.working != nil)
                                Button("Decline") { Task { await runner.decline(t) } }.disabled(runner.working != nil)
                                if runner.working == t.id { ProgressView().controlSize(.small) }
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
            if !runner.recent.isEmpty {
                Section("Done lately") {
                    ForEach(runner.recent) { t in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(t.description).font(.subheadline.weight(.semibold))
                            Text(t.stateLine).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .task { await runner.collect() }
    }
}

/// "Tidy with Olo" in the library: files conversations into projects and folders, with Undo.
struct MacOrganiseRow: View {
    @Environment(AppModel.self) private var model
    @State private var result: OrganiseResult?
    @State private var working = false
    @State private var undone = false
    private static let lastKey = "olo.organise.last"

    var body: some View {
        Group {
            if let r = result, !r.moves.isEmpty, !undone {
                VStack(alignment: .leading, spacing: 2) {
                    Text(r.summary).font(.caption)
                    if let batch = r.batchId {
                        Button("Undo") { Task { _ = try? await model.api.undoOrganise(batch); undone = true; await model.refreshConversations() } }
                            .buttonStyle(.link).font(.caption)
                    }
                }
            } else {
                Button { Task { await run() } } label: {
                    Label(working ? "Tidying..." : (undone ? "Put back" : "Tidy with Olo"), systemImage: "sparkles")
                }
                .buttonStyle(.plain)
                .disabled(working)
                .help("Olo files conversations into your projects and folders by topic, and learns from where you move things.")
            }
        }
        .task {
            let last = UserDefaults.standard.double(forKey: Self.lastKey)
            if model.api.token != nil, Date().timeIntervalSince1970 - last > 6 * 3600 { await run() }
        }
    }

    private func run() async {
        guard model.api.token != nil, !working else { return }
        working = true
        defer { working = false }
        guard let r = try? await model.api.organise() else { return }
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: Self.lastKey)
        result = r
        undone = false
        if !r.moves.isEmpty { await model.refreshConversations() }
    }
}

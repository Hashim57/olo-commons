import OloKit
import SwiftUI
import UIKit

/// The braille pad: a screen of virtual braille dots, for talking to Olo by touch.
///
/// Write: six large dots laid out as on a braille writer (1 2 3 down the left, 4 5 6 down the right).
/// Tap the dots of a letter, then "Next letter". Each dot answers with its own feel and, with VoiceOver,
/// its number. "Ask Olo" sends what is written; the answer arrives on the Read side.
///
/// Read: the answer as rows of braille cells. Run a finger over them: a raised dot is felt as a firm
/// tap the moment the finger reaches it, a flat place as nothing, and each new cell as a faint tick, so
/// the shape of each letter comes through the glass. A cell held still is spoken, on request. Pages move
/// with the buttons below or a three-finger swipe with VoiceOver.
///
/// This is uncontracted braille (OloKit Braille): letters, numbers, capitals and common punctuation.
struct BraillePadView: View {
    @EnvironmentObject var model: AppModel
    enum Side: String, CaseIterable { case write = "Write", read = "Read" }
    @State private var side: Side = .write

    var body: some View {
        VStack(spacing: 12) {
            Picker("Braille pad", selection: $side) {
                ForEach(Side.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)
            switch side {
            case .write: BrailleWriter(sent: { side = .read })
            case .read: BrailleReader(text: latestAnswer)
            }
        }
        .navigationTitle("Braille pad")
        .navigationBarTitleDisplayMode(.inline)
    }

    /// The newest answer in the conversation, as plain words.
    private var latestAnswer: String {
        guard let item = model.items.last(where: { $0.role == "assistant" && !$0.text.isEmpty }) else {
            return "No answer yet. Write a question on the Write side and ask Olo."
        }
        return item.streaming ? "Olo is answering. " + plain(item.text) : plain(item.text)
    }

    private func plain(_ markdown: String) -> String {
        markdown
            .replacingOccurrences(of: #"```[\s\S]*?```"#, with: " (code) ", options: .regularExpression)
            .replacingOccurrences(of: #"\[([^\]]+)\]\([^)]+\)"#, with: "$1", options: .regularExpression)
            .replacingOccurrences(of: #"[*_#>`|]"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }
}

// MARK: Write

private struct BrailleWriter: View {
    @EnvironmentObject var model: AppModel
    let sent: () -> Void
    @State private var dots: Set<Int> = []
    @State private var cells: [UInt8] = []

    private var written: String { Braille.text(cells) }
    private var current: UInt8 { Braille.mask(Array(dots)) }
    /// What is written, as braille patterns, with the letter being formed at the end.
    private var pattern: String {
        let shown: [UInt8] = cells + [current]
        return String(shown.map { Braille.Cell(dots: $0, source: nil).unicode })
    }

    var body: some View {
        VStack(spacing: 14) {
            VStack(spacing: 6) {
                Text(pattern)
                    .font(.system(size: 34)).lineLimit(2).minimumScaleFactor(0.4)
                    .accessibilityHidden(true)
                Text(written.isEmpty ? "Tap the dots of a letter, then Next letter." : written)
                    .font(.title3).multilineTextAlignment(.center)
                    .accessibilityLabel(written.isEmpty ? "Nothing written yet" : "Written so far: \(written)")
            }
            .frame(maxWidth: .infinity, minHeight: 90)
            .padding(.horizontal)

            HStack(spacing: 28) {
                VStack(spacing: 22) { ForEach([1, 2, 3], id: \.self) { dotButton($0) } }
                VStack(spacing: 22) { ForEach([4, 5, 6], id: \.self) { dotButton($0) } }
            }
            .padding(.vertical, 8)

            HStack(spacing: 10) {
                Button { commit() } label: { Label("Next letter", systemImage: "arrow.right.circle.fill").frame(maxWidth: .infinity) }
                    .buttonStyle(.borderedProminent).disabled(dots.isEmpty)
                Button { commitSpace() } label: { Label("Space", systemImage: "space").frame(maxWidth: .infinity) }
                    .buttonStyle(.bordered)
                Button { deleteLast() } label: { Label("Delete", systemImage: "delete.left").frame(maxWidth: .infinity) }
                    .buttonStyle(.bordered).disabled(cells.isEmpty && dots.isEmpty)
            }
            .controlSize(.large)
            .padding(.horizontal)

            Button {
                if !dots.isEmpty { commit() }
                let question = written.trimmingCharacters(in: .whitespaces)
                guard !question.isEmpty else { return }
                model.ask(question)
                cells = []; dots = []
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                sent()
            } label: { Label("Ask Olo", systemImage: "arrow.up.circle.fill").font(.headline).frame(maxWidth: .infinity) }
                .buttonStyle(.borderedProminent).controlSize(.large).padding(.horizontal)
                .disabled((written + (dots.isEmpty ? "" : "x")).trimmingCharacters(in: .whitespaces).isEmpty || model.sending)
            Spacer(minLength: 0)
        }
    }

    private func dotButton(_ n: Int) -> some View {
        let on = dots.contains(n)
        return Button {
            if on { dots.remove(n) } else { dots.insert(n) }
            // Raised dots feel firm, lowered ones soft.
            UIImpactFeedbackGenerator(style: on ? .soft : .rigid).impactOccurred()
        } label: {
            ZStack {
                Circle().fill(on ? Color.accentColor : Color(.secondarySystemFill)).frame(width: 84, height: 84)
                Text("\(n)").font(.title2.weight(.bold)).foregroundStyle(on ? Color.white : Color.secondary)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Dot \(n)")
        .accessibilityValue(on ? "raised" : "flat")
        .accessibilityHint("Double tap to raise or lower")
    }

    private func commit() {
        guard !dots.isEmpty else { return }
        cells.append(current)
        dots = []
        UISelectionFeedbackGenerator().selectionChanged()
        let letter = Braille.text([current])
        UIAccessibility.post(notification: .announcement, argument: letter.isEmpty ? "sign" : letter)
    }

    private func commitSpace() {
        if !dots.isEmpty { commit() }
        cells.append(0)
        UISelectionFeedbackGenerator().selectionChanged()
    }

    private func deleteLast() {
        if !dots.isEmpty { dots = []; return }
        if !cells.isEmpty { cells.removeLast() }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
}

// MARK: Read

private struct BrailleReader: View {
    let text: String
    @State private var page = 0
    @State private var lastDot: Int? = nil
    @State private var lastCell: Int? = nil
    @AppStorage("olo.braille.speakCells") private var speakCells = false

    static let perRow = 6
    static let rows = 4
    private var perPage: Int { Self.perRow * Self.rows }
    private var cells: [Braille.Cell] { Braille.cells(text) }
    private var pages: Int { max(1, (cells.count + perPage - 1) / perPage) }
    private var pageCells: [Braille.Cell] {
        let start = min(page * perPage, cells.count)
        return Array(cells[start..<min(start + perPage, cells.count)])
    }

    private let rigid = UIImpactFeedbackGenerator(style: .rigid)
    private let tick = UISelectionFeedbackGenerator()

    var body: some View {
        VStack(spacing: 10) {
            GeometryReader { geo in
                let cellW = geo.size.width / CGFloat(Self.perRow)
                let cellH = geo.size.height / CGFloat(Self.rows)
                ZStack(alignment: .topLeading) {
                    Color(.secondarySystemBackground)
                    ForEach(Array(pageCells.enumerated()), id: \.offset) { i, cell in
                        cellView(cell, width: cellW, height: cellH)
                            .position(x: cellW * (CGFloat(i % Self.perRow) + 0.5), y: cellH * (CGFloat(i / Self.perRow) + 0.5))
                    }
                }
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { feel($0.location, cellW: cellW, cellH: cellH) }
                    .onEnded { _ in lastDot = nil; lastCell = nil })
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Braille page \(page + 1) of \(pages)")
                .accessibilityValue(pageText)
                .accessibilityHint("Explore with one finger to feel the dots. Use the page buttons below to move on.")
            }
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .padding(.horizontal)
            .onAppear { rigid.prepare(); tick.prepare() }
            .onChange(of: text) { _, _ in page = 0 }

            HStack {
                Button { page = max(0, page - 1) } label: { Label("Previous", systemImage: "chevron.left") }.disabled(page == 0)
                Spacer()
                Text("\(page + 1) / \(pages)").font(.footnote).monospacedDigit()
                Spacer()
                Button { page = min(pages - 1, page + 1) } label: { Label("Next", systemImage: "chevron.right") }.disabled(page >= pages - 1)
            }
            .labelStyle(.iconOnly).font(.title2).padding(.horizontal, 24)

            Toggle("Say each letter as you reach it", isOn: $speakCells).padding(.horizontal)
            Text(pageText).font(.footnote).foregroundStyle(.secondary).lineLimit(3).padding(.horizontal)
                .accessibilityHidden(true)
        }
        .padding(.bottom, 8)
    }

    private var pageText: String {
        pageCells.compactMap(\.source).map(String.init).joined()
    }

    private func cellView(_ cell: Braille.Cell, width: CGFloat, height: CGFloat) -> some View {
        let d = min(width / 2.6, height / 3.8)
        return VStack(spacing: d * 0.35) {
            ForEach(0..<3, id: \.self) { row in
                HStack(spacing: d * 0.45) {
                    dot(cell.has(row + 1), size: d)
                    dot(cell.has(row + 4), size: d)
                }
            }
        }
    }

    private func dot(_ raised: Bool, size: CGFloat) -> some View {
        Circle()
            .fill(raised ? Color.primary : Color.primary.opacity(0.08))
            .frame(width: size, height: size)
    }

    /// Where the finger is, as (cell on this page, dot 1 to 6 or nil between dots).
    private func feel(_ p: CGPoint, cellW: CGFloat, cellH: CGFloat) {
        let col = Int(p.x / cellW), row = Int(p.y / cellH)
        guard col >= 0, col < Self.perRow, row >= 0, row < Self.rows else { return }
        let index = row * Self.perRow + col
        guard index < pageCells.count else { lastCell = nil; lastDot = nil; return }
        let cell = pageCells[index]
        if index != lastCell {
            lastCell = index
            lastDot = nil
            tick.selectionChanged()
            if speakCells, let source = cell.source, source != " " {
                UIAccessibility.post(notification: .announcement, argument: String(source))
                if !UIAccessibility.isVoiceOverRunning { SpeakForMe.shared.say(String(source)) }
            }
        }
        // The dot under the finger, inside its cell: two columns, three rows.
        let x = (p.x - CGFloat(col) * cellW) / cellW, y = (p.y - CGFloat(row) * cellH) / cellH
        let dotCol = x < 0.5 ? 0 : 1
        let dotRow = min(2, Int(y * 3))
        let dot = dotCol * 3 + dotRow + 1
        if dot != lastDot {
            lastDot = dot
            if cell.has(dot) { rigid.impactOccurred(intensity: 1.0); rigid.prepare() }
        }
    }
}

import Foundation

/// Six-dot braille for the iPhone's braille pad (BraillePad.swift): text to cells, so an answer can be
/// read dot by dot under a finger, and cells back to text, so a question can be written on the screen.
///
/// This is uncontracted (grade 1) braille: one cell per letter, with the capital sign (dot 6) and the
/// number sign (dots 3456) of Unified English Braille, and UEB's one-cell punctuation. Contractions
/// (grade 2) are not used, so what is written reads letter for letter. Accented Latin letters are read
/// as their base letter ("é" as "e"); a character with no cell here is shown as a full cell (all six
/// dots), which a reader feels as "something that is not a letter", and kept as itself in `Cell.source`.
public enum Braille {
    /// Dots 1 to 6 as bits 0 to 5, the same order as Unicode braille patterns (U+2800 + dots).
    public struct Cell: Equatable, Sendable {
        public let dots: UInt8
        /// The character this cell stands for (nil for a sign: capital, number).
        public let source: Character?
        public init(dots: UInt8, source: Character?) { self.dots = dots; self.source = source }

        public func has(_ dot: Int) -> Bool { dot >= 1 && dot <= 6 && dots & (1 << UInt8(dot - 1)) != 0 }
        /// The cell as a Unicode braille pattern, for showing it and for VoiceOver's braille display.
        public var unicode: Character { Character(UnicodeScalar(0x2800 + UInt32(dots))!) }
    }

    /// The bits for a list of dot numbers.
    public static func mask(_ dots: [Int]) -> UInt8 {
        dots.reduce(0) { $0 | (($1 >= 1 && $1 <= 6) ? UInt8(1 << ($1 - 1)) : 0) }
    }

    static let letters: [Character: UInt8] = {
        let rows: [(Character, [Int])] = [
            ("a", [1]), ("b", [1, 2]), ("c", [1, 4]), ("d", [1, 4, 5]), ("e", [1, 5]), ("f", [1, 2, 4]), ("g", [1, 2, 4, 5]),
            ("h", [1, 2, 5]), ("i", [2, 4]), ("j", [2, 4, 5]), ("k", [1, 3]), ("l", [1, 2, 3]), ("m", [1, 3, 4]), ("n", [1, 3, 4, 5]),
            ("o", [1, 3, 5]), ("p", [1, 2, 3, 4]), ("q", [1, 2, 3, 4, 5]), ("r", [1, 2, 3, 5]), ("s", [2, 3, 4]), ("t", [2, 3, 4, 5]),
            ("u", [1, 3, 6]), ("v", [1, 2, 3, 6]), ("w", [2, 4, 5, 6]), ("x", [1, 3, 4, 6]), ("y", [1, 3, 4, 5, 6]), ("z", [1, 3, 5, 6]),
        ]
        return Dictionary(uniqueKeysWithValues: rows.map { ($0.0, Braille.mask($0.1)) })
    }()

    /// Digits are the letters a to j after the number sign.
    static let digitLetters: [Character: Character] = ["1": "a", "2": "b", "3": "c", "4": "d", "5": "e", "6": "f", "7": "g", "8": "h", "9": "i", "0": "j"]

    static let punctuation: [Character: UInt8] = [
        ",": Braille.mask([2]), ";": Braille.mask([2, 3]), ":": Braille.mask([2, 5]), ".": Braille.mask([2, 5, 6]), "!": Braille.mask([2, 3, 5]),
        "?": Braille.mask([2, 3, 6]), "'": Braille.mask([3]), "-": Braille.mask([3, 6]), "/": Braille.mask([3, 4]),
    ]

    public static let capitalSign = Braille.mask([6])
    public static let numberSign = Braille.mask([3, 4, 5, 6])
    public static let unknown = Braille.mask([1, 2, 3, 4, 5, 6])

    /// Text as cells, a space as an empty cell. Line breaks are spaces.
    public static func cells(_ text: String) -> [Cell] {
        var out: [Cell] = []
        var inNumber = false
        for raw in text {
            let ch = fold(raw)
            if ch.isWhitespace {
                inNumber = false
                if let last = out.last, last.dots != 0 { out.append(Cell(dots: 0, source: " ")) }
                continue
            }
            if let letter = digitLetters[ch], let dots = letters[letter] {
                if !inNumber { out.append(Cell(dots: numberSign, source: nil)); inNumber = true }
                out.append(Cell(dots: dots, source: raw))
                continue
            }
            if ch == "." || ch == ",", inNumber {
                // A decimal point or a thousands comma inside a number keeps the number going.
                out.append(Cell(dots: punctuation[ch]!, source: raw))
                continue
            }
            let lower = Character(String(ch).lowercased())
            if let dots = letters[lower] {
                if inNumber && ("a"..."j").contains(lower) {
                    // A letter a to j straight after digits would read as a digit: UEB ends the number first.
                    out.append(Cell(dots: mask([5, 6]), source: nil))
                }
                inNumber = false
                if ch.isUppercase { out.append(Cell(dots: capitalSign, source: nil)) }
                out.append(Cell(dots: dots, source: raw))
                continue
            }
            inNumber = false
            out.append(Cell(dots: punctuation[ch] ?? unknown, source: raw))
        }
        while out.last?.dots == 0 { out.removeLast() }
        return out
    }

    /// The text the cells spell: the reverse of `cells` for letters, digits, signs and punctuation.
    /// A cell with no meaning here (the full cell among them) reads back as "?".
    public static func text(_ dots: [UInt8]) -> String {
        let byDots = Dictionary(letters.map { ($0.value, $0.key) }, uniquingKeysWith: { a, _ in a })
        let punctByDots = Dictionary(punctuation.map { ($0.value, $0.key) }, uniquingKeysWith: { a, _ in a })
        let digitByLetter = Dictionary(uniqueKeysWithValues: digitLetters.map { ($0.value, $0.key) })
        var out = ""
        var capital = false
        var number = false
        for d in dots {
            if d == 0 { out.append(" "); number = false; capital = false; continue }
            if d == capitalSign { capital = true; continue }
            if d == numberSign { number = true; continue }
            if d == mask([5, 6]) && number { number = false; continue }
            if number, let letter = byDots[d], let digit = digitByLetter[letter] { out.append(digit); continue }
            if number, let p = punctByDots[d], p == "." || p == "," { out.append(p); continue }
            number = false
            if let letter = byDots[d] {
                out.append(capital ? Character(String(letter).uppercased()) : letter)
                capital = false
                continue
            }
            if let p = punctByDots[d] { out.append(p); capital = false; continue }
            out.append("?")
        }
        return out
    }

    /// "é" as "e", "Ü" as "U": the base letter of an accented Latin letter.
    static func fold(_ c: Character) -> Character {
        let s = String(c).folding(options: [.diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        return s.count == 1 ? s.first! : c
    }

    /// The dots of a cell spoken, for VoiceOver and for a reader learning: "dots 1 2 5".
    public static func spoken(_ dots: UInt8) -> String {
        let on = (1...6).filter { dots & (1 << UInt8($0 - 1)) != 0 }
        if on.isEmpty { return "space" }
        return (on.count == 1 ? "dot " : "dots ") + on.map(String.init).joined(separator: " ")
    }
}

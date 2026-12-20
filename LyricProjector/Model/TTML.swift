import Foundation

struct TTMLDocument {
    let title: String?
    let lines: [[LyricWord]]
}

enum TTML {
    static func read(_ url: URL) -> TTMLDocument? {
        guard let parser = XMLParser(contentsOf: url) else { return nil }
        let reader = TTMLReader()
        parser.delegate = reader
        parser.shouldProcessNamespaces = true
        guard parser.parse(), !reader.lines.isEmpty else { return nil }
        let title = reader.title.trimmingCharacters(in: .whitespacesAndNewlines)
        return TTMLDocument(title: title.isEmpty ? nil : title, lines: reader.lines)
    }

    static func milliseconds(_ raw: String?) -> Double? {
        guard let raw else { return nil }
        let value = raw.trimmingCharacters(in: .whitespaces)
        let units: [(String, Double)] = [("ms", 1), ("h", 3_600_000), ("m", 60_000), ("s", 1000)]
        for (suffix, scale) in units where value.hasSuffix(suffix) {
            if let number = Double(value.dropLast(suffix.count)) { return number * scale }
        }
        let parts = value.split(separator: ":").map { Double($0) }
        guard (1...4).contains(parts.count), parts.allSatisfy({ $0 != nil }) else { return nil }
        let clock = parts.prefix(3).compactMap { $0 }
        return clock.reduce(0) { $0 * 60 + $1 } * 1000
    }
}

private struct Piece {
    let text: String
    let start: Double?
    let end: Double?
}

private struct Atom {
    var text: String
    let start: Double
    var end: Double
    let spaceBefore: Bool
}

private final class TTMLReader: NSObject, XMLParserDelegate {
    private(set) var lines: [[LyricWord]] = []
    private(set) var title = ""

    private var inHead = false
    private var inTitle = false
    private var lineTiming: (start: Double?, end: Double?)?
    private var pieces: [Piece] = []
    private var spans: [(start: Double?, end: Double?)] = []
    private var skipDepth = 0

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
        switch name {
        case "head":
            inHead = true
        case "title" where inHead:
            inTitle = true
        case "p" where !inHead:
            lineTiming = (TTML.milliseconds(attributes["begin"]), TTML.milliseconds(attributes["end"]))
            pieces = []
            spans = []
            skipDepth = 0
        case "span" where lineTiming != nil:
            let role = attributes["ttm:role"] ?? attributes["role"]
            if skipDepth > 0 || role == "x-bg" || role == "x-translation" || role == "x-roman" {
                skipDepth += 1
            } else {
                let parent = spans.last
                spans.append((TTML.milliseconds(attributes["begin"]) ?? parent?.start, TTML.milliseconds(attributes["end"]) ?? parent?.end))
            }
        case "br" where lineTiming != nil && skipDepth == 0:
            pieces.append(Piece(text: " ", start: nil, end: nil))
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if inTitle {
            title += string
            return
        }
        guard lineTiming != nil, skipDepth == 0 else { return }
        let timing = spans.last
        pieces.append(Piece(text: string, start: timing?.start, end: timing?.end))
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        switch name {
        case "head":
            inHead = false
        case "title":
            inTitle = false
        case "span" where lineTiming != nil:
            if skipDepth > 0 {
                skipDepth -= 1
            } else if !spans.isEmpty {
                spans.removeLast()
            }
        case "p":
            if let timing = lineTiming {
                let words = Self.words(from: pieces, lineStart: timing.start, lineEnd: timing.end)
                if !words.isEmpty { lines.append(words) }
            }
            lineTiming = nil
        default:
            break
        }
    }

    private static func words(from pieces: [Piece], lineStart: Double?, lineEnd: Double?) -> [LyricWord] {
        let timed = pieces.contains { $0.start != nil && $0.end != nil }
        let sources: [Piece]
        if timed {
            sources = pieces
        } else if let lineStart, let lineEnd {
            sources = [Piece(text: pieces.map(\.text).joined(), start: lineStart, end: lineEnd)]
        } else {
            return []
        }

        var atoms: [Atom] = []
        var pendingSpace = false
        for piece in sources {
            let runs = piece.text.split(whereSeparator: \.isWhitespace).map(String.init)
            let leadingSpace = piece.text.first?.isWhitespace ?? false
            let trailingSpace = piece.text.last?.isWhitespace ?? false
            guard !runs.isEmpty else {
                if leadingSpace || trailingSpace { pendingSpace = true }
                continue
            }
            guard let start = piece.start, let end = piece.end else {
                if pendingSpace || leadingSpace || atoms.isEmpty {
                    pendingSpace = trailingSpace
                    continue
                }
                atoms[atoms.count - 1].text += runs.joined(separator: " ")
                pendingSpace = trailingSpace
                continue
            }
            let total = Double(runs.reduce(0) { $0 + $1.count })
            var cursor = start
            for (index, run) in runs.enumerated() {
                let share = (end - start) * Double(run.count) / max(total, 1)
                let space = index > 0 || pendingSpace || leadingSpace
                atoms.append(Atom(text: run, start: cursor, end: cursor + share, spaceBefore: space))
                cursor += share
            }
            pendingSpace = trailingSpace
        }

        var words: [Atom] = []
        for atom in atoms {
            if atom.spaceBefore || words.isEmpty {
                words.append(atom)
            } else {
                words[words.count - 1].text += atom.text
                words[words.count - 1].end = max(words[words.count - 1].end, atom.end)
            }
        }
        return words.map { LyricWord(text: $0.text, start: $0.start, duration: max(1, $0.end - $0.start)) }
    }
}

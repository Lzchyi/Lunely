import Foundation

/// A bounded reader for Lyricsfile 1.0 block sequences. No general YAML
/// construction, tags, aliases or imports. Other layouts fall back to LRC.
enum Lyricsfile {
    private struct Segment {
        var start: Int?
        var end: Int?
        var text: String?

        mutating func insert(_ key: String, _ raw: String) -> Bool {
            guard let value = scalar(raw), value.utf8.count <= 4096 else { return false }
            if key == "text" && text == nil { text = value; return true }
            guard let ms = Int(value), (0...86_400_000).contains(ms) else { return false }
            if key == "start_ms" && start == nil { start = ms; return true }
            if key == "end_ms" && end == nil { end = ms; return true }
            return false
        }
    }

    private static func scalar(_ value: String) -> String? {
        guard let first = value.first else { return nil }
        if first == "\"" { return try? JSONDecoder().decode(String.self, from: Data(value.utf8)) }
        if first == "'" {
            guard value.count >= 2, value.last == "'" else { return nil }
            return value.dropFirst().dropLast().replacingOccurrences(of: "''", with: "'")
        }
        guard !"*&#|>![]{}@".contains(first), !value.contains(" #") else { return nil }
        return value
    }

    private struct Row {
        var line = Segment()
        var words = [Segment]()
        var hasWords = false

        func render(until next: Int?) -> LyricLine? {
            guard let start = line.start, let text = line.text, !text.isEmpty,
                  (line.end ?? start) >= start else { return nil }
            var rendered = LyricLine(time: Double(start) / 1000, text: text)
            guard !words.isEmpty, words.compactMap(\.text).joined().utf8.elementsEqual(text.utf8) else { return rendered }
            var offset = 0, previous = start
            var ranges = [LyricLine.Word]()
            for (i, word) in words.enumerated() {
                guard let begin = word.start, begin >= previous, let token = word.text else { return rendered }
                let following = i + 1 < words.count ? words[i + 1].start : (line.end ?? next)
                let end = word.end ?? following ?? min(begin + 500, 86_400_000)
                guard end > begin, end <= (line.end ?? 86_400_000) else { return rendered }
                let range = NSRange(location: offset, length: token.utf16.count)
                guard Range(range, in: text) != nil else { return rendered }
                ranges.append(.init(start: Double(begin) / 1000, end: Double(end) / 1000, range: range))
                previous = begin
                offset += range.length
            }
            rendered.words = ranges
            return rendered
        }
    }

    static func parse(_ document: String) -> [LyricLine] {
        guard document.utf8.count <= 1_000_000 else { return [] }
        var version: String?
        var inLines = false, foundLines = false
        var indent: Int?, wordIndent: Int?
        var rows = [Row]()
        for raw in document.split(maxSplits: 50_000, whereSeparator: \.isNewline) {
            guard raw.utf8.count <= 8192, !raw.contains("\t"), !raw.contains(where: \.isNewline) else { return [] }
            let spaces = raw.prefix(while: { $0 == " " }).count
            var part = raw.dropFirst(spaces)
            if part.isEmpty || part.first == "#" || part == "---" { continue }
            if part == "..." { break }
            let new = part.hasPrefix("- ")
            if new { part = part.dropFirst(2) }
            guard spaces <= 20 else { return [] }
            if !inLines && (spaces > 0 || new) { continue }
            guard let colon = part.firstIndex(of: ":") else { return [] }
            let key = String(part[..<colon])
            let rawValue = part[part.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            if spaces == 0 && !new {
                inLines = key == "lines"
                if key == "version" {
                    guard version == nil else { return [] }
                    version = scalar(rawValue)
                }
                if inLines {
                    guard !foundLines, rawValue.isEmpty else { return [] }
                    foundLines = true
                }
                continue
            }
            guard inLines else { continue }
            if indent == nil { indent = spaces }
            guard let indent else { return [] }
            if new && spaces == indent {
                guard rows.count < 4000 else { return [] }
                rows.append(Row())
                wordIndent = nil
            }
            guard !rows.isEmpty else { return [] }
            let i = rows.count - 1
            if (new && spaces == indent) || (!new && spaces == indent + 2) {
                wordIndent = nil
                if key == "words" {
                    guard !rows[i].hasWords, rawValue.isEmpty || rawValue == "[]" else { return [] }
                    rows[i].hasWords = true
                } else if !rows[i].line.insert(key, rawValue) { return [] }
            } else {
                guard rows[i].hasWords, spaces >= indent + 2 else { return [] }
                if new {
                    guard rows[i].words.count < 500, wordIndent == nil || spaces == wordIndent else { return [] }
                    wordIndent = spaces
                    rows[i].words.append(Segment())
                }
                guard let wordIndent, new || spaces == wordIndent + 2 else { return [] }
                let j = rows[i].words.count - 1
                guard j >= 0, rows[i].words[j].insert(key, rawValue) else { return [] }
            }
        }
        guard version == "1.0" else { return [] }
        rows.sort { ($0.line.start ?? 0) < ($1.line.start ?? 0) }
        return rows.indices.compactMap { i in
            rows[i].render(until: i + 1 < rows.count ? rows[i + 1].line.start : nil)
        }
    }
}

import Foundation

// Read only lyric paragraphs and their foreground, timed and translation
// spans. Never load external entities or treat provider markup as UI.
final class TimedText: NSObject, XMLParserDelegate {
    private var lines: [LyricLine] = []
    private var start: Double?
    private var text = ""
    private var translation = ""
    private var words: [LyricLine.Word] = []
    private var word: (start: Double, end: Double, offset: Int)?
    private var depth = 0
    private var ignoredDepth: Int?
    private var translationDepth: Int?

    static func parse(_ data: Data) -> [LyricLine] {
        guard data.count <= 2_000_000, let xml = String(data: data, encoding: .utf8),
              !xml.contains("<!DOCTYPE"), !xml.contains("<!ENTITY") else { return [] }
        let reader = TimedText()
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.externalEntityResolvingPolicy = .never
        parser.delegate = reader
        guard parser.parse() else { return [] }
        return reader.lines.sorted { $0.time < $1.time }
    }

    static func seconds(_ value: String?) -> Double? {
        guard var value else { return nil }
        let millis = value.hasSuffix("ms")
        if millis { value.removeLast(2) }
        else if value.hasSuffix("s") { value.removeLast() }
        let parts = value.split(separator: ":", omittingEmptySubsequences: false)
        guard (1...3).contains(parts.count) else { return nil }
        var total = 0.0
        for (index, part) in parts.enumerated() {
            guard let n = Double(part), n.isFinite, n >= 0, index == 0 || n < 60 else { return nil }
            total = total * 60 + n
        }
        if millis { total /= 1000 }
        return total <= 86400 ? total : nil
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes attrs: [String: String]) {
        depth += 1
        guard depth <= 40 else { parser.abortParsing(); return }
        if elementName == "p" {
            start = Self.seconds(attrs["begin"])
            text = ""
            words = []
            translation = ""
            word = nil
        } else if start != nil, elementName == "span", ignoredDepth == nil, translationDepth == nil {
            if let role = attrs["ttm:role"] {
                if role == "x-translation", translation.isEmpty { translationDepth = depth }
                else { ignoredDepth = depth }
            } else if let begin = Self.seconds(attrs["begin"]), let end = Self.seconds(attrs["end"]), end > begin {
                word = (begin, end, text.utf16.count)
            }
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        guard start != nil, ignoredDepth == nil else { return }
        if translationDepth != nil { translation += string }
        else if word != nil || !string.contains(where: \.isNewline) { text += string }
        else { text += string.trimmingCharacters(in: .whitespacesAndNewlines) }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        defer { depth -= 1 }
        if ignoredDepth == depth { ignoredDepth = nil; return }
        if translationDepth == depth { translationDepth = nil; return }
        guard let start, ignoredDepth == nil, translationDepth == nil else { return }
        if elementName == "span", let word {
            let range = NSRange(location: word.offset, length: text.utf16.count - word.offset)
            if range.length > 0 { words.append(.init(start: word.start, end: word.end, range: range)) }
            self.word = nil
        } else if elementName == "p" {
            self.start = nil
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
            let translated = translation.trimmingCharacters(in: .whitespacesAndNewlines)
            lines.append(LyricLine(time: start, text: text, words: words,
                                   translation: translated.isEmpty ? nil : translated))
        }
    }
}

import Foundation

struct LyricLine: Equatable, Sendable {
    let time: Double
    let text: String
    var words: [Word] = []
    var translation: String?

    struct Word: Equatable, Sendable {
        let start: Double
        let end: Double
        let range: NSRange
    }

    func activeWord(at time: Double) -> Range<String.Index>? {
        guard let word = words.first(where: { $0.start <= time && time < $0.end }) else { return nil }
        return Range(word.range, in: text)
    }

    static func parse(_ source: String) -> [LyricLine] {
        var result: [LyricLine] = []
        var offset = 0.0
        guard source.utf8.count <= 2_000_000 else { return [] }
        for line in source.trimmingCharacters(in: CharacterSet(charactersIn: "\u{feff}")).split(whereSeparator: \.isNewline) {
            guard line.utf8.count <= 16384, result.count <= 5000 else { return [] }
            if line.lowercased().hasPrefix("[offset:"), line.last == "]",
               let ms = Int(line.dropFirst(8).dropLast()), (-60000...60000).contains(ms) {
                offset = Double(ms) / 1000
                continue
            }
            var rest = line[...]
            var stamps: [Double] = []
            while rest.first == "[", let end = rest.firstIndex(of: "]") {
                let parts = rest[rest.index(after: rest.startIndex)..<end].split(separator: ":")
                guard parts.count == 2, let minutes = Int(parts[0]), minutes >= 0,
                      let seconds = Double(parts[1]), (0..<60).contains(seconds) else { break }
                guard stamps.count < 32, minutes <= 1440 else { return [] }
                stamps.append(Double(minutes) * 60 + seconds)
                rest = rest[rest.index(after: end)...]
            }
            let text = rest.trimmingCharacters(in: .whitespaces)
            if !text.isEmpty { result += stamps.map { Self(time: $0, text: text) } }
        }
        return result.sorted { $0.time < $1.time }.map { Self(time: max(0, $0.time - offset), text: $0.text) }
    }
}

struct LyricRecord: Decodable, Sendable {
    let trackName: String
    let artistName: String
    let duration: Double?
    let instrumental: Bool
    let plainLyrics: String?
    let syncedLyrics: String?
    var id: Int64?
    var albumName: String?
    var hasWordSync: Bool?
    var hasSyncedLyrics: Bool?
    var hasPlainLyrics: Bool?
    var lyricsfile: String?
}

enum Lyrics {
    static func query(_ song: CatalogItem, metadata: Bool = false) -> URLRequest {
        var fields = [URLQueryItem(name: "track_name", value: song.title)]
        if !song.subtitle.isEmpty { fields.append(.init(name: "artist_name", value: song.subtitle)) }
        var parts = URLComponents(string: metadata ? "https://lrclib.net/api/v2/search" : "https://lrclib.net/api/search")!
        parts.queryItems = fields
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return request(parts.url!)
    }

    static func request(_ url: URL) -> URLRequest {
        var request = URLRequest(url: url, timeoutInterval: 7)
        request.setValue(MusicSite.userAgent, forHTTPHeaderField: "User-Agent")
        request.httpShouldHandleCookies = false
        return request
    }

    static func seconds(_ label: String) -> Double? {
        let fields = label.split(separator: ":", omittingEmptySubsequences: false)
        let numbers = fields.compactMap { Int($0) }
        guard (2...3).contains(fields.count), numbers.count == fields.count,
              (0...999).contains(numbers[0]), numbers.dropFirst().allSatisfy({ (0..<60).contains($0) }) else { return nil }
        let seconds = numbers.reduce(0) { $0 * 60 + $1 }
        return seconds > 0 ? Double(seconds) : nil
    }

    // Strip publishing labels only. A live take, remix, acoustic version
    // or remaster remains part of the title and must match the candidate.
    private static func title(_ value: String) -> String {
        value.replacingOccurrences(
            of: #"(?i)\s*[\[(]\s*(?:(?:official\s+)?(?:music video|video|audio|lyric video|lyrics)|(?:feat\.?|ft\.?)\s+[^)\]]+)\s*[)\]]"#,
            with: " ", options: .regularExpression
        ).trimmingCharacters(in: .whitespaces)
    }

    private static func artist(_ value: String) -> String {
        value.replacingOccurrences(of: #"(?i)(?:\s+-\s+topic$|,\s+.*$|\s+(?:feat\.?|ft\.?)\s+.*$)"#,
                                   with: "", options: .regularExpression).trimmingCharacters(in: .whitespaces)
    }

    static func simplified(_ value: String) -> String {
        guard value.unicodeScalars.contains(where: { (0x3400...0x9fff).contains($0.value) }) else { return value }
        return value.applyingTransform(StringTransform("Traditional-Simplified"), reverse: false) ?? value
    }

    static func normalized(_ value: String) -> String {
        simplified(value).folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive],
                      locale: Locale(identifier: "en_US_POSIX"))
            .components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }.joined(separator: " ")
    }

    static func matchScore(title track: String, artist creditName: String, length: Double?,
                           for song: CatalogItem, duration: Double) -> Double? {
        // Some LRCLIB rows have a null duration. Keep them for explicit
        // manual selection without guessing the recording during lookup.
        guard let length, length.isFinite, length > 0 else { return nil }
        let name = normalized(title(song.title))
        let fullArtist = normalized(song.subtitle)
        let lead = normalized(artist(song.subtitle))
        guard !name.isEmpty, !lead.isEmpty, normalized(title(track)) == name else { return nil }
        let credit = normalized(creditName)
        let exact = credit == fullArtist
        let delta = duration > 0 ? abs(length - duration) : 0
        let primaryOnly = (credit == lead || fullArtist == lead) && normalized(artist(creditName)) == lead
        guard delta <= 8, exact || (duration > 0 && delta <= 3 && primaryOnly) else { return nil }
        return delta + (exact ? 0 : 5)
    }

    static func best(_ records: [LyricRecord], for song: CatalogItem, duration: Double) -> LyricRecord? {
        var best: LyricRecord?
        var lowest = Double.infinity
        for record in records {
            guard let match = matchScore(title: record.trackName, artist: record.artistName,
                                         length: record.duration, for: song, duration: duration) else { continue }
            let synced = !LyricLine.parse(record.syncedLyrics ?? "").isEmpty
            let plain = record.plainLyrics?.trimmingCharacters(in: .whitespacesAndNewlines)
            guard record.instrumental || synced || plain?.isEmpty == false else { continue }
            let score = match + (synced ? 0 : 1)
            if score < lowest { lowest = score; best = record }
        }
        return best
    }

    static func fallback(_ song: CatalogItem) -> CatalogItem? {
        let clean = title(song.title)
        let lead = artist(song.subtitle)
        guard !clean.isEmpty, !lead.isEmpty, clean != song.title || lead != song.subtitle else { return nil }
        return CatalogItem(key: song.key, kind: .song, title: clean, subtitle: lead)
    }
}

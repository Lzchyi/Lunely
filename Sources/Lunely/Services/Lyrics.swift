import Foundation

struct LyricLine: Equatable, Sendable {
    let time: Double
    let text: String

    static func parse(_ source: String) -> [LyricLine] {
        var result: [LyricLine] = []
        for line in source.split(whereSeparator: \.isNewline) {
            var rest = line[...]
            var stamps: [Double] = []
            while rest.first == "[", let end = rest.firstIndex(of: "]") {
                let parts = rest[rest.index(after: rest.startIndex)..<end].split(separator: ":")
                guard parts.count == 2, let minutes = Int(parts[0]), minutes >= 0,
                      let seconds = Double(parts[1]), (0..<60).contains(seconds) else { break }
                stamps.append(Double(minutes) * 60 + seconds)
                rest = rest[rest.index(after: end)...]
            }
            let text = rest.trimmingCharacters(in: .whitespaces)
            if !text.isEmpty { result += stamps.map { Self(time: $0, text: text) } }
        }
        return result.sorted { $0.time < $1.time }
    }
}

struct LyricRecord: Decodable, Sendable {
    let trackName: String
    let artistName: String
    let duration: Double
    let instrumental: Bool
    let plainLyrics: String?
    let syncedLyrics: String?
}

enum Lyrics {
    static func query(_ song: CatalogItem) -> URLRequest {
        var fields = [URLQueryItem(name: "track_name", value: song.title)]
        if !song.subtitle.isEmpty { fields.append(.init(name: "artist_name", value: song.subtitle)) }
        var parts = URLComponents(string: "https://lrclib.net/api/search")!
        parts.queryItems = fields
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        var request = URLRequest(url: parts.url!, timeoutInterval: 12)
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

    private static func normalized(_ value: String) -> String {
        value.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive],
                      locale: Locale(identifier: "en_US_POSIX"))
            .components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }.joined(separator: " ")
    }

    static func best(_ records: [LyricRecord], for song: CatalogItem, duration: Double) -> LyricRecord? {
        let name = normalized(title(song.title))
        let fullArtist = normalized(song.subtitle)
        let lead = normalized(artist(song.subtitle))
        guard !name.isEmpty, !lead.isEmpty else { return nil }
        var best: LyricRecord?
        var lowest = Double.infinity
        for record in records {
            guard normalized(title(record.trackName)) == name else { continue }
            let credit = normalized(record.artistName)
            let exact = credit == fullArtist
            let delta = duration > 0 ? abs(record.duration - duration) : 0
            let primaryOnly = (credit == lead || fullArtist == lead) && normalized(artist(record.artistName)) == lead
            guard delta <= 8, exact || (duration > 0 && delta <= 3 && primaryOnly) else { continue }
            let synced = !LyricLine.parse(record.syncedLyrics ?? "").isEmpty
            let plain = record.plainLyrics?.trimmingCharacters(in: .whitespacesAndNewlines)
            guard record.instrumental || synced || plain?.isEmpty == false else { continue }
            let score = delta + (exact ? 0 : 5) + (synced ? 0 : 1)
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

    static func lookup(_ song: CatalogItem, duration: Double) async throws -> LyricRecord? {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        guard !song.subtitle.isEmpty else { return nil }
        for candidate in [song, fallback(song)].compactMap({ $0 }) {
            try Task.checkCancellation()
            let (data, reply) = try await session.data(for: query(candidate), delegate: NoRedirect())
            guard (reply as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            let records = try JSONDecoder().decode([LyricRecord].self, from: data)
            if let found = best(records, for: song, duration: duration) { return found }
        }
        return nil
    }

    private final class NoRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest) async -> URLRequest? { nil }
    }
}

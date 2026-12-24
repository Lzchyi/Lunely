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
        request.setValue("Lunely v0.4 (https://github.com/Lzchyi/Lunely)", forHTTPHeaderField: "User-Agent")
        request.httpShouldHandleCookies = false
        return request
    }

    static func best(_ records: [LyricRecord], for song: CatalogItem, duration: Double) -> LyricRecord? {
        let candidates = records.filter {
            ($0.instrumental || $0.plainLyrics?.isEmpty == false || $0.syncedLyrics?.isEmpty == false)
                && (duration <= 0 || abs($0.duration - duration) <= 8)
        }
        func score(_ record: LyricRecord) -> Double {
            var value = duration > 0 ? abs(record.duration - duration) : 0
            if record.trackName.localizedCaseInsensitiveCompare(song.title) != .orderedSame { value += 10 }
            if record.artistName.localizedCaseInsensitiveCompare(song.subtitle) != .orderedSame { value += 4 }
            if record.syncedLyrics?.isEmpty != false { value += 2 }
            return value
        }
        return candidates.min { score($0) < score($1) }
    }

    static func lookup(_ song: CatalogItem, duration: Double) async throws -> LyricRecord? {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        let (data, reply) = try await session.data(for: query(song), delegate: NoRedirect())
        guard (reply as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return best(try JSONDecoder().decode([LyricRecord].self, from: data), for: song, duration: duration)
    }

    private final class NoRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest) async -> URLRequest? { nil }
    }
}

import Foundation

enum LyricSource: String, CaseIterable, Sendable {
    case lrclib = "LRCLIB"
    case amll = "AMLL"
    case ovh = "lyrics.ovh"

    case local = "Local"
    case community = "AMLL Index"

    static let providers: [Self] = [.lrclib, .community, .amll, .ovh]

    var website: URL? {
        switch self {
        case .local: nil
        case .lrclib: URL(string: "https://lrclib.net")!
        case .amll, .community: URL(string: "https://github.com/amll-dev/amll-ttml-db")!
        case .ovh: URL(string: "https://lyrics.ovh")!
        }
    }
}

struct LyricMatch: Sendable {
    let source: LyricSource
    var lines: [LyricLine] = []
    var plain = ""
    var instrumental = false
    var recordID: Int64?
}

extension Lyrics {
    typealias Fetch = @Sendable (URLRequest) async throws -> Data?

    // Try enabled services in order. Keep plain lyrics in reserve while
    // looking for a timed match, and stop as soon as one is available.
    static func lookup(_ song: CatalogItem, duration: Double, sources: Set<LyricSource>, preferTimed: Bool = false,
                       fetch: Fetch = download) async throws -> LyricMatch? {
        guard !song.subtitle.isEmpty, !song.title.isEmpty else { return nil }
        let clean = fallback(song) ?? song
        var reserve: LyricMatch?
        var failure: Error?
        let order: [LyricSource] = preferTimed ? [.community, .amll, .lrclib, .ovh] : LyricSource.providers
        for source in order where sources.contains(source) {
            try Task.checkCancellation()
            do {
                switch source {
                case .lrclib:
                    if let match = try await automatic(song, duration: duration, fetch: fetch) {
                        if !match.lines.isEmpty { return match }
                        reserve = match
                    }
                case .local: continue
                case .community:
                    if let index = try await IndexCache.shared.load(fetch: fetch),
                       let result = try await index.lookup(song, duration: duration, fetch: fetch) { return result }
                case .amll:
                    if let match = try await amll(clean, duration: duration, preferTimed: preferTimed, fetch: fetch) { return match }
                case .ovh:
                    if let reserve { return reserve }
                    guard ![".", ".."].contains(clean.title), ![".", ".."].contains(clean.subtitle) else { continue }
                    let url = URL(string: "https://api.lyrics.ovh/v1")!
                        .appending(component: clean.subtitle).appending(component: clean.title)
                    guard let data = try await fetch(request(url)) else { continue }
                    struct Plain: Decodable { let lyrics: String }
                    let plain = try JSONDecoder().decode(Plain.self, from: data).lyrics
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    if !plain.isEmpty { return LyricMatch(source: source, plain: plain) }
                }
            } catch {
                try Task.checkCancellation()
                if error is CancellationError { throw error }
                failure = error
            }
        }
        if let reserve { return reserve }
        if let failure { throw failure }
        return nil
    }

    private struct Search: Decodable {
        struct Results: Decodable { let songs: [Song]? }
        struct Artist: Decodable { let name: String }
        struct Song: Decodable {
            let id: Int64
            let name: String
            let artists: [Artist]
            let duration: Double
        }
        let result: Results?
        let code: Int
    }

    // NetEase supplies catalog IDs only. AMLL publishes timed files by ID.
    private static func amll(_ song: CatalogItem, duration: Double, preferTimed: Bool, fetch: Fetch) async throws -> LyricMatch? {
        var parts = URLComponents(string: "https://music.163.com/api/search/get")!
        parts.queryItems = [
            .init(name: "s", value: simplified("\(song.title) \(song.subtitle)")),
            .init(name: "type", value: "1"), .init(name: "limit", value: "10"), .init(name: "offset", value: "0")
        ]
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let data = try await fetch(request(parts.url!)) else { return nil }
        let page = try JSONDecoder().decode(Search.self, from: data)
        guard page.code == 200 else { throw URLError(.badServerResponse) }
        let matches = (page.result?.songs ?? []).compactMap { track -> (Int64, Double)? in
            let credit = track.artists.map(\.name).joined(separator: ", ")
            guard track.id > 0, let score = matchScore(title: track.name, artist: credit,
                length: track.duration / 1000, for: song, duration: duration) else { return nil }
            return (track.id, score)
        }
        for (id, _) in matches.sorted(by: { $0.1 < $1.1 }).prefix(2) {
            try Task.checkCancellation()
            let base = URL(string: "https://raw.githubusercontent.com/amll-dev/amll-ttml-db/refs/heads/main/ncm-lyrics/\(id)")!
            if preferTimed {
                if let data = try await fetch(request(base.appendingPathExtension("ttml"))) {
                    let lines = TimedText.parse(data)
                    if !lines.isEmpty { return LyricMatch(source: .amll, lines: lines) }
                }
                try Task.checkCancellation()
            }
            let url = base.appendingPathExtension("lrc")
            guard let data = try await fetch(request(url)), let text = String(data: data, encoding: .utf8) else { continue }
            let lines = LyricLine.parse(text)
            if !lines.isEmpty { return LyricMatch(source: .amll, lines: lines) }
        }
        return nil
    }

    private final class NoRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest) async -> URLRequest? { nil }
    }

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForResource = 10
        return URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
    }()

    static func download(_ request: URLRequest) async throws -> Data? {
        let (bytes, response) = try await session.bytes(for: request)
        defer { bytes.task.cancel() }
        if (response as? HTTPURLResponse)?.statusCode == 404 { return nil }
        if (response as? HTTPURLResponse)?.statusCode == 429 { throw CatalogError.tooManyRequests }
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        let limit = request.url == CommunityIndex.url ? 6_000_000 : 2_000_000
        var data = Data()
        for try await byte in bytes {
            guard data.count < limit else { throw URLError(.dataLengthExceedsMaximum) }
            data.append(byte)
        }
        return data
    }
}

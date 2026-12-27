import Foundation

/// Public metadata only. No song names or account data leave the Mac during
/// index search. Prefer the newest submission when multiple revisions exist.
struct CommunityIndex: Sendable {
    static let url = URL(string: "https://raw.githubusercontent.com/amll-dev/amll-ttml-db/refs/heads/main/metadata/raw-lyrics-index.jsonl")!
    private struct Row: Decodable {
        struct Pair: Decodable {
            let key: String
            let values: [String]
            init(from decoder: Decoder) throws {
                var input = try decoder.unkeyedContainer()
                key = try input.decode(String.self)
                values = try input.decode([String].self)
            }
        }
        let metadata: [Pair]
    }
    private struct Entry: Sendable {
        let titles: [String]
        let artists: [String]
        let files: [String]
    }
    private var entries: [Entry] = []

    init(_ data: Data) throws {
        guard data.count <= 6_000_000 else { throw URLError(.dataLengthExceedsMaximum) }
        let decoder = JSONDecoder()
        for line in data.split(separator: 10, maxSplits: 15000) {
            try Task.checkCancellation()
            guard line.count < 16_384, let row = try? decoder.decode(Row.self, from: line) else { continue }
            func values(_ key: String) -> [String] {
                Array((row.metadata.first { $0.key == key }?.values ?? []).prefix(12)).filter { !$0.isEmpty && $0.count <= 240 }
            }
            let titles = values("musicName"), artists = values("artists")
            guard !titles.isEmpty, !artists.isEmpty else { continue }
            var paths = [String]()
            for (key, folder) in [("ncmMusicId", "ncm-lyrics"), ("qqMusicId", "qq-lyrics"),
                                  ("appleMusicId", "am-lyrics"), ("spotifyId", "spotify-lyrics")] {
                if let id = values(key).first(where: { $0.range(of: #"^[A-Za-z0-9]{1,48}\z"#, options: .regularExpression) != nil }) {
                    paths.append(folder + "/" + id)
                }
            }
            if !paths.isEmpty { entries.append(Entry(titles: titles, artists: artists, files: paths)) }
        }
        if entries.isEmpty { throw URLError(.cannotParseResponse) }
    }

    func files(for song: CatalogItem) -> [String] {
        let variants = Lyrics.variants(song)
        let artists = Set(variants.map { $0.subtitle.lowercased() }).subtracting([""])
        let names = Set(variants.map { Lyrics.normalized($0.title) }).subtracting([""])
        var found = [String]()
        for entry in entries.reversed() {
            if Task.isCancelled { return [] }
            guard entry.artists.contains(where: { artists.contains($0.lowercased()) }) ||
                  artists.contains(entry.artists.joined(separator: ", ").lowercased()) else { continue }
            guard entry.titles.contains(where: { names.contains(Lyrics.normalized($0)) }) else { continue }
            for path in entry.files where !found.contains(path) {
                found.append(path)
                if found.count == 2 { return found }
            }
        }
        return found
    }

    func lookup(_ song: CatalogItem, duration: Double, fetch: Lyrics.Fetch) async throws -> LyricMatch? {
        for file in files(for: song) {
            try Task.checkCancellation()
            let base = "https://raw.githubusercontent.com/amll-dev/amll-ttml-db/refs/heads/main/"
            guard let url = URL(string: base + file + ".ttml"), let data = try await fetch(Lyrics.request(url)) else { continue }
            let lines = TimedText.parse(data)
            guard let last = lines.last, duration <= 0 || last.time <= duration + 2 else { continue }
            return LyricMatch(source: .community, lines: lines)
        }
        return nil
    }
}

actor IndexCache {
    static let shared = IndexCache()
    private var index: CommunityIndex?
    private var expiry = Date.distantPast
    func load(fetch: Lyrics.Fetch) async throws -> CommunityIndex? {
        if let index, expiry > Date() { return index }
        guard let data = try await fetch(Lyrics.request(CommunityIndex.url)) else { return nil }
        let fresh = try CommunityIndex(data)
        try Task.checkCancellation()
        index = fresh
        expiry = Date().addingTimeInterval(6 * 3600)
        return fresh
    }
}

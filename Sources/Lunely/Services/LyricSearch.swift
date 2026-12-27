import Foundation

extension Lyrics {
    static func variants(_ song: CatalogItem) -> [CatalogItem] {
        let clean = fallback(song) ?? song
        var variants = [song]
        if clean != song { variants.append(clean) }
        func add(_ title: String, _ artist: String) {
            guard !variants.contains(where: { $0.title == title && $0.subtitle == artist }) else { return }
            variants.append(CatalogItem(key: song.key, kind: .song, title: title, subtitle: artist))
        }
        let title = simplified(clean.title), artist = simplified(clean.subtitle)
        add(title, artist)
        if (title + artist).unicodeScalars.contains(where: { (0x3400...0x9fff).contains($0.value) }) {
            func traditional(_ text: String) -> String {
                text.applyingTransform(StringTransform("Traditional-Simplified"), reverse: true) ?? text
            }
            add(traditional(title), traditional(artist))
        }
        // Independent public title pairs from the multilingual metadata check.
        // Never treat a translated base title as an alternate live/remix edition.
        if ["jay chou", "周杰伦"].contains(normalized(artist)) {
            let pairs = [("Sunny Day", "晴天"), ("A Dandelion's Promise", "蒲公英的约定"),
                         ("Rice Field", "稻香"), ("Blue and White Porcelain", "青花瓷"),
                         ("The Longest Movie", "最长的电影"), ("Love Confession", "告白气球")]
            if let pair = pairs.first(where: { normalized($0.0) == normalized(title) || $0.1 == title }) {
                add(pair.1, "周杰伦")
                add(pair.0, "Jay Chou")
            } else if artist == "Jay Chou" { add(title, "周杰伦") }
        }
        return variants
    }

    static func records(_ song: CatalogItem, fetch: Fetch = download) async throws -> [LyricRecord] {
        for metadata in [true, false] {
            try Task.checkCancellation()
            let data: Data
            do {
                guard let response = try await fetch(query(song, metadata: metadata)) else { continue }
                data = response
            } catch let error as URLError where metadata && error.code == .badServerResponse {
                continue
            }
            if let result = try? JSONDecoder().decode([LyricRecord].self, from: data) {
                return Array(result.prefix(20))
            }
            if !metadata { throw URLError(.cannotParseResponse) }
        }
        return []
    }

    static func byID(_ id: Int64, fetch: Fetch = download) async throws -> LyricMatch? {
        guard id > 0, let url = URL(string: "https://lrclib.net/api/get/\(id)"),
              let data = try await fetch(request(url)) else { return nil }
        let record = try JSONDecoder().decode(LyricRecord.self, from: data)
        guard record.id == id else { return nil }
        return record.match
    }

    static func ranked(_ rows: [LyricRecord], for song: CatalogItem, duration: Double,
                       album: String?) -> [LyricRecord] {
        rows.compactMap { record -> (LyricRecord, Double)? in
            guard record.available, let delta = matchScore(title: record.trackName, artist: record.artistName,
                length: record.duration, for: song, duration: duration) else { return nil }
            let albumBonus: Double = if let album, !album.isEmpty,
                normalized(record.albumName ?? "") == normalized(album) { 1 } else { 0 }
            let bonus: Double = record.hasWordSync == true ? 2 : record.synced ? 1 : 0
            return (record, delta - bonus - albumBonus)
        }.sorted { $0.1 < $1.1 }.map(\.0)
    }

    static func automatic(_ song: CatalogItem, duration: Double, fetch: Fetch) async throws -> LyricMatch? {
        var reserve: LyricMatch?
        var seen = Set<Int64>()
        let spellings = variants(song)
        let original = fallback(song) ?? song
        for variant in spellings {
            try Task.checkCancellation()
            let alias = normalized(variant.title) != normalized(original.title) ||
                normalized(variant.subtitle) != normalized(original.subtitle)
            if alias && duration <= 0 { continue }
            let rows: [LyricRecord]
            do { rows = try await records(variant, fetch: fetch) }
            catch { try Task.checkCancellation(); if let reserve { return reserve }; throw error }
            let identity = alias ? variant : song
            for record in ranked(rows, for: identity, duration: duration, album: song.album?.name).prefix(3) {
                if alias {
                    guard let length = record.duration, abs(length - duration) <= 3 else { continue }
                }
                if let id = record.id, !seen.insert(id).inserted { continue }
                if reserve?.lines.isEmpty == false && record.hasWordSync != true { continue }
                var result = record.match
                if result == nil, let id = record.id {
                    do { result = try await byID(id, fetch: fetch) }
                    catch is CancellationError { throw CancellationError() }
                    catch { if let reserve { return reserve }; throw error }
                }
                guard let result else { continue }
                if result.lines.contains(where: { !$0.words.isEmpty }) { return result }
                if !result.lines.isEmpty {
                    reserve = result
                    break
                }
                if reserve == nil || reserve?.instrumental == true { reserve = result }
            }
        }
        return reserve
    }
}

extension LyricRecord {
    var synced: Bool { hasSyncedLyrics == true || !(syncedLyrics ?? "").isEmpty }
    var available: Bool {
        instrumental || synced || hasWordSync == true || hasPlainLyrics == true || !(plainLyrics ?? "").isEmpty
    }
    var match: LyricMatch? {
        let rich = lyricsfile.map(Lyricsfile.parse) ?? []
        let lines = rich.isEmpty ? LyricLine.parse(syncedLyrics ?? "") : rich
        let plain = plainLyrics?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !lines.isEmpty || !plain.isEmpty || instrumental else { return nil }
        return LyricMatch(source: .lrclib, lines: lines, plain: plain,
                          instrumental: instrumental && lines.isEmpty && plain.isEmpty, recordID: id)
    }
}

import Foundation
import Observation
import CryptoKit

// One lookup for all visible lyric surfaces. Discard results when the song,
// provider permissions or last visible surface changes.
@Observable @MainActor
final class LyricSession {
    private let defaults: UserDefaults
    private let fetch: Lyrics.Fetch?
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var track: CatalogItem?
    @ObservationIgnored var duration = 0.0
    private(set) var match: LyricMatch?
    private(set) var message: String?
    var delay = 0.0 {
        didSet {
            // A temporary provider fallback must not replace a saved record ID.
            if !restoring, var saved = choice {
                saved.delay = delay
                store(saved)
            }
        }
    }
    private(set) var revision = UUID()
    private(set) var remembered = false
    @ObservationIgnored private var restoring = false
    private var choiceKey: String?
    private var choice: Choice?
    private struct Choice: Codable {
        var id: Int64?
        var instrumental: Bool
        var delay: Double
    }

    var hasOwner: Bool { choiceKey != nil }
    var canRemember: Bool { hasOwner && (match?.source != .local || match?.instrumental == true) }

    private func store(_ value: Choice) {
        guard let choiceKey else { return }
        choice = value
        defaults.set(try? JSONEncoder().encode(value), forKey: choiceKey)
        remembered = true
    }

    func remember() {
        guard canRemember, let match else { return }
        store(Choice(id: match.recordID, instrumental: match.instrumental, delay: delay))
    }

    func forget(reloadResult: Bool = true) {
        if let choiceKey { defaults.removeObject(forKey: choiceKey) }
        remembered = false
        choice = nil
        delay = 0
        if reloadResult { reload() }
    }

    func use(_ result: LyricMatch, remember: Bool) {
        guard visible, track != nil, result.source != .lrclib || lrclib else { return }
        task?.cancel()
        task = nil
        revision = UUID()
        message = nil
        if remember {
            forget(reloadResult: false)
        } else {
            remembered = false
            choice = nil
            delay = 0
        }
        match = result
        if remember { self.remember() }
    }

    func applyTranslations(_ values: [String], to ticket: UUID) {
        guard ticket == revision, var result = match, result.lines.count == values.count else { return }
        for index in values.indices where !values[index].isEmpty {
            result.lines[index].translation = values[index]
        }
        match = result
        translations = true
    }
    var panel = false { didSet { visibilityChanged() } }
    var viewerVisible = false { didSet { visibilityChanged() } }
    var desktop = false { didSet { visibilityChanged() } }
    var menu: Bool { didSet { defaults.set(menu, forKey: "menuLyrics"); visibilityChanged() } }
    var lrclib: Bool { didSet { save("allowLRCLIB", lrclib) } }
    var amll: Bool { didSet { save("allowAMLL", amll) } }
    var community: Bool { didSet { save("allowCommunityIndex", community) } }
    var ovh: Bool { didSet { save("allowLyricsOVH", ovh) } }
    var preferTimed: Bool { didSet { save("preferTimedLyrics", preferTimed) } }
    var translations: Bool { didSet { defaults.set(translations, forKey: "lyricTranslations") } }

    init(defaults: UserDefaults = .standard, fetch: Lyrics.Fetch? = nil) {
        self.defaults = defaults
        self.fetch = fetch
        menu = defaults.bool(forKey: "menuLyrics")
        lrclib = defaults.bool(forKey: "allowLRCLIB")
        amll = defaults.bool(forKey: "allowAMLL")
        community = defaults.bool(forKey: "allowCommunityIndex")
        ovh = defaults.bool(forKey: "allowLyricsOVH")
        preferTimed = defaults.bool(forKey: "preferTimedLyrics")
        translations = defaults.object(forKey: "lyricTranslations") as? Bool ?? true
    }

    var enabled: Bool { lrclib || amll || community || ovh }
    private var visible: Bool { panel || viewerVisible || desktop || menu }

    private func save(_ key: String, _ value: Bool) {
        defaults.set(value, forKey: key)
        reload()
    }

    func setTrack(_ song: CatalogItem?, owner: QueueMemory.Owner? = .guest) {
        track = song
        duration = 0
        restoring = true
        choiceKey = nil
        choice = nil
        if let song, let owner {
            let salt = defaults.string(forKey: "lyricsSalt").flatMap(UUID.init(uuidString:)) ?? UUID()
            defaults.set(salt.uuidString, forKey: "lyricsSalt")
            let key = Data((salt.uuidString + song.key).utf8) + owner.fingerprint(salt: salt)
            choiceKey = "lyricChoice." + Data(SHA256.hash(data: key)).base64EncodedString()
            if let choiceKey, let data = defaults.data(forKey: choiceKey),
               let saved = try? JSONDecoder().decode(Choice.self, from: data), (-10...10).contains(saved.delay) {
                choice = saved
            }
        }
        remembered = choice != nil
        delay = choice?.delay ?? 0
        restoring = false
        reload()
    }

    private func visibilityChanged() {
        if !visible || (task == nil && match == nil && message == nil) { reload() }
    }

    func reload() {
        task?.cancel()
        task = nil
        revision = UUID()
        match = nil
        message = nil
        guard visible, let song = track else { return }
        if choice?.instrumental == true {
            match = LyricMatch(source: .local, instrumental: true)
            return
        }
        guard enabled else { return }
        let preferredID = lrclib ? choice?.id : nil
        var sources = Set<LyricSource>()
        if lrclib { sources.insert(.lrclib) }
        if amll { sources.insert(.amll) }
        if community { sources.insert(.community) }
        if ovh { sources.insert(.ovh) }
        task = Task { [weak self, sources, preferTimed, fetch] in
            do {
                if let preferredID, let result = try await Lyrics.byID(preferredID, fetch: fetch ?? Lyrics.download) {
                    try Task.checkCancellation()
                    self?.match = result
                    self?.task = nil
                    return
                }
                let listed = Lyrics.seconds(song.duration)
                for _ in 0..<16 where listed == nil && self?.duration == 0 {
                    try await Task.sleep(for: .milliseconds(250))
                }
                try Task.checkCancellation()
                let length = listed ?? self?.duration ?? 0
                let result: LyricMatch?
                if let fetch {
                    result = try await Lyrics.lookup(song, duration: length, sources: sources,
                                                     preferTimed: preferTimed, fetch: fetch)
                } else {
                    result = try await Lyrics.lookup(song, duration: length, sources: sources, preferTimed: preferTimed)
                }
                try Task.checkCancellation()
                self?.match = result
                if result == nil { self?.message = "No matching lyrics" }
            } catch {
                guard !Task.isCancelled else { return }
                if case CatalogError.tooManyRequests = error { self?.message = "Lyrics request limit reached. Try later." }
                else { self?.message = "Couldn’t load lyrics" }
            }
            self?.task = nil
        }
    }

    func currentLine(at seconds: Double) -> LyricLine? {
        match?.lines.last { $0.time + delay <= seconds }
    }
}

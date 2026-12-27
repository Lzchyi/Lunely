import AVFoundation
import Foundation
import JavaScriptCore
import Testing
@testable import Lunely

private let example = CatalogItem(key: "abcdefghijk", kind: .song, title: "Sunny Day", subtitle: "Jay Chou", duration: "4:30")

private let sample = """
version: '1.0'
metadata:
  title: 'Fixture'
lines:
  - text: 'A 🪐'
    start_ms: 120
    end_ms: 1700
    words:
      - text: 'A '
        start_ms: 120
      - text: '🪐'
        start_ms: 940
  - start_ms: 1750
    text: "B"
plain: |
  A 🪐
  B
"""

@Test func richTimingHasSafeBoundsAndLineFallback() throws {
    let lines = Lyricsfile.parse(sample)
    #expect(lines.map(\.time) == [0.12, 1.75])
    let line = try #require(lines.first)
    let range = try #require(line.activeWord(at: 0.941))
    #expect(line.text[range] == "🪐")
    #expect(line.activeWord(at: 1.71) == nil)
    let mismatched = sample.replacingOccurrences(of: "text: 'A '", with: "text: 'C '")
    #expect(Lyricsfile.parse(mismatched).first?.words.isEmpty == true)
    #expect(Lyricsfile.parse(sample.replacingOccurrences(of: "1.0'", with: "2.0'")).isEmpty)
    #expect(Lyricsfile.parse(sample.replacingOccurrences(of: "start_ms: 940", with: "start_ms: -1")).isEmpty)
    #expect(Lyricsfile.parse(sample.replacingOccurrences(of: "text: '🪐'", with: "text: *anchor")).isEmpty)
    #expect(Lyricsfile.parse(sample.replacingOccurrences(of: "  - ", with: "- ")).isEmpty)
}

@Test func alternateSpellingsFindTimedLyricsWithoutSendingIdentifiers() async throws {
    let result = try await Lyrics.lookup(example, duration: 270, sources: [.lrclib]) { request in
        let url = try #require(request.url)
        #expect(url.host == "lrclib.net")
        #expect(!url.absoluteString.contains(example.key) && !request.httpShouldHandleCookies)
        if url.path == "/api/get/51" {
            #expect(url.query == nil)
            return try JSONSerialization.data(withJSONObject: ["id": 51, "trackName": "晴天",
                "artistName": "周杰伦", "duration": 269, "instrumental": false, "lyricsfile": sample])
        }
        #expect(url.path == "/api/v2/search")
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        #expect(Set(query.map(\.name)) == ["track_name", "artist_name"])
        if query.first?.value == "Sunny Day" { return Data("[]".utf8) }
        return Data("""
        [{"id":40,"trackName":"晴天 (Live)","artistName":"周杰伦","duration":270,"instrumental":false,"hasWordSync":true},
         {"id":50,"trackName":"晴天","artistName":"周杰伦","duration":240,"instrumental":false,"hasWordSync":true},
         {"id":51,"trackName":"晴天","artistName":"周杰伦","duration":269,"instrumental":false,"hasWordSync":true}]
        """.utf8)
    }
    #expect(result?.recordID == 51)
    #expect(result?.lines.first?.words.count == 2)
}

@Test func fallbackWorksWithoutBetaSearch() async throws {
    let song = CatalogItem(key: example.key, kind: .song, title: "Fixture", subtitle: "Test")
    let result = try await Lyrics.lookup(song, duration: 25, sources: [.lrclib]) { req in
        if req.url?.path == "/api/v2/search" { return nil }
        #expect(req.url?.path == "/api/search")
        return Data(#"[{"id":8,"trackName":"Fixture","artistName":"Test","duration":25,"instrumental":false,"lyricsfile":"unsupported","syncedLyrics":"[00:02]Demo"}]"#.utf8)
    }
    #expect(result?.lines.first?.text == "Demo")
}

@MainActor @Test func choicesArePrivateToSongAndProfileAndImportsStayLocal() async throws {
    let name = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    let session = LyricSession(defaults: defaults) { _ in Issue.record("Unexpected request"); return nil }
    session.panel = true
    session.setTrack(example)
    let result = try #require(Lyrics.imported(Data("[00:00]Fixture".utf8), extension: "lrc"))
    session.use(result, remember: false)
    #expect(session.currentLine(at: 0)?.text == "Fixture")
    let ticket = session.revision
    session.use(LyricMatch(source: .local, instrumental: true), remember: true)
    session.delay = 0.75
    session.setTrack(example, owner: .profile(name: "A", photo: URL(string: "https://yt3.ggpht.com/test")!))
    #expect(session.match == nil && !session.remembered)
    session.setTrack(example)
    #expect(session.match?.instrumental == true && session.delay == 0.75)
    session.forget()
    session.use(result, remember: false)
    session.applyTranslations(["Old"], to: ticket)
    #expect(session.match?.lines.first?.translation == nil)
    session.applyTranslations(["New"], to: session.revision)
    #expect(session.match?.lines.first?.translation == "New")
    session.setTrack(nil)
    #expect(session.match == nil)
    #expect(Lyrics.imported(Data("<!DOCTYPE x>".utf8), extension: "ttml") == nil)
    #expect(Lyrics.imported(Data(repeating: 1, count: 2_000_001), extension: "lrc") == nil)
}

@MainActor @Test func changingDelayKeepsTheChosenRecordAcrossConsentChanges() async throws {
    let name = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    let session = LyricSession(defaults: defaults) { request in
        #expect(request.url?.path == "/api/get/89")
        return Data(#"{"id":89,"trackName":"Fixture","artistName":"Test","duration":42,"instrumental":false,"syncedLyrics":"[00:01]Demo"}"#.utf8)
    }
    session.setTrack(example)
    session.lrclib = true
    session.panel = true
    session.use(LyricMatch(source: .lrclib, plain: "Fixture", recordID: 89), remember: true)
    session.lrclib = false
    session.delay = -0.25
    session.setTrack(nil)
    session.setTrack(example)
    #expect(session.match == nil && session.delay == -0.25)
    session.lrclib = true
    for _ in 0..<100 where session.match == nil { try await Task.sleep(for: .milliseconds(5)) }
    #expect(session.match?.recordID == 89 && session.currentLine(at: 0.75)?.text == "Demo")
}

@Test func recoveryNeedsBothChoicesAndNeverRestoresPositionAcrossUsers() throws {
    let name = UUID().uuidString
    let prefs = try #require(UserDefaults(suiteName: name))
    defer { prefs.removePersistentDomain(forName: name) }
    let memory = QueueMemory(defaults: prefs)
    var q = PlayQueue()
    q.replace(with: [example])
    let now = Playback(elapsed: 3, duration: 12, playing: true)
    prefs.set(true, forKey: QueueMemory.preference)
    memory.checkpoint(q, playback: now, owner: .guest)
    #expect(memory.take() == nil)
    prefs.set(true, forKey: QueueMemory.recovery)
    memory.checkpoint(q, playback: now, owner: .guest)
    let saved = try #require(memory.take())
    #expect(saved.restore(for: .guest)?.playback == Playback(elapsed: 3, duration: 12))
    #expect(saved.restore(for: .profile(name: "X", photo: URL(string: "https://yt3.ggpht.com/a")!)) == nil)
    memory.checkpoint(q, playback: now, owner: .guest)
    memory.clear()
    #expect(memory.take() == nil)
}

@MainActor @Test func sleepAndRecommendationTasksRespectChanges() async throws {
    let timer = SleepTimer()
    var fires = 0
    timer.schedule(seconds: 0.01) { fires += 1 }
    timer.afterSong()
    try await Task.sleep(for: .milliseconds(30))
    #expect(fires == 0 && timer.endOfSong)
    timer.schedule(seconds: 0.005) { fires += 1 }
    for _ in 0..<50 where fires == 0 { try await Task.sleep(for: .milliseconds(5)) }
    #expect(fires == 1 && timer.deadline == nil)
    var q = PlayQueue()
    q.replace(with: [example])
    let prep = RadioPreparation()
    let position = Playback(elapsed: 46, duration: 60, playing: true)
    q.repeatMode = .all
    prep.prepare(queue: q, playback: position) { _ in Issue.record("Repeat"); return [] }
    #expect(prep.take(for: example.key) == nil)
    q.repeatMode = .off
    prep.prepare(queue: q, playback: position) { _ in [example] }
    prep.prepare(queue: q, playback: position) { _ in Issue.record("Duplicate"); return [] }
    let request = try #require(prep.take(for: example.key))
    #expect(await request.value?.first == example)
    #expect(prep.take(for: example.key) == nil)
}

@Test func albumAndArtistLinksSurviveQueueing() throws {
    let data = Data("""
    {"contents":{"sectionListRenderer":{"contents":[{"musicShelfRenderer":{"contents":[
    {"musicResponsiveListItemRenderer":{"playlistItemData":{"videoId":"abcdefghijk"},"flexColumns":[
      {"musicResponsiveListItemFlexColumnRenderer":{"text":{"simpleText":"Example"}}},
      {"musicResponsiveListItemFlexColumnRenderer":{"text":{"runs":[{"text":"Artist","navigationEndpoint":{"browseEndpoint":{"browseId":"UCdemo"}}}]}}}
    ]}}]}}]}}}
    """.utf8)
    let album = CatalogItem(key: "MPREtest", kind: .album, title: "Collection")
    let page = try CatalogParser.parse(data, for: .collection(album))
    let song = try #require(page.shelves.first?.items.first)
    var queue = PlayQueue()
    queue.replace(with: [song])
    #expect(queue.current?.album?.key == album.key)
    #expect(queue.current?.artists?.first?.name == "Artist")
}

@Test func localPreviewRendersContinuousPCMAndRejectsWrongSampleRate() async throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: folder) }
    func writeProbe(_ hz: Double) throws -> URL {
        let url = folder.appending(path: "\(Int(hz)).wav")
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: hz, channels: 1))
        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4800))
        buffer.frameLength = buffer.frameCapacity
        let channel = try #require(buffer.floatChannelData?[0])
        for i in 0..<4800 { channel[i] = i < 2400 ? 0.25 : -0.25 }
        try file.write(from: buffer)
        return url
    }
    let url = try writeProbe(48000)
    let joined = try await AudioExperiment.render([url, url], fade: 0)
    #expect(joined.count == 44 + 2 * 9600)
    // Read the signed PCM samples directly on each side of the join.
    let boundary = 44 + 2 * 4800
    let last = joined.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: boundary - 2, as: Int16.self) }
    let first = joined.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: boundary, as: Int16.self) }
    #expect(last < 0 && first > 0 && last == -first)
    let mixed = try await AudioExperiment.render([url, url], fade: 0.05)
    #expect(mixed.count == 44 + 2 * 7200)
    let invalid = try writeProbe(44100)
    await #expect(throws: AudioExperiment.Failure.self) {
        try await AudioExperiment.render([invalid], fade: 0)
    }
}

@Test func transitionIsContiguousAndHasEqualPower() {
    let a = [Float](repeating: 1, count: 9)
    let b = [Float](repeating: 0, count: 7)
    #expect(AudioExperiment.transition(a, b, frames: 0) == a + b)
    let left = AudioExperiment.transition(a, b, frames: 5)
    let right = AudioExperiment.transition(b, a, frames: 5)
    #expect(left.count == 11)
    for i in 0..<5 {
        let x = left[4 + i], y = right[2 + i]
        #expect(abs(x * x + y * y - 1) < 0.0001)
    }
}

@MainActor @Test func levelingOnlyAttenuatesEligibleAudioAndReleasesItsMeter() throws {
    let js = try #require(JSContext())
    js.evaluateScript("""
    const location = {origin: "https://music.youtube.com"};
    const media = {readyState:4, currentSrc:"blob:"+location.origin+"/probe", volume:1};
    const node = () => ({ connect(){}, disconnect(){}, Q:{}, frequency:{},
        gain:{value:1, setTargetAtTime(v){ this.value = v; }} });
    let power = -18;
    class AudioContext {
        constructor() { this.state = 'running'; this.currentTime = 0; this.sampleRate = 48000; }
        createGain() { return node(); }
        createBiquadFilter() { return node(); }
        createMediaElementSource() { return node(); }
        createAnalyser() {
            return {frequencyBinCount: 1024, getFloatFrequencyData(data) {
                data.fill(-Infinity); data[60] = power;
            }};
        }
    }
    function run(normalizeVolume, advertising=false, eqGains=[]) {
        if (media.lunelyGraph) media.lunelyGraph.context.currentTime++;
        \(EqualizerBridge.script)
        return eqStatus;
    }
    """)
    #expect(js.evaluateScript("run(false); !media.lunelyGraph").toBool())
    js.evaluateScript("for (let i=0; i<6; i++) run(true)")
    let reduced = js.evaluateScript("media.lunelyGraph.preamp.gain.value").toDouble()
    #expect(reduced < 1 && reduced > 0.24)
    #expect(js.evaluateScript("run(true,true); !media.lunelyGraph.meter && media.lunelyGraph.preamp.gain.value===1").toBool())
    #expect(js.evaluateScript("power=-60; for (let i=0;i<6;i++) run(true); media.lunelyGraph.preamp.gain.value===1").toBool())
    #expect(js.evaluateScript("run(false,false,[3,0,0,0,0]); !media.lunelyGraph.meter && media.lunelyGraph.filters[0].gain.value===3").toBool())
    #expect(js.exception == nil)
}


@Test func multilingualIndexChecksArtistEditionAndSafeCatalogPaths() async throws {
    let data = Data("""
    {"metadata":[["artists",["Test"]],["musicName",["One","第一"]],["qqMusicId",["QQdemo"]],["ncmMusicId",["../wrong"]]]}
    {"metadata":[["artists",["Test"]],["musicName",["第一 (Live)"]],["ncmMusicId",["112"]]]}
    {"metadata":[["artists",["Another"]],["musicName",["第一"]],["ncmMusicId",["113"]]]}
    """.utf8)
    let index = try CommunityIndex(data)
    let first = CatalogItem(key: example.key, kind: .song, title: "第一", subtitle: "Test")
    #expect(index.files(for: first) == ["qq-lyrics/QQdemo"])
    let result = try await index.lookup(first, duration: 50) { request in
        let url = try #require(request.url)
        #expect(url.host == "raw.githubusercontent.com" && url.query == nil)
        #expect(url.path.hasSuffix("/qq-lyrics/QQdemo.ttml"))
        return Data("<tt><p begin='1s'>Fixture</p></tt>".utf8)
    }
    #expect(result?.lines.first?.text == "Fixture")
    #expect(result?.source == .community)
}

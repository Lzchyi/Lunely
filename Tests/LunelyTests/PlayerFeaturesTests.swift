import AppKit
import Foundation
import JavaScriptCore
import MediaPlayer
import Testing
@testable import Lunely

private let first = CatalogItem(key: "abcdefghijk", kind: .song, title: "One", subtitle: "Test", duration: "2:00")
private let second = CatalogItem(key: "test0000002", kind: .song, title: "Two")
private let third = CatalogItem(key: "test0000003", kind: .song, title: "Three")

@MainActor @Test func systemArtworkCanBeRequestedOnABackgroundQueue() async throws {
    let context = try #require(CGContext(data: nil, width: 96, height: 96, bitsPerComponent: 8,
        bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    context.setFillColor(CGColor(gray: 0.4, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: 96, height: 96))
    let bitmap = try #require(context.makeImage())
    let image = NSImage(cgImage: bitmap, size: CGSize(width: 96, height: 96))
    // Construct on the main actor as in update(), then call the real
    // MediaPlayer API from a worker like the system's Now Playing service.
    let artwork = MediaControls.makeArtwork(image)
    let sizes = await Task.detached {
        [24, 48, 96].compactMap { length in
            artwork?.image(at: CGSize(width: length, height: length))?.size.width
        }
    }.value
    #expect(sizes == [24, 48, 96])
}

@Test func reorderAndShuffleProtectCurrentHistoryAndDuplicates() {
    var q = PlayQueue()
    q.replace(with: [first, second, third, first, third], startingAt: second)
    let ids = q.entries.map(\.id)
    #expect(Set(ids).count == 5)
    q.moveUpcoming(from: [0], to: 3)
    #expect(q.entries.map(\.id) == [ids[0], ids[1], ids[3], ids[4], ids[2]])
    let before = q.entries.map(\.id)
    q.toggleShuffle()
    #expect(q.shuffled && q.index == 1)
    #expect(q.entries.prefix(2).map(\.id) == Array(ids.prefix(2)))
    #expect(Set(q.entries.map(\.id)) == Set(before))
    q.toggleShuffle()
    #expect(q.entries.map(\.id) == before)
    q.moveUpcoming(from: [7], to: 0)
    #expect(q.entries.map(\.id) == before)
    q.toggleShuffle()
    q.enqueue(second, next: true)
    q.toggleShuffle()
    #expect(q.upcoming.first?.song == second)
    #expect(q.current == second)
}

@Test func repeatOneIgnoresManualSkipAndAllWraps() {
    var q = PlayQueue()
    q.repeatMode = .all
    #expect(q.nextIndex(automatic: true) == nil)
    q.replace(with: [first, second])
    q.repeatMode = .one
    #expect(q.nextIndex(automatic: true) == 0)
    #expect(q.nextIndex(automatic: false) == 1)
    q.select(1)
    #expect(q.nextIndex(automatic: true) == 1)
    #expect(q.nextIndex(automatic: false) == nil)
    q.repeatMode = .all
    #expect(q.nextIndex(automatic: true) == 0)
    q.repeatMode = .off
    #expect(q.nextIndex(automatic: true) == nil)
}

@Test func radioOnlyReadsTheMusicQueueAndRejectsRecentTracks() throws {
    let req = try CatalogClient.radioRequest(seed: first.key)
    #expect(req.url?.path == "/youtubei/v1/next")
    #expect(!req.httpShouldHandleCookies)
    #expect(throws: CatalogError.self) { try CatalogClient.radioRequest(seed: "not-an-id") }
    let item = #"{"videoId":"test0000002","title":{"simpleText":"Two"},"shortBylineText":{"runs":[{"text":"Fixture"}]}}"#
    let data = Data("""
    {"contents":{"singleColumnMusicWatchNextResultsRenderer":{"tabbedRenderer":{
      "watchNextTabbedResultsRenderer":{"tabs":[{"tabRenderer":{"content":{"musicQueueRenderer":{
        "content":{"playlistPanelRenderer":{"contents":[
          {"playlistPanelVideoRenderer":\(item)},{"menu":{"playlistPanelVideoRenderer":\(item)}},
          {"playlistPanelVideoRenderer":{"videoId":"invalid","title":{"simpleText":"Invalid"}}}
        ]}}
      }}}}]}
    }}}}
    """.utf8)
    let parsed = try CatalogParser.radio(data)
    #expect(parsed.map(\.key) == [second.key])
    #expect(parsed.first?.subtitle == "Fixture")
    var q = PlayQueue()
    q.replace(with: [first])
    #expect(q.appendRadio([first, first]) == false)
    let added = q.appendRadio(parsed + [second, first, third])
    #expect(added)
    #expect(q.songs.map(\.key) == [first.key, second.key, third.key])
}

@MainActor @Test func systemMediaMetadataOnlyIncludesDisplayAndTimingFields() {
    let info = MediaControls.metadata(song: first, playback: Playback(elapsed: 42, duration: 120, playing: true))
    #expect(info[MPMediaItemPropertyTitle] as? String == "One")
    #expect(info[MPMediaItemPropertyArtist] as? String == "Test")
    #expect(info[MPNowPlayingInfoPropertyElapsedPlaybackTime] as? Double == 42)
    #expect(info[MPNowPlayingInfoPropertyPlaybackRate] as? Double == 1)
    #expect(info.values.compactMap { $0 as? String }.contains(first.key) == false)
}

@MainActor @Test func accessoryPlayAndPauseAreIdempotent() throws {
    let js = try #require(JSContext())
    js.evaluateScript("""
    const location = {origin:'https://music.youtube.com',pathname:'/watch'};
    const expectedID = 'abcdefghijk', outputVolume = 0.4, resumeAt = 0, value = 0;
    class URLSearchParams { get() { return expectedID; } }
    let plays = 0, pauses = 0;
    const media = {paused:true, addEventListener(){}, play(){plays++; this.paused=false;},
        pause(){pauses++; this.paused=true;}};
    const document = {querySelector:s => s.includes('ad-showing') ? null : media};
    const run = async command => { \(PlayerBridge.function) };
    run('play'); run('play'); run('pause'); run('pause');
    """)
    #expect(js.exception == nil)
    #expect(js.evaluateScript("plays===1 && pauses===1 && media.paused").toBool())
}

private let fixtureXML = """
<tt xmlns:ttm="http://www.w3.org/ns/ttml#metadata"><body><div>
<p begin="00:01.000" end="00:04"><span begin="1s" end="2s">🌗</span> <span begin="2000ms" end="00:03">Test</span><span ttm:role="x-translation" xml:lang="zh">測試</span><span ttm:role="x-bg">Ignored</span></p>
<p begin="00:00:04.2" end="6s">Plain</p>
</div></body></tt>
"""

@Test func timedTextPreservesSpacingEmojiTranslationAndWordBoundaries() throws {
    let lines = TimedText.parse(Data(fixtureXML.utf8))
    let line = try #require(lines.first)
    #expect(lines.map(\.time) == [1, 4.2])
    #expect(line.text == "🌗 Test")
    #expect(line.translation == "測試")
    let word = try #require(line.activeWord(at: 2))
    #expect(line.text[word] == "Test")
    #expect(line.activeWord(at: 3) == nil)
    #expect(TimedText.seconds("01:70") == nil)
    #expect(TimedText.seconds("-1s") == nil)
    #expect(TimedText.parse(Data("<!DOCTYPE tt><tt><p begin='0s'>No</p></tt>".utf8)).isEmpty)
}

@Test func richSourceRequestsTTMLOnlyForAnEnabledMatchingProvider() async throws {
    let result = try await Lyrics.lookup(first, duration: 120, sources: [.lrclib, .amll], preferTimed: true) { request in
        if request.url?.host == "music.163.com" {
            return Data(#"{"code":200,"result":{"songs":[{"id":52,"name":"One","artists":[{"name":"Test"}],"duration":120000}]}}"#.utf8)
        }
        #expect(request.url?.host == "raw.githubusercontent.com")
        #expect(request.url?.path.hasSuffix("/52.ttml") == true)
        return Data(fixtureXML.utf8)
    }
    #expect(result?.lines.first?.words.count == 2)
}

private actor Requests {
    var count = 0
    func fetch() -> Data {
        count += 1
        return Data(#"[{"trackName":"One","artistName":"Test","duration":120,"instrumental":false,"syncedLyrics":"[00:01]Test"}]"#.utf8)
    }
}

@MainActor @Test func lyricWindowsShareOneRequestAndReleasePrivateResults() async throws {
    let name = "TestLyrics-\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    let requests = Requests()
    let session = LyricSession(defaults: defaults) { _ in await requests.fetch() }
    session.setTrack(first)
    session.viewerVisible = true
    #expect(await requests.count == 0)
    session.lrclib = true
    for _ in 0..<100 where session.match == nil { try await Task.sleep(for: .milliseconds(5)) }
    #expect(session.currentLine(at: 1)?.text == "Test")
    session.panel = true
    session.desktop = true
    session.menu = true
    session.delay = 1
    #expect(session.currentLine(at: 1) == nil)
    session.panel = false
    session.desktop = false
    #expect(session.currentLine(at: 2)?.text == "Test")
    #expect(await requests.count == 1)
    session.menu = false
    #expect(session.currentLine(at: 2)?.text == "Test")
    session.viewerVisible = false
    #expect(session.match == nil)
}

@MainActor @Test func viewerLocalLyricsSurvivePanelCloseButNeverFollowTheNextTrack() throws {
    let name = "LocalLyrics-\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    let session = LyricSession(defaults: defaults)
    session.panel = true
    session.setTrack(first)
    session.use(LyricMatch(source: .local, lines: [.init(time: 3, text: "Local timing check")]), remember: false)
    let ticket = session.revision
    session.delay = 0.75
    session.viewerVisible = true
    session.panel = false
    #expect(session.currentLine(at: 3.5) == nil)
    #expect(session.currentLine(at: 3.75)?.text == "Local timing check")
    session.setTrack(second)
    session.applyTranslations(["Stale result"], to: ticket)
    #expect(session.match == nil)
    #expect(session.delay == 0)
    #expect(!session.enabled)
}

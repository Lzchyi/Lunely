import Foundation
import Testing
@testable import Lunely

@Test func lyricLookupEncodesOnlyTrackAndArtistAndPrefersTheMatchingVersion() throws {
    let song = CatalogItem(key: "abcdefghijk", kind: .song, title: "A + B", subtitle: "X & Y")
    let request = Lyrics.query(song)
    let url = try #require(request.url)
    #expect(url.host == "lrclib.net")
    #expect(url.absoluteString.contains("%2B"))
    #expect(!url.absoluteString.contains(song.key))
    #expect(!request.httpShouldHandleCookies)
    let records = [30.0, 183.0].map {
        LyricRecord(trackName: "A + B", artistName: "X & Y", duration: $0, instrumental: false,
                    plainLyrics: "Example", syncedLyrics: nil)
    }
    #expect(Lyrics.best(records, for: song, duration: 180)?.duration == 183)
    #expect(Lyrics.best(records, for: song, duration: 250) == nil)
}

@Test func missingDurationsDoNotBreakChineseLyricsOrChooseAnUnverifiedEdition() async throws {
    let song = CatalogItem(key: "abcdefghijk", kind: .song, title: "最長的電影", subtitle: "周杰倫")
    let fetch: Lyrics.Fetch = { request in
        switch request.url?.path {
        case "/api/v2/search":
            return Data("""
            [{"id":71,"trackName":"最長的電影","artistName":"周杰倫","duration":null,"instrumental":false,"hasWordSync":true},
             {"id":72,"trackName":"最長的電影","artistName":"周杰倫","duration":235,"instrumental":false,"hasSyncedLyrics":true},
             {"id":73,"trackName":"最長的電影","artistName":"周杰倫","instrumental":false,"hasWordSync":true}]
            """.utf8)
        case "/api/get/72":
            return Data(#"{"id":72,"trackName":"最長的電影","artistName":"周杰倫","duration":235,"instrumental":false,"syncedLyrics":"[00:01]測試"}"#.utf8)
        case "/api/get/71":
            return Data(#"{"id":71,"trackName":"最長的電影","artistName":"周杰倫","duration":null,"instrumental":false,"syncedLyrics":"[00:02]手動"}"#.utf8)
        default:
            Issue.record("Unexpected provider fallback")
            return nil
        }
    }
    let rows = try await Lyrics.records(song, fetch: fetch)
    #expect(rows.count == 3)
    #expect(rows.compactMap(\.duration) == [235])
    let ranked = Lyrics.ranked(rows, for: song, duration: 235, album: nil)
    #expect(ranked.compactMap(\.id) == [72])
    let automatic = try await Lyrics.lookup(song, duration: 235, sources: [.lrclib], fetch: fetch)
    #expect(automatic?.recordID == 72 && automatic?.lines.first?.time == 1)
    let manual = try await Lyrics.byID(71, fetch: fetch)
    #expect(manual?.recordID == 71 && manual?.lines.first?.time == 2)
}

@Test func timedLinesAcceptRepeatedTimestampsAndIgnoreInvalidMetadata() {
    let lines = LyricLine.parse("[ar:Example]\n[01:04.02][00:02.5]Second\n[00:00]First\n[00:70]Invalid")
    #expect(lines.map(\.text) == ["First", "Second", "Second"])
    #expect(lines.map(\.time) == [0, 2.5, 64.02])
}

@Test func lyricsRequireIdentityAndRetainEditionInformation() {
    let song = CatalogItem(key: "abcdefghijk", kind: .song, title: "Café (Official Video)", subtitle: "Band, Guest")
    func record(_ title: String, _ artist: String, _ seconds: Double = 181) -> LyricRecord {
        LyricRecord(trackName: title, artistName: artist, duration: seconds, instrumental: true,
                    plainLyrics: nil, syncedLyrics: nil)
    }
    let bad = [record("Cafe (Live)", "Band"), record("Cafe", "Someone"), record("Cafe", "Band, Other"),
               record("Cafe", "Band", 190), record("Cafe (Remix)", "Band, Guest")]
    #expect(Lyrics.best(bad, for: song, duration: 180) == nil)
    let records = bad + [record("Cafe", "Band")]
    #expect(Lyrics.best(records, for: song, duration: 180)?.instrumental == true)
    #expect(Lyrics.best(records, for: song, duration: 0) == nil)
    #expect(Lyrics.fallback(song)?.title == "Café")
    #expect(Lyrics.fallback(song)?.subtitle == "Band")
    #expect(Lyrics.seconds("1:03:04") == 3784)
    #expect(Lyrics.seconds("3:00") == 180)
    #expect(Lyrics.seconds("3:70") == nil)
}

@Test func missingOrMalformedLinesDoNotDisplaceUsablePlainText() {
    let song = CatalogItem(key: "abcdefghijk", kind: .song, title: "Example", subtitle: "Artist")
    let empty = LyricRecord(trackName: "Example", artistName: "Artist", duration: 100,
                            instrumental: false, plainLyrics: " ", syncedLyrics: "[invalid]")
    let plain = LyricRecord(trackName: "Example", artistName: "Artist", duration: 102,
                            instrumental: false, plainLyrics: "Fixture", syncedLyrics: nil)
    #expect(Lyrics.best([empty], for: song, duration: 100) == nil)
    #expect(Lyrics.best([empty, plain], for: song, duration: 100)?.plainLyrics == "Fixture")
}

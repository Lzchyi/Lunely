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

import Foundation
import Testing
@testable import Lunely

private let track = CatalogItem(key: "abcdefghijk", kind: .song, title: "時鐘", subtitle: "實驗室")

@Test func disabledLyricsSendNothing() async throws {
    let result = try await Lyrics.lookup(track, duration: 180, sources: []) { _ in
        Issue.record("Unexpected request")
        return nil
    }
    #expect(result == nil)
}

@Test func chineseLookupMatchesScriptAndVersionAndUsesOnlyTheCatalogID() async throws {
    let match = try await Lyrics.lookup(track, duration: 180, sources: [.lrclib, .amll, .ovh]) { request in
        let url = try #require(request.url)
        #expect(url.scheme == "https")
        #expect(!url.absoluteString.contains(track.key))
        #expect(!request.httpShouldHandleCookies)
        switch url.host {
        case "lrclib.net": throw URLError(.timedOut)
        case "music.163.com":
            #expect(url.absoluteString.removingPercentEncoding?.contains("时钟 实验室") == true)
            return Data("""
            {"code":200,"result":{"songs":[
                {"id":1,"name":"时钟 (Live)","artists":[{"name":"实验室"}],"duration":180000},
                {"id":2,"name":"时钟","artists":[{"name":"实验室"}],"duration":198000},
                {"id":3,"name":"时钟","artists":[{"name":"实验室"}],"duration":181000}
            ]}}
            """.utf8)
        case "raw.githubusercontent.com":
            #expect(url.path.hasSuffix("/ncm-lyrics/3.lrc"))
            #expect(url.query == nil)
            return Data("\u{feff}[offset:+500]\n[00:02]測試".utf8)
        default: Issue.record("Unexpected fallback"); return nil
        }
    }
    #expect(match?.source == .amll)
    #expect(match?.lines == [LyricLine(time: 1.5, text: "測試")])
}

@Test func plainFallbackSurvivesAMLLFailureAndAvoidsExtraRequests() async throws {
    let match = try await Lyrics.lookup(track, duration: 180, sources: [.lrclib, .amll, .ovh]) { request in
        switch request.url?.host {
        case "lrclib.net":
            return Data(#"[{"trackName":"時鐘","artistName":"實驗室","duration":180,"instrumental":false,"plainLyrics":"Fixture"}]"#.utf8)
        case "music.163.com": return Data("invalid".utf8)
        default: Issue.record("Unnecessary lookup"); return nil
        }
    }
    #expect(match?.plain == "Fixture")
    #expect(match?.source == .lrclib)
}

@Test func ovhUsesOnlyEscapedArtistAndTitleAndHonorsCancellation() async throws {
    let song = CatalogItem(key: "abcdefghijk", kind: .song, title: "A + B?", subtitle: "X/Y")
    let match = try await Lyrics.lookup(song, duration: 100, sources: [.ovh]) { request in
        let url = try #require(request.url)
        #expect(url.host == "api.lyrics.ovh")
        #expect(url.query == nil)
        #expect(url.absoluteString.contains("X%2FY"))
        #expect(!url.absoluteString.contains(song.key))
        return Data(#"{"lyrics":"Fallback"}"#.utf8)
    }
    #expect(match?.plain == "Fallback")
    await #expect(throws: CancellationError.self) {
        try await Lyrics.lookup(song, duration: 100, sources: [.lrclib, .ovh]) { request in
            #expect(request.url?.host == "lrclib.net")
            throw CancellationError()
        }
    }
}

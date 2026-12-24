import Foundation
import Testing
@testable import Lunely

@Test func navigationIsNarrowerThanGoogleAndPlaybackIsMusicOnly() throws {
    let signIn = try #require(URL(string: "https://accounts.google.com/ServiceLogin"))
    #expect(MusicSite.allowsNavigation(signIn))
    #expect(!MusicSite.isPlayer(signIn))
    #expect(MusicSite.isPlayer(MusicSite.library))
    for address in ["http://music.youtube.com/", "https://music.youtube.com.example.org",
                    "https://music.youtube.com@evil.invalid", "https://evil.invalid@music.youtube.com",
                    "https://music.youtube.com:8443", "file:///tmp/test", "https://www.youtube.com/watch",
                    "https://accounts.google.com.fakesite.net/", "https://drive.google.com"] {
        let url = try #require(URL(string: address))
        #expect(!MusicSite.allowsNavigation(url))
        #expect(!MusicSite.isPlayer(url))
    }
}

@Test func searchKeepsUnicodeAndPunctuationInsideOneQueryItem() throws {
    let input = "夏 & winter? #1 + ' / ="
    let url = MusicSite.search(input)
    let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
    #expect(components.queryItems == [URLQueryItem(name: "q", value: input)])
    #expect(components.fragment == nil)
    #expect(!url.absoluteString.contains("+"))
}

@Test func pinsStripUnrelatedParametersAndRejectUntrustedIDs() throws {
    var playback = Playback(title: "Example", artist: "Test")
    playback.link = "https://music.youtube.com/watch?list=private&v=a-b_cdEF123&t=21"
    let pin = try #require(playback.pin)
    #expect(pin.url.absoluteString == "https://music.youtube.com/watch?v=a-b_cdEF123")
    for link in ["https://music.youtube.com/watch?v=1234567890%0A", "https://music.youtube.com/watch?v=short",
                 "https://example.org/watch?v=a-b_cdEF123", "https://music.youtube.com/watch?v=12345678901%0A"] {
        playback.link = link
        #expect(playback.pin == nil)
    }
}

@Test func artworkIsLimitedToKnownImageHosts() {
    #expect(MusicSite.cover("https://lh3.googleusercontent.com/test") != nil)
    #expect(MusicSite.cover("https://i.ytimg.com.local/test") == nil)
    #expect(MusicSite.cover("http://localhost/image") == nil)
}

@Test func timelineHandlesLongAndInvalidDurations() {
    #expect(Playback.clock(3695.5) == "1:01:35")
    #expect(Playback.clock(.infinity) == "–:––")
}

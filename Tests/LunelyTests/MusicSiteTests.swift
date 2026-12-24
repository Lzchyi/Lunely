import Foundation
import Testing
@testable import Lunely

@Test func navigationIsNarrowerThanGoogleAndPlaybackIsMusicOnly() throws {
    let signIn = try #require(URL(string: "https://accounts.google.com/ServiceLogin"))
    #expect(MusicSite.allowsNavigation(signIn))
    #expect(!MusicSite.isPlayer(signIn))
    #expect(MusicSite.isPlayer(MusicSite.home))
    for address in ["http://music.youtube.com/", "https://music.youtube.com.example.org",
                    "https://music.youtube.com@evil.invalid", "https://evil.invalid@music.youtube.com",
                    "https://music.youtube.com:8443", "file:///tmp/test", "https://www.youtube.com/watch",
                    "https://accounts.google.com.fakesite.net/", "https://drive.google.com"] {
        let url = try #require(URL(string: address))
        #expect(!MusicSite.allowsNavigation(url))
        #expect(!MusicSite.isPlayer(url))
    }
}

@Test func searchKeepsUnicodeAndPunctuationInsideRequestBody() throws {
    let input = "夏 & winter? #1 + ' / ="
    let request = try CatalogClient.request(for: .search(input, nil))
    let data = try #require(request.httpBody)
    let json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    #expect(json["query"] as? String == input)
    #expect(request.httpShouldHandleCookies == false)
}

@Test func pinsStripUnrelatedParametersAndRejectUntrustedIDs() throws {
    let id = try #require(MusicSite.trackID(URL(string: "https://music.youtube.com/watch?list=private&v=a-b_cdEF123&t=21")))
    let pin = Pin(id: id, title: "Example", artist: "Test")
    #expect(pin.url.absoluteString == "https://music.youtube.com/watch?v=a-b_cdEF123")
    for link in ["https://music.youtube.com/watch?v=1234567890%0A", "https://music.youtube.com/watch?v=short",
                 "https://example.org/watch?v=a-b_cdEF123", "https://music.youtube.com/watch?v=12345678901%0A"] {
        #expect(MusicSite.trackID(URL(string: link)) == nil)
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

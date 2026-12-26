import Foundation
import JavaScriptCore
import Testing
@testable import Lunely

@Test @MainActor func onlyMusicHomeCanReportAccountStatus() throws {
    #expect(PlaybackAccount.isHome(MusicSite.home))
    for url in ["https://accounts.google.com/", "https://music.youtube.com/watch?v=abcdefghijk",
                "http://music.youtube.com/", "https://music.youtube.com.example.org/",
                "https://consent.youtube.com/", "https://music.youtube.com:8443/"] {
        #expect(!PlaybackAccount.isHome(URL(string: url)))
    }
    let context = try #require(JSContext())
    context.evaluateScript("""
    const location = {origin: 'https://accounts.google.com', pathname: '/'};
    let value = true, reads = 0;
    const window = { ytcfg: {get(key) {
        if (key !== 'LOGGED_IN') throw new Error('Unexpected property');
        reads++;
        return value;
    }}};
    const check = () => { \(PlaybackAccount.script) };
    check();
    location.origin = 'https://music.youtube.com';
    location.pathname = '/watch';
    check();
    """)
    #expect(context.evaluateScript("reads").toInt32() == 0)
    context.evaluateScript("location.pathname = '/'")
    func status(_ expression: String) -> AccountStatus {
        AccountStatus.result(context.evaluateScript(expression).toString())
    }
    #expect(status("check()") == .signedIn)
    #expect(status("value = false; check()") == .signedOut)
    #expect(status("value = 'true'; check()") == .unavailable)
    #expect(status("value = undefined; check()") == .unavailable)
    #expect(status("delete window.ytcfg; check()") == .unavailable)
    #expect(context.exception == nil)
}

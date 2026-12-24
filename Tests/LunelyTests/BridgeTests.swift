import JavaScriptCore
import Testing
@testable import Lunely

@MainActor
@Test func playerBridgeIsOriginBoundAndClampsControls() throws {
    let context = try #require(JSContext())
    context.evaluateScript("""
    const location = {origin: 'https://accounts.google.com', pathname: '/watch', search: '?v=a-b_cdEF123'};
    class URLSearchParams { constructor(search) { this.search = search; } get(key) { return key === 'v' ? 'a-b_cdEF123' : null; } }
    let reads = 0;
    const media = {currentTime: 10, duration: 90, seekable: {length: 1}, volume: 0.4, paused: false, ended: false, addEventListener() {}};
    const document = {querySelector: s => { reads++; return s === '#movie_player.ad-showing' ? null : media; }};
    const expectedID = 'a-b_cdEF123';
    const outputVolume = 0.4;
    const run = async (command, value) => { \(PlayerBridge.function) };
    run('volume', 0);
    """)
    #expect(context.exception == nil)
    #expect(context.evaluateScript("reads").toInt32() == 0)
    #expect(context.evaluateScript("media.volume").toDouble() == 0.4)
    context.evaluateScript("""
    location.origin = 'https://music.youtube.com';
    run('volume', 4);
    run('seek', 150);
    """)
    #expect(context.exception == nil)
    #expect(context.evaluateScript("media.volume").toDouble() == 1)
    #expect(context.evaluateScript("media.currentTime").toDouble() == 90)
}

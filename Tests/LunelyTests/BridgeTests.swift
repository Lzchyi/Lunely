import JavaScriptCore
import Testing
@testable import Lunely

// The JavaScript runs on plain objects. No web views, sign-in or media.
@MainActor
@Test func playerBridgeGuardsOriginClampsControlsAndReportsCompletion() throws {
    let context = try #require(JSContext())
    context.evaluateScript("""
    const location = {origin: 'https://accounts.google.com', pathname: '/watch'};
    const expectedID = 'abcdefghijk';
    const outputVolume = 0.5;
    const URLSearchParams = class { get() { return expectedID } };
    let reads = 0, handler, ad = false;
    const media = { currentTime: 10, duration: 90, seekable: {length: 1}, volume: 0.4, paused: false,
                    addEventListener: (name, callback) => handler = callback };
    const document = { querySelector: s => { reads++; return s.includes('ad-showing') ? ad : media; } };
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
    #expect(context.evaluateScript("media.volume").toDouble() == 1)
    #expect(context.evaluateScript("media.currentTime").toDouble() == 90)
    context.evaluateScript("let done = false; ad = true; run('seek', 10); handler(); run('snapshot').then(result => done = result.finished);")
    #expect(context.evaluateScript("media.currentTime").toDouble() == 90)
    #expect(!context.evaluateScript("done").toBool())
    context.evaluateScript("ad = false; handler(); run('snapshot').then(result => done = result.finished);")
    #expect(context.evaluateScript("done").toBool())
}

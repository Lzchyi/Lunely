import JavaScriptCore
import Testing
@testable import Lunely

// Run the actual isolated function against plain objects. No player or network is loaded.
@MainActor
@Test func playerBridgeIsOriginBoundAndClampsControls() throws {
    let context = try #require(JSContext())
    context.evaluateScript("""
    const location = {origin: 'https://accounts.google.com', pathname: '/'};
    let reads = 0;
    const media = { currentTime: 10, duration: 90, seekable: {length: 1}, volume: 0.4, paused: false };
    const bar = { querySelector: selector => selector === '.title' ? {textContent: '  Fixture '} : null };
    const document = { querySelector: s => { reads++; return s === 'ytmusic-player-bar' ? bar : media; } };
    const navigator = {};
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
    let title = '';
    run('snapshot').then(result => title = result.title);
    """)
    #expect(context.evaluateScript("media.volume").toDouble() == 1)
    #expect(context.evaluateScript("media.currentTime").toDouble() == 90)
    #expect(context.evaluateScript("title").toString() == "Fixture")
}

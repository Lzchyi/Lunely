import JavaScriptCore
import Testing
@testable import Lunely

@MainActor
@Test func aSongSelectionStartsOnceWhenTheSourceArrivesAndDoesNotUndoPause() throws {
    let js = try #require(JSContext())
    js.evaluateScript("""
    const location = {origin: 'https://music.youtube.com', pathname: '/watch'};
    const expectedID = 'abcdefghijk', outputVolume = 0.45, resumeAt = 0, value = 0;
    let current = expectedID, present = false, plays = 0, reject = '', response;
    class URLSearchParams { get() { return current; } }
    const media = {
        readyState: 0, currentSrc: '', paused: true, currentTime: 0, duration: 200,
        addEventListener(){}, pause(){ this.paused = true; },
        async play() { plays++; if (reject) throw {name:reject}; this.paused = false; }
    };
    const document = {querySelector: s => s.includes('ad-showing') || !present ? null : media};
    const run = async (startRequested, command = 'snapshot') => { \(PlayerBridge.function) };
    const poll = wanted => run(wanted).then(r => response = r);
    poll(true);
    present = true; poll(true);
    """)
    #expect(js.exception == nil)
    #expect(js.evaluateScript("plays === 0 && !response.playing").toBool())
    js.evaluateScript("media.readyState = 2; reject = 'AbortError'; poll(true)")
    #expect(js.evaluateScript("plays === 1 && response === null").toBool())
    js.evaluateScript("reject = ''; poll(true)")
    #expect(js.evaluateScript("plays === 2 && response.playing").toBool())
    js.evaluateScript("poll(true); run(false, 'pause'); poll(false)")
    #expect(js.evaluateScript("plays === 2 && media.paused && !response.playing").toBool())
    js.evaluateScript("reject = 'NotAllowedError'; poll(true)")
    #expect(js.evaluateScript("plays === 3 && response.startFailed").toBool())
    js.evaluateScript("current = 'other000000'; poll(true)")
    #expect(js.evaluateScript("plays === 3 && response.finished").toBool())
    #expect(js.exception == nil)
}

@MainActor
@Test func legacyAudioPreferencesCannotAttachAWebAudioGraphDuringPlayback() throws {
    let js = try #require(JSContext())
    js.evaluateScript("""
    const location = {origin: 'https://music.youtube.com', pathname: '/watch'};
    const expectedID = 'abcdefghijk', outputVolume = 0.4, resumeAt = 0, startRequested = false;
    const eqGains = [4, 2, 0, 0, 0], normalizeVolume = true;
    class URLSearchParams { get() { return expectedID; } }
    let contexts = 0, snapshot;
    class AudioContext { constructor() { contexts++; } }
    const media = {currentSrc: 'blob:' + location.origin + '/test', readyState: 4, paused: false,
                   currentTime: 15, duration: 80, addEventListener() {}};
    const document = {querySelector: s => s.includes('ad-showing') ? null : media};
    const run = async (command, value) => { \(PlayerBridge.function) };
    run('snapshot');
    run('volume', 0.2);
    run('snapshot').then(result => snapshot = result);
    """)
    #expect(js.exception == nil)
    #expect(js.evaluateScript("snapshot.playing && snapshot.elapsed === 15 && media.volume === 0.2").toBool())
    #expect(js.evaluateScript("contexts === 0 && !('eqStatus' in snapshot)").toBool())
}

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
    const run = async (command, value, resumeAt = 0) => { \(PlayerBridge.function) };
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
    context.evaluateScript("run('snapshot', 0, 23);")
    #expect(context.evaluateScript("media.currentTime").toDouble() == 90)
    context.evaluateScript("ad = false; media.seekable.length = 0; run('snapshot', 0, 23);")
    #expect(context.evaluateScript("media.currentTime").toDouble() == 90)
    context.evaluateScript("media.seekable.length = 1; run('snapshot', 0, 23);")
    #expect(context.evaluateScript("media.currentTime").toDouble() == 23)
    context.evaluateScript("handler(); run('snapshot').then(result => done = result.finished);")
    #expect(context.evaluateScript("done").toBool())
}

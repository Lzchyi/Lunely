import Foundation
import JavaScriptCore
import Testing
@testable import Lunely

@Test func equalizerIsOptInPersistsAndRejectsMalformedBands() throws {
    let name = "LunelyEQ-\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    var eq = Equalizer(defaults: defaults)
    eq.apply(.bass)
    #expect(eq.activeGains.isEmpty)
    eq.enabled = true
    eq.set(.infinity, at: 0)
    eq.set(-9, at: 4)
    #expect(eq.activeGains == [4, 2, 0, 0, -6])
    eq.save(to: defaults)
    #expect(Equalizer(defaults: defaults) == eq)
    defaults.set([1, 2, 3], forKey: "equalizerBands")
    #expect(Equalizer(defaults: defaults).activeGains.isEmpty)
    eq.apply(.flat)
    #expect(eq.activeGains.isEmpty)
}

@Test func threeToneControlsRetainTheFiveBandCurveAndRespectLimits() throws {
    let name = "LunelyTone-\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    defaults.set([-2.0, -1, 2, 3, 0], forKey: "equalizerBands")
    defaults.set(true, forKey: "equalizerEnabled")
    var eq = Equalizer(defaults: defaults)
    let bands = Equalizer.toneBands
    #expect(bands.map { eq.gain(for: $0) } == [-1.5, 2, 1.5])
    #expect(eq.activeGains == [-2, -1, 2, 3, 0])
    eq.set(1, for: bands[0])
    eq.set(-3.5, for: bands[1])
    eq.set(5.5, for: bands[2])
    #expect(eq.activeGains == [0.5, 1.5, -3.5, 6, 5])
    eq.set(.nan, for: bands[0])
    eq.set(-10, for: bands[2])
    eq.set(2.5, for: Equalizer.fineBands[1])
    #expect(eq.activeGains == [0.5, 2.5, -3.5, -6, -6])
    eq.enabled = false
    eq.save(to: defaults)
    var restored = Equalizer(defaults: defaults)
    #expect(restored.activeGains.isEmpty)
    restored.enabled = true
    #expect(restored.activeGains == eq.gains)
}

@MainActor @Test func equalizerKeepsOneGraphAndBypassesAdsAndUnsupportedPlayers() throws {
    let js = try #require(JSContext())
    js.evaluateScript("""
    const location = { origin: 'https://music.youtube.com' };
    const media = { readyState: 4, currentSrc: 'https://example.org/test' };
    const bands = [4,2,0,0,-2];
    let contexts = 0, sources = 0;
    const node = () => ({ connect() {}, Q: {}, frequency: {},
                           gain: {setTargetAtTime(v) { this.value = v; }} });
    class AudioContext {
        constructor() { contexts++; this.state = 'suspended'; }
        async resume() { this.state = 'running'; }
        async close() {}
        createGain() { return node(); }
        createBiquadFilter() { return node(); }
        createMediaElementSource() { sources++; return node(); }
    }
    function run(eqGains, advertising = false) {
        \(EqualizerBridge.script)
        return eqStatus;
    }
    """)
    #expect(js.evaluateScript("run(bands)").toString() == "unavailable")
    js.evaluateScript("media.currentSrc = 'blob:' + location.origin + '/demo'; run([]); run(bands,true); run([99]);")
    #expect(js.evaluateScript("contexts").toInt32() == 0)
    js.evaluateScript("media.mediaKeys = {}; run(bands); delete media.mediaKeys;")
    #expect(js.evaluateScript("contexts").toInt32() == 0)
    #expect(js.evaluateScript("run(bands)").toString() == "waiting")
    #expect(js.evaluateScript("sources").toInt32() == 0)
    #expect(js.evaluateScript("run(bands)").toString() == "active")
    #expect(js.evaluateScript("media.lunelyGraph.preamp.gain.value").toDouble() < 1)
    #expect(js.evaluateScript("media.lunelyGraph.filters[0].gain.value").toDouble() == 4)
    js.evaluateScript("run(bands, true)")
    #expect(js.evaluateScript("media.lunelyGraph.filters.every(f => f.gain.value === 0)").toBool())
    js.evaluateScript("run(bands); run([]);")
    #expect(js.evaluateScript("media.lunelyGraph.preamp.gain.value").toDouble() == 1)
    #expect(js.evaluateScript("contexts === 1 && sources === 1").toBool())
    #expect(js.exception == nil)
}

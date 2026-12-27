import AppKit
import WebKit

// Optional Mac-host check for the archived Web Audio experiment only.
// These filters are excluded from the shipping player. Synthetic measurements
// here cannot establish whether a service stream reaches those filters.
@main
struct VerifyAudio {
    enum Failure: Error { case silentFixture, filters, bypass, signal }

    @MainActor static func main() async throws {
        _ = NSApplication.shared
        let host = PlaybackHost()
        defer { withExtendedLifetime(host) {} }
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.mediaTypesRequiringUserActionForPlayback = []
        config.preferences.inactiveSchedulingPolicy = .throttle
        let web = WKWebView(frame: .zero, configuration: config)
        host.mount(web)
        defer { web.pauseAllMediaPlayback(completionHandler: nil) }
        web.loadHTMLString("""
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; media-src blob:">
        <audio loop></audio>
        """, baseURL: URL(string: "https://fixture.invalid/"))
        for _ in 0..<60 where web.isLoading { try await Task.sleep(for: .milliseconds(100)) }
        let started = try await web.callAsyncJavaScript("""
        const media = document.querySelector('audio');
        const bytes = new Uint8Array(44 + 96000);
        const data = new DataView(bytes.buffer);
        const str = (at, s) => [...s].forEach((c,i) => bytes[at+i] = c.charCodeAt(0));
        str(0, 'RIFF'); data.setUint32(4, bytes.length-8, true); str(8, 'WAVEfmt ');
        data.setUint32(16, 16, true); data.setUint16(20, 1, true); data.setUint16(22, 1, true);
        data.setUint32(24, 48000, true); data.setUint32(28, 96000, true);
        data.setUint16(32, 2, true); data.setUint16(34, 16, true); str(36, 'data');
        data.setUint32(40, 96000, true);
        media.src = URL.createObjectURL(new Blob([bytes], {type:'audio/wav'}));
        await Promise.race([media.play(), new Promise(resolve => setTimeout(resolve, 5000))]);
        return !media.paused && media.readyState >= 2 && !media.error;
        """, arguments: [:], in: nil, contentWorld: .defaultClient)
        guard started as? Bool == true else { throw Failure.silentFixture }

        var custom = Equalizer()
        custom.enabled = true
        custom.apply(.flat)
        for (band, value) in zip(Equalizer.toneBands, [4.0, -3.0, 2.0]) {
            custom.set(value, for: band)
        }
        for bands in [Equalizer.Preset.bass.gains, custom.activeGains, []] {
            var passed = false
            for _ in 0..<10 {
                let result = try await web.callAsyncJavaScript("""
                const media = document.querySelector('audio');
                const advertising = false;
                \(EqualizerBridge.script)
                const graph = media.lunelyGraph;
                if (!graph || graph.context.state !== 'running') return false;
                const response = new Float32Array(2);
                graph.filters[0].getFrequencyResponse(new Float32Array([40,4000]), response, new Float32Array(2));
                if (eqGains[2] < 0) {
                    const hz = new Float32Array([40, 1000, 16000]);
                    const total = new Float32Array([1, 1, 1]);
                    for (const filter of graph.filters) {
                        const mag = new Float32Array(3);
                        filter.getFrequencyResponse(hz, mag, new Float32Array(3));
                        for (let i=0; i<3; i++) total[i] *= mag[i];
                    }
                    return eqStatus === 'active' && total[0] > 1.4 && total[1] < 0.9 && total[2] > 1.1;
                }
                if (eqGains.length)
                    return eqStatus === 'active' && response[0] > 1.4 && Math.abs(response[1]-1) < 0.01 &&
                        graph.preamp.gain.value < 0.6;
                return Math.abs(graph.preamp.gain.value-1) < 0.001 &&
                    graph.filters.every(f => Math.abs(f.gain.value) < 0.001);
                """, arguments: ["eqGains": bands], in: nil, contentWorld: .defaultClient)
                if result as? Bool == true { passed = true; break }
                try await Task.sleep(for: .milliseconds(400))
            }
            guard passed else { throw bands.isEmpty ? Failure.bypass : Failure.filters }
        }
        print("Verified WebKit playback of silence, bass, Low/Mid/High response and flat bypass.")
        try await measureSignal(in: web, gains: custom.activeGains)
    }

    // Use the live filter chain from the silent media fixture. Disconnect
    // its output BEFORE starting any probes. A zero-gain sink keeps the
    // graph rendering without sending the tones to the speakers.
    @MainActor private static func measureSignal(in web: WKWebView, gains: [Double]) async throws {
        let result = try await web.callAsyncJavaScript("""
        const media = document.querySelector('audio');
        const advertising = false;
        function apply(eqGains) {
            \(EqualizerBridge.script)
            return eqStatus;
        }
        const {context, preamp, filters} = media.lunelyGraph;
        const tail = filters[filters.length - 1];
        tail.disconnect(context.destination);
        const silent = context.createGain();
        silent.gain.value = 0;
        silent.connect(context.destination);
        const input = context.createGain();
        input.gain.value = 0.05;
        input.connect(preamp);
        const meters = [input, preamp, tail].map(node => {
            const meter = context.createAnalyser();
            meter.fftSize = 8192;
            meter.smoothingTimeConstant = 0;
            node.connect(meter);
            meter.connect(silent);
            return meter;
        });
        const frequencies = [40, 1000, 16000];
        const probes = frequencies.map(hz => {
            const osc = context.createOscillator();
            osc.frequency.value = hz;
            osc.connect(input);
            return osc;
        });
        async function measure() {
            // Wait for the gain ramps to settle and a fresh FFT window.
            const windowMs = 1000 * meters[0].fftSize / context.sampleRate;
            await new Promise(resolve => setTimeout(resolve, 400 + windowMs));
            return meters.map(meter => {
                const bins = new Float32Array(meter.frequencyBinCount);
                meter.getFloatFrequencyData(bins);
                return frequencies.map(hz => bins[Math.round(hz * meter.fftSize / context.sampleRate)]);
            });
        }
        try {
            if (apply(custom) !== 'active') return [];
            probes.forEach(osc => osc.start());
            const [dry, trimmed, wet] = await measure();
            apply([]);
            const [flatInput, , flatOutput] = await measure();
            return frequencies.map((hz, i) => [
                hz, dry[i], trimmed[i] - dry[i], wet[i] - trimmed[i],
                wet[i] - dry[i], flatOutput[i] - flatInput[i]
            ]);
        } finally {
            await context.close();
        }
        """, arguments: ["custom": gains], in: nil, contentWorld: .defaultClient)
        guard let rows = result as? [[Double]], rows.count == 3 else { throw Failure.signal }
        let expectedTrim = -5.5 // +4 dB peak setting and 1.5 dB of additional headroom.
        for (row, target) in zip(rows, [4.0, -3.0, 2.0]) {
            guard row.count == 6, row.allSatisfy(\.isFinite), row[1] > -60 else { throw Failure.signal }
            print(String(format: "%.0f Hz  headroom %+.2f dB  filters %+.2f dB  net %+.2f dB  bypass %+.2f dB",
                         row[0], row[2], row[3], row[4], row[5]))
            // Adjacent filters overlap, so band gains need some tolerance.
            guard abs(row[2] - expectedTrim) < 0.15, abs(row[3] - target) < 1,
                  abs(row[4] - (target + expectedTrim)) < 1, abs(row[5]) < 0.15 else { throw Failure.signal }
        }
    }
}

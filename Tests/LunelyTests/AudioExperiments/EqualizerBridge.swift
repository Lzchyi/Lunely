// Runs only inside PlayerBridge's isolated watch-page world. Keep audio in
// WebKit. Only spectral power estimates are used, never exported or recorded.
enum EqualizerBridge {
    static let script = """
    function updateEQ() {
        const bands = \(Equalizer.frequencies);
        const enabled = Array.isArray(eqGains) && eqGains.length === bands.length &&
            eqGains.every(g => Number.isFinite(g) && Math.abs(g) <= 6);
        const leveling = typeof normalizeVolume === 'boolean' && normalizeVolume;
        if (!enabled && !leveling && !media.lunelyGraph && !media.lunelyPending) return 'waiting';
        const compatible = !media.mediaKeys && !media.srcObject &&
            media.currentSrc?.startsWith('blob:' + location.origin + '/');
        let graph = media.lunelyGraph;
        const apply = (enabled || leveling) && !advertising && compatible;
        const status = !(enabled || leveling) || advertising || !media.currentSrc ? 'waiting' : 'unavailable';
        if (!graph && !apply) {
            if (media.lunelyPending) {
                media.lunelyPending.close().catch(() => {});
                media.lunelyPending = null;
            }
            return status;
        }
        if (!graph) {
            if (media.paused || media.readyState < 2) return 'waiting';
            if (typeof AudioContext !== 'function' || media.lunelyEQFailed) return 'unavailable';
            let context;
            try {
                context = media.lunelyPending || new AudioContext();
                if (context.state === 'suspended' && !media.lunelyPending) {
                    // Never block a transport command on an autoplay permission.
                    media.lunelyPending = context;
                    context.resume().catch(() => {});
                    return 'waiting';
                }
                media.lunelyPending = null;
                if (context.state !== 'running') {
                    context.close().catch(() => {});
                    media.lunelyEQFailed = true;
                    return 'unavailable';
                }
                const preamp = context.createGain();
                const filters = bands.map((hz, index) => {
                    const filter = context.createBiquadFilter();
                    filter.type = index === 0 ? 'lowshelf' : index === bands.length - 1 ? 'highshelf' : 'peaking';
                    filter.frequency.value = hz;
                    filter.Q.value = 0.95;
                    return filter;
                });
                // Assemble the complete output before attaching the media element.
                let tail = preamp;
                for (const filter of filters) { tail.connect(filter); tail = filter; }
                tail.connect(context.destination);
                const source = context.createMediaElementSource(media);
                try { source.connect(preamp); }
                catch { source.connect(context.destination); media.lunelyEQFailed = true; return 'unavailable'; }
                graph = media.lunelyGraph = {context, source, preamp, filters};
            } catch {
                if (context) context.close().catch(() => {});
                media.lunelyEQFailed = true;
                return 'unavailable';
            }
        }
        // Observe an unmodified branch. The gain stage stays on the existing
        // path and never boosts. Aggregate non-silent frames over the song.
        let attenuation = 0;
        if (leveling && apply && !media.paused && !media.seeking) {
            if (!graph.meter) {
                const meter = graph.context.createAnalyser();
                meter.fftSize = 2048;
                meter.smoothingTimeConstant = 0;
                graph.source.connect(meter);
                graph.meter = meter;
                graph.spectrum = new Float32Array(meter.frequencyBinCount);
                graph.power = 0;
                graph.frames = 0;
                graph.lastRead = -1;
            }
            if (graph.context.currentTime - graph.lastRead >= 0.35) {
                graph.lastRead = graph.context.currentTime;
                graph.meter.getFloatFrequencyData(graph.spectrum);
                let sum = 0;
                const step = graph.context.sampleRate / graph.meter.fftSize;
                for (let i = 1; i < graph.spectrum.length; i++) {
                    const hz = i * step, db = graph.spectrum[i];
                    if (!Number.isFinite(db) || hz < 40 || hz > 18000) continue;
                    const weight = hz < 100 ? 0.5 : hz > 1600 ? 2 : 1;
                    sum += weight * 10 ** (db / 10);
                }
                // Correct for the one-sided Blackman-windowed spectrum.
                const power = sum * 2 / (0.3046 * Math.max(0.01, media.volume ** 2));
                if (Number.isFinite(power) && power > 0.0001 && media.volume > 0.1) {
                    graph.frames++;
                    graph.power += (power - graph.power) / Math.min(80, graph.frames);
                }
            }
            if (graph.frames >= 4) attenuation = Math.min(12, Math.max(0, 16 + 10 * Math.log10(graph.power)));
        } else if (graph.meter && (!leveling || !apply)) {
            graph.source.disconnect(graph.meter);
            graph.meter = graph.spectrum = null;
        } else if (graph.meter) attenuation = graph.attenuation || 0;
        const values = enabled && apply ? eqGains : bands.map(() => 0);
        const key = values.join(',');
        if (graph.key !== key || graph.attenuation !== attenuation) {
            const now = graph.context.currentTime;
            const boost = Math.max(0, ...values);
            const trim = (boost > 0 ? boost + 1.5 : 0) + attenuation;
            const ramp = leveling && apply && graph.key === key ? 0.8 : 0.015;
            graph.preamp.gain.setTargetAtTime(10 ** (-trim / 20), now, ramp);
            graph.attenuation = attenuation;
            graph.filters.forEach((filter, i) => filter.gain.setTargetAtTime(values[i], now, 0.025));
            graph.key = key;
        }
        if (graph.context.state !== 'running') {
            if (!media.paused) graph.context.resume().catch(() => {});
            return 'unavailable';
        }
        return apply ? 'active' : status;
    }
    let eqStatus = 'waiting';
    try { eqStatus = updateEQ(); } catch { eqStatus = 'unavailable'; }
    """
}

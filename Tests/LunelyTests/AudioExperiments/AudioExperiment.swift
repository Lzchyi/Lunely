import AVFoundation

/// Render only user-selected files. No service audio enters this renderer.
enum AudioExperiment {
    enum Failure: LocalizedError {
        case format
        var errorDescription: String? {
            "Choose one or two local mono or stereo 48 kHz WAV or AIFF files."
        }
    }

    static func transition(_ a: [Float], _ b: [Float], frames: Int) -> [Float] {
        let count = max(0, min(frames, a.count, b.count))
        guard count > 1 else { return a + b }
        var result = Array(a.dropLast(count))
        for i in 0..<count {
            let angle = Float(i) / Float(count - 1) * .pi / 2
            result.append(a[a.count - count + i] * cosf(angle) + b[i] * sinf(angle))
        }
        result.append(contentsOf: b.dropFirst(count))
        return result
    }

    private static func read(_ url: URL, tail: Bool) throws -> [[Float]] {
        guard url.isFileURL, ["wav", "aiff", "aif"].contains(url.pathExtension.lowercased()) else { throw Failure.format }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else { throw Failure.format }
        let file = try AVAudioFile(forReading: url, commonFormat: .pcmFormatFloat32, interleaved: false)
        let format = file.processingFormat
        guard format.sampleRate == 48000, (1...2).contains(format.channelCount), file.length > 64 else {
            throw Failure.format
        }
        let length = min(file.length, 6 * 48000)
        if tail { file.framePosition = file.length - length }
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(length))
            else { throw Failure.format }
        try file.read(into: buffer)
        guard let samples = buffer.floatChannelData, buffer.frameLength > 64 else { throw Failure.format }
        return (0..<Int(format.channelCount)).map { channel in
            UnsafeBufferPointer(start: samples[channel], count: Int(buffer.frameLength)).map {
                $0.isFinite ? min(1, max(-1, $0)) : 0
            }
        }
    }

    static func render(_ files: [URL], fade: Double) async throws -> Data {
        guard (1...2).contains(files.count), (0...4).contains(fade) else { throw Failure.format }
        let first = try read(files[0], tail: files.count > 1)
        let second = files.count > 1 ? try read(files[1], tail: false) : [[]]
        var channels = [[Float]]()
        for index in 0..<max(first.count, second.count) {
            try Task.checkCancellation()
            let a = first[index % first.count], b = second[index % second.count]
            channels.append(transition(a, b, frames: Int(fade * 48000)))
        }
        // Leave headroom for overlapping samples in the crossfade.
        let frames = channels[0].count
        let stride = channels.count * 2
        var wav = Data("RIFF".utf8)
        func append<T: FixedWidthInteger>(_ value: T) {
            withUnsafeBytes(of: value.littleEndian) { wav.append(contentsOf: $0) }
        }
        append(UInt32(36 + frames * stride))
        wav.append(Data("WAVEfmt ".utf8))
        append(UInt32(16)); append(UInt16(1)); append(UInt16(channels.count))
        append(UInt32(48000)); append(UInt32(48000 * stride)); append(UInt16(stride)); append(UInt16(16))
        wav.append(Data("data".utf8)); append(UInt32(frames * stride))
        for frame in 0..<frames {
            for channel in channels { append(Int16(clamping: Int(channel[frame] * 19500))) }
        }
        return wav
    }
}

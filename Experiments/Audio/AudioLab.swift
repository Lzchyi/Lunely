import SwiftUI
import AVFoundation
import UniformTypeIdentifiers

struct AudioLab: View {
    @Environment(MusicSession.self) private var session
    @State private var enabled = false
    @State private var choosing = false
    @State private var fade = 0.0
    @State private var message = ""
    @State private var task: Task<Void, Never>?
    @State private var player: AVAudioPlayer?

    var body: some View {
        Form {
            Section {
                Toggle("Preview local audio transitions", isOn: $enabled)
            } footer: {
                Text("Preview the first six seconds of one file, or the transition from the end of one file to the start of another. Only local 48 kHz WAV and AIFF files are supported. YouTube Music is unaffected.")
            }
            if enabled {
                Section {
                    Picker("Transition", selection: $fade) {
                        Text("Gapless").tag(0.0)
                        ForEach([1, 2, 3, 4], id: \.self) { n in Text("Crossfade · \(n)s").tag(Double(n)) }
                    }
                    HStack {
                        Button("Choose & Preview…") { choosing = true }
                            .disabled(task != nil || session.playback.playing || session.isLoading)
                        Button("Stop", action: stop).disabled(task == nil && player == nil)
                        if task != nil { ProgressView().controlSize(.small) }
                    }
                    if session.playback.playing || session.isLoading { Text("Pause Lunely to preview.") }
                    if !message.isEmpty { Text(message).font(.caption).foregroundStyle(.secondary) }
                }
            }
        }
        .formStyle(.grouped)
        .onChange(of: enabled) { if !enabled { stop() } }
        .onChange(of: session.playback.playing) { if session.playback.playing { stop() } }
        .onDisappear { stop(); enabled = false }
        .fileImporter(isPresented: $choosing, allowedContentTypes: [.wav, .aiff], allowsMultipleSelection: true) { result in
            if case .success(let urls) = result { preview(urls) }
        }
    }

    private func stop() {
        task?.cancel()
        task = nil
        player?.stop()
        player = nil
        message = ""
    }

    private func preview(_ urls: [URL]) {
        stop()
        task = Task {
            do {
                let data = try await AudioExperiment.render(urls, fade: fade)
                try Task.checkCancellation()
                guard enabled && !session.playback.playing && !session.isLoading else { task = nil; return }
                let audio = try AVAudioPlayer(data: data, fileTypeHint: AVFileType.wav.rawValue)
                audio.volume = Float(session.volume)
                guard audio.play() else { throw AudioExperiment.Failure.format }
                player = audio
                message = urls.map(\.lastPathComponent).joined(separator: " → ")
                while audio.isPlaying { try await Task.sleep(for: .milliseconds(150)) }
                player = nil
            } catch {
                guard !Task.isCancelled else { return }
                message = AudioExperiment.Failure.format.localizedDescription
            }
            task = nil
        }
    }
}

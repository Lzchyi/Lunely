import MediaPlayer
import AppKit

// Let macOS route media keys and accessories to the selected player. A
// restored, paused queue must not take control from another application.
@MainActor
final class MediaControls {
    typealias Handler = @MainActor @Sendable (PlayerCommand, Double) -> Void
    private var targets: [(MPRemoteCommand, Any)] = []
    private var artwork: MPMediaItemArtwork?
    private var displayed: NSImage?
    private var last: (key: String, playback: Playback, date: Date)?

    func update(song: CatalogItem?, playback: Playback, canSkip: Bool, image: NSImage?, perform: @escaping Handler) {
        guard let song else { clear(); return }
        guard playback.playing || !targets.isEmpty else { return }
        let remote = MPRemoteCommandCenter.shared()
        if targets.isEmpty {
            bind(remote.playCommand, .play, perform)
            bind(remote.pauseCommand, .pause, perform)
            bind(remote.togglePlayPauseCommand, .toggle, perform)
            bind(remote.previousTrackCommand, .previous, perform)
            bind(remote.nextTrackCommand, .next, perform)
            bind(remote.changePlaybackPositionCommand, .seek, perform)
        }
        if remote.nextTrackCommand.isEnabled != canSkip { remote.nextTrackCommand.isEnabled = canSkip }
        let seekable = playback.duration > 0
        if remote.changePlaybackPositionCommand.isEnabled != seekable {
            remote.changePlaybackPositionCommand.isEnabled = seekable
        }
        if displayed !== image {
            displayed = image
            artwork = image.flatMap { Self.makeArtwork($0) }
            last = nil
        }
        let now = Date()
        // Control Center advances its own clock between transitions and seeks.
        if let last, last.key == song.key, last.playback.playing == playback.playing,
           last.playback.duration == playback.duration {
            let predicted = last.playback.elapsed + (playback.playing ? now.timeIntervalSince(last.date) : 0)
            if abs(predicted - playback.elapsed) < 0.85 { return }
        }
        last = (song.key, playback, now)
        let center = MPNowPlayingInfoCenter.default()
        var info = Self.metadata(song: song, playback: playback)
        info[MPMediaItemPropertyArtwork] = artwork
        center.nowPlayingInfo = info
        center.playbackState = playback.playing ? .playing : .paused
    }

    static func makeArtwork(_ image: NSImage) -> sending MPMediaItemArtwork? {
        // MediaPlayer calls this synchronously on its own queue. Snapshot the
        // bitmap here and never capture the main-actor view image or session.
        guard let bitmap = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let bounds = CGSize(width: bitmap.width, height: bitmap.height)
        return MPMediaItemArtwork(boundsSize: bounds) { @Sendable size in
            let valid = size.width.isFinite && size.height.isFinite && size.width > 0 && size.height > 0
            let target = valid ? CGSize(width: min(size.width, bounds.width),
                                        height: min(size.height, bounds.height)) : bounds
            return NSImage(cgImage: bitmap, size: target)
        }
    }

    static func metadata(song: CatalogItem, playback: Playback) -> [String: Any] {
        [MPMediaItemPropertyTitle: song.title, MPMediaItemPropertyArtist: song.subtitle,
         MPMediaItemPropertyPlaybackDuration: playback.duration,
         MPNowPlayingInfoPropertyElapsedPlaybackTime: playback.elapsed,
         MPNowPlayingInfoPropertyPlaybackRate: playback.playing ? 1.0 : 0.0]
    }

    private func bind(_ remote: MPRemoteCommand, _ command: PlayerCommand, _ perform: @escaping Handler) {
        remote.isEnabled = true
        let token = remote.addTarget { @Sendable event in
            let value = (event as? MPChangePlaybackPositionCommandEvent)?.positionTime ?? 0
            guard value.isFinite, value >= 0 else { return .commandFailed }
            Task { @MainActor in perform(command, value) }
            return .success
        }
        targets.append((remote, token))
    }

    func clear() {
        guard !targets.isEmpty else { return }
        for (command, token) in targets { command.removeTarget(token) }
        targets.removeAll()
        artwork = nil
        displayed = nil
        last = nil
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        MPNowPlayingInfoCenter.default().playbackState = .stopped
    }
}

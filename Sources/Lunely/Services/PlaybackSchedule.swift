import Foundation
import Observation

@MainActor @Observable
final class SleepTimer {
    private(set) var deadline: Date?
    private(set) var endOfSong = false
    @ObservationIgnored private var task: Task<Void, Never>?

    var label: String {
        if let deadline { return "Sleep at " + deadline.formatted(date: .omitted, time: .shortened) }
        return endOfSong ? "Sleep After This Song" : "Sleep Timer"
    }

    func cancel() {
        task?.cancel()
        task = nil
        deadline = nil
        endOfSong = false
    }

    func cancelAtEnd() { if endOfSong { cancel() } }

    func afterSong() {
        cancel()
        endOfSong = true
    }

    func schedule(seconds: TimeInterval, pause: @escaping @MainActor () -> Void) {
        cancel()
        guard seconds > 0, seconds <= 86400 else { return }
        deadline = Date().addingTimeInterval(seconds)
        task = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
            guard let self, !Task.isCancelled else { return }
            self.cancel()
            pause()
        }
    }
}

/// Speculative requests fetch only recommendation metadata. The queue is
/// unchanged until the final song ends or the user explicitly skips it.
@MainActor
final class RadioPreparation {
    private var pending: Task<[CatalogItem]?, Never>?
    private var seed: String?

    func cancel() {
        pending?.cancel()
        pending = nil
        seed = nil
    }

    func prepare(queue: PlayQueue, playback: Playback,
                 load: @escaping @Sendable (String) async throws -> [CatalogItem]) {
        guard queue.repeatMode == .off, playback.playing, playback.duration > 0,
              queue.upcoming.count <= 1, playback.duration - playback.elapsed <= 25,
              let last = queue.entries.last?.song.key, last != seed else { return }
        cancel()
        seed = last
        pending = Task { try? await load(last) }
    }

    func take(for id: String) -> Task<[CatalogItem]?, Never>? {
        guard id == seed else { cancel(); return nil }
        defer { pending = nil; seed = nil }
        return pending
    }
}

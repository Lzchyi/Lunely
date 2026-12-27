import Foundation
import Testing
@testable import Lunely

private struct QueueFixture {
    let suite = "LunelyQueueTests-\(UUID())"
    let defaults: UserDefaults
    var memory: QueueMemory { QueueMemory(defaults: defaults) }
    let owner = QueueMemory.Owner.profile(name: "Demo", photo: URL(string: "https://yt3.ggpht.com/profile")!)
    let playback = Playback(elapsed: 83, duration: 300, playing: true)
    let queue: PlayQueue

    init() throws {
        defaults = try #require(UserDefaults(suiteName: suite))
        let one = CatalogItem(key: "abcdefghijk", kind: .song, title: "First")
        let two = CatalogItem(key: "12345678901", kind: .song, title: "Current", subtitle: "Artist",
                              parameters: "private-params", playlistEntry: "playlist-entry")
        var queue = PlayQueue()
        queue.replace(with: [one, two, one, two], startingAt: two)
        self.queue = queue
    }

    func clean() { defaults.removePersistentDomain(forName: suite) }
}

@Test func restoresOnlyCurrentAndUpcomingPausedAndOnlyOnce() throws {
    let f = try QueueFixture()
    defer { f.clean() }
    f.memory.save(f.queue, playback: f.playback, owner: f.owner)
    #expect(f.memory.take() == nil)
    f.defaults.set(true, forKey: QueueMemory.preference)
    f.memory.save(f.queue, playback: f.playback, owner: f.owner)
    let raw = try #require(f.defaults.data(forKey: "lastQueue"))
    let text = String(decoding: raw, as: UTF8.self)
    for field in ["private-params", "playlist-entry", "Demo", "yt3.ggpht.com"] {
        #expect(!text.contains(field))
    }
    let pending = try #require(f.memory.take())
    #expect(f.defaults.data(forKey: "lastQueue") == nil)
    let restored = try #require(pending.restore(for: f.owner))
    #expect(restored.queue.songs.compactMap(\.pin) == f.queue.songs.dropFirst().compactMap(\.pin))
    #expect(restored.queue.index == 0)
    #expect(restored.playback == Playback(elapsed: 83, duration: 300))
    #expect(f.memory.take() == nil)
}

@Test func rejectsDifferentProfilesMissingIdentityAndCorruptQueues() throws {
    let f = try QueueFixture()
    defer { f.clean() }
    f.defaults.set(true, forKey: QueueMemory.preference)
    let other = QueueMemory.Owner.profile(name: "Demo", photo: URL(string: "https://yt3.ggpht.com/other")!)
    for owner in [other, .guest, nil] {
        f.memory.save(f.queue, playback: f.playback, owner: f.owner)
        let pending = try #require(f.memory.take())
        #expect(pending.restore(for: owner) == nil)
        #expect(f.memory.take() == nil)
    }
    #expect(QueueMemory.Owner(status: .signedIn, name: "Demo", photo: nil) == nil)
    #expect(QueueMemory.Owner(status: .checking, name: "", photo: nil) == nil)
    f.memory.save(f.queue, playback: f.playback, owner: .guest)
    let raw = try #require(f.defaults.data(forKey: "lastQueue"))
    let broken = String(decoding: raw, as: UTF8.self).replacingOccurrences(of: "12345678901", with: "invalid")
    f.defaults.set(Data(broken.utf8), forKey: "lastQueue")
    #expect(f.memory.take()?.restore(for: .guest) == nil)
    f.memory.save(f.queue, playback: Playback(elapsed: 300, duration: 300), owner: .guest)
    #expect(f.memory.take()?.restore(for: .guest)?.playback.elapsed == 0)
}

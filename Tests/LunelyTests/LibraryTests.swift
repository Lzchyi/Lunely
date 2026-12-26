import Foundation
import Testing
@testable import Lunely

private let song = CatalogItem(key: "abcdefghijk", kind: .song, title: "One", subtitle: "Artist")
private let album = CatalogItem(key: "MPRE_fixture", kind: .album, title: "Album")

@Test @MainActor func existingPinsAndLocalCollectionsSurviveReopening() throws {
    let suite = "LunelyTests-\(UUID())"
    let store = try #require(UserDefaults(suiteName: suite))
    defer { store.removePersistentDomain(forName: suite) }
    let legacy = #"[{"id":"abcdefghijk","title":"One","artist":"Artist"},{"id":"bad","title":"Invalid","artist":""}]"#
    store.set(Data(legacy.utf8), forKey: "pinnedTracks")
    let library = LocalLibrary(defaults: store)
    #expect(library.items(.song).map(\.key) == [song.key])
    #expect(library.contains(song))
    library.toggle(album)
    let reopened = LocalLibrary(defaults: store)
    #expect(reopened.items(.album) == [album])
    reopened.toggle(song)
    reopened.toggle(album)
    #expect(LocalLibrary(defaults: store).items(.song).isEmpty)
    #expect(LocalLibrary(defaults: store).items(.album).isEmpty)
}

@Test func queueStartsAtSelectionAndPreservesHistoryWhenEditingUpcoming() {
    let two = CatalogItem(key: "12345678901", kind: .song, title: "Two")
    let three = CatalogItem(key: "12345678902", kind: .song, title: "Three")
    var queue = PlayQueue()
    queue.replace(with: [album, song, two, three], startingAt: two)
    #expect(queue.current == two)
    queue.enqueue(song, next: true)
    queue.enqueue(album, next: false)
    #expect(queue.songs == [song, two, song, three])
    queue.removeUpcoming(0)
    queue.removeUpcoming(2)
    #expect(queue.songs == [song, two, three])
    queue.clearUpcoming()
    queue.select(99)
    #expect(!queue.hasNext)
    #expect(queue.current == two)
    queue.select(0)
    #expect(queue.current == song)
}

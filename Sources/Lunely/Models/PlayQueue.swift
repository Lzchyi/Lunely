import Foundation

struct PlayQueue {
    private(set) var songs: [CatalogItem] = []
    private(set) var index = 0
    var current: CatalogItem? { songs.indices.contains(index) ? songs[index] : nil }
    var hasNext: Bool { songs.indices.contains(index + 1) }

    mutating func replace(with items: [CatalogItem], startingAt selected: CatalogItem? = nil) {
        songs = items.filter { $0.pin != nil }
        index = selected.flatMap { songs.firstIndex(of: $0) } ?? 0
    }

    mutating func select(_ position: Int) {
        guard songs.indices.contains(position) else { return }
        index = position
    }

    mutating func enqueue(_ item: CatalogItem, next: Bool) {
        guard item.pin != nil else { return }
        songs.insert(item, at: next ? min(index + 1, songs.count) : songs.count)
    }

    mutating func removeUpcoming(_ position: Int) {
        guard songs.indices.contains(position), position > index else { return }
        songs.remove(at: position)
    }

    mutating func clearUpcoming() {
        if hasNext { songs.removeSubrange((index + 1)...) }
    }
}

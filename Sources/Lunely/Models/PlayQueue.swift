import Foundation
import SwiftUI

enum RepeatMode: String, CaseIterable {
    case off = "Off", all = "All", one = "One"

    var next: Self {
        switch self {
        case .off: .all
        case .all: .one
        case .one: .off
        }
    }
}

struct PlayQueue {
    struct Entry: Identifiable {
        let id = UUID()
        let song: CatalogItem
    }

    private(set) var entries: [Entry] = []
    private(set) var index = 0
    private var original: [UUID]?
    var repeatMode = RepeatMode.off
    var shuffled: Bool { original != nil }
    var songs: [CatalogItem] { entries.map(\.song) }
    var current: CatalogItem? { entries.indices.contains(index) ? entries[index].song : nil }
    var upcoming: ArraySlice<Entry> { entries.dropFirst(index + 1) }
    var hasNext: Bool { entries.indices.contains(index + 1) }

    func nextIndex(automatic: Bool) -> Int? {
        guard current != nil else { return nil }
        if automatic && repeatMode == .one { return index }
        if hasNext { return index + 1 }
        return repeatMode == .all ? 0 : nil
    }

    mutating func replace(with items: [CatalogItem], startingAt selected: CatalogItem? = nil, shuffle: Bool = false) {
        entries = items.filter { $0.pin != nil }.map { Entry(song: $0) }
        index = selected.flatMap { song in entries.firstIndex { $0.song == song } } ?? 0
        original = nil
        if shuffle && entries.count > 1 {
            original = entries.map(\.id)
            entries.shuffle()
            index = 0
        }
    }

    mutating func toggleShuffle() {
        guard current != nil else { return }
        if let original {
            let ranks = Dictionary(uniqueKeysWithValues: original.enumerated().map { ($1, $0) })
            entries[(index + 1)...].sort { ranks[$0.id, default: .max] < ranks[$1.id, default: .max] }
            self.original = nil
        } else if upcoming.count > 1 {
            original = entries.map(\.id)
            entries[(index + 1)...].shuffle()
        }
    }

    mutating func select(_ position: Int) {
        guard entries.indices.contains(position) else { return }
        index = position
    }

    mutating func enqueue(_ item: CatalogItem, next: Bool) {
        guard item.pin != nil else { return }
        let entry = Entry(song: item)
        entries.insert(entry, at: next ? min(index + 1, entries.count) : entries.count)
        if next { original?.insert(entry.id, at: 0) } else { original?.append(entry.id) }
    }

    // SwiftUI's offsets are relative to the movable rows, excluding Now Playing.
    mutating func moveUpcoming(from offsets: IndexSet, to destination: Int) {
        guard !offsets.isEmpty, (0...upcoming.count).contains(destination),
              offsets.allSatisfy({ (0..<upcoming.count).contains($0) }) else { return }
        let start = index + 1
        entries.move(fromOffsets: IndexSet(offsets.map { start + $0 }), toOffset: start + destination)
        original = nil
    }

    mutating func removeUpcoming(_ position: Int) {
        guard entries.indices.contains(position), position > index else { return }
        let removed = entries.remove(at: position)
        original?.removeAll { $0 == removed.id }
    }

    mutating func clearUpcoming() {
        if hasNext { entries.removeSubrange((index + 1)...) }
        original = nil
    }

    mutating func appendRadio(_ items: [CatalogItem]) -> Bool {
        var seen = Set(entries.suffix(100).map { $0.song.key })
        let fresh = items.filter { $0.pin != nil && seen.insert($0.key).inserted }.prefix(12)
        guard !fresh.isEmpty else { return false }
        if index > 99 {
            entries.removeFirst(index - 99)
            index = 99
        }
        original = nil
        for song in fresh { enqueue(song, next: false) }
        return true
    }
}

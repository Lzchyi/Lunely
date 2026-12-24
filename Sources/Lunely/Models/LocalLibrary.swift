import Foundation
import Observation

@MainActor @Observable
final class LocalLibrary {
    private(set) var pins: [Pin]
    private(set) var collections: [CatalogItem]
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        // The original Lunely pins stay readable without a migration.
        pins = Self.read([Pin].self, key: "pinnedTracks", from: defaults)?.filter {
            MusicSite.isTrackID($0.id)
        } ?? []
        collections = Self.read([CatalogItem].self, key: "savedCollections", from: defaults) ?? []
    }

    private static func read<T: Decodable>(_ type: T.Type, key: String, from defaults: UserDefaults) -> T? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    func items(_ kind: ItemKind) -> [CatalogItem] {
        if kind == .song { return pins.map(CatalogItem.saved) }
        return collections.filter { $0.kind == kind }
    }

    func contains(_ item: CatalogItem) -> Bool {
        if item.kind == .song { return pins.contains { $0.id == item.key } }
        return collections.contains { $0.id == item.id }
    }

    func toggle(_ item: CatalogItem) {
        guard item.kind != .category else { return }
        if let pin = item.pin {
            if contains(item) { pins.removeAll { $0.id == pin.id } }
            else { pins.insert(pin, at: 0) }
            defaults.set(try? JSONEncoder().encode(pins), forKey: "pinnedTracks")
        } else if item.kind != .song {
            if contains(item) { collections.removeAll { $0.id == item.id } }
            else { collections.insert(item, at: 0) }
            defaults.set(try? JSONEncoder().encode(collections), forKey: "savedCollections")
        }
    }
}

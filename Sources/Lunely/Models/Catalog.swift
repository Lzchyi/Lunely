import Foundation

enum ItemKind: String, Codable, CaseIterable, Sendable {
    case song = "Songs"
    case album = "Albums"
    case artist = "Artists"
    case playlist = "Playlists"
    case category = "Categories"

    var icon: String {
        switch self {
        case .song: "music.note"
        case .album: "square.stack"
        case .artist: "music.mic"
        case .playlist: "music.note.list"
        case .category: "square.grid.2x2"
        }
    }
}

struct CatalogItem: Identifiable, Hashable, Codable, Sendable {
    let key: String
    let kind: ItemKind
    let title: String
    var subtitle = ""
    var image: URL?
    var duration = ""
    var parameters: String?
    var playlistEntry: String?

    var id: String { "\(kind.rawValue):\(key):\(parameters ?? "")" }

    var pin: Pin? {
        guard kind == .song, MusicSite.isTrackID(key) else { return nil }
        return Pin(id: key, title: title, artist: subtitle)
    }

    static func saved(_ pin: Pin) -> Self {
        Self(key: pin.id, kind: .song, title: pin.title, subtitle: pin.artist,
             image: MusicSite.cover("https://i.ytimg.com/vi/\(pin.id)/hqdefault.jpg"))
    }
}

struct Shelf: Hashable, Sendable {
    var title: String
    var items: [CatalogItem]
}

struct SearchFilter: Hashable, Sendable {
    let title: String
    let params: String
}

struct CatalogPage: Sendable {
    var editablePlaylist = false
    var shelves: [Shelf] = []
    var filters: [SearchFilter] = []
    var continuation: String?
}

enum CatalogRequest: Hashable, Sendable {
    case home, explore
    case library(LibrarySection)
    case search(String, SearchFilter?)
    case collection(CatalogItem)

    var endpoint: String {
        if case .search = self { return "search" }
        return "browse"
    }

    var fields: [String: String] {
        switch self {
        case .library: return [:]
        case .home: return ["browseId": "FEmusic_home"]
        case .explore: return ["browseId": "FEmusic_explore"]
        case .search(let text, let filter):
            var fields = ["query": text]
            fields["params"] = filter?.params
            return fields
        case .collection(let item):
            var fields = ["browseId": item.key]
            fields["params"] = item.parameters
            return fields
        }
    }
}

extension CatalogPage {
    mutating func append(_ next: CatalogPage) {
        let previousCursor = continuation
        for incoming in next.shelves {
            if let index = shelves.firstIndex(where: {
                $0.title == incoming.title && $0.items.first?.kind == incoming.items.first?.kind
            }) {
                var seen = Set(shelves[index].items.map(\.id))
                shelves[index].items += incoming.items.filter { seen.insert($0.id).inserted }
            } else {
                shelves.append(incoming)
            }
        }
        continuation = next.continuation == previousCursor ? nil : next.continuation
    }
}

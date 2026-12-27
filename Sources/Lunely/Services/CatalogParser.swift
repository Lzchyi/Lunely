import Foundation

// Read known content containers only. Menus and playback overlays can reference
// unrelated songs and must never turn into results or queue entries.
private struct Node {
    let raw: Any?
    init(_ raw: Any?) { self.raw = raw }
    subscript(_ key: String) -> Node { Node((raw as? [String: Any])?[key]) }
    var exists: Bool { raw != nil && !(raw is NSNull) }
    var list: [Node] { (raw as? [Any] ?? []).map(Node.init) }
    var string: String { raw as? String ?? "" }
    var text: String {
        let runs = self["runs"].list
        return (runs.isEmpty ? self["simpleText"].string : runs.map { $0["text"].string }.joined())
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var art: [Artwork] {
        ["thumbnail", "thumbnailRenderer"].flatMap { wrapper -> [Artwork] in
            let images = self[wrapper]["musicThumbnailRenderer"]["thumbnail"]["thumbnails"].list
            return images.compactMap { image in
                guard let url = MusicSite.cover(image["url"].string) else { return nil }
                let width = image["width"].raw as? Int ?? 0
                let height = image["height"].raw as? Int ?? 0
                return Artwork(url: url, pixels: max(0, min(width, height)))
            }
        }
    }

}

enum CatalogParser {
    private static func credits(_ nodes: [Node]) -> (artists: [MusicCredit]?, album: MusicCredit?) {
        var artists = [MusicCredit]()
        var album: MusicCredit?
        for run in nodes.flatMap({ $0["runs"].list }) {
            let endpoint = run["navigationEndpoint"]["browseEndpoint"]
            let id = endpoint["browseId"].string
            let name = run["text"].string.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, !id.isEmpty, id.count <= 256 else { continue }
            let credit = MusicCredit(key: id, name: name)
            if id.hasPrefix("UC"), !artists.contains(credit) { artists.append(credit) }
            if id.hasPrefix("MPRE") || endpoint["browseEndpointContextSupportedConfigs"]["browseEndpointContextMusicConfig"]["pageType"].string == "MUSIC_PAGE_TYPE_ALBUM" {
                album = credit
            }
        }
        return (artists.isEmpty ? nil : artists, album)
    }

    static func radio(_ data: Data) throws -> [CatalogItem] {
        let root = Node(try JSONSerialization.jsonObject(with: data))
        let next = root["contents"]["singleColumnMusicWatchNextResultsRenderer"]["tabbedRenderer"]
        let tabs = next["watchNextTabbedResultsRenderer"]["tabs"].list
        let panel = tabs.first?["tabRenderer"]["content"]["musicQueueRenderer"]["content"]["playlistPanelRenderer"]
        return (panel?["contents"].list ?? []).compactMap { row in
            let item = row["playlistPanelVideoRenderer"]
            let id = item["videoId"].string
            guard MusicSite.isTrackID(id), !item["title"].text.isEmpty,
                  item["unplayableText"].text.isEmpty else { return nil }
            let art = item["thumbnail"]["thumbnails"].list.last?["url"].string ?? ""
            let links = credits([item["longBylineText"], item["shortBylineText"]])
            return CatalogItem(key: id, kind: .song, title: item["title"].text,
                               subtitle: item["shortBylineText"].text, image: MusicSite.cover(art),
                               duration: item["lengthText"].text, artists: links.artists, album: links.album)
        }
    }

    static func parse(_ data: Data, for request: CatalogRequest, isNextPage: Bool = false) throws -> CatalogPage {
        let root = Node(try JSONSerialization.jsonObject(with: data))
        guard !root["error"].exists else { throw CatalogError.unavailable }
        let content = root["contents"]
        let split = content["twoColumnBrowseResultsRenderer"]
        let tabs = [content["singleColumnBrowseResultsRenderer"], content["tabbedSearchResultsRenderer"], split]
            .flatMap { $0["tabs"].list }.map { $0["tabRenderer"]["content"] }
        let containers = tabs + [split["secondaryContents"], content]
        let sections = containers.map { $0["sectionListRenderer"] }.filter(\.exists)
        let header = sections.flatMap { $0["contents"].list }
            .map { $0["musicResponsiveHeaderRenderer"] }.first(where: \.exists)
        let artist = header?["straplineTextOne"].text ?? ""
        let image = header?.art ?? []
        var page = CatalogPage()
        var loose: [CatalogItem] = []
        let isSearch = request.endpoint == "search"

        // Prefer the cursor for the entire page over a nested shelf's cursor.
        var shelfCursors: [String] = []
        var shelfTitle: String?
        func cursor(_ row: Node, pageLevel: Bool) {
            let endpoint = row["continuationItemRenderer"]["continuationEndpoint"]
            let nested = endpoint["commandExecutorCommand"]["commands"].list
            let keys = [endpoint["continuationCommand"]["token"].string,
                        row["nextContinuationData"]["continuation"].string,
                        row["continuationCommand"]["token"].string] + nested.map { $0["continuationCommand"]["token"].string }
            guard let key = keys.first(where: { !$0.isEmpty }) else { return }
            if pageLevel { page.continuation = key }
            else if !shelfCursors.contains(key) {
                shelfCursors.append(key)
                page.cursorTitles[key] = shelfTitle
            }
        }

        func next(_ renderer: Node, pageLevel: Bool = false) {
            for row in renderer["continuations"].list { cursor(row, pageLevel: pageLevel) }
        }

        func add(_ rows: [Node], title: String) {
            shelfTitle = title
            for row in rows where row["continuationItemRenderer"].exists { cursor(row, pageLevel: false) }
            var entries = Set<String>()
            let values = rows.compactMap { item($0, artist: artist, artwork: image) }
                .filter { $0.playlistEntry == nil || entries.insert($0.id).inserted }
            if !values.isEmpty { page.shelves.append(Shelf(title: title, items: values)) }
        }

        func visit(_ row: Node) {
            if row["continuationItemRenderer"].exists {
                cursor(row, pageLevel: true)
            } else if row["itemSectionRenderer"].exists {
                shelfTitle = nil
                next(row["itemSectionRenderer"])
                for child in row["itemSectionRenderer"]["contents"].list { visit(child) }
            } else if row["musicCarouselShelfRenderer"].exists {
                let shelf = row["musicCarouselShelfRenderer"]
                let title = shelf["header"]["musicCarouselShelfBasicHeaderRenderer"]["title"].text
                add(shelf["contents"].list, title: title)
            } else if row["gridRenderer"].exists {
                let grid = row["gridRenderer"]
                add(grid["items"].list, title: grid["header"]["gridHeaderRenderer"]["title"].text)
                next(grid)
            } else if row["musicShelfRenderer"].exists || row["musicPlaylistShelfRenderer"].exists {
                let shelf = row["musicShelfRenderer"].exists ? row["musicShelfRenderer"] : row["musicPlaylistShelfRenderer"]
                add(shelf["contents"].list, title: shelf["title"].text)
                next(shelf)
            } else if row["musicCardShelfRenderer"].exists {
                if let card = item(row, artist: artist, artwork: image) { loose.append(card) }
                for nested in row["musicCardShelfRenderer"]["contents"].list { visit(nested) }
            } else if let entry = item(row, artist: artist, artwork: image) {
                loose.append(entry)
            }
        }

        for section in sections {
            if isSearch {
                let chips = section["header"]["chipCloudRenderer"]["chips"].list
                for node in chips {
                    let chip = node["chipCloudChipRenderer"]
                    let label = chip["text"].text
                    let params = chip["navigationEndpoint"]["searchEndpoint"]["params"].string
                    if ["Songs", "Albums", "Artists", "Featured playlists", "Community playlists"].contains(label),
                       !params.isEmpty {
                        page.filters.append(SearchFilter(title: label, params: params))
                    }
                }
            }
            for row in section["contents"].list { visit(row) }
            next(section, pageLevel: true)
        }

        let more = root["continuationContents"]
        for name in ["sectionListContinuation", "musicShelfContinuation", "musicPlaylistShelfContinuation", "gridContinuation"] {
            guard more[name].exists else { continue }
            for row in more[name]["contents"].list + more[name]["items"].list { visit(row) }
            next(more[name], pageLevel: true)
        }
        var hasActions = false
        for group in ["onResponseReceivedActions", "onResponseReceivedEndpoints", "onResponseReceivedCommands"] {
            for action in root[group].list {
                for name in ["appendContinuationItemsAction", "reloadContinuationItemsCommand"] {
                    let items = action[name]["continuationItems"]
                    guard items.exists else { continue }
                    hasActions = true
                    for row in items.list { visit(row) }
                    next(action[name], pageLevel: true)
                }
            }
        }
        if page.continuation == nil {
            page.continuation = shelfCursors.first
            page.remainingCursors = Array(shelfCursors.dropFirst())
        } else {
            page.cursorTitles.removeAll()
        }
        if !loose.isEmpty {
            var seen = Set<String>()
            let items = loose.filter { seen.insert($0.id).inserted }
            for kind in ItemKind.allCases {
                let matches = items.filter { $0.kind == kind }
                if !matches.isEmpty { page.shelves.append(Shelf(title: kind.rawValue, items: matches)) }
            }
        }
        if isNextPage && page.shelves.isEmpty && (!tabs.isEmpty || !sections.isEmpty || more.exists || hasActions) { return CatalogPage() }
        guard !page.shelves.isEmpty || (isSearch && !sections.isEmpty) else { throw CatalogError.format }
        if case .collection(let parent) = request, [.album, .artist].contains(parent.kind) {
            let link = MusicCredit(key: parent.key, name: parent.title)
            for i in page.shelves.indices {
                for j in page.shelves[i].items.indices where page.shelves[i].items[j].kind == .song {
                    if parent.kind == .album { page.shelves[i].items[j].album = link }
                    else if page.shelves[i].items[j].artists == nil,
                            page.shelves[i].items[j].subtitle == link.name { page.shelves[i].items[j].artists = [link] }
                }
            }
        }
        return page
    }

    private static func item(_ row: Node, artist: String, artwork: [Artwork]) -> CatalogItem? {
        let keys = ["musicResponsiveListItemRenderer", "musicTwoRowItemRenderer",
                    "musicCardShelfRenderer", "musicNavigationButtonRenderer"]
        guard let renderer = keys.map({ row[$0] }).first(where: \.exists) else { return nil }
        let columns = renderer["flexColumns"].list.map { $0["musicResponsiveListItemFlexColumnRenderer"]["text"] }
        let titleNode = columns.first ?? renderer["title"]
        let title = titleNode.exists ? titleNode.text : renderer["buttonText"].text
        guard !title.isEmpty else { return nil }
        let endpoints = [renderer["navigationEndpoint"], renderer["onTap"], renderer["clickCommand"],
                         titleNode["runs"].list.first?["navigationEndpoint"] ?? Node(nil)]
        let details = columns.dropFirst().first ?? renderer["subtitle"]
        let parts = details.text.components(separatedBy: " • ")
        let own = renderer.art
        let options = (own.isEmpty ? artwork : own).sorted { $0.pixels < $1.pixels }
        let standard = options.first { (240...480).contains($0.pixels) }
            ?? options.last { (80..<240).contains($0.pixels) }
            ?? options.first { $0.pixels > 480 }
        let image = (standard ?? options.last)?.url
        let expanded = options.last
        if let browse = endpoints.map({ $0["browseEndpoint"] }).first(where: \.exists) {
            var key = browse["browseId"].string
            if key.hasPrefix("MPLAUC") { key = String(key.dropFirst(4)) }
            let type = browse["browseEndpointContextSupportedConfigs"]["browseEndpointContextMusicConfig"]["pageType"].string
            guard !key.isEmpty, key.count <= 256 else { return nil }
            let kind: ItemKind
            switch type {
            case "MUSIC_PAGE_TYPE_ALBUM": kind = .album
            case "MUSIC_PAGE_TYPE_ARTIST": kind = .artist
            case "MUSIC_PAGE_TYPE_PLAYLIST": kind = .playlist
            default:
                if key.hasPrefix("UC") { kind = .artist }
                else if key.hasPrefix("VL") { kind = .playlist }
                else if key.hasPrefix("MPRE") { kind = .album }
                else if key.hasPrefix("FEmusic_") { kind = .category }
                else { return nil }
            }
            let params = browse["params"].string
            return CatalogItem(key: key, kind: kind, title: title, subtitle: details.text,
                               image: image, expandedArtwork: expanded, parameters: kind == .category && !params.isEmpty ? params : nil)
        }

        let ids = [renderer["playlistItemData"]["videoId"].string] + endpoints.map { $0["watchEndpoint"]["videoId"].string }
        guard let key = ids.first(where: MusicSite.isTrackID) else { return nil }
        let names = details["runs"].list.filter {
            $0["navigationEndpoint"]["browseEndpoint"]["browseId"].string.hasPrefix("UC")
        }.map { $0["text"].string }
        let fallback = ["Song", "Video"].contains(parts.first ?? "") ? parts.dropFirst().first : parts.first
        let byline = names.isEmpty ? (fallback ?? "") : names.joined(separator: ", ")
        let fixed = renderer["fixedColumns"].list.first?["musicResponsiveListItemFixedColumnRenderer"]["text"].text
        let time = (fixed ?? parts.last ?? "").trimmingCharacters(in: .whitespaces)
        let duration = time.range(of: #"^\d{1,3}:\d{2}(:\d{2})?$"#, options: .regularExpression) == nil ? "" : time
        let links = credits([details] + Array(columns.dropFirst(2)))
        return CatalogItem(key: key, kind: .song, title: title, subtitle: byline.isEmpty ? artist : byline,
                           image: image, expandedArtwork: expanded, duration: duration,
                           playlistEntry: ["playlistSetVideoId", "setVideoId"].map { renderer["playlistItemData"][$0].string }
                               .first { !$0.isEmpty }, artists: links.artists, album: links.album)
    }
}

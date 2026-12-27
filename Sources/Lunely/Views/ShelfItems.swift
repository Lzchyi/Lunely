import SwiftUI

extension EnvironmentValues {
    @Entry var editingPlaylist: CatalogItem? = nil
}

struct SongActions: View {
    @Environment(MusicSession.self) private var session
    @Environment(\.editingPlaylist) private var playlist
    let song: CatalogItem

    var body: some View {
        if session.account.status == .signedIn {
            Button("Like, Library & Playlists…", systemImage: "heart") { session.editor = .song(song) }
            if let playlist, song.playlistEntry != nil {
                Button("Remove from Playlist…", role: .destructive) { session.editor = .remove(song, playlist) }
            }
            Divider()
        }
        Button("Play Next") { session.enqueue(song, next: true) }
        Button("Add to Queue") { session.enqueue(song, next: false) }
        SaveButton(item: song, iconOnly: false)
    }
}

struct SongButton: View {
    @Environment(MusicSession.self) private var session
    let song: CatalogItem
    var body: some View {
        if session.account.status == .signedIn {
            Button("Like, Library & Playlists", systemImage: "heart") { session.editor = .song(song) }
                .buttonStyle(.plain).labelStyle(.iconOnly).help("Like, Library & Playlists")
        } else { SaveButton(item: song) }
    }
}

private enum BrowseLayout: String {
    case list, grid
}

struct LayoutPicker: View {
    @AppStorage("browseLayout") private var layout = BrowseLayout.grid

    var body: some View {
        Picker("Browse Layout", selection: $layout) {
            Label("List", systemImage: "list.bullet").tag(BrowseLayout.list).help("List")
            Label("Grid", systemImage: "square.grid.2x2").tag(BrowseLayout.grid).help("Grid")
        }.pickerStyle(.segmented).labelStyle(.iconOnly).labelsHidden().fixedSize()
    }
}

struct Cover: View {
    @Environment(MusicSession.self) private var session
    @Environment(\.displayScale) private var displayScale
    let item: CatalogItem
    var radius: CGFloat = 7
    var expanded = false
    var grid = false

    var body: some View {
        let shape = item.kind == .artist ? AnyShape(Circle()) : AnyShape(RoundedRectangle(cornerRadius: radius))
        let large = expanded ? item.expandedArtwork.flatMap { MusicSite.cover($0.url.absoluteString) } : nil
        Rectangle().fill(.quaternary)
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if grid {
                    GeometryReader { proxy in
                        let side = min(proxy.size.width, proxy.size.height)
                        if let url = item.gridArtworkURL(points: side, scale: displayScale), url != item.image {
                            GridArtwork(url: url, scale: displayScale, placeholder: placeholder, fallback: standard)
                                .id(url)
                                .frame(width: side, height: side)
                        } else { standard.frame(width: side, height: side) }
                    }
                } else if let large, large != item.image {
                    AsyncImage(url: large) { phase in
                        if let image = phase.image { image.resizable().scaledToFill() }
                        else if phase.error != nil { standard }
                        else { placeholder }
                    }
                } else { standard }
            }
            .clipShape(shape)
            .overlay { shape.stroke(.primary.opacity(0.06), lineWidth: 1) }
            .accessibilityHidden(true)
    }

    private var standard: some View {
        Group {
            if item.image != nil, session.artwork.url == item.image, let image = session.artwork.image {
                Image(nsImage: image).resizable().scaledToFill()
            } else {
                AsyncImage(url: item.image.flatMap { MusicSite.cover($0.absoluteString) }) { phase in
                    if let image = phase.image { image.resizable().scaledToFill() }
                    else { placeholder }
                }
            }
        }
    }

    private var placeholder: some View {
        ZStack {
            LinearGradient(colors: [.indigo.opacity(0.16), .purple.opacity(0.06)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            Image(systemName: item.kind.icon).font(.title2).foregroundStyle(.secondary)
        }
    }
}

// Larger grid renditions use the same bounded, cookie-free decoder as
// Now Playing. Keep the original URL as a fallback on missing renditions.
private struct GridArtwork<Placeholder: View, Fallback: View>: View {
    let url: URL
    let scale: CGFloat
    let placeholder: Placeholder
    let fallback: Fallback
    @State private var image: CGImage?
    @State private var failed = false

    var body: some View {
        Group {
            if let image {
                Image(decorative: image, scale: scale)
                    .resizable().interpolation(.high).scaledToFill()
            } else if failed { fallback }
            else { placeholder }
        }
        .task(id: url) {
            guard image == nil, !failed else { return }
            // The catalog also supplies 16:9 images cropped to a square.
            let result = try? await PlayerArtwork.thumbnail(url, maxPixels: 960)
            guard !Task.isCancelled else { return }
            image = result
            failed = result == nil
        }
    }
}

struct ShelfView: View {
    let shelf: Shelf
    let showAll: Bool
    @State private var expanded = false
    @State private var width: CGFloat = 780

    private var limit: Int {
        if shelf.items.allSatisfy({ $0.kind == .song }) { return 6 }
        if shelf.items.allSatisfy({ $0.kind == .category }) { return max(1, Int((width + 12) / 172)) * 2 }
        return max(1, Int((width + 18) / 168))
    }

    var body: some View {
        let clipped = !showAll && !expanded && shelf.items.count > limit
        VStack(alignment: .leading, spacing: 13) {
            if !shelf.title.isEmpty || (!showAll && shelf.items.count > limit) {
                HStack(alignment: .firstTextBaseline) {
                    Text(shelf.title.isEmpty ? (shelf.items.first?.kind.rawValue ?? "") : shelf.title)
                        .font(.title2.bold())
                    Spacer()
                    if !showAll && shelf.items.count > limit {
                        Button(expanded ? "Show Less" : "Show All") { expanded.toggle() }
                            .buttonStyle(.link)
                    }
                }
            }
            ShelfItems(items: shelf.items, limit: clipped ? limit : nil)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }
}

struct ShelfItems: View {
    @Environment(MusicSession.self) private var session
    @AppStorage("browseLayout") private var layout = BrowseLayout.grid
    let items: [CatalogItem]
    var limit: Int?

    var body: some View {
        let shown = Array(items.prefix(limit ?? items.count))
        if items.allSatisfy({ $0.kind == .category }) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 12)], spacing: 10) {
                ForEach(shown.indices, id: \.self) { index in
                    let item = shown[index]
                    NavigationLink(value: item) {
                        HStack {
                            Text(item.title).lineLimit(1).fontWeight(.medium)
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                        }
                        .padding(13).background(.quaternary, in: RoundedRectangle(cornerRadius: 9))
                    }.buttonStyle(.plain)
                }
            }
        } else if layout == .list {
            LazyVStack(spacing: 0) {
                ForEach(shown.indices, id: \.self) { index in
                    let item = shown[index]
                    if item.kind == .song {
                        SongRow(song: item) { session.play(items, from: item) }
                    } else {
                        HStack {
                            NavigationLink(value: item) {
                                HStack(spacing: 12) {
                                    Cover(item: item, radius: 5).frame(width: 42, height: 42)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(item.title).fontWeight(.medium)
                                        if !item.subtitle.isEmpty {
                                            Text(item.subtitle).font(.callout).foregroundStyle(.secondary)
                                        }
                                    }.lineLimit(1)
                                    Spacer()
                                }.contentShape(Rectangle())
                            }.buttonStyle(.plain)
                            if item.kind != .category { SaveButton(item: item) }
                        }.padding(.vertical, 7)
                    }
                    Divider().padding(.leading, 54)
                }
            }
        } else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 238), spacing: 18)],
                      alignment: .leading, spacing: 20) {
                ForEach(shown.indices, id: \.self) { index in
                    let item = shown[index]
                    if item.kind == .song {
                        Button { session.play(items, from: item) } label: { Tile(item: item) }
                            .buttonStyle(.plain)
                            .contextMenu { SongActions(song: item) }
                    } else {
                        NavigationLink(value: item) { Tile(item: item) }.buttonStyle(.plain)
                            .contextMenu { SaveButton(item: item, iconOnly: false) }
                    }
                }
            }
        }
    }
}

private struct Tile: View {
    let item: CatalogItem
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Cover(item: item, grid: true)
                .opacity(hovering ? 0.83 : 1)
                .padding(.bottom, 4)
            Text(item.title).font(.body.weight(.medium)).lineLimit(1)
            Text(item.subtitle.isEmpty ? " " : item.subtitle).lineLimit(1).font(.callout).foregroundStyle(.secondary)
        }.contentShape(Rectangle()).onHover { hovering = $0 }.help(item.title)
    }
}

private struct SongRow: View {
    @Environment(MusicSession.self) private var session
    let song: CatalogItem
    let play: () -> Void
    @State private var hovering = false

    var body: some View {
        let active = session.queue.current?.id == song.id
        HStack(spacing: 14) {
            Button(action: play) {
                HStack(spacing: 12) {
                    Cover(item: song, radius: 5).frame(width: 42, height: 42)
                        .overlay {
                            if hovering || active {
                                RoundedRectangle(cornerRadius: 5).fill(.black.opacity(0.42))
                                Image(systemName: active && session.playback.playing ? "waveform" : "play.fill")
                                    .foregroundStyle(.white)
                            }
                        }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(song.title).fontWeight(.medium).foregroundStyle(active ? Color.indigo : .primary)
                        Text(song.subtitle).font(.callout).foregroundStyle(.secondary)
                    }.lineLimit(1)
                    Spacer()
                    Text(song.duration).monospacedDigit().foregroundStyle(.secondary)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            SongButton(song: song)
            Menu("More", systemImage: "ellipsis") {
                SongActions(song: song)
            }
            .labelStyle(.iconOnly).menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        }
        .padding(.vertical, 7)
        .onHover { hovering = $0 }
    }
}

struct SaveButton: View {
    @Environment(MusicSession.self) private var session
    let item: CatalogItem
    var iconOnly = true

    var body: some View {
        let saved = session.library.contains(item)
        let title = saved ? "Remove from On My Mac" : "Save to On My Mac"
        if iconOnly {
            Button(title, systemImage: saved ? "checkmark.circle.fill" : "plus.circle") {
                session.library.toggle(item)
            }
            .buttonStyle(.plain).labelStyle(.iconOnly).foregroundStyle(saved ? Color.indigo : .secondary)
            .font(.title3).help(title)
        } else {
            Button(title) { session.library.toggle(item) }
        }
    }
}

struct PlayActions: View {
    @Environment(MusicSession.self) private var session
    let songs: [CatalogItem]
    var body: some View {
        HStack {
            Button("Play", systemImage: "play.fill") { session.play(songs) }
                .buttonStyle(.borderedProminent)
            Button("Shuffle", systemImage: "shuffle") { session.play(songs, shuffle: true) }
        }.controlSize(.large)
    }
}

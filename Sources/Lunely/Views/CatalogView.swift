import SwiftUI

struct CatalogView: View {
    @Environment(MusicSession.self) private var session
    let route: CatalogRequest
    let title: String
    @Environment(\.scenePhase) private var phase
    @State private var lastSync: Date?
    @State private var reader = AccountCatalog()
    @State private var page = CatalogPage()
    @State private var filters: [SearchFilter] = []
    @State private var selectedFilter: SearchFilter?
    @State private var fetching = true
    @State private var error: String?
    @State private var generation = 0
    @State private var lastLoad: LoadKey?
    @State private var pagination: Task<Void, Never>?

    private var request: CatalogRequest {
        if case .search(let term, _) = route { return .search(term, selectedFilter) }
        return route
    }

    private var tracks: [CatalogItem] {
        page.shelves.flatMap(\.items).filter { $0.kind == .song }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 26) {
                header
                if !filters.isEmpty {
                    ScrollView(.horizontal) {
                        HStack(spacing: 7) {
                            filterButton(nil)
                            ForEach(filters, id: \.self) { filter in filterButton(filter) }
                        }
                    }.scrollIndicators(.hidden)
                }
                if fetching && page.shelves.isEmpty {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 220)
                } else if page.shelves.isEmpty && error == nil {
                    if case .search = route { ContentUnavailableView.search(text: title) }
                    else { ContentUnavailableView("Nothing here yet", systemImage: "music.note.list") }
                }
                ForEach(Array(page.shelves.enumerated()), id: \.offset) { _, shelf in
                    ShelfView(shelf: shelf, showAll: showsAll)
                        .environment(\.editingPlaylist, editablePlaylist)
                }
                if let error {
                    VStack(spacing: 12) {
                        Label(error, systemImage: "exclamationmark.circle").foregroundStyle(.secondary)
                        Button("Try Again") {
                            if page.continuation == nil { generation += 1 } else { more() }
                        }
                    }.frame(maxWidth: .infinity, minHeight: 140)
                } else if page.continuation != nil {
                    HStack {
                        Spacer()
                        if fetching { ProgressView().controlSize(.small) }
                        else { Button("Load More") { more() }.controlSize(.large) }
                        Spacer()
                    }
                }
            }
            .padding(.horizontal, 30).padding(.top, 16).padding(.bottom, 40)
            .id(LoadKey(request: request, generation: generation))
        }
        .background {
            if let web = reader.view {
                WebSurface(view: web).id(ObjectIdentifier(web))
                    .frame(width: 1160, height: 480).opacity(0)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
        }
        .task(id: LoadKey(request: request, generation: generation)) {
            let key = LoadKey(request: request, generation: generation)
            guard lastLoad != key else { return }
            lastLoad = nil
            pagination?.cancel()
            page = CatalogPage()
            await load(request, refresh: generation > 0)
            if !Task.isCancelled && error == nil { lastLoad = key }
        }
        .onChange(of: session.libraryRevision) {
            if request.accountURL != nil { generation += 1 }
        }
        .onChange(of: phase) {
            if phase == .active, !fetching, let lastSync, Date().timeIntervalSince(lastSync) >= 300 {
                generation += 1
            }
        }
        .onDisappear {
            pagination?.cancel()
            reader.stop()
            fetching = false
        }
        .toolbar {
            ToolbarItem {
                Button("Refresh", systemImage: "arrow.clockwise") { generation += 1 }
                    .keyboardShortcut("r").disabled(fetching)
            }
        }
    }

    private struct LoadKey: Hashable {
        var request: CatalogRequest
        var generation: Int
    }

    private var editablePlaylist: CatalogItem? {
        guard session.account.status == .signedIn, case .collection(let item) = route,
              page.editablePlaylist, item.kind == .playlist, item.key.hasPrefix("VLPL") else { return nil }
        return item
    }

    private var showsAll: Bool {
        switch route {
        case .library: true
        case .collection(let item): item.kind != .artist
        case .search: selectedFilter != nil
        default: false
        }
    }

    @ViewBuilder private var header: some View {
        if case .collection(let item) = route, item.kind != .category {
            HStack(alignment: .center, spacing: 26) {
                Cover(item: item, radius: 10).frame(width: 176, height: 176)
                    .shadow(color: .black.opacity(0.12), radius: 10, y: 6)
                VStack(alignment: .leading, spacing: 8) {
                    Text(session.renamedPlaylists[item.key] ?? item.title).font(.largeTitle.bold()).lineLimit(2)
                    if !item.subtitle.isEmpty {
                        Text(item.subtitle).font(.title3).foregroundStyle(.secondary).lineLimit(2)
                    }
                    HStack(spacing: 12) {
                        if !tracks.isEmpty { PlayActions(songs: tracks) }
                        SaveButton(item: item)
                        if let list = editablePlaylist {
                            Button("Rename Playlist…", systemImage: "pencil") { session.editor = .rename(list) }
                                .labelStyle(.iconOnly).help("Rename Playlist")
                        }
                    }.padding(.top, 10)
                }
            }.padding(.bottom, 8)
        } else {
            VStack(alignment: .leading, spacing: 4) {
                if route == .home && session.account.status == .signedIn {
                    Label("Made for you", systemImage: "person.crop.circle").foregroundStyle(.secondary)
                }
                if case .search = route {
                    Text("Search results").font(.callout.weight(.medium)).foregroundStyle(.secondary)
                }
                Text(title).font(.largeTitle.bold()).lineLimit(2)
                if route == .library(.playlists) {
                    Button("New Playlist…", systemImage: "plus") { session.editor = .create }
                        .buttonStyle(.borderedProminent).padding(.top, 10)
                }
                if case .library = route, !tracks.isEmpty {
                    PlayActions(songs: tracks).padding(.top, 10)
                }
            }
        }
    }

    private func filterButton(_ filter: SearchFilter?) -> some View {
        let active = filter == selectedFilter
        return Button(filter?.title ?? "All") { selectedFilter = filter }
            .buttonStyle(.plain).font(.callout.weight(.medium))
            .padding(.horizontal, 13).padding(.vertical, 6)
            .background(active ? Color.indigo : Color.secondary.opacity(0.1), in: Capsule())
            .foregroundStyle(active ? Color.white : .primary)
            .accessibilityAddTraits(active ? .isSelected : [])
    }

    private func more() {
        guard let cursor = page.continuation, !fetching else { return }
        pagination = Task { await load(request, cursor: cursor) }
    }

    private func load(_ route: CatalogRequest, cursor: String? = nil, refresh: Bool = false) async {
        fetching = true
        error = nil
        defer { if !Task.isCancelled { fetching = false } }
        do {
            if session.account.status == .signedIn, route.accountURL != nil {
                let snapshot = try await reader.load(route, after: Int(cursor ?? "") ?? 0)
                try Task.checkCancellation()
                guard session.account.status == .signedIn else { return }
                lastSync = Date()
                page = snapshot
                return
            }
            let result = try await session.catalog.load(route, continuation: cursor, refresh: refresh)
            try Task.checkCancellation()
            if cursor == nil {
                page = result
                if selectedFilter == nil { filters = result.filters }
            } else {
                page.append(result)
            }
        } catch {
            guard !Task.isCancelled else { return }
            reader.stop()
            if case CatalogError.signedOut = error {
                session.account.cleared()
                return
            }
            self.error = (error as? CatalogError)?.localizedDescription ?? "Couldn’t reach YouTube Music. Check your connection."
        }
    }
}

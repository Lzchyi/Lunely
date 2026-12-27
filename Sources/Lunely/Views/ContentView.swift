import SwiftUI

private enum Destination: Hashable {
    case home, explore, search, listening, library(ItemKind), cloud(LibrarySection)
}

struct ContentView: View {
    @Environment(MusicSession.self) private var session
    @AppStorage("appearance") private var appearance = Appearance.system
    @State private var selection: Destination? = .home
    @State private var path: [CatalogItem] = []
    @State private var text = ""
    @State private var query = ""
    @State private var confirmingClear = false
    @State private var resetting = false
    @State private var columns: NavigationSplitViewVisibility = .all
    @FocusState private var searching: Bool

    var body: some View {
        @Bindable var session = session
        NavigationSplitView(columnVisibility: $columns) {
            sidebar
                .background(appearance.background)
                .navigationSplitViewColumnWidth(min: 186, ideal: 212, max: 280)
        } detail: {
            NavigationStack(path: $path) {
                playerPage(fullPlayer: selection == .listening) {
                    switch selection ?? .home {
                    case .home:
                        if session.account.status == .checking { ProgressView() }
                        else { CatalogView(route: .home, title: "Home") }
                    case .cloud(let section):
                        if session.account.status == .signedIn {
                            CatalogView(route: .library(section), title: section.rawValue).id(section)
                        } else { ProgressView() }
                    case .explore: CatalogView(route: .explore, title: "Explore")
                    case .search: CatalogView(route: .search(query, nil), title: query).id(query)
                    case .listening:
                        ListeningView(search: submitSearch) { select(.home) }
                    case .library(let kind):
                        LibraryView(kind: kind) { select(.explore) }.id(kind)
                    }
                }
                .navigationDestination(for: CatalogItem.self) { item in
                    playerPage {
                        CatalogView(route: .collection(item), title: item.title)
                    }
                }
            }
            .id(session.account.generation)
        }
        .inspector(isPresented: Binding(
            get: { session.showQueue || session.showLyrics },
            set: { if !$0 { session.showQueue = false; session.showLyrics = false } }
        )) {
            VStack(spacing: 0) {
                if session.showLyrics { LyricsView().frame(maxHeight: .infinity) }
                if session.showLyrics && session.showQueue { Divider() }
                if session.showQueue { QueueView().frame(maxHeight: .infinity) }
            }
            .background(appearance.background)
            .inspectorColumnWidth(min: 245, ideal: 310, max: 420)
        }
        .scrollContentBackground(appearance == .black ? .hidden : .automatic)
        .onChange(of: session.nowPlayingRequest) { select(.listening) }
        .onChange(of: session.account.generation) {
            path = []
            query = ""
            text = ""
            if selection == .search { select(.home) }
            if session.account.status != .signedIn, case .cloud = selection { select(.home) }
        }
        .onChange(of: selection) { path = [] }
        .sheet(item: $session.accountStep, onDismiss: session.accountDismissed) { step in
            AccountSheet(step: step) { session.accountFinished() }
        }
        .sheet(item: $session.editor) { target in
            MusicEditor(target: target, generation: session.account.generation)
        }
        .disabled(resetting)
        .confirmationDialog("Clear Lunely’s website data?", isPresented: $confirmingClear) {
            Button("Clear Website Data", role: .destructive) {
                resetting = true
                Task { await session.clearSession(); resetting = false }
            }
        } message: {
            Text("This stops playback and removes your local web session. Your local bookmarks stay in On My Mac.")
        }
    }

    // Each pushed destination replaces the detail page. Give it its own
    // footer so the sidebar stays full-height and the last row stays reachable.
    private func playerPage<Content: View>(fullPlayer: Bool = false,
                                           @ViewBuilder content: () -> Content) -> some View {
        @Bindable var session = session
        return VStack(spacing: 0) {
            content().frame(maxWidth: .infinity, maxHeight: .infinity)
            if session.radioUnavailable {
                HStack {
                    Text("No similar songs available.").font(.callout)
                    Spacer()
                    Button("Retry") { session.perform(.next) }
                    Button("Dismiss", systemImage: "xmark") { session.radioUnavailable = false }.labelStyle(.iconOnly)
                }.padding(12).background(.bar)
            } else if let message = session.failure {
                HStack {
                    Text(message).font(.callout)
                    Spacer()
                    Button("Retry") { session.loadCurrent() }
                    Button("Account") { session.accountStep = .login }
                    Button("Dismiss", systemImage: "xmark") { session.failure = nil }.labelStyle(.iconOnly)
                }.padding(12).background(.bar)
            }
            if !fullPlayer && session.queue.current != nil {
                CompactPlayer { select(.listening) }
            }
        }
        .frame(minWidth: 340)
        .background(appearance.background)
        .toolbarBackground(appearance.background, for: .windowToolbar)
        .toolbarBackgroundVisibility(appearance == .black ? .visible : .automatic, for: .windowToolbar)
        .navigationTitle("")
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button("Search", systemImage: "magnifyingglass") {
                    columns = .all
                    searching = true
                }.help("Search").keyboardShortcut("f")
                Toggle("Lyrics", systemImage: "quote.bubble", isOn: $session.showLyrics)
                    .toggleStyle(.button).help("Lyrics").keyboardShortcut("y")
                Toggle("Up Next", systemImage: "list.bullet.circle", isOn: $session.showQueue)
                    .toggleStyle(.button).help("Up Next")
            }
        }
    }

    private func submitSearch(_ raw: String) {
        let term = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return }
        text = term
        query = term
        select(.search)
    }

    private func select(_ destination: Destination) {
        path = []
        selection = destination
        searching = false
    }

    private var sidebar: some View {
        VStack(spacing: 0) {
            TextField("Search music", text: $text)
                .textFieldStyle(.roundedBorder).focused($searching)
                .onSubmit { submitSearch(text) }.padding(12)
            if searching && !text.isEmpty {
                SearchSuggestions(text: text, submit: submitSearch).id(session.account.generation)
            }
            List(selection: $selection) {
                Section {
                    Label("Home", systemImage: "house").tag(Destination.home)
                    Label("Explore", systemImage: "safari").tag(Destination.explore)
                    Label("Now Playing", systemImage: "waveform").tag(Destination.listening)
                    if !query.isEmpty {
                        Label(query, systemImage: "magnifyingglass").lineLimit(1).tag(Destination.search)
                    }
                }
                if session.account.status == .signedIn {
                    Section("YouTube Music") {
                        ForEach(LibrarySection.allCases, id: \.self) { section in
                            Label(section.rawValue, systemImage: section.symbol).tag(Destination.cloud(section))
                        }
                    }
                }
                Section("On My Mac") {
                    ForEach([ItemKind.song, .album, .artist, .playlist], id: \.self) { kind in
                        Label(kind.rawValue, systemImage: kind.icon).tag(Destination.library(kind))
                    }
                }
            }.listStyle(.sidebar)
            Divider()
            // AppKit renders menu label images at their intrinsic size.
            HStack(spacing: 8) {
                AccountAvatar(account: session.account)
                Menu {
                    if session.account.status == .consentRequired {
                        Button("Review YouTube Consent…") { session.accountStep = .consent }
                    }
                    Button(session.account.status == .signedIn ? "Switch Account…" : "Sign In…") {
                        session.accountStep = .login
                    }
                    Button("Check Sign-In") { session.checkAccount() }
                        .disabled(session.account.status == .checking)
                    Divider()
                    SettingsLink()
                    if !session.account.displayName.isEmpty { Text(session.account.displayName) }
                    Button("Clear Website Data…", role: .destructive) { confirmingClear = true }
                } label: {
                    Text(session.account.displayName.isEmpty ? session.account.status.rawValue : session.account.displayName)
                        .lineLimit(1)
                }.menuStyle(.borderlessButton)
                    .help("YouTube Music Account")
            }.padding(.horizontal, 14).padding(.vertical, 11)
        }
    }
}

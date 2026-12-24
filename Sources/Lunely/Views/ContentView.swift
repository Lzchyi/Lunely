import SwiftUI
import WebKit

private enum Page: String {
    case listen = "Now Playing"
    case pins = "Pinned"
    case music = "YouTube Music"
}

struct ContentView: View {
    let session: MusicSession
    @State private var page: Page = .listen
    @State private var query = ""
    @State private var confirmingClear = false
    @State private var resetting = false
    @FocusState private var searching: Bool

    var body: some View {
        NavigationSplitView {
            sidebar.navigationSplitViewColumnWidth(min: 180, ideal: 208, max: 270)
        } detail: {
            VStack(spacing: 0) {
                if let failure = session.failure {
                    HStack {
                        Text(failure).font(.callout)
                        Spacer()
                        Button("Retry") { open(MusicSite.home) }
                        Button("Dismiss") { session.failure = nil }
                    }.padding(12).background(.thinMaterial)
                }
                ZStack {
                    // Keep a single WebKit view mounted as the listener switches panes.
                    MusicPage(webView: session.webView)
                        .id(ObjectIdentifier(session.webView))
                        .opacity(page == .music ? 1 : 0)
                        .allowsHitTesting(page == .music)
                        .accessibilityHidden(page != .music)
                    switch page {
                    case .listen:
                        ListeningView(session: session) { showPlayer() }
                    case .pins:
                        PinsView(session: session, open: open)
                    case .music:
                        if session.isLoading {
                            VStack { ProgressView().progressViewStyle(.linear); Spacer() }
                                .allowsHitTesting(false)
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                if page != .listen && !session.playback.title.isEmpty && session.onMusicSite {
                    Divider()
                    CompactPlayer(session: session) { page = .listen }
                }
            }
            .navigationTitle(page.rawValue)
            .toolbar {
                if page == .music {
                    ToolbarItemGroup(placement: .navigation) {
                        Button("Back", systemImage: "chevron.left") { session.webView.goBack() }
                            .disabled(!session.canGoBack)
                        Button("Forward", systemImage: "chevron.right") { session.webView.goForward() }
                            .disabled(!session.canGoForward)
                    }
                    ToolbarItem {
                        Button("Reload", systemImage: "arrow.clockwise") { session.webView.reload() }
                            .keyboardShortcut("r")
                    }
                }
                ToolbarItem {
                    Button("Search", systemImage: "magnifyingglass") { searching = true }
                        .keyboardShortcut("f")
                }
            }
        }
        .task { await session.monitor() }
        .disabled(resetting)
        .confirmationDialog("Clear Lunely’s website data?", isPresented: $confirmingClear) {
            Button("Clear Website Data", role: .destructive) {
                resetting = true
                query = ""
                page = .listen
                Task {
                    await session.clearSession()
                    resetting = false
                }
            }
        } message: {
            Text("This stops playback and removes the local web session. Your pinned tracks stay on this Mac.")
        }
    }

    private var sidebar: some View {
        VStack(spacing: 0) {
            TextField("Search music", text: $query)
                .textFieldStyle(.roundedBorder)
                .focused($searching)
                .onSubmit {
                    let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !term.isEmpty { open(MusicSite.search(term)) }
                }
                .padding(12)
            List {
                Section("Lunely") {
                    row(.listen, "waveform") { page = .listen }
                    row(.pins, "pin") { page = .pins }
                }
                Section("Browse") {
                    row(.music, "play.circle") { showPlayer() }
                    Button("Home", systemImage: "house") { open(MusicSite.home) }
                    Button("Explore", systemImage: "safari") { open(MusicSite.explore) }
                    Button("Library", systemImage: "square.stack") { open(MusicSite.library) }
                }
            }
            .listStyle(.sidebar)
            .buttonStyle(.plain)
            Divider()
            HStack {
                Image(systemName: "moon.stars.fill").foregroundStyle(.indigo)
                Text("Lunely").font(.headline)
                Spacer()
                Menu("Privacy", systemImage: "ellipsis.circle") {
                    Button("Clear Website Data…", role: .destructive) { confirmingClear = true }
                }.menuStyle(.borderlessButton).labelStyle(.iconOnly).fixedSize()
            }.padding()
        }
    }

    private func row(_ destination: Page, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(destination.rawValue, systemImage: icon)
                .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        }
        .listRowBackground(RoundedRectangle(cornerRadius: 7)
            .fill(page == destination ? Color.indigo.opacity(0.16) : .clear))
    }

    private func showPlayer() {
        if session.hasOpenedSite { page = .music } else { open(MusicSite.home) }
    }

    private func open(_ url: URL) {
        searching = false
        page = .music
        session.open(url)
    }
}

private struct MusicPage: NSViewRepresentable {
    let webView: WKWebView
    func makeNSView(context: Context) -> WKWebView { webView }
    func updateNSView(_ view: WKWebView, context: Context) {}
}

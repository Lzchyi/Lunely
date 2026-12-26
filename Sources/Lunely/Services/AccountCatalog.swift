import WebKit
import Observation

enum LibrarySection: String, CaseIterable, Sendable {
    case playlists = "Playlists", liked = "Liked Music", songs = "Songs", albums = "Albums", artists = "Artists"

    var symbol: String {
        switch self {
        case .playlists: "music.note.list"
        case .liked: "heart"
        case .songs: "music.note"
        case .albums: "square.stack"
        case .artists: "music.mic"
        }
    }

    var url: URL {
        if self == .liked {
            return MusicSite.home.appendingPathComponent("playlist")
                .appending(queryItems: [.init(name: "list", value: "LM")])
        }
        return MusicSite.home.appendingPathComponent("library/\(rawValue.lowercased())")
    }
}

extension CatalogRequest {
    var accountURL: URL? {
        switch self {
        case .home: return MusicSite.home
        case .library(let section): return section.url
        case .collection(let item) where item.kind == .playlist:
            guard item.key.range(of: #"^VL[A-Za-z0-9_-]{1,200}\z"#, options: .regularExpression) != nil else { return nil }
            return MusicSite.home.appendingPathComponent("playlist").appending(queryItems: [
                .init(name: "list", value: String(item.key.dropFirst(2)))
            ])
        default: return nil
        }
    }
}

// A read-only Music page loads its own authenticated content. Keep session
// handling and pagination inside WebKit. Never transfer headers or page state.
@MainActor @Observable
final class AccountCatalog: NSObject, WKNavigationDelegate, WKUIDelegate {
    private(set) var view: WKWebView?
    private var target: URL?
    private var failed = false

    static func matches(_ url: URL?, target: URL) -> Bool {
        guard let url, MusicSite.isPlayer(url), url.path == target.path,
              url.path == "/" || url.path == "/playlist" || LibrarySection.allCases.contains(where: { $0.url.path == url.path })
        else { return false }
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        if target.path == "/playlist" {
            let lists = query.filter { $0.name == "list" }
            guard let expected = URLComponents(url: target, resolvingAgainstBaseURL: false)?.queryItems?.first?.value,
                  lists.count == 1, lists.first?.value == expected else { return false }
        }
        return !query.contains { ["v", "autoplay", "start_radio"].contains($0.name) }
    }

    func stop() {
        view?.navigationDelegate = nil
        view?.uiDelegate = nil
        view?.stopLoading()
        view = nil
        target = nil
    }

    private func open(_ url: URL) -> WKWebView {
        stop()
        failed = false
        let web = MusicSession.makeView(player: false)
        web.frame = NSRect(x: 0, y: 0, width: 1160, height: 480)
        web.navigationDelegate = self
        web.uiDelegate = self
        view = web
        target = url
        web.load(URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData))
        return web
    }

    func load(_ request: CatalogRequest, after count: Int = 0) async throws -> CatalogPage {
        guard let url = request.accountURL else { throw CatalogError.unavailable }
        let web = count > 0 && target == url && !failed ? (view ?? open(url)) : open(url)
        // Load one additional batch on short landing pages when available.
        let preview = count == 0 && (request == .home || request == .library(.playlists))
        var firstBatch: Int?
        var previous = -1
        var stable = 0
        for _ in 0..<70 {
            try await Task.sleep(for: .milliseconds(300))
            guard view === web else { throw CancellationError() }
            guard !failed else { throw CatalogError.sync }
            guard Self.matches(web.url, target: url) else { continue }
            // If a shelf arrived before its scrolling listener, move away
            // from the bottom once so the next scroll can trigger loading.
            let scrolling = (count > 0 && previous <= count) || (firstBatch != nil && firstBatch == previous)
            let raw = try? await web.callAsyncJavaScript(
                Self.snapshot, arguments: ["path": url.path,
                    "scroll": scrolling, "backUp": stable == 4 || stable == 12],
                in: nil, contentWorld: .page
            )
            try Task.checkCancellation()
            guard view === web else { throw CancellationError() }
            guard let fields = raw as? [String: Any] else { continue }
            if fields["signedOut"] as? Bool == true { throw CatalogError.signedOut }
            if fields["empty"] as? Bool == true {
                stop()
                return CatalogPage(editablePlaylist: fields["editable"] as? Bool == true)
            }
            guard let content = fields["content"] as? String,
                  var page = try? CatalogParser.parse(Data(content.utf8), for: request) else { continue }
            page.editablePlaylist = fields["editable"] as? Bool == true
            let size = page.shelves.reduce(0) { $0 + $1.items.count }
            stable = size == previous ? stable + 1 : 0
            previous = size
            guard stable >= 1 else { continue }
            let more = fields["more"] as? Bool == true
            if preview && more {
                if firstBatch == nil { firstBatch = size }
                if firstBatch == size && stable < 7 { continue }
            }
            if count > 0 && size <= count {
                if stable >= 20 { break }
                if more || stable < 8 { continue }
                if size < count { throw CatalogError.sync }
            }
            page.continuation = more && size > count ? String(size) : nil
            if page.continuation == nil { stop() }
            return page
        }
        stop()
        throw CatalogError.sync
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard webView === view, let frame = action.targetFrame else { return .cancel }
        guard frame.isMainFrame else { return .allow }
        guard let target, Self.matches(action.request.url, target: target), action.request.httpMethod == "GET" else {
            failed = true
            return .cancel
        }
        return .allow
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        if webView === view { failed = true }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        if webView === view { failed = true }
    }

    func webView(_ webView: WKWebView, decideMediaCapturePermissionsFor origin: WKSecurityOrigin,
                 initiatedBy frame: WKFrameInfo, type: WKMediaCaptureType) async -> WKPermissionDecision { .deny }

    // Only project shelf display fields into the existing native parser.
    // No account menus, tracking parameters, continuation values or raw responses.
    static let snapshot = """
    if (location.origin !== 'https://music.youtube.com' || location.pathname !== path) return null;
    const active = window.ytcfg?.get?.('LOGGED_IN');
    if (active === false) return {signedOut: true};
    if (active !== true) return null;
    const kinds = {
        'ytmusic-carousel-shelf-renderer': 'musicCarouselShelfRenderer',
        'ytmusic-shelf-renderer': 'musicShelfRenderer',
        'ytmusic-playlist-shelf-renderer': 'musicPlaylistShelfRenderer',
        'ytmusic-grid-renderer': 'gridRenderer'
    };
    const contents = [];
    let more = false, last;
    for (const node of document.querySelectorAll(Object.keys(kinds).join(','))) {
        if (node.closest('ytmusic-player-page, ytmusic-guide-renderer, ytmusic-popup-container')) continue;
        const kind = kinds[node.localName];
        if (path === '/playlist' && kind !== 'musicPlaylistShelfRenderer') continue;
        if (path.startsWith('/library/') && kind === 'musicCarouselShelfRenderer') continue;
        const data = node.data;
        if (!data || !(data.contents || data.items)) continue;
        contents.push({[kind]: data});
        if (node.clientHeight) last = node;
        if (data.continuations?.length || (data.contents || data.items)?.some(row => row.continuationItemRenderer)) more = true;
    }
    // The PL prefix is shared by owned and followed playlists.
    let editable = false;
    if (path === '/playlist') {
        const header = document.querySelector('ytmusic-responsive-header-renderer, ytmusic-detail-header-renderer')?.data;
        function allowsEditing(value, depth = 0) {
            if (!value || typeof value !== 'object' || depth > 10) return false;
            if (value.editPlaylistEndpoint || value.playlistEditorEndpoint || value.musicPlaylistEditEndpoint ||
                value.playlistEditEndpoint?.actions?.some(a => a.action === 'ACTION_REMOVE_VIDEO') ||
                value.iconType === 'EDIT' || value.iconType === 'REMOVE_FROM_PLAYLIST') return true;
            return Object.values(value).some(v => allowsEditing(v,depth+1));
        }
        editable = allowsEditing(header) || contents.some(row => row.musicPlaylistShelfRenderer?.contents?.some(
            item => allowsEditing(item.musicResponsiveListItemRenderer?.menu)));
    }
    if (!contents.length && document.querySelector('ytmusic-message-renderer, ytmusic-background-promo-renderer')) {
        return {empty:true,editable};
    }
    if (!contents.length) return null;
    if (document.querySelector('ytmusic-section-list-renderer')?.data?.continuations?.length) more = true;
    if (scroll && last) {
        // Music scrolls nested panels, not necessarily the document.
        for (let n = last; n; n = n.parentElement) {
            if (n.clientHeight && n.scrollHeight > n.clientHeight + 2)
                n.scrollTop = backUp ? 0 : n.scrollHeight;
        }
        if (!backUp) last.scrollIntoView({block: 'end'});
    }
    const fields = [
        'contents','sectionListRenderer',...Object.values(kinds),'items','header','gridHeaderRenderer',
        'musicCarouselShelfBasicHeaderRenderer','musicTwoRowItemRenderer','musicResponsiveListItemRenderer',
        'title','subtitle','flexColumns','musicResponsiveListItemFlexColumnRenderer','fixedColumns',
        'musicResponsiveListItemFixedColumnRenderer','text','runs','simpleText','playlistItemData','playlistSetVideoId','videoId',
        'navigationEndpoint','watchEndpoint','browseEndpoint','browseId','browseEndpointContextSupportedConfigs',
        'browseEndpointContextMusicConfig','pageType','thumbnail','thumbnailRenderer','musicThumbnailRenderer',
        'thumbnails','url','width','height','setVideoId'
    ];
    return {more, editable, content: JSON.stringify({contents:{sectionListRenderer:{contents}}},fields)};
    """
}

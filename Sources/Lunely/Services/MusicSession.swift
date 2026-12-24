import Observation
import WebKit

@MainActor @Observable
final class MusicSession: NSObject, WKNavigationDelegate, WKUIDelegate {
    private(set) var webView: WKWebView
    private(set) var playback = Playback()
    private(set) var isLoading = false
    private(set) var onMusicSite = false
    private(set) var hasOpenedSite = false
    private(set) var canGoBack = false
    private(set) var canGoForward = false
    private(set) var pins: [Pin] = []
    var failure: String?
    private let pinsKey = "pinnedTracks"
    private var revision = 0

    private static func makeWebView() -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        return WKWebView(frame: .zero, configuration: configuration)
    }

    private func attachDelegates() {
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
    }

    override init() {
        webView = Self.makeWebView()
        super.init()
        attachDelegates()
        if let data = UserDefaults.standard.data(forKey: pinsKey),
           let saved = try? JSONDecoder().decode([Pin].self, from: data) {
            pins = saved.filter { MusicSite.trackID($0.url) == $0.id }
        }
    }

    func togglePin(_ track: Pin) {
        if pins.contains(where: { $0.id == track.id }) {
            pins.removeAll { $0.id == track.id }
        } else {
            pins.insert(track, at: 0)
        }
        UserDefaults.standard.set(try? JSONEncoder().encode(pins), forKey: pinsKey)
    }

    func open(_ url: URL) {
        guard MusicSite.isPlayer(url) else { return }
        hasOpenedSite = true
        failure = nil
        webView.load(URLRequest(url: url))
    }

    func clearSession() async {
        revision += 1
        // A new view also drops the old page cache and back/forward history.
        let store = webView.configuration.websiteDataStore
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        webView.stopLoading()
        webView.loadHTMLString("", baseURL: nil)
        webView = Self.makeWebView()
        attachDelegates()
        canGoBack = false
        canGoForward = false
        isLoading = false
        playback = Playback()
        onMusicSite = false
        hasOpenedSite = false
        failure = nil
        await store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
    }

    func perform(_ command: PlayerCommand, _ value: Double = 0) {
        Task { await update(command, value) }
    }

    func monitor() async {
        while !Task.isCancelled {
            if hasOpenedSite {
                canGoBack = webView.canGoBack
                canGoForward = webView.canGoForward
                await update(.snapshot, 0)
            }
            do { try await Task.sleep(for: .milliseconds(850)) } catch { return }
        }
    }

    private func update(_ command: PlayerCommand, _ value: Double) async {
        guard onMusicSite, MusicSite.isPlayer(webView.url), value.isFinite else { return }
        revision += 1
        let current = revision
        do {
            let result = try await webView.callAsyncJavaScript(
                PlayerBridge.function, arguments: ["command": command.rawValue, "value": value],
                in: nil, contentWorld: .defaultClient
            )
            guard current == revision, MusicSite.isPlayer(webView.url) else { return }
            guard let fields = result as? [String: Any] else {
                playback = Playback()
                return
            }
            let data = try JSONSerialization.data(withJSONObject: fields)
            let next = try JSONDecoder().decode(Playback.self, from: data)
            if playback != next { playback = next }
        } catch {
            if current == revision && command != .snapshot {
                failure = "Use the controls in YouTube Music to resume playback."
            }
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard action.targetFrame?.isMainFrame != false else { return .allow }
        guard let url = action.request.url else { return .cancel }
        if url.absoluteString == "about:blank" { return .allow }
        guard MusicSite.allowsNavigation(url) else {
            if action.navigationType == .linkActivated {
                failure = "This link leads outside YouTube Music and was blocked."
            }
            return .cancel
        }
        if action.targetFrame == nil {
            if action.navigationType == .linkActivated { webView.load(action.request) }
            return .cancel
        }
        return .allow
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        revision += 1
        isLoading = true
        onMusicSite = false
        failure = nil
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        isLoading = false
        onMusicSite = MusicSite.isPlayer(webView.url)
        if !onMusicSite { playback = Playback() }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        navigationFailed(error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        navigationFailed(error)
    }

    private func navigationFailed(_ error: Error) {
        guard (error as NSError).code != NSURLErrorCancelled else { return }
        isLoading = false
        onMusicSite = MusicSite.isPlayer(webView.url)
        failure = "Couldn’t load YouTube Music. Check your connection and try again."
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        playback = Playback()
        onMusicSite = false
        isLoading = false
        failure = "The player stopped. Reload YouTube Music to continue."
    }

    func webView(_ webView: WKWebView, decideMediaCapturePermissionsFor origin: WKSecurityOrigin,
                 initiatedBy frame: WKFrameInfo, type: WKMediaCaptureType) async -> WKPermissionDecision {
        .deny
    }
}

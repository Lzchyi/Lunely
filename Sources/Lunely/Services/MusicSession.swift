import Observation
import WebKit

enum AccountStep: String, Identifiable {
    case login, consent
    var id: Self { self }
    var url: URL { self == .login ? MusicSite.accountChooser : MusicSite.home }
}

// One invisible playback surface. No search, browse or library navigation.
@MainActor @Observable
final class MusicSession: NSObject, WKNavigationDelegate, WKUIDelegate {
    let library = LocalLibrary()
    let catalog = CatalogClient()
    let account = PlaybackAccount()
    private(set) var player: WKWebView
    private(set) var playback = Playback()
    private(set) var queue = PlayQueue()
    private(set) var isLoading = false
    private(set) var volume = 1.0
    var accountStep: AccountStep?
    var failure: String?
    var nowPlayingRequest = 0
    var renamedPlaylists: [String: String] = [:]
    var editor: EditorTarget?
    let pages = CatalogCache()
    var libraryRevision = 0 {
        didSet { pages.invalidateAccountPages() }
    }
    @ObservationIgnored private var commands = PlaybackOrder()
    @ObservationIgnored private var navigation = NavigationOrder<WKNavigation>()
    var showQueue = false {
        didSet { if showQueue { showLyrics = false } }
    }
    var showLyrics = false {
        didSet { if showLyrics { showQueue = false } }
    }
    private var revision = 0
    private var ready = false
    private var waitingForAccount = false
    private var retriedAfterAccount = false
    @ObservationIgnored private var timeout: Task<Void, Never>?

    static func makeView(player: Bool) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        let major = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
        configuration.applicationNameForUserAgent = "Version/\(major >= 26 ? major : 18).0 Safari/605.1.15"
        configuration.mediaTypesRequiringUserActionForPlayback = player ? [] : .all
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.allowsBackForwardNavigationGestures = false
        return view
    }

    override init() {
        player = Self.makeView(player: true)
        super.init()
        attachPlayer()
        account.onInvalidate = { [weak self] previous in self?.discardSessionState(previous) }
        if UserDefaults.standard.bool(forKey: "checkPlaybackAccount") {
            account.verify()
        }
    }

    private func attachPlayer() {
        player.navigationDelegate = self
        player.uiDelegate = self
    }

    func play(_ songs: [CatalogItem], from item: CatalogItem? = nil) {
        guard songs.contains(where: { $0.pin != nil }) else { return }
        queue.replace(with: songs, startingAt: item)
        loadCurrent()
    }

    func select(_ position: Int) {
        guard queue.songs.indices.contains(position) else { return }
        queue.select(position)
        loadCurrent()
    }

    func enqueue(_ song: CatalogItem, next: Bool) {
        queue.enqueue(song, next: next)
    }

    func removeUpcoming(_ position: Int) { queue.removeUpcoming(position) }
    func clearUpcoming() { queue.clearUpcoming() }

    func loadCurrent(afterAccount: Bool = false) {
        guard let url = queue.current?.pin?.url else { return }
        navigation.current = nil
        commands.invalidate()
        revision += 1
        let ticket = revision
        waitingForAccount = false
        retriedAfterAccount = afterAccount
        ready = false
        player.pauseAllMediaPlayback(completionHandler: nil)
        playback = Playback()
        failure = nil
        isLoading = true
        timeout?.cancel()
        timeout = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(22)) } catch { return }
            guard let self, self.revision == ticket, self.isLoading else { return }
            self.resetPlayer()
            self.failure = "The player didn’t start. Retry or check your YouTube Music account."
        }
        navigation.current = player.load(URLRequest(url: url))
        if navigation.current == nil { stopWithError() }
    }

    private func discardSessionState(_ previous: AccountStatus) {
        pages.removeAll()
        editor = nil
        renamedPlaylists.removeAll()
        // The single pending guest request may be retried after consent.
        guard !waitingForAccount || previous == .signedIn || account.status == .unavailable else { return }
        resetPlayer()
        playback = Playback()
        queue = PlayQueue()
        failure = nil
    }

    func accountOpened() {
        account.beginSwitch()
    }

    func checkAccount() {
        UserDefaults.standard.set(true, forKey: "checkPlaybackAccount")
        account.verify()
    }

    func accountFinished() {
        account.completeSwitch()
        accountStep = nil
        if waitingForAccount, queue.current != nil {
            loadCurrent(afterAccount: true)
        }
    }

    func accountDismissed() {
        guard account.needsRecheckOnDismiss() else { return }
        waitingForAccount = false
        // The chooser may have changed WebKit's account before cancellation.
        checkAccount()
    }

    // Release the previous document as well as pausing it. YouTube's page
    // can otherwise start another track after the native queue has ended.
    private func resetPlayer() {
        navigation.current = nil
        commands.invalidate()
        revision += 1
        timeout?.cancel()
        ready = false
        isLoading = false
        waitingForAccount = false
        playback.playing = false
        player.navigationDelegate = nil
        player.uiDelegate = nil
        player.pauseAllMediaPlayback(completionHandler: nil)
        player.stopLoading()
        player.loadHTMLString("", baseURL: nil)
        player = Self.makeView(player: true)
        attachPlayer()
    }

    func clearSession() async {
        let store = player.configuration.websiteDataStore
        account.completeSwitch()
        waitingForAccount = false
        UserDefaults.standard.removeObject(forKey: "checkPlaybackAccount")
        account.cleared()
        accountStep = nil
        await store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
    }

    func perform(_ command: PlayerCommand, _ value: Double = 0) {
        guard value.isFinite else { return }
        switch command {
        case .previous:
            if ready && (playback.elapsed > 4 || queue.index == 0) { perform(.seek, 0) }
            else if queue.index == 0 { loadCurrent() }
            else { select(queue.index - 1) }
            return
        case .next: select(queue.index + 1); return
        case .volume: volume = max(0, min(value, 1))
        case .toggle where !ready && !isLoading: loadCurrent(); return
        default: break
        }
        guard ready else { return }
        if command == .seek { playback.elapsed = max(0, min(playback.duration, value)) }
        commands.enqueue(command, value: value)
        startNextCommand()
    }

    private func startNextCommand() {
        guard let request = commands.begin() else { return }
        Task {
            await update(request)
            commands.finish(request)
            startNextCommand()
        }
    }

    func monitor() async {
        while !Task.isCancelled {
            if ready { perform(.snapshot) }
            do { try await Task.sleep(for: .milliseconds(650)) } catch { return }
        }
    }

    private func update(_ request: PlaybackOrder.Request) async {
        guard ready, commands.isActive(request), let track = queue.current,
              MusicSite.isPlayer(player.url) else { return }
        let command = request.command
        let value = request.value
        do {
            let raw = try await player.callAsyncJavaScript(
                PlayerBridge.function,
                arguments: ["command": command.rawValue, "value": value, "outputVolume": volume,
                            "expectedID": track.key],
                in: nil, contentWorld: .defaultClient
            )
            guard commands.accepts(request), ready, let fields = raw as? [String: Any] else { return }
            if (fields["finished"] as? Bool) == true {
                if queue.hasNext { select(queue.index + 1) }
                else { resetPlayer(); playback.elapsed = playback.duration }
                return
            }
            let data = try JSONSerialization.data(withJSONObject: fields)
            let next = try JSONDecoder().decode(Playback.self, from: data)
            if next.duration > 0 || next.playing {
                isLoading = false
                timeout?.cancel()
                if next.playing { failure = nil }
            }
            if playback != next { playback = next }
        } catch {
            if commands.accepts(request) && command != .snapshot {
                failure = "Playback couldn’t resume. Try loading this track again."
            }
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard webView === player else { return .cancel }
        if action.targetFrame?.isMainFrame == false { return .allow }
        guard let url = action.request.url, action.targetFrame != nil else { return .cancel }
        if let id = MusicSite.trackID(url), id == queue.current?.key { return .allow }
        if MusicSite.allowsNavigation(url), !MusicSite.isPlayer(url) {
            navigation.current = nil
            commands.invalidate()
            let consent = url.host?.hasPrefix("consent.") == true
            isLoading = false
            ready = false
            timeout?.cancel()
            failure = consent ? "YouTube needs your consent before playback." : "Sign in to continue playback."
            waitingForAccount = true
            if !retriedAfterAccount { accountStep = consent ? .consent : .login }
        }
        return .cancel
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard webView === player, MusicSite.trackID(webView.url) == queue.current?.key,
              queue.current != nil, self.navigation.complete(navigation) else { return }
        ready = true
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        guard webView === player, self.navigation.complete(navigation) else { return }
        navigationFailed(error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        guard webView === player, self.navigation.complete(navigation) else { return }
        navigationFailed(error)
    }

    private func navigationFailed(_ error: Error) {
        guard !waitingForAccount, (error as NSError).code != NSURLErrorCancelled else { return }
        stopWithError()
    }

    private func stopWithError() {
        commands.invalidate()
        navigation.current = nil
        timeout?.cancel()
        ready = false
        isLoading = false
        playback.playing = false
        failure = "The player stopped. Check your connection and retry."
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { if webView === player { stopWithError() } }

    func webView(_ webView: WKWebView, decideMediaCapturePermissionsFor origin: WKSecurityOrigin,
                 initiatedBy frame: WKFrameInfo, type: WKMediaCaptureType) async -> WKPermissionDecision { .deny }
}

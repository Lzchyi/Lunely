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
    private var player: WKWebView
    private let playbackHost = PlaybackHost()
    private(set) var playback = Playback() {
        didSet {
            playbackDate = Date()
            updateMediaControls()
        }
    }
    private(set) var playbackDate = Date()
    private(set) var queue = PlayQueue() {
        didSet {
            queueDirty = true
            if oldValue.entries.last?.id != queue.entries.last?.id { preparation.cancel() }
            if oldValue.current != queue.current {
                lyrics.setTrack(queue.current, owner: queueOwner)
                artwork.update(queue.current?.image) { [weak self] in self?.updateMediaControls() }
            }
            updateMediaControls()
        }
    }
    let lyrics = LyricSession()
    let sleep = SleepTimer()
    private let preparation = RadioPreparation()
    var restoreEnabled = UserDefaults.standard.bool(forKey: QueueMemory.preference) {
        didSet {
            UserDefaults.standard.set(restoreEnabled, forKey: QueueMemory.preference)
            if !restoreEnabled { recoverEnabled = false }
            configureRecovery()
        }
    }
    var recoverEnabled = UserDefaults.standard.bool(forKey: QueueMemory.recovery) {
        didSet {
            UserDefaults.standard.set(recoverEnabled, forKey: QueueMemory.recovery)
            configureRecovery()
        }
    }
    @ObservationIgnored private var checkpoint: Task<Void, Never>?
    @ObservationIgnored private var queueDirty = true
    @ObservationIgnored private var savedTime = -1.0
    let artwork = PlayerArtwork()
    private let controls = MediaControls()
    var autoplay = UserDefaults.standard.bool(forKey: "autoplayRadio") {
        didSet {
            UserDefaults.standard.set(autoplay, forKey: "autoplayRadio")
            if !autoplay { cancelRadio() }
            updateMediaControls()
        }
    }
    var canSkip: Bool { queue.nextIndex(automatic: false) != nil ||
        (autoplay && queue.current != nil && queue.repeatMode == .off && radioTask == nil) }
    private var radioTask: Task<Void, Never>? {
        didSet { updateMediaControls() }
    }
    var radioUnavailable = false
    private(set) var isLoading = false
    private(set) var volume = 1.0
    var accountStep: AccountStep?
    var failure: String?
    var nowPlayingRequest = 0
    var lyricsViewerRequest: LyricsViewerMode?
    var renamedPlaylists: [String: String] = [:]
    var editor: EditorTarget?
    let pages = CatalogCache()
    var libraryRevision = 0 {
        didSet { pages.invalidateAccountPages() }
    }
    @ObservationIgnored private var commands = PlaybackOrder()
    @ObservationIgnored private var navigation = NavigationOrder<WKNavigation>()
    var showQueue = false
    var showLyrics = false
    private var revision = 0
    private var ready = false {
        didSet {
            monitor?.cancel()
            monitor = nil
            guard ready else { return }
            // Auto-advance is independent of the lifetime of the visible window.
            monitor = Task { [weak self] in
                while !Task.isCancelled, let self {
                    self.perform(.snapshot)
                    do { try await Task.sleep(for: .milliseconds(650)) } catch { return }
                }
            }
        }
    }
    @ObservationIgnored private var monitor: Task<Void, Never>?
    @ObservationIgnored private var resumeAt = 0.0
    @ObservationIgnored private var lastContent = Playback() {
        didSet { lyrics.duration = lastContent.duration }
    }
    private let memory = QueueMemory(defaults: .standard)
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
        if player { configuration.preferences.inactiveSchedulingPolicy = .throttle }
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.allowsBackForwardNavigationGestures = false
        return view
    }

    override init() {
        player = Self.makeView(player: true)
        super.init()
        attachPlayer()
        account.onInvalidate = { [weak self] previous in self?.discardSessionState(previous) }
        let saved = memory.take()
        configureRecovery()
        if UserDefaults.standard.bool(forKey: "checkPlaybackAccount") {
            account.verify { [weak self] in self?.restoreQueue(saved) }
        } else {
            restoreQueue(saved)
        }
    }

    private var queueOwner: QueueMemory.Owner? {
        guard accountStep == nil else { return nil }
        return QueueMemory.Owner(status: account.status, name: account.displayName, photo: account.photo)
    }

    private func configureRecovery() {
        checkpoint?.cancel()
        checkpoint = nil
        memory.clear()
        guard recoverEnabled && restoreEnabled else { return }
        queueDirty = true
        checkpoint = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(15)) } catch { return }
                self?.saveChanges()
            }
        }
    }

    private func saveChanges() {
        guard queueDirty || savedTime != lastContent.elapsed else { return }
        memory.checkpoint(queue, playback: lastContent, owner: queueOwner)
        savedTime = lastContent.elapsed
        queueDirty = false
    }

    func sleepAfter(minutes: Int) {
        sleep.schedule(seconds: Double(minutes) * 60) { [weak self] in self?.pauseForSleep() }
    }

    private func pauseForSleep() {
        if isLoading {
            resetPlayer()
        } else if ready {
            perform(.pause)
        }
    }

    func saveQueueOnQuit() {
        checkpoint?.cancel()
        controls.clear()
        memory.save(queue, playback: lastContent, owner: queueOwner)
    }

    private func restoreQueue(_ snapshot: QueueMemory.Snapshot?) {
        guard let snapshot, queue.current == nil, UserDefaults.standard.bool(forKey: QueueMemory.preference),
              let saved = snapshot.restore(for: queueOwner) else { return }
        queue = saved.queue
        playback = saved.playback
        lastContent = saved.playback
        resumeAt = playback.elapsed
    }

    private func attachPlayer() {
        playbackHost.mount(player)
        player.navigationDelegate = self
        player.uiDelegate = self
    }

    func play(_ songs: [CatalogItem], from item: CatalogItem? = nil, shuffle: Bool = false) {
        guard songs.contains(where: { $0.pin != nil }) else { return }
        preparation.cancel()
        sleep.cancelAtEnd()
        queue.replace(with: songs, startingAt: item, shuffle: shuffle)
        resumeAt = 0
        loadCurrent()
    }

    func select(_ position: Int) {
        guard queue.entries.indices.contains(position) else { return }
        sleep.cancelAtEnd()
        queue.select(position)
        resumeAt = 0
        loadCurrent()
    }

    func enqueue(_ song: CatalogItem, next: Bool) {
        cancelRadio()
        queue.enqueue(song, next: next)
    }

    func removeUpcoming(_ position: Int) { queue.removeUpcoming(position) }
    func clearUpcoming() { cancelRadio(); queue.clearUpcoming() }
    func toggleShuffle() { queue.toggleShuffle() }
    func cycleRepeat() { cancelRadio(); queue.repeatMode = queue.repeatMode.next }
    func moveUpcoming(from offsets: IndexSet, to destination: Int) {
        queue.moveUpcoming(from: offsets, to: destination)
    }

    private func updateMediaControls() {
        controls.update(song: queue.current, playback: playback, canSkip: canSkip, image: artwork.image) { [weak self] command, value in
            self?.perform(command, value)
        }
    }

    private func cancelRadio() {
        preparation.cancel()
        radioUnavailable = false
        guard let radioTask else { return }
        radioTask.cancel()
        self.radioTask = nil
        isLoading = false
    }

    private func advance(automatic: Bool) {
        if automatic && sleep.endOfSong {
            sleep.cancel()
            resetPlayer()
            lastContent = Playback()
            playback = Playback()
            resumeAt = 0
            if queue.hasNext { queue.select(queue.index + 1) }
            return
        }
        if let index = queue.nextIndex(automatic: automatic) { select(index); return }
        guard let seed = queue.current?.key, radioTask == nil else { return }
        let requestRadio = autoplay && queue.repeatMode == .off
        guard automatic || requestRadio else { return }
        let prepared = requestRadio ? preparation.take(for: seed) : nil
        // Next and natural completion must both retire the old document.
        // Otherwise an end event can race a pending request for similar songs.
        resetPlayer()
        playback.elapsed = playback.duration
        lastContent = Playback()
        resumeAt = 0
        guard requestRadio else { return }
        failure = nil
        let ticket = revision
        isLoading = true
        radioTask = Task { [weak self, catalog] in
            let items = try? await withTaskCancellationHandler {
                if let available = await prepared?.value, !available.isEmpty { return available }
                try Task.checkCancellation()
                return try await catalog.radio(seed: seed)
            } onCancel: {
                prepared?.cancel()
            }
            guard let self, !Task.isCancelled, self.revision == ticket,
                  self.queue.current?.key == seed, self.autoplay else { return }
            self.radioTask = nil
            self.isLoading = false
            if let items, self.queue.appendRadio(items) {
                self.select(self.queue.index + 1)
            } else {
                self.radioUnavailable = true
            }
        }
    }

    func loadCurrent(afterAccount: Bool = false) {
        guard let url = queue.current?.pin?.url else { return }
        if radioTask != nil { cancelRadio() }
        radioUnavailable = false
        navigation.current = nil
        commands.invalidate()
        revision += 1
        let ticket = revision
        waitingForAccount = false
        retriedAfterAccount = afterAccount
        ready = false
        player.pauseAllMediaPlayback(completionHandler: nil)
        if resumeAt == 0 { lastContent = Playback() }
        playback = lastContent
        playback.playing = false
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
        sleep.cancel()
        memory.clear()
        preparation.cancel()
        pages.removeAll()
        editor = nil
        renamedPlaylists.removeAll()
        // The single pending guest request may be retried after consent.
        guard !waitingForAccount || previous == .signedIn || account.status == .unavailable else { return }
        resetPlayer()
        playback = Playback()
        lastContent = Playback()
        resumeAt = 0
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
            // A guest track can survive a sign-in prompt. Re-scope corrections
            // to the verified profile before retrying that same track.
            lyrics.setTrack(queue.current, owner: queueOwner)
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
        cancelRadio()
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
            resumeAt = 0
            if ready && (playback.elapsed > 4 || queue.index == 0) { perform(.seek, 0) }
            else if queue.index == 0 { loadCurrent() }
            else { select(queue.index - 1) }
            return
        case .next: advance(automatic: false); return
        case .volume: volume = max(0, min(value, 1))
        case .pause where isLoading:
            // A pending play() can outlive a pause queued behind it.
            resetPlayer()
            return
        case .toggle, .play:
            guard !isLoading else { return }
            if !ready { loadCurrent(); return }
        case .seek:
            let seconds = max(0, min(playback.duration, value))
            if !ready && !isLoading {
                resumeAt = seconds
                playback.elapsed = seconds
                lastContent = playback
                return
            }
            guard ready else { return }
            resumeAt = 0
            playback.elapsed = seconds
        default: break
        }
        guard ready else { return }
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

    private func update(_ request: PlaybackOrder.Request) async {
        guard ready, commands.isActive(request), let track = queue.current,
              MusicSite.isPlayer(player.url) else { return }
        let command = request.command
        let value = request.value
        do {
            let raw = try await player.callAsyncJavaScript(
                PlayerBridge.function,
                arguments: ["command": command.rawValue, "value": value, "outputVolume": volume,
                            "expectedID": track.key, "resumeAt": resumeAt,
                            "startRequested": isLoading && command == .snapshot],
                in: nil, contentWorld: .defaultClient
            )
            guard commands.accepts(request), ready, let fields = raw as? [String: Any] else { return }
            if fields["startFailed"] as? Bool == true {
                resetPlayer()
                failure = "Playback couldn’t start. Retry or check your YouTube Music account."
                return
            }
            if (fields["finished"] as? Bool) == true {
                advance(automatic: true)
                return
            }
            if fields["resumed"] as? Bool == true { resumeAt = 0 }
            let data = try JSONSerialization.data(withJSONObject: fields)
            let next = try JSONDecoder().decode(Playback.self, from: data)
            // Metadata can arrive while the player is still paused. Only a
            // confirmed start consumes the selection's playback intent.
            if next.playing {
                isLoading = false
                timeout?.cancel()
                failure = nil
            }
            if fields["advertising"] as? Bool != true, resumeAt == 0, next.duration > 0 {
                lastContent = next
                if autoplay && !sleep.endOfSong {
                    preparation.prepare(queue: queue, playback: next) { [catalog] in try await catalog.radio(seed: $0) }
                }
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

import Observation
import WebKit

enum AccountStatus: String {
    case unchecked = "Account"
    case checking = "Checking Account…"
    case signedIn = "Signed In"
    case signedOut = "Signed Out"
    case consentRequired = "Consent Required"
    case unavailable = "Couldn’t Verify"

    static func result(_ value: String?) -> Self {
        switch value {
        case "in": .signedIn
        case "out": .signedOut
        default: .unavailable
        }
    }
}

// Treat a verification attempt as a fresh scope, even if two profiles
// happen to have the same name or picture.
struct AccountScope {
    private(set) var generation = UUID()
    private(set) var status: AccountStatus = .unchecked
    private(set) var choosing = false

    mutating func openChooser() { choosing = true }
    mutating func completeChooser() { choosing = false }

    mutating func needsRecheckOnDismiss() -> Bool {
        defer { choosing = false }
        return choosing
    }

    mutating func transition(to next: AccountStatus) -> Bool {
        let invalidate = next != .signedIn || status != .checking
        if invalidate { generation = UUID() }
        status = next
        return invalidate
    }
}

@MainActor @Observable
final class PlaybackAccount: NSObject, WKNavigationDelegate {
    private var scope = AccountScope()
    var status: AccountStatus { scope.status }
    var generation: UUID { scope.generation }
    private(set) var photo: URL?
    private(set) var displayName = ""
    @ObservationIgnored var onInvalidate: ((AccountStatus) -> Void)?
    @ObservationIgnored private var probe: WKWebView?
    @ObservationIgnored private var check: Task<Void, Never>?

    // This separate view cannot visit
    // sign-in pages or watch pages. Never run this script in the account sheet.
    static let script = """
    if (location.origin !== 'https://music.youtube.com' || location.pathname !== '/') return null;
    const loggedIn = window.ytcfg?.get?.('LOGGED_IN');
    if (typeof loggedIn !== 'boolean') return null;
    return loggedIn ? 'in' : 'out';
    """

    static let profile = #"""
    if (location.origin !== 'https://music.youtube.com' || location.pathname !== '/' ||
        window.ytcfg?.get?.('LOGGED_IN') !== true) return null;
    const settings = document.querySelector('ytmusic-settings-button');
    const avatar = settings?.querySelector('img');
    const selector = 'ytd-active-account-header-renderer, ytmusic-active-account-header-renderer';
    const header = document.querySelector(selector);
    if (openMenu && !header && avatar?.src) (settings.querySelector('button') || settings).click();
    const name = header?.querySelector('#account-name')?.textContent?.trim() || '';
    return {name, photo: avatar?.currentSrc || avatar?.src || ''};
    """#

    private func readProfile(_ web: WKWebView) async {
        var opened = false
        for _ in 0..<10 {
            guard probe === web, !Task.isCancelled, Self.isHome(web.url) else { return }
            let raw = try? await web.callAsyncJavaScript(Self.profile, arguments: ["openMenu": !opened],
                                                        in: nil, contentWorld: .page)
            guard probe === web, !Task.isCancelled else { return }
            if let fields = raw as? [String: String] {
                if let url = MusicSite.cover(fields["photo"] ?? ""), url.query == nil {
                    opened = true
                    photo = url
                }
                if let name = fields["name"], !name.isEmpty {
                    displayName = String(name.prefix(100))
                    if photo != nil { return }
                }
            }
            try? await Task.sleep(for: .milliseconds(300))
        }
    }

    static func isHome(_ url: URL?) -> Bool {
        guard let url, MusicSite.isPlayer(url) else { return false }
        return url.path == "/" || url.path.isEmpty
    }

    func verify(onVerified: (() -> Void)? = nil) {
        finish(.checking)
        let view = MusicSession.makeView(player: false)
        probe = view
        view.frame = NSRect(x: 0, y: 0, width: 1100, height: 760)
        view.navigationDelegate = self
        view.load(URLRequest(url: MusicSite.home, cachePolicy: .reloadIgnoringLocalCacheData))
        check = Task { [weak self, weak view] in
            for _ in 0..<30 {
                do { try await Task.sleep(for: .milliseconds(400)) } catch { return }
                guard let self, let view, self.probe === view else { return }
                guard Self.isHome(view.url) else { continue }
                let raw = try? await view.callAsyncJavaScript(
                    Self.script, arguments: [:], in: nil, contentWorld: .page
                )
                guard self.probe === view else { return }
                guard Self.isHome(view.url) else { continue }
                let result = AccountStatus.result(raw as? String)
                if result != .unavailable {
                    if result == .signedIn { await self.readProfile(view) }
                    guard self.probe === view, !Task.isCancelled else { return }
                    self.finish(result)
                    onVerified?()
                    return
                }
            }
            if let self, self.probe === view { self.finish(.unavailable) }
        }
    }

    // Reuse the verified Music document. It is never the login or player view.
    func execute(_ action: MusicEdit, generation expected: UUID) async throws -> EditResult {
        guard generation == expected, status == .signedIn, let web = probe, Self.isHome(web.url),
              !displayName.isEmpty, let photo else { throw EditError.profile }
        let args = try action.arguments()
        let raw = try await web.callAsyncJavaScript(EditBridge.script, arguments: [
            "input": args, "accountName": displayName, "accountPhoto": photo.absoluteString
        ], in: nil, contentWorld: .page)
        try Task.checkCancellation()
        guard generation == expected, probe === web, Self.isHome(web.url) else { throw EditError.profile }
        guard let text = raw as? String else { throw EditError.unconfirmed }
        let result = try JSONDecoder().decode(EditResult.self, from: Data(text.utf8))
        if result.error == "profile" {
            finish(.unavailable)
            throw EditError.profile
        }
        if result.error == "unsupported" { throw EditError.unsupported }
        if result.error == "duplicate" { throw EditError.duplicate }
        guard result.ok == true else { throw EditError.unconfirmed }
        return result
    }

    func beginSwitch() {
        scope.openChooser()
        finish(.unchecked)
    }

    func completeSwitch() { scope.completeChooser() }
    func needsRecheckOnDismiss() -> Bool { scope.needsRecheckOnDismiss() }

    func cancel() {
        if status == .checking { finish(.unchecked) }
    }

    func cleared() { finish(.signedOut) }

    private func finish(_ result: AccountStatus) {
        check?.cancel()
        check = nil
        let previous = status
        if scope.transition(to: result) {
            onInvalidate?(previous)
            probe?.navigationDelegate = nil
            probe?.stopLoading()
            probe = nil
            photo = nil
            displayName = ""
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard webView === probe, let frame = action.targetFrame else { return .cancel }
        guard frame.isMainFrame else { return .allow }
        let url = action.request.url
        if Self.isHome(url) { return .allow }
        if let url, MusicSite.allowsNavigation(url), url.host?.hasPrefix("consent.") == true {
            finish(.consentRequired)
        } else {
            finish(.unavailable)
        }
        return .cancel
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        if webView === probe { finish(.unavailable) }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        if webView === probe { finish(.unavailable) }
    }
}

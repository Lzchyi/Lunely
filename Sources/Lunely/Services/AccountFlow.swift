import Observation
import WebKit

/// The only visible WebKit surface. No script handlers or access to form contents.
@MainActor @Observable
final class AccountFlow: NSObject, WKNavigationDelegate, WKUIDelegate {
    let view = MusicSession.makeView(player: false)
    private(set) var loading = false
    private(set) var returned = false
    private(set) var step: AccountStep = .login
    private(set) var requiresLogin = false
    var issue: String?
    @ObservationIgnored private var redirectCheck: Task<Void, Never>?

    override init() {
        super.init()
        view.navigationDelegate = self
        view.uiDelegate = self
    }

    func start(_ step: AccountStep) {
        self.step = step
        if step == .login { requiresLogin = true }
        returned = false
        issue = nil
        view.load(URLRequest(url: step.url))
    }

    func stop() {
        redirectCheck?.cancel()
        view.stopLoading()
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        if action.targetFrame?.isMainFrame == false { return .allow }
        guard let url = action.request.url, MusicSite.allowsNavigation(url) else {
            issue = "Lunely blocked a redirect outside the sign-in flow."
            return .cancel
        }
        if MusicSite.isPlayer(url), url.path != "/" && !url.path.isEmpty {
            issue = "Return to Google to finish signing in."
            return .cancel
        }
        if action.targetFrame == nil {
            if action.request.httpMethod == "GET" && action.sourceFrame.isMainFrame {
                webView.load(action.request)
            } else { issue = "Google requested another window." }
            return .cancel
        }
        return .allow
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        redirectCheck?.cancel()
        returned = false
        loading = true
        issue = nil
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        // Let the callback finish. A redirect alone does not confirm sign-in.
        returned = PlaybackAccount.isHome(webView.url)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        loading = false
        redirectCheck?.cancel()
        guard webView.url?.host == "accounts.google.com" else { return }
        redirectCheck = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(6)) } catch { return }
            guard let self, self.issue == nil,
                  MusicSite.isGoogleRedirect(self.view.url, title: self.view.title) else { return }
            self.issue = "Google hasn’t finished redirecting."
        }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        fail(error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        fail(error)
    }

    private func fail(_ error: Error) {
        guard !returned, (error as NSError).code != NSURLErrorCancelled else { return }
        loading = false
        issue = "Sign-in couldn’t load. Check your connection or try again."
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        loading = false
        issue = "The account window stopped responding."
    }

    func webView(_ webView: WKWebView, decideMediaCapturePermissionsFor origin: WKSecurityOrigin,
                 initiatedBy frame: WKFrameInfo, type: WKMediaCaptureType) async -> WKPermissionDecision { .deny }
}

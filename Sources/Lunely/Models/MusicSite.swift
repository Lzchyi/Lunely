import Foundation

enum MusicSite {
    static var userAgent: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
        return "Lunely/\(version) (macOS, https://github.com/Lzchyi/Lunely)"
    }

    static let home = URL(string: "https://music.youtube.com/")!

    // Start a fresh, interactive account choice. Never reuse a stalled request's
    // query string or replay a form submission.
    static let accountChooser: URL = {
        let callback = URL(string: "https://www.youtube.com/signin")!.appending(queryItems: [
            .init(name: "action_handle_signin", value: "true"),
            .init(name: "app", value: "desktop"),
            .init(name: "next", value: home.absoluteString)
        ])
        return URL(string: "https://accounts.google.com/AccountChooser")!.appending(queryItems: [
            .init(name: "service", value: "youtube"),
            .init(name: "continue", value: callback.absoluteString)
        ])
    }()

    static func isGoogleRedirect(_ url: URL?, title: String?) -> Bool {
        guard let url, isSecure(url), url.host == "accounts.google.com" else { return false }
        return url.path == "/ServiceLogin" && title == "Redirecting"
    }

    static func isPlayer(_ url: URL?) -> Bool {
        guard let url else { return false }
        return isSecure(url) && url.host == home.host
    }

    // Applies to main-frame navigation only. WebKit loads the site's own subresources.
    static func allowsNavigation(_ url: URL) -> Bool {
        guard isSecure(url), let host = url.host else { return false }
        switch host {
        case "music.youtube.com", "accounts.google.com", "consent.youtube.com", "consent.google.com":
            return true
        case "www.youtube.com", "youtube.com":
            return ["/signin", "/signin_passive", "/logout", "/account_switcher"].contains(url.path)
        case "accounts.youtube.com":
            return ["/accounts/SetSID", "/accounts/CheckCookie"].contains(url.path)
        default:
            return false
        }
    }

    private static func isSecure(_ url: URL) -> Bool {
        url.scheme == "https" && (url.port == nil || url.port == 443)
            && url.user == nil && url.password == nil
    }

    // Never save an entire link from a page, including playlist or session parameters.
    static func trackID(_ url: URL?) -> String? {
        guard let url, isPlayer(url), url.path == "/watch",
              let id = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "v" })?.value,
              isTrackID(id)
        else { return nil }
        return id
    }

    static func isTrackID(_ id: String) -> Bool {
        id.range(of: #"^[a-zA-Z0-9_-]{11}\z"#, options: .regularExpression) != nil
    }

    static func cover(_ address: String) -> URL? {
        guard let url = URL(string: address), isSecure(url), let host = url.host,
              ["yt3.googleusercontent.com", "lh3.googleusercontent.com", "yt3.ggpht.com", "i.ytimg.com", "i1.ytimg.com", "i9.ytimg.com"].contains(host)
        else { return nil }
        return url
    }
}

struct Pin: Identifiable, Codable, Equatable {
    let id: String
    let title: String
    let artist: String

    var url: URL {
        MusicSite.home.appendingPathComponent("watch").appending(queryItems: [.init(name: "v", value: id)])
    }
}

struct Playback: Decodable, Equatable {
    var elapsed = 0.0
    var duration = 0.0
    var playing = false

    static func clock(_ seconds: Double) -> String {
        guard seconds.isFinite && (0...86_400_000).contains(seconds) else { return "–:––" }
        let t = Int(seconds)
        return t < 3600 ? String(format: "%d:%02d", t / 60, t % 60)
            : String(format: "%d:%02d:%02d", t / 3600, t / 60 % 60, t % 60)
    }
}

import Foundation

enum MusicSite {
    static let home = URL(string: "https://music.youtube.com/")!
    static let explore = home.appendingPathComponent("explore")
    static let library = home.appendingPathComponent("library")

    static func search(_ query: String) -> URL {
        var url = URLComponents(url: home.appendingPathComponent("search"), resolvingAgainstBaseURL: false)!
        url.queryItems = [URLQueryItem(name: "q", value: query)]
        // Form-style query decoders treat a raw plus as a space.
        url.percentEncodedQuery = url.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return url.url!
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
              id.range(of: #"^[a-zA-Z0-9_-]{11}\z"#, options: .regularExpression) != nil
        else { return nil }
        return id
    }

    static func cover(_ address: String) -> URL? {
        guard let url = URL(string: address), isSecure(url), let host = url.host,
              ["lh3.googleusercontent.com", "i.ytimg.com", "i1.ytimg.com", "i9.ytimg.com"].contains(host)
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
    var title = ""
    var artist = ""
    var image = ""
    var link = ""
    var elapsed = 0.0
    var duration = 0.0
    var volume = 1.0
    var playing = false

    var pin: Pin? {
        guard !title.isEmpty, let id = MusicSite.trackID(URL(string: link)) else { return nil }
        return Pin(id: id, title: title, artist: artist)
    }

    static func clock(_ seconds: Double) -> String {
        guard seconds.isFinite && (0...86_400_000).contains(seconds) else { return "–:––" }
        let t = Int(seconds)
        return t < 3600 ? String(format: "%d:%02d", t / 60, t % 60)
            : String(format: "%d:%02d:%02d", t / 3600, t / 60 % 60, t % 60)
    }
}

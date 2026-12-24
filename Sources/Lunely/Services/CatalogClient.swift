import Foundation

enum CatalogError: LocalizedError {
    case unavailable, format, tooManyRequests, sync, signedOut

    var errorDescription: String? {
        switch self {
        case .sync: "Couldn’t sync this page. Retry or check your sign-in."
        case .signedOut: "Sign in to YouTube Music to view this library."
        case .unavailable: "YouTube Music couldn’t return this collection. It may be private or unavailable in your region."
        case .format: "This YouTube Music response isn’t supported yet."
        case .tooManyRequests: "YouTube Music asked Lunely to slow down. Try again in a few minutes."
        }
    }
}

// Catalog requests are independent of the account used by the audio player.
actor CatalogClient {
    private final class NoRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest) async -> URLRequest? { nil }
    }

    private let session: URLSession
    private var recent: [(request: CatalogRequest, time: Date, page: CatalogPage)] = []

    init() {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        config.timeoutIntervalForRequest = 18
        session = URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
    }

    static func request(for route: CatalogRequest, continuation: String? = nil) throws -> URLRequest {
        if case .library = route { throw CatalogError.signedOut }
        let base = MusicSite.home.appendingPathComponent("youtubei/v1/\(route.endpoint)")
        var request = URLRequest(url: base.appending(queryItems: [.init(name: "prettyPrint", value: "false")]))
        request.httpMethod = "POST"
        request.httpShouldHandleCookies = false
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("https://music.youtube.com", forHTTPHeaderField: "Origin")
        request.setValue(MusicSite.home.absoluteString, forHTTPHeaderField: "Referer")
        request.setValue("Lunely/0.2 (macOS)", forHTTPHeaderField: "User-Agent")
        // WEB_REMIX is an unofficial, versioned interface. Keep its protocol here.
        let client = ["clientName": "WEB_REMIX", "clientVersion": "1.20261221.01.00",
                      "hl": "en", "gl": Locale.current.region?.identifier ?? "US"]
        var body: [String: Any] = ["context": ["client": client]]
        for (name, value) in route.fields { body[name] = value }
        if let continuation {
            let cursor = continuation.removingPercentEncoding ?? continuation
            request.url = request.url?.appending(queryItems: [
                .init(name: "ctoken", value: cursor), .init(name: "continuation", value: cursor),
                .init(name: "type", value: "next")
            ])
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }

    func load(_ route: CatalogRequest, continuation: String? = nil, refresh: Bool = false) async throws -> CatalogPage {
        if !refresh, continuation == nil, let hit = recent.last(where: {
            $0.request == route && Date().timeIntervalSince($0.time) < 300
        }) { return hit.page }
        let (data, response) = try await session.data(for: Self.request(for: route, continuation: continuation))
        try Task.checkCancellation()
        let status = (response as? HTTPURLResponse)?.statusCode
        if status == 429 { throw CatalogError.tooManyRequests }
        guard status == 200 else { throw CatalogError.unavailable }
        let page = try CatalogParser.parse(data, for: route, isNextPage: continuation != nil)
        if continuation == nil {
            recent.removeAll { $0.request == route }
            recent.append((route, Date(), page))
            if recent.count > 20 { recent.removeFirst() }
        }
        return page
    }
}

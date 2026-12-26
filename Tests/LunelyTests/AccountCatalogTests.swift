import Foundation
import JavaScriptCore
import Testing
@testable import Lunely

@MainActor @Test func libraryRoutesStayOutOfThePublicClientAndRejectUnrelatedNavigation() throws {
    for section in LibrarySection.allCases {
        let route = CatalogRequest.library(section)
        #expect(throws: CatalogError.self) { try CatalogClient.request(for: route) }
        let target = try #require(route.accountURL)
        #expect(AccountCatalog.matches(target, target: target))
        #expect(!AccountCatalog.matches(MusicSite.accountChooser, target: target))
        #expect(!AccountCatalog.matches(target.appending(queryItems: [.init(name: "v", value: "abcdefghijk")]), target: target))
    }
    let playlist = CatalogItem(key: "VLPL_example", kind: .playlist, title: "Test")
    let url = try #require(CatalogRequest.collection(playlist).accountURL)
    #expect(url.absoluteString == "https://music.youtube.com/playlist?list=PL_example")
    #expect(!AccountCatalog.matches(LibrarySection.liked.url, target: url))
    #expect(!AccountCatalog.matches(url.appending(queryItems: [.init(name: "list", value: "other")]), target: url))
    for id in ["VL", "VL../../watch", "VLfake&v=abcdefghijk", "VLtest?list=other"] {
        let invalid = CatalogItem(key: id, kind: .playlist, title: "")
        #expect(CatalogRequest.collection(invalid).accountURL == nil)
    }
    #expect(CatalogRequest.search("query", nil).accountURL == nil)
}

@MainActor @Test func signedShelfProjectionChecksOriginAndExcludesAccountAndContinuationData() throws {
    let context = try #require(JSContext())
    context.evaluateScript("""
    let reads = 0, signedIn = false, scrolled = false;
    const location = {origin: "https://accounts.google.com", pathname: "/library/artists"};
    const window = {ytcfg: {get: name => name === "LOGGED_IN" && signedIn}};
    const node = {
        localName:"ytmusic-shelf-renderer", closest: () => null, clientHeight:120,
        scrollHeight:200, scrollIntoView: () => scrolled = true,
        data:{continuations:[{nextContinuationData:{continuation:"excluded"}}],
        contents:[{musicResponsiveListItemRenderer:{
            flexColumns:[{musicResponsiveListItemFlexColumnRenderer:{text:{runs:[{text:"Test Artist"}]}}}],
            navigationEndpoint:{browseEndpoint:{browseId:"MPLAUCexample",
                browseEndpointContextSupportedConfigs:{browseEndpointContextMusicConfig:{pageType:"MUSIC_PAGE_TYPE_LIBRARY_ARTIST"}}}},
            menu:{text:"excluded"}, trackingParams:"excluded"
        }}]}}
    const document = {querySelectorAll: () => { reads++; return [node]; }, querySelector: () => null};
    const run = (path, scroll, backUp = false) => { \(AccountCatalog.snapshot) };
    run('/library/artists', true);
    location.origin = 'https://music.youtube.com';
    run('/library/songs', true);
    """)
    #expect(context.exception == nil)
    #expect(context.evaluateScript("run('/library/artists', false).signedOut").toBool())
    #expect(context.evaluateScript("reads").toInt32() == 0)
    context.evaluateScript("signedIn = true; const result = run('/library/artists', true)")
    #expect(context.exception == nil)
    #expect(context.evaluateScript("result.more && scrolled && node.scrollTop === 200").toBool())
    let content = try #require(context.evaluateScript("result.content").toString())
    #expect(!content.contains("excluded"))
    let page = try CatalogParser.parse(Data(content.utf8), for: .library(.artists))
    let artist = try #require(page.shelves.first?.items.first)
    #expect(artist.kind == .artist)
    #expect(artist.key == "UCexample")
    #expect(artist.title == "Test Artist")
    #expect(page.continuation == nil)
}

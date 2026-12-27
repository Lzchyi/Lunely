import Foundation
import Testing
@testable import Lunely

@Test func nestedSearchResultsIgnoreMenusAndKeepFilterParameters() throws {
    let data = Data(#"""
    {"contents":{"tabbedSearchResultsRenderer":{"tabs":[{"tabRenderer":{"content":{"sectionListRenderer":{
      "header":{"chipCloudRenderer":{"chips":[{"chipCloudChipRenderer":{
        "text":{"runs":[{"text":"Albums"}]},"navigationEndpoint":{"searchEndpoint":{"params":"albums"}}}}]}},
      "contents":[{"itemSectionRenderer":{"contents":[
        {"musicResponsiveListItemRenderer":{
          "flexColumns":[
              {"musicResponsiveListItemFlexColumnRenderer":{"text":{"runs":[{"text":"First"}]}}},
              {"musicResponsiveListItemFlexColumnRenderer":{"text":{"runs":[{"text":"Song • Example • 3:04"}]}}}],
          "playlistItemData":{"videoId":"abcdefghijk"},
          "menu":{"watchEndpoint":{"videoId":"zzzzzzzzzzz"}}}},
        {"musicTwoRowItemRenderer":{"title":{"runs":[{"text":"Record"}]},
          "navigationEndpoint":{"browseEndpoint":{"browseId":"MPRE_one"}}}},
        {"musicTwoRowItemRenderer":{"title":{"runs":[{"text":"Invalid"}]},
          "navigationEndpoint":{"watchEndpoint":{"videoId":"bad"}}}}
      ]}}]
    }}}}]}}}
    """#.utf8)
    let page = try CatalogParser.parse(data, for: .search("example", nil))
    #expect(page.filters == [SearchFilter(title: "Albums", params: "albums")])
    #expect(page.shelves.flatMap(\.items).map(\.kind) == [.song, .album])
    let item = try #require(page.shelves.first?.items.first)
    #expect(item.duration == "3:04")
    #expect(item.subtitle == "Example")
    #expect(item.key == "abcdefghijk")
}

@Test func playlistContinuationKeepsOrderAndStopsRepeatedCursor() throws {
    let data = Data(#"""
    {"contents":{"twoColumnBrowseResultsRenderer":{"secondaryContents":{"sectionListRenderer":{"contents":[
      {"musicPlaylistShelfRenderer":{"contents":[{"musicResponsiveListItemRenderer":{
        "flexColumns":[{"musicResponsiveListItemFlexColumnRenderer":{"text":{"runs":[{"text":"First"}]}}}],
        "playlistItemData":{"videoId":"abcdefghijk"}}}],
        "continuations":[{"nextContinuationData":{"continuation":"next%3D"}}]}}
    ]}}}}}
    """#.utf8)
    var page = try CatalogParser.parse(data, for: .explore)
    #expect(page.continuation == "next%3D")
    let next = try CatalogClient.request(for: .explore, continuation: page.continuation)
    #expect(next.url?.absoluteString.contains("%253D") == false)
    let more = Data(#"""
    {"continuationContents":{"musicPlaylistShelfContinuation":{"contents":[
      {"musicTwoRowItemRenderer":{"title":{"simpleText":"Second"},"navigationEndpoint":{"watchEndpoint":{"videoId":"12345678901"}}}}
    ],"continuations":[{"nextContinuationData":{"continuation":"next%3D"}}]}}}
    """#.utf8)
    page.append(try CatalogParser.parse(more, for: .explore, isNextPage: true))
    #expect(page.shelves.flatMap(\.items).map(\.title) == ["First", "Second"])
    #expect(page.continuation == nil)
}

@Test func emptyLastPageAndMalformedInitialPageAreDistinct() throws {
    let data = Data(#"{"contents":{"singleColumnBrowseResultsRenderer":{"tabs":[{"tabRenderer":{}}]}}}"#.utf8)
    #expect(throws: CatalogError.self) { try CatalogParser.parse(data, for: .home) }
    let last = try CatalogParser.parse(data, for: .home, isNextPage: true)
    #expect(last.shelves.isEmpty)
}

@Test func continuationActionsKeepDistinctEntriesAndStopCursorCycles() throws {
    let initial = Data(#"""
    {"contents":{"sectionListRenderer":{"contents":[
      {"musicPlaylistShelfRenderer":{"contents":[
        {"musicResponsiveListItemRenderer":{"title":{"simpleText":"First"},"playlistItemData":{"videoId":"abcdefghijk","playlistSetVideoId":"a"}}}
      ],"continuations":[{"nextContinuationData":{"continuation":"shelf"}}]}},
      {"musicShelfRenderer":{"title":{"simpleText":"Other"},"contents":[
        {"musicTwoRowItemRenderer":{"title":{"simpleText":"Other"},"navigationEndpoint":{"browseEndpoint":{"browseId":"MPRE_album"}}}}
      ]}},
      {"continuationItemRenderer":{"continuationEndpoint":{"continuationCommand":{"token":"outer"}}}}
    ]}}}
    """#.utf8)
    var page = try CatalogParser.parse(initial, for: .home)
    #expect(page.shelves.count == 2 && page.continuation == "outer")
    func more(_ token: String, group: String, action: String) throws -> CatalogPage {
        let data = Data(#"""
        {"\#(group)":[{"\#(action)":{"continuationItems":[
          {"musicResponsiveListItemRenderer":{"title":{"simpleText":"First"},"playlistItemData":{"videoId":"abcdefghijk","playlistSetVideoId":"a"}}},
          {"musicResponsiveListItemRenderer":{"title":{"simpleText":"First"},"playlistItemData":{"videoId":"abcdefghijk","setVideoId":"b"}}},
          {"continuationItemRenderer":{"continuationEndpoint":{"continuationCommand":{"token":"\#(token)"}}}}
        ]}}]}
        """#.utf8)
        return try CatalogParser.parse(data, for: .home, isNextPage: true)
    }
    page.append(try more("middle", group: "onResponseReceivedActions", action: "appendContinuationItemsAction"))
    #expect(page.continuation == "middle")
    page.append(try more("outer", group: "onResponseReceivedEndpoints", action: "reloadContinuationItemsCommand"))
    #expect(page.continuation == nil)
    let songs = page.shelves[0].items
    #expect(songs.compactMap(\.playlistEntry) == ["a", "b"])
    let second = try #require(songs.last)
    var queue = PlayQueue()
    queue.replace(with: songs, startingAt: second)
    #expect(queue.index == 1)
    let entry = try #require(queue.current?.playlistEntry)
    let args = try MusicEdit.remove(second.key, entry: entry, from: "PL_fixture").arguments()
    #expect(args["entry"] == "b")
}

@Test func emptyAndMissingContinuationTokensEndPagination() throws {
    for rows in ["", #"{"musicTwoRowItemRenderer":{"title":{"simpleText":"Album"},"navigationEndpoint":{"browseEndpoint":{"browseId":"MPRE_test"}}}}"#] {
        let data = Data(#"{"onResponseReceivedCommands":[{"appendContinuationItemsAction":{"continuationItems":[\#(rows)]}}]}"#.utf8)
        let page = try CatalogParser.parse(data, for: .home, isNextPage: true)
        #expect(page.continuation == nil)
        #expect(page.shelves.isEmpty == rows.isEmpty)
    }
}

@Test func artworkUsesActualDimensionsAndAllowedHosts() throws {
    let data = Data(#"""
    {"contents":{"sectionListRenderer":{"contents":[{"musicTwoRowItemRenderer":{
      "title":{"simpleText":"Test"},"navigationEndpoint":{"watchEndpoint":{"videoId":"abcdefghijk"}},
      "thumbnailRenderer":{"musicThumbnailRenderer":{"thumbnail":{"thumbnails":[
        {"url":"https://lh3.googleusercontent.com/large","width":960,"height":960},
        {"url":"https://example.org/unsafe","width":2000,"height":2000},
        {"url":"https://lh3.googleusercontent.com/medium","width":256,"height":256},
        {"url":"https://lh3.googleusercontent.com/tiny","width":50,"height":50}
      ]}}}
    }}]}}}
    """#.utf8)
    let page = try CatalogParser.parse(data, for: .home)
    let song = try #require(page.shelves.first?.items.first)
    #expect(song.image?.lastPathComponent == "medium")
    #expect(song.expandedArtwork?.url.lastPathComponent == "large")
    #expect(song.expandedArtwork?.pixels == 960)
    #expect(song.gridArtworkURL(points: 180, scale: 2) == song.expandedArtwork?.url)
}

@Test func homeGridUsesDisplayPixelsAndPreservesCompactPreviews() throws {
    let preview = try #require(URL(string: "https://lh3.googleusercontent.com/album=w226-h226-l90-rj"))
    let large = try #require(URL(string: "https://lh3.googleusercontent.com/album=w544-h544-l90-rj"))
    let album = CatalogItem(key: "album", kind: .album, title: "Album", image: preview,
                            expandedArtwork: Artwork(url: large, pixels: 544))
    #expect(album.gridArtworkURL(points: 180, scale: 1) == preview)
    #expect(album.gridArtworkURL(points: 180, scale: 2) == large)
    #expect(album.gridArtworkURL(points: 42, scale: 2) == preview)
}

@Test func smallSongCoversUseBoundedSquareRenditionsOnly() throws {
    func song(_ path: String) throws -> CatalogItem {
        let url = try #require(URL(string: "https://lh3.googleusercontent.com/cover=" + path))
        return CatalogItem(key: "song", kind: .song, title: "Song", image: url,
                           expandedArtwork: Artwork(url: url, pixels: 120))
    }
    let small = try song("w120-h120-p-l90-rj")
    #expect(small.gridArtworkURL(points: 180, scale: 2)?.lastPathComponent == "cover=w384-h384-p-l90-rj")
    #expect(small.gridArtworkURL(points: 280, scale: 2)?.lastPathComponent == "cover=w512-h512-p-l90-rj")
    #expect(small.gridArtworkURL(points: 42, scale: 2) == small.image)
    let square = try song("s120")
    #expect(square.gridArtworkURL(points: 180, scale: 1)?.lastPathComponent == "cover=s256")
    for path in ["w120-h90", "w120-h120?sig=test", "s120#test", "w120-h120-unknown", "s90"] {
        let original = try song(path)
        #expect(original.gridArtworkURL(points: 180, scale: 2) == original.image)
    }
}

@Test func independentShelvesKeepTheirOwnContinuationTargets() throws {
    let data = Data(#"""
    {"contents":{"sectionListRenderer":{"contents":[
      {"musicShelfRenderer":{"title":{"simpleText":"First"},"contents":[
        {"musicTwoRowItemRenderer":{"title":{"simpleText":"A"},"navigationEndpoint":{"browseEndpoint":{"browseId":"MPRE_A"}}}},
        {"continuationItemRenderer":{"continuationEndpoint":{"continuationCommand":{"token":"one"}}}}]}},
      {"gridRenderer":{"header":{"gridHeaderRenderer":{"title":{"simpleText":"Second"}}},"items":[
        {"musicTwoRowItemRenderer":{"title":{"simpleText":"B"},"navigationEndpoint":{"browseEndpoint":{"browseId":"MPRE_B"}}}}
      ],"continuations":[{"nextContinuationData":{"continuation":"two"}}]}}
    ]}}}
    """#.utf8)
    var page = try CatalogParser.parse(data, for: .explore)
    #expect(page.continuation == "one")
    page.append(CatalogPage())
    #expect(page.continuation == "two")
    let continuation = Data(#"""
    {"continuationContents":{"gridContinuation":{"items":[
      {"musicTwoRowItemRenderer":{"title":{"simpleText":"C"},"navigationEndpoint":{"browseEndpoint":{"browseId":"MPRE_C"}}}}
    ]}}}
    """#.utf8)
    page.append(try CatalogParser.parse(continuation, for: .explore, isNextPage: true))
    #expect(page.shelves.map { $0.items.map(\.title) } == [["A"], ["B", "C"]])
    #expect(page.continuation == nil)
}

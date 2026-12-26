import Foundation
import JavaScriptCore
import Testing
@testable import Lunely

private let video = "abcdefghijk"

@Test func invalidMutationsCannotReachWebKit() {
    for edit in [MusicEdit.like("invalid", true), .add(video, to: "LM"), .remove(video, entry: "", from: "PL_example"),
                 .create("   ", song: nil), .rename("VLPL_example", title: "Bad ID"),
                 .rename("PL_example", title: String(repeating: "X", count: 151))] {
        #expect(throws: EditError.self) { try edit.arguments() }
    }
}

// JavaScriptCore fixture only. No web views, credentials or real changes.
@MainActor @Test func editorTargetsOneProfileAndOnlySendsTheRequestedMutation() throws {
    let js = try #require(JSContext())
    js.evaluateScript("""
    const location = {origin:'https://music.youtube.com', pathname:'/'};
    const window = {ytcfg:{get: () => true}};
    const setTimeout = () => 0, clearTimeout = () => {};
    let writes = [], result, accountName = 'Test', accountPhoto = 'fixture', saved = false, liked = false;
    let duplicate = false, decline = false;
    const client = {fetch:async (route, body) => {
      if (route === '/music/get_queue') {
        const toggle = {defaultIcon:{iconType:'BOOKMARK_BORDER'}, toggledIcon:{iconType:'BOOKMARK'},
          isToggled:saved, defaultServiceEndpoint:{feedbackEndpoint:{feedbackToken:'fixture-add'}},
          toggledServiceEndpoint:{feedbackEndpoint:{feedbackToken:'fixture-remove'}}};
        const item = {videoId:'abcdefghijk',likeStatus:liked ? 'LIKE' : 'INDIFFERENT',
          menu:{menuRenderer:{items:[{toggleMenuServiceItemRenderer:toggle}]}}};
        return {queueDatas:[{content:{playlistPanelVideoRenderer:item}}]};
      }
      if (route === '/playlist/get_add_to_playlist') return {playlists:[
        {playlistAddToOptionRenderer:{playlistId:'PL_example',title:{simpleText:'Example'},containsSelectedVideos:duplicate?'ALL':'NONE'}}]};
      writes.push({route,body});
      if (decline) throw Error();
      if (route === '/feedback') {
        saved = body.feedbackTokens[0] === 'fixture-add';
        return {feedbackResponses:[{isProcessed:true}]};
      }
      if (route.startsWith('/like/')) { liked = route === '/like/like'; return {responseContext:{}}; }
      if (route === '/playlist/create') return {playlistId:'PL_new'};
      return {status:'STATUS_SUCCEEDED'};
    }};
    const document = {querySelector:s => s === 'ytmusic-app' ? {networkManager:client} :
        s.endsWith('img') ? {src:'fixture'} : {querySelector:()=>({textContent:'Test'})}};
    const run = async input => { \(EditBridge.script) };
    """)
    #expect(js.exception == nil)
    func run(_ action: MusicEdit) throws -> EditResult {
        js.setObject(try action.arguments(), forKeyedSubscript: "command" as NSString)
        js.evaluateScript("result = ''; run(command).then(v => result = v)")
        let text = try #require(js.evaluateScript("result").toString())
        #expect(!text.contains("fixture-"))
        return try JSONDecoder().decode(EditResult.self, from: Data(text.utf8))
    }
    let inspected = try run(.inspect(video))
    #expect(inspected.playlists?.first?.id == "PL_example")
    #expect(inspected.saved == false)
    #expect(js.evaluateScript("writes.length").toInt32() == 0)
    for state in [true, false] {
        #expect(try run(.like(video, state)).ok == true)
        #expect(try run(.library(video, state)).ok == true)
        let fresh = try run(.inspect(video))
        #expect(fresh.liked == state && fresh.saved == state)
    }
    #expect(try run(.create(" First ", song: video)).ok == true)
    #expect(js.evaluateScript("writes.at(-1).body.privacyStatus === 'PRIVATE' && writes.at(-1).body.title === 'First'").toBool())
    #expect(try run(.rename("PL_example", title: "Second")).ok == true)
    #expect(js.evaluateScript("writes.at(-1).body.actions[0].playlistName === 'Second'").toBool())
    #expect(try run(.add(video, to: "PL_example")).ok == true)
    #expect(try run(.remove(video, entry: "entry2", from: "PL_example")).ok == true)
    #expect(js.evaluateScript("writes.at(-1).body.actions[0].setVideoId === 'entry2'").toBool())
    js.evaluateScript("duplicate = true")
    #expect(try run(.add(video, to: "PL_example")).error == "duplicate")
    js.evaluateScript("accountName = 'Other'")
    #expect(try run(.like(video, true)).error == "profile")
    js.evaluateScript("accountName = 'Test'; location.origin = 'https://accounts.google.com'")
    #expect(try run(.like(video, true)).error == "profile")
    #expect(js.evaluateScript("writes.length").toInt32() == 8)
    js.evaluateScript("location.origin = 'https://music.youtube.com'; decline = true")
    #expect(try run(.create("No retry", song: nil)).error == "unknown")
    #expect(js.evaluateScript("writes.length").toInt32() == 9)
}

import Foundation

enum EditError: LocalizedError {
    case profile, unsupported, unconfirmed, duplicate

    var errorDescription: String? {
        switch self {
        case .profile: "Couldn’t verify the active profile. Close this window and check sign-in."
        case .unsupported: "YouTube Music didn’t offer this action for this item."
        case .duplicate: "That song is already in this playlist."
        case .unconfirmed: "YouTube Music didn’t confirm the change. Refresh before trying again."
        }
    }
}

enum MusicEdit {
    case inspect(String)
    case like(String, Bool)
    case library(String, Bool)
    case create(String, song: String?)
    case add(String, to: String)
    case rename(String, title: String)
    case remove(String, entry: String, from: String)

    func arguments() throws -> [String: String] {
        var result: [String: String] = [:]
        var song: String?
        var playlist: String?
        var title: String?
        switch self {
        case .inspect(let id): result["op"] = "inspect"; song = id
        case .like(let id, let on): result["op"] = on ? "like" : "unlike"; song = id
        case .library(let id, let on): result["op"] = on ? "save" : "unsave"; song = id
        case .create(let name, let seed): result["op"] = "create"; title = name; song = seed
        case .add(let id, let list): result["op"] = "add"; song = id; playlist = list
        case .rename(let list, let name): result["op"] = "rename"; playlist = list; title = name
        case .remove(let id, let entry, let list):
            guard !entry.isEmpty, entry.count <= 512 else { throw EditError.unsupported }
            result["op"] = "remove"
            result["entry"] = entry
            song = id
            playlist = list
        }
        if let song {
            guard MusicSite.isTrackID(song) else { throw EditError.unsupported }
            result["song"] = song
        }
        if let playlist {
            guard playlist.range(of: #"^PL[A-Za-z0-9_-]{1,198}\z"#, options: .regularExpression) != nil else {
                throw EditError.unsupported
            }
            result["playlist"] = playlist
        }
        if let title {
            let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard (1...150).contains(clean.utf16.count),
                  clean.rangeOfCharacter(from: .controlCharacters) == nil else { throw EditError.unsupported }
            result["title"] = clean
        }
        return result
    }
}

struct EditResult: Decodable {
    struct Option: Decodable, Identifiable {
        let id: String
        let title: String
        let contains: Bool
    }
    let ok: Bool?
    let error: String?
    let liked: Bool?
    let saved: Bool?
    let playlists: [Option]?
}

// No generic request interface is exposed to Swift. The existing Music client
// handles authentication and the site's opaque menu actions inside WebKit.
enum EditBridge {
    static let script = #"""
    const fail = error => JSON.stringify({error});
    function current() {
        if (location.origin !== 'https://music.youtube.com' || location.pathname !== '/' ||
            window.ytcfg?.get?.('LOGGED_IN') !== true) return false;
        const header = document.querySelector('ytd-active-account-header-renderer, ytmusic-active-account-header-renderer');
        const avatar = document.querySelector('ytmusic-settings-button img');
        return !!accountName && !!accountPhoto &&
            header?.querySelector('#account-name')?.textContent?.trim() === accountName &&
            (avatar?.currentSrc || avatar?.src) === accountPhoto;
    }
    if (!current()) return fail('profile');
    const client = document.querySelector('ytmusic-app')?.networkManager;
    if (!client?.fetch) return fail('unsupported');
    const {op, song, playlist, title, entry} = input;
    let expired = false;
    const request = async (route, body) => {
        if (expired || !current()) throw new Error();
        const reply = await client.fetch('/' + route, body);
        const data = reply?.data ?? reply;
        if (!data || data.error || data.alerts?.some(a => a.alertRenderer?.type === 'ERROR')) throw new Error();
        return data;
    };
    function options(data) {
        const found = new Map();
        function visit(value, depth) {
            if (!value || typeof value !== 'object' || depth > 12) return;
            const row = value.playlistAddToOptionRenderer || value.addToPlaylistItemRenderer;
            if (row) {
                const id = row.playlistId;
                const name = row.title?.simpleText || row.title?.runs?.map(r=>r.text).join('') || row.text?.runs?.map(r=>r.text).join('');
                if (/^PL[\w-]+$/.test(id) && name)
                    found.set(id,{id, title:name, contains:row.containsSelectedVideos === 'ALL' || row.containsSelectedVideos === true || row.isSelected === true});
                return;
            }
            for (const v of Object.values(value)) visit(v,depth+1);
        }
        visit(data,0);
        return [...found.values()];
    }
    async function choices() {
        return options(await request('playlist/get_add_to_playlist',{videoIds:[song], excludeWatchLater:true}));
    }
    async function state() {
        const queue = await request('music/get_queue',{videoIds:[song]});
        const content = queue.queueDatas?.[0]?.content;
        const item = (content?.playlistPanelVideoWrapperRenderer?.primaryRenderer ?? content)?.playlistPanelVideoRenderer;
        if (!item || item.videoId !== song) return {};
        const status = statusOf(item);
        if (status.saved !== undefined) return status;
        // Some queue rows lack the bookmark option. Check the matching
        // track in the watch-next metadata before declaring it unavailable.
        try {
            const next = await request('next',{videoId:song, isAudioOnly:true});
            const tabs = next.contents?.singleColumnMusicWatchNextResultsRenderer?.tabbedRenderer?.watchNextTabbedResultsRenderer?.tabs || [];
            for (const tab of tabs) {
                const entries = tab.tabRenderer?.content?.musicQueueRenderer?.content?.playlistPanelRenderer?.contents || [];
                for (const row of entries) {
                    const video = (row.playlistPanelVideoWrapperRenderer?.primaryRenderer ?? row).playlistPanelVideoRenderer;
                    if (video?.videoId !== song) continue;
                    const alternate = statusOf(video);
                    if (alternate.saved !== undefined) return {...alternate, liked:status.liked ?? alternate.liked};
                }
            }
        } catch {}
        return status;
    }
    function statusOf(item) {
        const menu = item.menu?.menuRenderer;
        let rating = item.likeStatus ?? menu?.topLevelButtons?.find(b=>b.likeButtonRenderer)?.likeButtonRenderer.likeStatus;
        let liked = rating ? rating === 'LIKE' : undefined;
        let saved, feedback;
        for (const row of menu?.items || []) {
            const t = row.toggleMenuServiceItemRenderer;
            if (!t) continue;
            const active = t.isToggled ? t.toggledServiceEndpoint : t.defaultServiceEndpoint;
            const icon = (t.isToggled ? t.toggledIcon : t.defaultIcon)?.iconType;
            const like = active?.likeEndpoint;
            if (liked === undefined && like?.target?.videoId === song && ['LIKE','INDIFFERENT'].includes(like.status))
                liked = like.status === 'INDIFFERENT';
            if (['LIBRARY_ADD','LIBRARY_REMOVE','LIBRARY_SAVED','BOOKMARK_BORDER','BOOKMARK'].includes(icon) && active?.feedbackEndpoint) {
                saved = !['LIBRARY_ADD','BOOKMARK_BORDER'].includes(icon);
                feedback = active.feedbackEndpoint;
            }
        }
        return {liked, saved, feedback};
    }
    async function run() {
        if (op === 'inspect') {
            const [info, lists] = await Promise.all([state().catch(()=>({})),choices().catch(()=>null)]);
            if (!lists && info.liked === undefined && info.saved === undefined) return fail('unsupported');
            return JSON.stringify({ok:true, liked:info.liked, saved:info.saved, playlists:lists});
        }
        let ok = false;
        if (op === 'like' || op === 'unlike') {
            const reply = await request(op === 'like' ? 'like/like' : 'like/removelike',{target:{videoId:song}});
            ok = reply.status === 'STATUS_SUCCEEDED';
            if (!ok) ok = (await state()).liked === (op === 'like');
        } else if (op === 'save' || op === 'unsave') {
            const info = await state();
            if (info.saved === undefined) return fail('unsupported');
            if (info.saved === (op === 'save')) ok = true;
            else {
                if (!info.feedback?.feedbackToken) return fail('unsupported');
                const reply = await request('feedback',{feedbackTokens:[info.feedback.feedbackToken]});
                ok = reply.feedbackResponses?.[0]?.isProcessed === true;
                if (!ok) ok = (await state()).saved === (op === 'save');
            }
        } else if (op === 'create') {
            const reply = await request('playlist/create',{title,privacyStatus:'PRIVATE',videoIds:song ? [song] : []});
            ok = !!reply.playlistId;
        } else if (['add','remove','rename'].includes(op)) {
            let action;
            if (op === 'add') {
                const match = (await choices()).find(i => i.id === playlist);
                if (!match) return fail('unsupported');
                if (match.contains) return fail('duplicate');
                action = {action:'ACTION_ADD_VIDEO', addedVideoId:song};
            } else if (op === 'remove') {
                action = {action:'ACTION_REMOVE_VIDEO',removedVideoId:song,setVideoId:entry};
            } else {
                action = {action:'ACTION_SET_PLAYLIST_NAME',playlistName:title};
            }
            const reply = await request('browse/edit_playlist',{playlistId:playlist,actions:[action]});
            ok = reply.status === 'STATUS_SUCCEEDED';
        }
        return JSON.stringify({ok});
    }
    let timer;
    try {
        return await Promise.race([run(),new Promise(resolve=>{
            timer = setTimeout(()=>{ expired = true; resolve(fail('timeout')); },15000);
        })]);
    } catch { return fail('unknown'); }
    finally { clearTimeout(timer); }
    """#
}

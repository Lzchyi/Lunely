import Foundation

enum PlayerCommand: String {
    case snapshot, toggle, previous, next, seek, volume
}

enum PlayerBridge {
    // This function runs in WebKit's isolated client world, without using page JS globals.
    // Commands and numbers arrive as data. No page content is evaluated as code.
    static let function = """
    if (location.origin !== "https://music.youtube.com") return null;
    const media = document.querySelector('#movie_player video, video.html5-main-video, audio, video');
    const bar = document.querySelector('ytmusic-player-bar');
    if (!media || !bar) return null;
    const click = selector => {
        const button = bar.querySelector(selector);
        if (button && !button.disabled) button.click();
    };
    switch (command) {
        case 'toggle':
            if (media.paused) await media.play(); else media.pause();
            break;
        case 'previous': click('.previous-button'); break;
        case 'next': click('.next-button'); break;
        case 'seek':
            if (Number.isFinite(media.duration) && media.seekable.length)
                media.currentTime = Math.max(0, Math.min(value, media.duration));
            break;
        case 'volume':
            media.volume = Math.max(0, Math.min(value, 1));
            if (media.volume > 0) media.muted = false;
            break;
    }
    const text = selector => (bar.querySelector(selector)?.textContent || '').trim().slice(0, 240);
    const meta = navigator.mediaSession?.metadata;
    const href = bar.querySelector('a[href*="/watch?"]')?.href;
    const link = href || (location.pathname === '/watch' ? location.href : '');
    const art = meta?.artwork;
    return {
        title: text('.title') || meta?.title || '',
        artist: text('.byline a') || meta?.artist || text('.byline'),
        image: art?.[art.length - 1]?.src || bar.querySelector('img')?.src || '',
        link,
        elapsed: Number.isFinite(media.currentTime) ? media.currentTime : 0,
        duration: Number.isFinite(media.duration) ? media.duration : 0,
        volume: media.muted ? 0 : media.volume,
        playing: !media.paused && !media.ended
    };
    """
}

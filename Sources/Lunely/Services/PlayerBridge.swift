enum PlayerCommand: String {
    case snapshot, toggle, previous, next, seek, volume
}

enum PlayerBridge {
    // Runs in an isolated world on the selected watch page. Never extract streams.
    static let function = """
    if (location.origin !== 'https://music.youtube.com' || location.pathname !== '/watch') return null;
    const media = document.querySelector('#movie_player video, video.html5-main-video, audio, video');
    if (!media) return null;
    const currentID = new URLSearchParams(location.search).get('v');
    if (currentID !== expectedID) {
        if (!media.paused) media.pause();
        return {finished: true};
    }
    if (media.lunelyID !== expectedID) {
        media.lunelyID = expectedID;
        media.volume = Math.max(0, Math.min(outputVolume, 1));
        media.addEventListener('ended', () => {
            if (!document.querySelector('#movie_player.ad-showing')) media.lunelyFinished = true;
        }, {once: false});
    }
    if (media.lunelyFinished) return {finished: true};
    switch (command) {
        case 'toggle':
            if (media.paused) await media.play(); else media.pause();
            break;
        case 'seek':
            if (!document.querySelector('#movie_player.ad-showing') &&
                Number.isFinite(media.duration) && media.seekable.length)
                media.currentTime = Math.max(0, Math.min(value, media.duration));
            break;
        case 'volume':
            media.volume = Math.max(0, Math.min(value, 1));
            if (media.volume > 0) media.muted = false;
            break;
    }
    return {
        elapsed: Number.isFinite(media.currentTime) ? media.currentTime : 0,
        duration: Number.isFinite(media.duration) ? media.duration : 0,
        playing: !media.paused && !media.ended
    };
    """
}

enum PlayerCommand: String {
    case snapshot, toggle, play, pause, previous, next, seek, volume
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
    const advertising = !!document.querySelector('#movie_player.ad-showing');
    let resumed = false;
    if (resumeAt > 0 && !advertising && Number.isFinite(media.duration) &&
        media.duration > 0 && media.seekable.length) {
        if (resumeAt < media.duration) media.currentTime = resumeAt;
        resumed = true;
    }
    switch (command) {
        case 'snapshot':
            // The document can finish before the service attaches its source.
            // Only the initial load carries a play request. Ordinary polling
            // must never restart a track the listener has paused.
            if (typeof startRequested !== 'undefined' && startRequested &&
                media.paused && !media.ended && (media.currentSrc || media.readyState >= 1)) {
                if (media.error) return {startFailed: true};
                try {
                    await media.play();
                } catch (error) {
                    // The site replaced a source during loading. Wait for the next snapshot.
                    if (error.name === 'AbortError') return null;
                    return {startFailed: true};
                }
            }
            break;
        case 'play':
            if (media.paused) await media.play();
            break;
        case 'pause':
            if (!media.paused) media.pause();
            break;
        case 'toggle':
            if (media.paused) await media.play(); else media.pause();
            break;
        case 'seek':
            if (!advertising &&
                Number.isFinite(media.duration) && media.seekable.length)
                media.currentTime = Math.max(0, Math.min(value, media.duration));
            break;
        case 'volume':
            media.volume = Math.max(0, Math.min(value, 1));
            if (media.volume > 0) media.muted = false;
            break;
    }
    return {
        resumed, advertising,
        elapsed: Number.isFinite(media.currentTime) ? media.currentTime : 0,
        duration: Number.isFinite(media.duration) ? media.duration : 0,
        playing: !media.paused && !media.ended
    };
    """
}

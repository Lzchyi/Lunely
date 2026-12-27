<p align="center">
  <img src="Resources/Lunely.svg" width="128" alt="Lunely crescent and waveform">
</p>

<h1 align="center">Lunely</h1>
<p align="center"><strong>Give your music its own window.</strong></p>
<p align="center">A lightweight, native macOS companion for YouTube Music.</p>
<p align="center">
  <a href="https://github.com/Lzchyi/Lunely"><img alt="macOS 15+" src="https://img.shields.io/badge/macOS-15%2B-282444?style=flat-square"></a>
  <img alt="Swift 6" src="https://img.shields.io/badge/Swift-6-282444?style=flat-square">
  <a href="LICENSE"><img alt="MIT License" src="https://img.shields.io/badge/License-MIT-282444?style=flat-square"></a>
</p>

## Why Lunely?

YouTube Music has the music you want to listen to. On a Mac, though, it is easy for your player to disappear among a dozen browser tabs.

Lunely gives it a dedicated place on your desktop: a quiet, focused window for finding music, seeing what's playing and getting on with your day. Built with SwiftUI and WebKit, it brings the familiar YouTube Music experience together with a Mac-native player, without trying to reinvent the music service.

## The experience

- **Browse naturally:** Native Home, Explore, search, albums, artists and playlists.
- **Stay in the music:** Compact playback controls, full Now Playing and an Up Next queue.
- **Your library, your way:** Sign in to browse your YouTube Music collections and use supported library and playlist actions. Keep personal bookmarks separately under On My Mac.
- **Follow the lyrics** in a resizable window, full screen, on the desktop or in the menu bar.
- **Simple by design:** No third-party packages, built-in analytics, downloader or ad blocker.

> **Early development.** Lunely uses unofficial catalog interfaces and a WebKit playback surface. Account features, playback and lyrics depend on external services and may change or be unavailable. Google may restrict embedded sign-in; Premium membership and playback eligibility remain subject to YouTube Music. Internet required.

## Download

**[Download Lunely v0.6.0 (build 18) for macOS](https://github.com/Lzchyi/Lunely/releases/download/v0.6.0/Lunely-0.6.0-build18-arm64.zip)** · Early preview · Apple silicon (arm64) · macOS 15+

Unzip the download and open Lunely.app. This preview is ad-hoc signed and has not been notarized. macOS may block it on first launch. See the [release notes and SHA-256 checksum](https://github.com/Lzchyi/Lunely/releases/tag/v0.6.0) or build from source below.

![Windowed Lyrics with artwork, playback controls and synchronized Chinese and English text](docs/lyrics-window.png)

*Windowed Lyrics with sample artwork and bilingual captions. Choose View → Windowed Lyrics or press ⌃⌘Y.*

## Build from source

You'll need macOS 15 or newer and Xcode with Swift 6. No API key or Apple developer account is required to build locally.

```sh
git clone https://github.com/Lzchyi/Lunely.git
cd Lunely
swift test
./script/build_and_run.sh --build-only
open dist/Lunely.app
```

The script creates an ad-hoc-signed, sandboxed app using Hardened Runtime. It is not notarized. For development, run `./script/build_and_run.sh` to rebuild and open the app.

### Checking a release

Set the next version and increment the build number in `Resources/Info.plist` before building. The build script checks both fields in the resulting bundle. Run `./script/verify_version.sh v0.6.0` with the intended tag before distribution. Create a new tag only after verification. Existing release tags stay unchanged.

The macOS workflow runs offline fixture tests and builds the bundle on pushes and pull requests. Version tags also run the tag check. Manual checks remain separate. Verify the last row and transport at minimum window size, switch and cancel accounts, check playback during rapid skips and seeks, and confirm edits and lyrics only in an authorized test session.

## Privacy, by design

Google sign-in and website storage stay in WebKit. Public catalog requests use an ephemeral session without credentials; account catalog data and the active profile are kept in memory. Supported account changes are performed when explicitly requested in the editor. Local bookmarks are separate from your YouTube Music library.

Choose each lyrics service in **Settings → Lyrics** or the Lyrics panel. New sources start off. The main panel, lyrics viewer, desktop window and menu bar share a lookup while any of them is visible. Album and duration comparisons happen on this Mac. No Google cookies or YouTube account IDs go to lyrics providers.

| Option | What leaves this Mac |
| --- | --- |
| [LRCLIB](https://lrclib.net) | Title and artist, including spelling variants or a manual query. A separate request can send the selected LRCLIB record ID. |
| [AMLL multilingual index](https://github.com/amll-dev/amll-ttml-db) | Lunely downloads public metadata from GitHub and matches aliases locally. GitHub receives a matched catalog ID when fetching a timed file. The index stays in memory for up to six hours between refreshes. |
| AMLL via NetEase | An unofficial NetEase catalog search receives title and artist. GitHub receives a matched NetEase ID for community lyrics. |
| [lyrics.ovh](https://github.com/NTag/lyrics.ovh) | Title and artist for a plain text fallback. |

The usual order follows the table. **Prefer AMLL word timing and translations** tries enabled AMLL options first. Catalog IDs in the community index can refer to NetEase, QQ Music, Apple Music or Spotify. Coverage depends on community submissions.

Clearing website data stops playback and clears the WebKit session. Local bookmarks and remembered corrections stay on the Mac. Use **Forget Correction** for a saved match. The sandbox allows outgoing connections and read-only access to files you select for lyric imports.

## What's new in v0.6.0 (build 18)

### Lyrics

- Choose **View → Windowed Lyrics** (⌃⌘Y) for a resizable window or **View → Full Screen Lyrics** (⇧⌘Y). Both options are also in the window menu in the Lyrics panel and Now Playing. Use the arrows in the top right to switch modes. **Lyrics Only** hides the artwork and controls. Press Esc to close the viewer and keep listening.
- Select a line to jump there. Scroll to read ahead and choose **Resume Sync** to follow playback again. The panel and viewer share timing corrections, translations, local imports and provider permissions.
- Open **View → Desktop Lyrics** (⌥⌘Y) or **View → Menu Bar Lyrics**. For supported tracks, the main panel and floating strip highlight words and show a second line for translations.
- In the Lyrics panel, use the clock to adjust timing in quarter-second steps. Positive values delay highlighting.
- LRCLIB results with an unknown duration show a dash in manual search. Automatic matching skips those records and still checks the other candidates.
- In the Lyrics **…** menu, use **Find Other Lyrics…** to compare LRCLIB versions by artist, album, length and timing. Choose **Remember for This Song** to keep the record ID when available and the timing adjustment. You can also mark an instrumental. These preferences use a salted key for this profile and track. Lunely does not save lyric text.
- Import a local UTF-8 LRC or TTML file up to 2 MB for the current session. **Translate on This Mac…** uses Apple Translation for timed lyrics. Supported language pairs vary and macOS may offer to download a language pack.

### Player and queue

- Click a song once to start it. Lunely waits for the player to load and respects manual pauses. Home grid covers use the display scale and tile size to choose a larger image when available.
- Open **View → Mini Player** (⌥⌘M). Drag the title to move the window, drag the colored bar to seek and click the artwork to return to Lunely. Its menu includes **All Spaces** and a sleep timer.
- Choose **Playback → Sleep Timer** for a fixed interval or the end of the current song. Open **Up Next** (⌘U) to revisit queue history, reorder upcoming songs, shuffle or repeat.
- Click available artist and album links in Now Playing. After playback starts, macOS media controls receive the title, artist, artwork when available, timing and playback state.
- Search suggestions use local bookmarks and queue entries. **Online search suggestions** also sends partial searches to the public YouTube Music catalog after a short typing pause. It starts off.
- **Autoplay Similar Songs** starts off. With Repeat off, it may send the final track ID to the public YouTube Music catalog during the last 25 seconds of playback with at most one song left in Up Next. Lunely prepares recommendation metadata and adds up to 12 songs when the queue ends or you skip the final song.
- Choose System, Light or Black in **View → Appearance**. Closing the main window leaves Lunely running. Click its Dock icon to return. Quit with ⌘Q.

**Settings → General → Restore song and Up Next on launch** starts off. A normal Quit can save the current and upcoming track IDs, titles, artists, position and a salted profile check. **Recover after unexpected shutdown** separately opts in to saving changes every 15 seconds. Lunely consumes the snapshot once at launch and restores paused after a profile check. A changed or unavailable name or profile photo URL can prevent a match. Press Play to resume where seeking is available. No audio is cached.

### Sound

EQ, loudness leveling and Audio Lab remain disabled. Playback stays in WebKit. Settings from earlier previews have no effect. See the [audio research notes](docs/audio-enhancement.md).

## Browsing and accounts

The compact player stays below the music list and leaves the sidebar full height. Choose List or Grid in the toolbar. Open Lyrics and Up Next together to stack them in the right panel. Returning to a collection can reuse its in-memory page for five minutes. Use ⌘R to refresh. Switching accounts or rechecking sign-in clears the temporary queue, search and cached pages. Bookmarks under On My Mac remain in place.

The lyrics panel uses the track duration locally to compare LRCLIB results. It can retry with a shorter artist name or a cleaned-up title. A missing match may mean the provider lacks that version.

## Roadmap

The [issue tracker](https://github.com/Lzchyi/Lunely/issues) covers ongoing verification and research.

| Focus | Open work |
| --- | --- |
| **Playback and accounts** | Verify [account switching](https://github.com/Lzchyi/Lunely/issues/7), [rapid playback controls](https://github.com/Lzchyi/Lunely/issues/8) and [track changes on slow connections](https://github.com/Lzchyi/Lunely/issues/9) in live sessions. |
| **Listening** | Check [lyrics coverage](https://github.com/Lzchyi/Lunely/issues/4) and [Retina artwork](https://github.com/Lzchyi/Lunely/issues/5) with real tracks. |
| **Research** | Evaluate [on-device audio enhancement](https://github.com/Lzchyi/Lunely/issues/14) using authorized local audio. See the [research notes](docs/audio-enhancement.md). |

Reports about specific tracks or views are especially helpful. Please include the app version, macOS version, steps to reproduce and expected behavior, without account identifiers or credentials.

---

Lunely is an independent, unofficial project, unaffiliated with Google or YouTube. Released under the [MIT license](LICENSE).

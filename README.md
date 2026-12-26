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
- **Follow the lyrics:** Optional LRCLIB lookup for available synced or plain lyrics.
- **Simple by design:** No third-party packages, built-in analytics, downloader or ad blocker.

> **Early development.** Lunely uses unofficial catalog interfaces and a WebKit playback surface. Account features, playback and lyrics depend on external services and may change or be unavailable. Google may restrict embedded sign-in; Premium membership and playback eligibility remain subject to YouTube Music. Internet required.

## Download

**[Download Lunely v0.4.1 (build 9) for macOS](https://github.com/Lzchyi/Lunely/releases/download/v0.4.1/Lunely-0.4.1-build9-arm64.zip)** · Early preview · Apple silicon (arm64) · macOS 15+

Unzip the download and open Lunely.app. This preview is ad-hoc signed and has not been notarized. See the [release notes and SHA-256 checksum](https://github.com/Lzchyi/Lunely/releases/tag/v0.4.1).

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

Set the next version and increment the build number in `Resources/Info.plist` before building. The build script checks both fields in the resulting bundle. Run `./script/verify_version.sh v0.4.1` with the intended tag before distribution. Create a new tag only after verification. Existing release tags stay unchanged.

The macOS workflow runs offline fixture tests and builds the bundle on pushes and pull requests. Version tags also run the tag check. Manual checks remain separate. Verify the last row and transport at minimum window size, switch and cancel accounts, check playback during rapid skips and seeks, and confirm edits and lyrics only in an authorized test session.

## Privacy, by design

Google sign-in and website storage stay in WebKit. Public catalog requests use an ephemeral session without credentials; account catalog data and the active profile are kept in memory. Supported account changes are performed when explicitly requested in the editor. Local bookmarks are separate from your YouTube Music library.

When enabled, the lyrics panel sends track titles and artist names to LRCLIB. You can disable it anytime. Clearing website data stops playback and clears the local WebKit session without deleting bookmarks. Google/YouTube and LRCLIB receive the relevant network requests; their own terms, data collection and access rules apply.

## New in v0.4.1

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

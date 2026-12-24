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

- **Your music:** Browse and search YouTube Music within the app.
- **Now Playing:** See album artwork, play or pause, seek and adjust volume in a dedicated native view.
- **Local pins:** Keep shortcuts to tracks you love, saved on your Mac.
- **Simple by design:** No third-party packages, analytics, updater, downloader or ad blocker.

> **Early development.** The current build uses YouTube Music's website for browsing and playback. Web interfaces may change; Google may restrict embedded sign-in. Account access, Premium playback and transport controls still need live verification. An internet connection is required.

## Get started

You'll need macOS 15 or newer and Xcode with Swift 6. No API key or Apple developer account is required to build locally.

```sh
git clone https://github.com/Lzchyi/Lunely.git
cd Lunely
swift test
./script/build_and_run.sh --build-only
open dist/Lunely.app
```

The script creates an ad-hoc-signed, sandboxed app using Hardened Runtime. It is not notarized. For development, run `./script/build_and_run.sh` to rebuild and open the app.

## Privacy, by design

Lunely uses WebKit for Google sign-in and website storage. It does not collect passwords or export cookies. The app stores local pins (title, artist and video ID), and clearing website data removes the WebKit session without deleting your pins.

The app requests outgoing network access through the macOS sandbox. YouTube's playback and advertising rules, account requirements and data collection still apply. Artwork and site content are served by Google/YouTube; top-level navigation rules do not filter subresource requests.

## What's next?

Native browsing, lyrics and an optional equalizer are planned. Local fixture tests run without signing in or streaming audio. Contributions and feedback are welcome as the project evolves.

---

Lunely is an independent, unofficial project, unaffiliated with Google or YouTube. Released under the [MIT license](LICENSE).

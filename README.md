<p align="center"><img src="Resources/Lunely.svg" width="120" alt="Lunely crescent and waveform"></p>

<h1 align="center">Lunely</h1>

<p align="center">A minimal macOS client for YouTube Music.</p>

Lunely pairs a native SwiftUI player with the YouTube Music website in WebKit.
Search from the sidebar, choose a track on YouTube Music, then switch to
**Now Playing** for album artwork, transport controls, seeking and volume.
Use the pin button when a track link is available to keep a shortcut on this Mac.

**Early development build.** The player reads the website's current controls,
which can change. Google may restrict sign-in in embedded browsers.
Live account access, Premium playback and playback controls still need
verification on a Mac. Browsing and search results currently use the website.

## Build on a Mac

Requires macOS 15 or later and Xcode with Swift 6. No third-party packages,
API keys or developer account are needed to build locally.

```sh
git clone https://github.com/Lzchyi/Lunely.git
cd Lunely
swift test
./script/build_and_run.sh --build-only
```

Open `dist/Lunely.app` in Finder. For development, running
`./script/build_and_run.sh` without arguments stops a running instance,
rebuilds and opens the app. The script applies local ad-hoc signing,
Hardened Runtime and the sandbox entitlements. The build is not notarized.
Launching the bare Swift executable skips bundle packaging and sandbox signing.

## What stays on your Mac

- Lunely starts on a local screen. Opening YouTube Music or submitting a
  search connects to the service. WebKit manages sign-in and website storage.
  Lunely does not export cookies or collect passwords.
- **Clear Website Data** in the sidebar menu clears the local WebKit session.
  Pins remain until you unpin them. Pins contain a title, artist and video ID.
- Playback controls use an isolated script on `music.youtube.com`. The native
  player can load cover art from Google and YouTube image servers.
- The app requests App Sandbox and outgoing network access only. The
  top-level navigation list does not filter the site's subresource requests.
  YouTube's own data collection, ads and account rules still apply.
- Lunely includes no analytics, update service, download tool or ad blocker.

## Development

The host tests use local fixtures and never sign in or stream audio. The
next milestones are native browsing, lyrics and an optional equalizer.
Recording permission is not part of the current build.

Lunely is an independent project and is unaffiliated with Google or YouTube.
Released under the [MIT license](LICENSE).

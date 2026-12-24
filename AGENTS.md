# Lunely

Lunely is a single-window SwiftUI macOS app built with Swift Package Manager.
The app entry point owns one MusicSession. Views render playback state.
MusicSite defines navigation and link validation. PlayerBridge runs isolated
JavaScript only on the YouTube Music origin.

## Invariants

- Keep Google sign-in inside WebKit. Never read or log cookies, credentials,
  tokens, or full navigation URLs.
- Keep pins local and limited to the canonical video ID, title, and artist.
- Keep normal playback sandboxed with outbound networking only. Leave
  advertising, access controls, and playback eligibility to the service.
- Never start playback or sign in during automated checks.

## Verification

- Run `swift test` on the Mac host. Use local fixtures for player tests.
- Run `./script/build_and_run.sh --build-only` to build and verify the bundle.
- Never launch simulators for validation. Report live service checks separately.

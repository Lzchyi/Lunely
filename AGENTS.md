# Lunely

Lunely is a single-window SwiftUI macOS app built with Swift Package Manager. MusicSession owns playback, queue and local bookmarks. CatalogClient and AccountCatalog load public and signed-in catalog metadata. PlaybackAccount verifies the active session; MusicEdit and EditBridge handle scoped, user-initiated account edits. Lyrics provides optional LRCLIB integration.

## Invariants

- Keep Google sign-in inside WebKit. Never read, log or export cookies, credentials, tokens or full navigation URLs.
- Keep public catalog requests independent of WebKit and free of credentials. Never inject scripts into the account sheet. Run player scripts only on the chosen Music watch page.
- Keep signed-in account display metadata in memory. Do not assume an active session means Premium. Never export underlying responses, headers or tokens.
- Read account shelves separately from explicit edits. Verify the active profile and session generation for any supported account mutation; never mutate automatically.
- Local bookmarks remain separate from account data. Preserve the pinnedTracks and savedCollections formats.
- Only query LRCLIB when explicitly enabled; do not send account data. Respect provider terms and handle unavailable lyrics.
- Keep playback sandboxed with outgoing networking only. Leave advertising, access controls and playback eligibility to the service.
- Never sign in, stream music or perform account changes during automated tests.

## Verification

- Run swift test on a Mac host using local fixtures.
- Run ./script/build_and_run.sh --build-only to build and verify the bundle.
- Report live service checks separately. Track bugs in GitHub Issues; do not mark them fixed before verification.

## Catalog and release checks

- CatalogCache stores only in-memory page snapshots keyed by account generation and route. Invalidate signed-in pages after edits and all pages on session changes. Wrap the detail root and each pushed destination in playerPage. The player reserves space in the detail column, leaving both side panels full-height. Lyrics and Up Next can be open together.
- Resources/Info.plist is the version source. Bump the version and integer build together. After the build, run ./script/verify_version.sh vX.Y.Z with the intended tag. Never move a published tag.
- .github/workflows/macos.yml runs host tests and the build-only script on macOS. Keep tests offline with synthetic fixtures. Never launch simulators. Live sign-in, real account edits, playback and third-party lyrics checks are separate from CI.
- Cloud-backed folders can attach Finder metadata after signing. For a preview ZIP, use ditto -c -k --norsrc --keepParent on the verified app. Extract into a fresh local temporary directory and run codesign --verify --strict --verbose on that copy before sharing.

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

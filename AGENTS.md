# Lunely

Lunely is a single-player SwiftUI macOS app built with Swift Package Manager. MusicSession owns playback, queue and local bookmarks. PlaybackHost keeps the player mounted in an unpresented window. CatalogClient and AccountCatalog load public and signed-in catalog metadata. PlaybackAccount verifies the active session. MusicEdit and EditBridge handle scoped, user-initiated account edits. LyricSources handles optional lyrics providers.

## Invariants

- Keep Google sign-in inside WebKit. Never read, log or export cookies, credentials, tokens or full navigation URLs.
- Keep public catalog requests independent of WebKit and free of credentials. Never inject scripts into the account sheet. Run player scripts only on the chosen Music watch page.
- Keep signed-in account display metadata in memory. Do not assume an active session means Premium. Never export underlying responses, headers or tokens.
- Read account shelves separately from explicit edits. Verify the active profile and session generation for any supported account mutation; never mutate automatically.
- Local bookmarks remain separate from account data. Preserve the pinnedTracks and savedCollections formats.
- The app delegate owns MusicSession. Closing the player window must leave queue monitoring active. Queue restoration requires opt-in. Save at normal Quit and, only with separate recovery consent, checkpoint changes every 15 seconds. Consume once at launch and restore paused after checking the profile. Clear on opt-out and account changes. Never persist audio, profile fields or playlist edit IDs.
- Keep all windows on one playback session. Register MediaControls only after playback starts and release them on sign-out or Quit. MediaPlayer artwork requests can run off the main actor. Use a sendable callback with an immutable bitmap. Do not monitor global keystrokes.
- Identify queue entries by occurrence. Reorder and shuffle only upcoming entries. Repeat One applies to natural completion. Only prepare recommendations with Autoplay enabled and Repeat off, in the last 25 seconds with at most one song left in Up Next. Append only at queue end. Cancel stale requests when the queue or account changes.
- Share one LyricSession across the panel, lyrics viewer, desktop window and menu bar. Windowed and full screen modes share a single resizable viewer. Request lyrics only with a visible surface and enabled provider. Cancel and discard results when the last surface closes.
- Require separate permission for LRCLIB, AMLL multilingual index, AMLL via NetEase and lyrics.ovh. Only send title and artist variants or a user-entered query for search. Fetch selected records by provider ID. Match index metadata, duration and album locally. Avoid redirects, credentials and account identifiers. Keep remembered choices per track and profile without storing lyric text.
- Keep service audio in WebKit and never capture or export samples. Keep EQ, loudness leveling, Audio Lab and model downloads out of the app target. Ignore legacy audio preferences.
- Keep the App Sandbox with outgoing networking and read-only access to user-selected files. Leave advertising, access controls and playback eligibility to the service.
- Never sign in, stream music or perform account changes during automated tests.

## Verification

- Run swift test on a Mac host using local fixtures.
- For playback or lyrics changes, use a silent offline fixture. Check Windowed Lyrics (⌃⌘Y) and Full Screen Lyrics (⇧⌘Y) from the panel and View menu. Resize and switch modes, seek a timed line, toggle Lyrics Only, switch tracks and exit with Esc. Check plain and missing lyrics. Verify Settings contains General and Lyrics only. Live streaming remains a separate manual check.
- Run ./script/build_and_run.sh --build-only to build and verify the bundle.
- Check window close, Dock reopen, Quit and paused restoration with an offline fixture. Check System, Light and Black in Settings.
- With a synthetic queue, open both floating windows, close the main player and reopen it via the mini player artwork. Check that the queue survives. Verify Control Center, hardware keys and accessory routing separately on a Mac with playback.
- Report live service checks separately. Track bugs in GitHub Issues; do not mark them fixed before verification.

## Catalog and release checks

- CatalogCache stores only in-memory page snapshots keyed by account generation and route. Invalidate signed-in pages after edits and all pages on session changes. Wrap the detail root and each pushed destination in playerPage. The player reserves space in the detail column, leaving both side panels full-height. Lyrics and Up Next can be open together.
- Resources/Info.plist is the version source. Bump the version and integer build together. After the build, run ./script/verify_version.sh vX.Y.Z with the intended tag. Never move a published tag.
- Strip the staged executable's debug map before signing release builds. Keep local home directory paths out of the distributed binary. Use --debug for LLDB.
- .github/workflows/macos.yml runs host tests and the build-only script on macOS. Keep tests offline with synthetic fixtures. Never launch simulators. Live sign-in, real account edits, playback and third-party lyrics checks are separate from CI.
- Cloud-backed folders can attach Finder metadata after signing. For a preview ZIP, use ditto -c -k --norsrc --keepParent on the verified app. Extract into a fresh local temporary directory and run codesign --verify --strict --verbose on that copy before sharing.

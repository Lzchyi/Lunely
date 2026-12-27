import SwiftUI

@MainActor
private final class AppDelegate: NSObject, NSApplicationDelegate {
    let session = MusicSession()

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Retire only the optional Audio Lab weights installed by earlier previews.
        UserDefaults.standard.removeObject(forKey: "extensionWeightsV1")
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationWillTerminate(_ notification: Notification) {
        session.saveQueueOnQuit()
    }
}

@main
struct LunelyApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @AppStorage("appearance") private var appearance = Appearance.system
    @Environment(\.openWindow) private var openWindow
    private var session: MusicSession { delegate.session }

    var body: some Scene {
        @Bindable var lyrics = session.lyrics
        WindowGroup("Lunely", id: "player", for: String.self) { _ in
            ContentView()
                .environment(session)
                .frame(minWidth: 900, minHeight: 630)
                .tint(.indigo)
                .preferredColorScheme(appearance.scheme)
        } defaultValue: { "main" }
        .defaultSize(width: 1180, height: 780)
        .commands {
            // Keep one player window, with standard Dock reopening after Close.
            CommandGroup(replacing: .newItem) {}
            CommandGroup(after: .toolbar) {
                Button("Show Lunely") { openWindow(id: "player", value: "main") }
                Button("Mini Player") { openWindow(id: "mini") }
                    .keyboardShortcut("m", modifiers: [.command, .option])
                LyricsWindowCommands(session: session)
                Button("Desktop Lyrics") { openWindow(id: "desktopLyrics") }
                    .keyboardShortcut("y", modifiers: [.command, .option])
                Toggle("Menu Bar Lyrics", isOn: $lyrics.menu)
                Divider()
                Menu("Appearance") {
                    AppearancePicker(selection: $appearance).pickerStyle(.inline).labelsHidden()
                }
            }
            CommandMenu("Playback") {
                Button(session.playback.playing ? "Pause" : "Play") { session.perform(.toggle) }
                    .keyboardShortcut(.space, modifiers: [.command, .shift])
                    .disabled(session.queue.current == nil)
                Button("Previous Track") { session.perform(.previous) }
                    .keyboardShortcut(.leftArrow, modifiers: .command)
                    .disabled(session.queue.current == nil)
                Button("Next Track") { session.perform(.next) }
                    .keyboardShortcut(.rightArrow, modifiers: .command)
                    .disabled(!session.canSkip)
                Divider()
                Button(session.queue.shuffled ? "Turn Shuffle Off" : "Shuffle Up Next") { session.toggleShuffle() }
                    .disabled(!session.queue.shuffled && session.queue.upcoming.count < 2)
                Button("Repeat · \(session.queue.repeatMode.rawValue)") { session.cycleRepeat() }
                Toggle("Autoplay Similar Songs", isOn: Binding(get: { session.autoplay }, set: { session.autoplay = $0 }))
                Divider()
                SleepMenu(session: session)
                Button("Now Playing") { session.nowPlayingRequest += 1 }.keyboardShortcut("l")
                Button("Up Next") { session.showQueue.toggle() }.keyboardShortcut("u")
            }
        }

        Window("Mini Player", id: "mini") {
            MiniPlayer().environment(session).preferredColorScheme(appearance.scheme).tint(.indigo)
        }
        .windowStyle(.plain)
        .windowLevel(.floating)
        .windowBackgroundDragBehavior(.enabled)
        .windowResizability(.contentSize)
        .defaultSize(width: 382, height: 72)
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)

        Window("Lyrics", id: "lyricsViewer") {
            LyricsViewer().environment(session)
                .windowFullScreenBehavior(.enabled)
        }
        .windowManagerRole(.principal)
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .defaultSize(width: 960, height: 640)
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)

        Window("Desktop Lyrics", id: "desktopLyrics") {
            DesktopLyrics().environment(session).preferredColorScheme(appearance.scheme).tint(.indigo)
        }
        .windowStyle(.plain)
        .windowLevel(.floating)
        .windowBackgroundDragBehavior(.enabled)
        .windowResizability(.contentSize)
        .defaultSize(width: 520, height: 82)
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)

        MenuBarExtra(isInserted: $lyrics.menu) {
            LyricsMenu(session: session)
        } label: {
            MenuLyricLabel(session: session)
        }

        Settings {
            LunelySettings(appearance: $appearance)
                .environment(session)
                .preferredColorScheme(appearance.scheme)
                .tint(.indigo)
        }
    }
}

import SwiftUI

@main
struct LunelyApp: App {
    @State private var session = MusicSession()

    var body: some Scene {
        Window("Lunely", id: "player") {
            ContentView(session: session)
                .frame(minWidth: 880, minHeight: 580)
                .tint(.indigo)
        }
        .defaultSize(width: 1140, height: 750)
        .commands {
            CommandMenu("Playback") {
                Button(session.playback.playing ? "Pause" : "Play") { session.perform(.toggle) }
                    .keyboardShortcut(.space, modifiers: [.command, .shift])
                    .disabled(!session.onMusicSite || session.playback.title.isEmpty)
                Button("Previous Track") { session.perform(.previous) }
                    .keyboardShortcut(.leftArrow, modifiers: .command)
                    .disabled(!session.onMusicSite || session.playback.title.isEmpty)
                Button("Next Track") { session.perform(.next) }
                    .keyboardShortcut(.rightArrow, modifiers: .command)
                    .disabled(!session.onMusicSite || session.playback.title.isEmpty)
            }
        }
    }
}

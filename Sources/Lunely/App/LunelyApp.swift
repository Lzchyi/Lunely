import SwiftUI

@main
struct LunelyApp: App {
    @State private var session = MusicSession()

    var body: some Scene {
        Window("Lunely", id: "player") {
            ContentView()
                .environment(session)
                .frame(minWidth: 900, minHeight: 630)
                .tint(.indigo)
        }
        .defaultSize(width: 1180, height: 780)
        .commands {
            CommandMenu("Playback") {
                Button(session.playback.playing ? "Pause" : "Play") { session.perform(.toggle) }
                    .keyboardShortcut(.space, modifiers: [.command, .shift])
                    .disabled(session.queue.current == nil)
                Button("Previous Track") { session.perform(.previous) }
                    .keyboardShortcut(.leftArrow, modifiers: .command)
                    .disabled(session.queue.current == nil)
                Button("Next Track") { session.perform(.next) }
                    .keyboardShortcut(.rightArrow, modifiers: .command)
                    .disabled(!session.queue.hasNext)
                Divider()
                Button("Now Playing") { session.nowPlayingRequest += 1 }.keyboardShortcut("l")
                Button("Up Next") { session.showQueue.toggle() }.keyboardShortcut("u")
            }
        }
    }
}

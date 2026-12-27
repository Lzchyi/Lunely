import SwiftUI

private struct CloseControl: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Button("Close", systemImage: "xmark.circle.fill") { dismiss() }
            .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.secondary)
            .font(.system(size: 15)).help("Close").keyboardShortcut(.cancelAction)
    }
}

struct MiniPlayer: View {
    @Environment(MusicSession.self) private var session
    @Environment(\.openWindow) private var openWindow
    @AppStorage("miniEverywhere") private var everywhere = false
    @State private var hovering = false
    @AppStorage("appearance") private var appearance = Appearance.system

    var body: some View {
        let song = session.queue.current
        HStack(spacing: 12) {
            Button {
                openWindow(id: "player", value: "main")
            } label: {
                if let song { Cover(item: song).frame(width: 46, height: 46) }
                else { Image(systemName: "moon.stars.fill").foregroundStyle(.indigo).frame(width: 46, height: 46) }
            }.help("Show Lunely").accessibilityLabel("Show Lunely")
            VStack(alignment: .leading, spacing: 3) {
                Text(song?.title ?? "Lunely").font(.headline)
                Text(song?.subtitle ?? "Choose a song").font(.callout).foregroundStyle(.secondary)
            }
            .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle()).gesture(WindowDragGesture())
            Transport(compact: true)
            VStack(spacing: 4) {
                CloseControl()
                Menu("More", systemImage: "ellipsis") {
                    Toggle("All Spaces", isOn: $everywhere)
                    Button("Desktop Lyrics") { openWindow(id: "desktopLyrics") }
                    SleepMenu(session: session)
                }.menuStyle(.borderlessButton).fixedSize().help("Mini Player Options")
            }.opacity(hovering ? 1 : 0.6)
        }
        .buttonStyle(.plain).labelStyle(.iconOnly)
        .padding(.horizontal, 13)
        .frame(minWidth: 310, idealWidth: 382, maxWidth: 640, minHeight: 72, maxHeight: 72)
        .onHover { hovering = $0 }
        .overlay(alignment: .bottom) {
            if session.playback.duration > 0 {
                MiniSeek().id(session.queue.current?.key).padding(.horizontal, 16)
            }
        }
        .background(MiniWindowOptions(everywhere: everywhere))
        .background(appearance.background).background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

struct DesktopLyrics: View {
    @Environment(MusicSession.self) private var session
    @State private var choosing = false

    var body: some View {
        let lyrics = session.lyrics
        let line = lyrics.currentLine(at: session.playback.elapsed)
        HStack(spacing: 10) {
            Button("Lyrics Sources", systemImage: "quote.bubble") { choosing.toggle() }
                .help("Lyrics Sources").foregroundStyle(.secondary)
                .popover(isPresented: $choosing) { LyricsSourcePopover() }
            VStack(spacing: 4) {
                if let line {
                    HighlightedLine(line: line).font(.system(size: 19, weight: .semibold, design: .rounded))
                    if lyrics.translations, let translation = line.translation {
                        Text(translation).font(.callout).foregroundStyle(.secondary)
                    }
                } else {
                    Text(session.lyricPlaceholder).font(.headline).foregroundStyle(.secondary)
                }
            }
            .lineLimit(2).minimumScaleFactor(0.8).multilineTextAlignment(.center)
            .frame(maxWidth: .infinity).contentShape(Rectangle()).gesture(WindowDragGesture())
            CloseControl()
        }
        .buttonStyle(.plain).labelStyle(.iconOnly).padding(.horizontal, 14)
        .frame(minWidth: 290, idealWidth: 520, maxWidth: 920, minHeight: 82, maxHeight: 82)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .onAppear { lyrics.desktop = true }
        .onDisappear { lyrics.desktop = false }
    }
}

private extension MusicSession {
    var lyricPlaceholder: String {
        guard lyrics.enabled || lyrics.match != nil else { return "Choose a lyrics source" }
        guard let song = queue.current else { return "Nothing playing" }
        if let message = lyrics.message { return message }
        if lyrics.match?.instrumental == true { return "Instrumental" }
        if lyrics.match?.lines.isEmpty == true { return "Plain lyrics in Lunely" }
        return song.title
    }
}

struct MenuLyricLabel: View {
    let session: MusicSession
    var body: some View {
        let text = session.lyrics.currentLine(at: session.playback.elapsed)?.text ?? session.lyricPlaceholder
        Text(text.count > 24 ? String(text.prefix(23)) + "…" : text)
    }
}

struct LyricsMenu: View {
    @Environment(\.openWindow) private var openWindow
    let session: MusicSession
    var body: some View {
        Button(session.playback.playing ? "Pause" : "Play") { session.perform(.toggle) }
            .disabled(session.queue.current == nil)
        Button("Next Track") { session.perform(.next) }.disabled(!session.canSkip)
        Divider()
        Button("Show Lunely") { openWindow(id: "player", value: "main") }
        Button("Mini Player") { openWindow(id: "mini") }
        Button("Desktop Lyrics") { openWindow(id: "desktopLyrics") }
        SettingsLink()
        SleepMenu(session: session)
        Button("Hide Menu Bar Lyrics") { session.lyrics.menu = false }
    }
}

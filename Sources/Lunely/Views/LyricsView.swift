import SwiftUI

struct LyricsView: View {
    @Environment(MusicSession.self) private var session
    @AppStorage("allowLRCLIB") private var enabled = false
    @State private var lines: [LyricLine] = []
    @State private var plain = ""
    @State private var message: String?
    @State private var retry = 0
    @State private var follow = true

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Lyrics").font(.title2.bold())
                Spacer()
                if !lines.isEmpty {
                    Toggle("Follow", isOn: $follow).toggleStyle(.button).controlSize(.small)
                }
                if enabled {
                    Menu("Lyrics Options", systemImage: "ellipsis.circle") {
                        Button("Disable LRCLIB") { enabled = false }
                    }.labelStyle(.iconOnly).menuStyle(.borderlessButton).fixedSize()
                }
            }.padding()
            Divider()
            if let song = session.queue.current {
                if enabled {
                    content
                        .task(id: "\(song.key)-\(retry)") { await load(song) }
                    Divider()
                    Link("Lyrics from LRCLIB", destination: URL(string: "https://lrclib.net")!)
                        .font(.caption).padding(12)
                } else {
                    ContentUnavailableView {
                        Label("Show Lyrics", systemImage: "quote.bubble")
                    } description: {
                        Text("While this panel is open, Lunely sends song titles and artist names to LRCLIB to find lyrics. You can turn this off here anytime.")
                    } actions: {
                        Button("Enable LRCLIB") { enabled = true }.buttonStyle(.borderedProminent)
                    }
                }
            } else {
                ContentUnavailableView("Choose a Song", systemImage: "music.note",
                                       description: Text("Open a track to see available lyrics."))
            }
        }
    }

    @ViewBuilder private var content: some View {
        if let message {
            ContentUnavailableView {
                Label(message, systemImage: "quote.bubble")
            } actions: {
                Button("Try Again") { retry += 1 }
            }
        } else if !lines.isEmpty {
            TimedLyrics(lines: lines, follow: follow)
        } else if !plain.isEmpty {
            ScrollView {
                Text(plain).font(.title3.weight(.medium)).lineSpacing(6)
                    .frame(maxWidth: .infinity, alignment: .leading).padding()
            }
        } else {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func load(_ song: CatalogItem) async {
        lines = []
        plain = ""
        message = nil
        follow = true
        do {
            let listed = Lyrics.seconds(song.duration)
            for _ in 0..<16 where session.playback.duration <= 0 && listed == nil {
                try await Task.sleep(for: .milliseconds(250))
            }
            try Task.checkCancellation()
            guard enabled, session.queue.current?.id == song.id else { return }
            let record = try await Lyrics.lookup(song, duration: listed ?? session.playback.duration)
            try Task.checkCancellation()
            guard let record else { message = "No matching lyrics"; return }
            if record.instrumental { message = "Instrumental"; return }
            lines = LyricLine.parse(record.syncedLyrics ?? "")
            plain = record.plainLyrics?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if lines.isEmpty && plain.isEmpty { message = "Lyrics unavailable" }
        } catch {
            if !Task.isCancelled { message = "Couldn’t load lyrics" }
        }
    }
}

private struct TimedLyrics: View {
    @Environment(MusicSession.self) private var session
    let lines: [LyricLine]
    let follow: Bool

    var body: some View {
        let active = lines.lastIndex { $0.time <= session.playback.elapsed }
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    ForEach(lines.indices, id: \.self) { index in
                        Text(lines[index].text)
                            .font(.title2.bold())
                            .foregroundStyle(index == active ? .primary : .secondary)
                            .id(index)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).padding()
            }
            .onChange(of: follow ? active : nil, initial: true) {
                if follow, let active {
                    withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo(active, anchor: .center) }
                }
            }
        }
    }
}

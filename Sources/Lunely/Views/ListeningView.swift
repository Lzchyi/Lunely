import SwiftUI

struct ListeningView: View {
    @Environment(MusicSession.self) private var session
    let search: (String) -> Void
    let browse: () -> Void

    var body: some View {
        if let song = session.queue.current {
            ZStack {
                RadialGradient(colors: [.indigo.opacity(0.16), .clear],
                               center: UnitPoint(x: 0.5, y: 0.32), startRadius: 8, endRadius: 430)
                GeometryReader { proxy in
                    let pixels = song.expandedArtwork?.pixels ?? 0
                    let limit = pixels > 0 ? min(380, max(160, CGFloat(pixels))) : 380
                    let side = min(limit, max(120, min(proxy.size.height - 285, proxy.size.width - 90)))
                    VStack(spacing: 17) {
                        Cover(item: song, radius: 16, expanded: true)
                            .frame(width: side, height: side)
                            .shadow(color: .black.opacity(0.20), radius: 20, y: 10)
                            .padding(.bottom, 12)
                        TrackLabel(song: song, compact: false, search: search)
                        Timeline()
                        HStack(spacing: 30) {
                            SongButton(song: song)
                            Transport(compact: false)
                            LyricsViewerButton()
                            Button("Up Next", systemImage: "list.bullet") { session.showQueue.toggle() }
                                .help("Up Next")
                        }
                        Volume().frame(width: 180)
                    }
                    .frame(maxWidth: 430)
                    .padding(.horizontal, 20)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }.buttonStyle(.plain).labelStyle(.iconOnly)
        } else {
            ContentUnavailableView {
                Label("Nothing Playing", systemImage: "waveform")
            } description: {
                Text("Choose a song from Home or your library.")
            } actions: {
                Button("Browse Music", action: browse).buttonStyle(.borderedProminent)
            }
        }
    }
}

struct CompactPlayer: View {
    @Environment(MusicSession.self) private var session
    @AppStorage("appearance") private var appearance = Appearance.system
    let expand: () -> Void
    @State private var width: CGFloat = 0

    var body: some View {
        if let song = session.queue.current {
            VStack(spacing: 0) {
                Divider()
                HStack(spacing: width < 550 ? 10 : 18) {
                    Button(action: expand) {
                        HStack(spacing: 11) {
                            Cover(item: song, radius: 5).frame(width: 46, height: 46)
                            TrackLabel(song: song, compact: true)
                        }.contentShape(Rectangle())
                    }.help("Now Playing")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    VStack(spacing: 3) {
                        Transport(compact: true)
                        Timeline()
                    }.frame(width: min(320, max(155, width * 0.35)))
                    if width >= 610 {
                        HStack(spacing: 16) {
                            SongButton(song: song)
                            Volume().frame(width: 108)
                        }.frame(maxWidth: .infinity, alignment: .trailing)
                    } else { SongButton(song: song) }
                }
                .padding(.horizontal, 20).padding(.vertical, 12)
            }
            .buttonStyle(.plain).labelStyle(.iconOnly)
            .background(appearance.background).background(.bar)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        }
    }
}

private struct TrackLabel: View {
    let song: CatalogItem
    let compact: Bool
    var search: ((String) -> Void)?
    var body: some View {
        VStack(alignment: compact ? .leading : .center, spacing: 4) {
            Text(song.title).font(compact ? .headline : .title2.bold())
            if compact {
                Text(song.subtitle).font(.caption).foregroundStyle(.secondary)
            } else {
                HStack(spacing: 5) {
                    if let artists = song.artists, !artists.isEmpty {
                        ForEach(artists, id: \.self) { artist in
                            NavigationLink(artist.name, value: CatalogItem(key: artist.key, kind: .artist, title: artist.name))
                        }
                    } else if !song.subtitle.isEmpty {
                        Button(song.subtitle) { search?(song.subtitle) }
                    }
                    if let album = song.album {
                        Text("·").foregroundStyle(.secondary)
                        NavigationLink(album.name, value: CatalogItem(key: album.key, kind: .album, title: album.name))
                    }
                }.font(.title3).foregroundStyle(.tint)
            }
        }.lineLimit(1).help(song.title)
    }
}

struct Transport: View {
    @Environment(MusicSession.self) private var session
    let compact: Bool
    var body: some View {
        HStack(spacing: compact ? 18 : 28) {
            Button("Previous", systemImage: "backward.fill") { session.perform(.previous) }
                .disabled(session.queue.current == nil)
            Group {
                if session.isLoading {
                    ProgressView().controlSize(.small)
                } else {
                    Button(session.playback.playing ? "Pause" : "Play",
                           systemImage: session.playback.playing ? "pause.fill" : "play.fill") {
                        session.perform(.toggle)
                    }.font(.system(size: compact ? 21 : 32))
                        .disabled(session.queue.current == nil)
                }
            }.frame(width: compact ? 30 : 44, height: compact ? 24 : 40)
            Button("Next", systemImage: "forward.fill") { session.perform(.next) }
                .disabled(!session.canSkip)
        }.font(.system(size: compact ? 15 : 21))
    }
}

private struct Volume: View {
    @Environment(MusicSession.self) private var session
    var body: some View {
        HStack {
            Image(systemName: session.volume == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill")
                .foregroundStyle(.secondary)
            Slider(value: Binding(get: { session.volume }, set: { session.perform(.volume, $0) }))
                .controlSize(.small).accessibilityLabel("Volume")
        }
    }
}

private struct Timeline: View {
    @Environment(MusicSession.self) private var session
    @State private var position: Double?
    var body: some View {
        let track = session.playback
        let seconds = position ?? track.elapsed
        HStack {
            Text(Playback.clock(seconds))
            Slider(value: Binding(get: { min(seconds, track.duration) }, set: { position = $0 }),
                   in: 0...max(1, track.duration)) { editing in
                if !editing, let position {
                    session.perform(.seek, position)
                    self.position = nil
                }
            }
            .controlSize(.small).disabled(track.duration <= 0).accessibilityLabel("Playback position")
            Text(Playback.clock(track.duration))
        }
        .monospacedDigit().font(.caption).foregroundStyle(.secondary)
        .onChange(of: session.queue.current?.key) { position = nil }
    }
}

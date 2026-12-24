import SwiftUI

struct ListeningView: View {
    let session: MusicSession
    let browse: () -> Void

    var body: some View {
        ZStack {
            RadialGradient(colors: [.indigo.opacity(0.18), .clear],
                           center: UnitPoint(x: 0.5, y: 0.34), startRadius: 8, endRadius: 430)
            if session.playback.title.isEmpty || !session.onMusicSite {
                VStack(spacing: 14) {
                    Image(nsImage: NSApplication.shared.applicationIconImage)
                        .resizable().frame(width: 124, height: 124)
                    Text("Lunely").font(.system(size: 38, weight: .semibold, design: .rounded))
                    Text("Search the sidebar or choose a track in YouTube Music.")
                        .foregroundStyle(.secondary)
                    Button("Open YouTube Music", action: browse)
                        .buttonStyle(.borderedProminent).controlSize(.large).padding(.top, 10)
                    Text("Sign in on Google’s page to use your library and Premium benefits.")
                        .font(.caption).foregroundStyle(.secondary).padding(.top, 8)
                }
            } else {
                GeometryReader { geometry in
                    let side = min(380, max(148, geometry.size.height - 305))
                    VStack(spacing: 20) {
                        Artwork(address: session.playback.image, side: side)
                            .shadow(color: .black.opacity(0.18), radius: 20, y: 12)
                            .padding(.bottom, 6)
                        TrackLabel(track: session.playback, compact: false)
                        Timeline(session: session)
                        HStack(spacing: 30) {
                            PinControl(session: session)
                            Transport(session: session, compact: false)
                            Button("Show YouTube Music", systemImage: "rectangle.on.rectangle", action: browse)
                                .help("Show YouTube Music")
                        }
                        Volume(session: session).frame(width: 180)
                    }
                    .frame(width: 430)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }.buttonStyle(.plain).labelStyle(.iconOnly)
    }
}

struct CompactPlayer: View {
    let session: MusicSession
    let expand: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            Button(action: expand) {
                HStack(spacing: 12) {
                    Artwork(address: session.playback.image, side: 48)
                    TrackLabel(track: session.playback, compact: true)
                }
            }.help("Now Playing")
            .frame(maxWidth: .infinity, alignment: .leading)
            Transport(session: session, compact: true)
            HStack(spacing: 20) {
                PinControl(session: session)
                Volume(session: session).frame(width: 112)
            }.frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, 20).padding(.vertical, 12)
        .buttonStyle(.plain).labelStyle(.iconOnly).background(.bar)
    }
}

private struct TrackLabel: View {
    let track: Playback
    let compact: Bool
    var body: some View {
        VStack(alignment: compact ? .leading : .center, spacing: 4) {
            Text(track.title).font(compact ? .headline : .title2.bold())
            Text(track.artist).font(compact ? .caption : .title3).foregroundStyle(.secondary)
        }.lineLimit(1).help(track.title)
    }
}

private struct Artwork: View {
    let address: String
    let side: CGFloat

    var body: some View {
        AsyncImage(url: MusicSite.cover(address)) { phase in
            if let image = phase.image {
                image.resizable().scaledToFill()
            } else {
                LinearGradient(colors: [.indigo, .purple.opacity(0.5)], startPoint: .top, endPoint: .bottomTrailing)
                    .overlay {
                        Image(systemName: "moon.stars.fill").font(.system(size: side * 0.32))
                            .foregroundStyle(.white.opacity(0.85))
                    }
            }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: min(16, side * 0.16), style: .continuous))
        .accessibilityHidden(true)
    }
}

private struct PinControl: View {
    let session: MusicSession
    var body: some View {
        if let track = session.playback.pin {
            let pinned = session.pins.contains { $0.id == track.id }
            Button(pinned ? "Unpin" : "Pin to this Mac", systemImage: pinned ? "pin.fill" : "pin") {
                session.togglePin(track)
            }
            .foregroundStyle(pinned ? Color.indigo : .secondary)
            .help(pinned ? "Unpin" : "Pin to this Mac")
        }
    }
}

private struct Transport: View {
    let session: MusicSession
    let compact: Bool
    var body: some View {
        HStack(spacing: compact ? 18 : 28) {
            Button("Previous", systemImage: "backward.fill") { session.perform(.previous) }
            Button(session.playback.playing ? "Pause" : "Play",
                   systemImage: session.playback.playing ? "pause.fill" : "play.fill") {
                session.perform(.toggle)
            }.font(.system(size: compact ? 22 : 34)).frame(width: compact ? 30 : 44)
            Button("Next", systemImage: "forward.fill") { session.perform(.next) }
        }.font(.system(size: compact ? 15 : 21))
    }
}

private struct Volume: View {
    let session: MusicSession
    var body: some View {
        HStack {
            Image(systemName: session.playback.volume == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill")
                .foregroundStyle(.secondary)
            Slider(value: Binding(get: { session.playback.volume }, set: { session.perform(.volume, $0) }))
                .controlSize(.small).accessibilityLabel("Volume")
        }
    }
}

private struct Timeline: View {
    let session: MusicSession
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
        .onChange(of: track.link) { position = nil }
    }
}

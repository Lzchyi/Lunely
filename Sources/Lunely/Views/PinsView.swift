import SwiftUI

struct PinsView: View {
    let session: MusicSession
    let open: (URL) -> Void

    var body: some View {
        if session.pins.isEmpty {
            ContentUnavailableView("No pinned tracks", systemImage: "pin",
                description: Text("Use the pin in Now Playing to keep a track on this Mac."))
        } else {
            List(session.pins) { track in
                HStack(spacing: 16) {
                    Button { open(track.url) } label: {
                        HStack(spacing: 16) {
                            Image(systemName: track.id == session.playback.pin?.id ? "waveform" : "play.fill")
                                .foregroundStyle(.indigo).frame(width: 26)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(track.title).font(.headline)
                                Text(track.artist).foregroundStyle(.secondary)
                            }.lineLimit(1)
                        }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                    Button("Unpin", systemImage: "pin.slash") { session.togglePin(track) }
                        .labelStyle(.iconOnly).buttonStyle(.borderless).help("Unpin")
                }.padding(.vertical, 8)
            }.listStyle(.inset)
        }
    }
}

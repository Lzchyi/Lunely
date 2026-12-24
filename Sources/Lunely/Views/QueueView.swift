import SwiftUI

struct QueueView: View {
    @Environment(MusicSession.self) private var session

    var body: some View {
        let queue = session.queue
        VStack(spacing: 0) {
            HStack {
                Text("Up Next").font(.title2.bold())
                Spacer()
                Button("Clear") { session.clearUpcoming() }
                    .disabled(!queue.hasNext)
            }.padding()
            if queue.current == nil {
                ContentUnavailableView("Empty Queue", systemImage: "list.bullet")
            } else {
                List {
                    ForEach(queue.index..<queue.songs.count, id: \.self) { index in
                        let song = queue.songs[index]
                        HStack {
                            Button { session.select(index) } label: {
                                HStack {
                                    Cover(item: song, radius: 4).frame(width: 36, height: 36)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(song.title).font(.callout.weight(.medium))
                                        Text(song.subtitle).font(.caption).foregroundStyle(.secondary)
                                    }.lineLimit(1)
                                    Spacer()
                                }.contentShape(Rectangle())
                            }.buttonStyle(.plain)
                            if index == queue.index {
                                Image(systemName: "waveform").foregroundStyle(.indigo)
                            } else {
                                Button("Remove", systemImage: "xmark") { session.removeUpcoming(index) }
                                    .buttonStyle(.borderless).labelStyle(.iconOnly)
                            }
                        }.padding(.vertical, 4)
                    }
                }.listStyle(.inset)
            }
        }
    }
}

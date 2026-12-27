import SwiftUI

struct QueueView: View {
    @Environment(MusicSession.self) private var session

    @State private var history = false

    var body: some View {
        let queue = session.queue
        @Bindable var session = session
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text("Up Next").font(.title2.bold())
                Spacer()
                Button("Shuffle", systemImage: "shuffle") { session.toggleShuffle() }
                    .foregroundStyle(queue.shuffled ? Color.accentColor : .secondary)
                    .disabled(!queue.shuffled && queue.upcoming.count < 2)
                    .help(queue.shuffled ? "Restore original order" : "Shuffle upcoming tracks")
                Button("Repeat \(queue.repeatMode.rawValue)", systemImage: queue.repeatMode == .one ? "repeat.1" : "repeat") {
                    session.cycleRepeat()
                }
                .foregroundStyle(queue.repeatMode == .off ? Color.secondary : .accentColor)
                .help("Repeat \(queue.repeatMode.rawValue)")
                Menu("Queue options", systemImage: "ellipsis.circle") {
                    Toggle("Autoplay similar songs", isOn: $session.autoplay)
                    Divider()
                    Button("Clear Up Next") { session.clearUpcoming() }.disabled(!queue.hasNext)
                }.menuStyle(.borderlessButton).fixedSize()
            }
            .labelStyle(.iconOnly).buttonStyle(.plain).padding()
            if queue.current == nil {
                ContentUnavailableView("Empty Queue", systemImage: "list.bullet")
            } else {
                List {
                    if queue.index > 0 {
                        DisclosureGroup("History (\(queue.index))", isExpanded: $history) {
                            ForEach(Array(queue.entries.prefix(queue.index).enumerated().reversed()), id: \.element.id) { i, entry in
                                row(entry.song, index: i, current: false)
                            }
                        }
                    }
                    if let song = queue.current { row(song, index: queue.index, current: true) }
                    ForEach(Array(queue.upcoming.enumerated()), id: \.element.id) { offset, entry in
                        row(entry.song, index: queue.index + 1 + offset, current: false)
                    }
                    .onMove { offsets, destination in
                        session.moveUpcoming(from: offsets, to: destination)
                    }
                }.listStyle(.inset)
                if session.autoplay {
                    Label(queue.repeatMode == .off ? "Autoplay similar songs" : "Autoplay paused during repeat",
                          systemImage: "infinity").font(.caption).foregroundStyle(.secondary).padding(10)
                }
            }
        }
    }

    private func row(_ song: CatalogItem, index: Int, current: Bool) -> some View {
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
            if current {
                Image(systemName: "waveform").foregroundStyle(.indigo)
            } else if index > session.queue.index {
                Image(systemName: "line.3.horizontal").foregroundStyle(.tertiary).help("Drag to reorder")
                Button("Remove", systemImage: "xmark") { session.removeUpcoming(index) }
                    .buttonStyle(.borderless).labelStyle(.iconOnly)
            }
        }.padding(.vertical, 4)
    }
}

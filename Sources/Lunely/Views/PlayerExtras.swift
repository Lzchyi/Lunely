import SwiftUI

struct SearchSuggestions: View {
    @Environment(MusicSession.self) private var session
    @AppStorage("onlineSuggestions") private var online = false
    @State private var suggestions = [String]()
    let text: String
    let submit: (String) -> Void

    private var query: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var local: [String] {
        let library = session.library
        var names = library.pins.flatMap { [$0.title, $0.artist] }
        names += library.collections.map(\.title)
        names += session.queue.entries.suffix(100).flatMap { [$0.song.title, $0.song.subtitle] }
        return names.filter { $0.localizedStandardContains(query) }
    }

    private var hits: [String] {
        var seen: Set<String> = [query.lowercased()]
        return Array((local + (online ? suggestions : [])).filter {
            !$0.isEmpty && seen.insert($0.lowercased()).inserted
        }.prefix(5))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            ForEach(hits, id: \.self) { name in
                Button { submit(name) } label: {
                    Label(name, systemImage: "magnifyingglass").lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 15)
        .task(id: online ? query : "") {
            suggestions = []
            guard online, (2...160).contains(query.count) else { return }
            do {
                try await Task.sleep(for: .milliseconds(320))
                let page = try await session.catalog.load(.search(query, nil))
                try Task.checkCancellation()
                suggestions = page.shelves.flatMap(\.items).prefix(10).map(\.title)
            } catch { /* Local matches are still useful offline. */ }
        }
    }
}

struct SleepMenu: View {
    let session: MusicSession
    var body: some View {
        Menu(session.sleep.label) {
            Button("End of This Song") { session.sleep.afterSong() }
                .disabled(session.queue.current == nil)
            ForEach([15, 30, 45, 60, 90, 120], id: \.self) { minutes in
                Button("\(minutes) minutes") { session.sleepAfter(minutes: minutes) }
            }
            if session.sleep.deadline != nil || session.sleep.endOfSong {
                Divider()
                Button("Cancel Timer") { session.sleep.cancel() }
            }
        }
    }
}

struct MiniWindowOptions: NSViewRepresentable {
    var everywhere: Bool

    final class Hook: NSView {
        var everywhere = false { didSet { apply() } }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            apply()
        }
        func apply() {
            guard let window else { return }
            var behavior = window.collectionBehavior
            if everywhere {
                behavior.remove(.moveToActiveSpace)
                behavior.insert(.canJoinAllSpaces)
            } else { behavior.remove(.canJoinAllSpaces) }
            if behavior != window.collectionBehavior { window.collectionBehavior = behavior }
        }
    }

    func makeNSView(context: Context) -> Hook { Hook() }
    func updateNSView(_ view: Hook, context: Context) { view.everywhere = everywhere }
}

struct MiniSeek: View {
    @Environment(MusicSession.self) private var session
    var fill: Color?
    @State private var preview: Double?
    @State private var hover = false

    var body: some View {
        let track = session.playback
        let duration = max(track.duration, 1)
        let elapsed = preview ?? track.elapsed
        GeometryReader { proxy in
            let width = max(1, proxy.size.width)
            ZStack(alignment: .leading) {
                Capsule().fill(.secondary.opacity(0.23))
                Capsule().fill(fill ?? session.artwork.tint)
                    .frame(width: min(1, max(0, elapsed / duration)) * width)
            }
            .frame(height: hover || preview != nil ? 5 : 3)
            .frame(maxHeight: .infinity).contentShape(Rectangle())
            .onHover { hover = $0 }
            .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                preview = max(0, min(1, value.location.x / width)) * duration
            }.onEnded { _ in
                if let preview { session.perform(.seek, preview) }
                preview = nil
            })
        }
        .frame(height: 12)
        .accessibilityElement()
        .accessibilityLabel("Song position")
        .accessibilityValue(Playback.clock(elapsed))
        .accessibilityAdjustableAction { direction in
            session.perform(.seek, elapsed + (direction == .increment ? 5 : -5))
        }
        .help(Playback.clock(elapsed) + " / " + Playback.clock(duration))
        .disabled(track.duration <= 0 || session.isLoading)
    }
}

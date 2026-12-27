import SwiftUI

enum LyricsViewerMode { case windowed, fullScreen }

struct LyricsWindowCommands: View {
    let session: MusicSession
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Windowed Lyrics") { show(.windowed) }
            .keyboardShortcut("y", modifiers: [.control, .command])
        Button("Full Screen Lyrics") { show(.fullScreen) }
            .keyboardShortcut("y", modifiers: [.shift, .command])
    }

    private func show(_ mode: LyricsViewerMode) {
        session.lyricsViewerRequest = mode
        openWindow(id: "lyricsViewer")
    }
}

struct LyricsViewerButton: View {
    @Environment(MusicSession.self) private var session

    var body: some View {
        Menu("Open Lyrics", systemImage: "macwindow") {
            LyricsWindowCommands(session: session)
        }
        .labelStyle(.iconOnly).menuStyle(.borderlessButton).fixedSize()
        .help("Open windowed or full screen lyrics")
    }
}

struct LyricsViewer: View {
    @Environment(MusicSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openWindow) private var openWindow
    @State private var mode = LyricsViewerMode.windowed
    @State private var lyricsOnly = false
    @State private var choosing = false

    var body: some View {
        GeometryReader { proxy in
            if let song = session.queue.current {
                let width = min(proxy.size.width * 0.85, 1620)
                let side = min(width * 0.39, proxy.size.height - 256, 560)
                let size = min(54, max(24, width * 0.035))
                HStack(spacing: width * 0.095) {
                    if !lyricsOnly {
                        LyricsPlayer(song: song, side: side)
                    }
                    words(size: size, height: proxy.size.height)
                        .id(session.lyrics.revision)
                        .frame(maxWidth: lyricsOnly ? min(1000, width * 0.87) : .infinity, maxHeight: .infinity)
                }
                .frame(width: width)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ContentUnavailableView {
                    Label("Nothing Playing", systemImage: "music.note")
                } actions: {
                    Button("Choose a Song") {
                        openWindow(id: "player", value: "main")
                        dismiss()
                    }
                }
            }
        }
        .frame(minWidth: 640, minHeight: 450)
        .background { LyricsBackdrop().ignoresSafeArea() }
        .overlay(alignment: .topTrailing) { controls }
        .background(LyricsWindowBridge(session: session, mode: $mode))
        .preferredColorScheme(.dark)
        .onAppear { session.lyrics.viewerVisible = true }
        .onDisappear { session.lyrics.viewerVisible = false }
    }

    private var controls: some View {
        HStack(spacing: 20) {
            if session.queue.current != nil {
                LyricTools().help("Lyrics Options")
                Button("Lyrics Sources", systemImage: "slider.horizontal.3") { choosing.toggle() }
                    .help("Lyrics Sources")
                    .popover(isPresented: $choosing) { LyricsSourcePopover() }
                Button(lyricsOnly ? "Show Player" : "Lyrics Only",
                       systemImage: lyricsOnly ? "rectangle.split.2x1" : "text.alignleft") {
                    lyricsOnly.toggle()
                }.help(lyricsOnly ? "Show Player" : "Lyrics Only")
            }
            Button(mode == .fullScreen ? "Windowed Lyrics" : "Full Screen Lyrics",
                   systemImage: mode == .fullScreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right") {
                session.lyricsViewerRequest = mode == .fullScreen ? .windowed : .fullScreen
            }
            .help(mode == .fullScreen ? "Windowed Lyrics (⌃⌘Y)" : "Full Screen Lyrics (⇧⌘Y)")
            Button("Close Lyrics", systemImage: "xmark") { dismiss() }
                .keyboardShortcut(.cancelAction).help("Close Lyrics (Esc)")
        }
        .labelStyle(.iconOnly).buttonStyle(.plain).font(.system(size: 16, weight: .medium))
        .foregroundStyle(.white.opacity(0.78))
        .padding(.horizontal, 28).padding(.vertical, 20)
    }

    @ViewBuilder private func words(size: CGFloat, height: CGFloat) -> some View {
        let lyrics = session.lyrics
        if let match = lyrics.match {
            if match.instrumental {
                ContentUnavailableView("Instrumental", systemImage: "music.note")
            } else if match.lines.isEmpty {
                ScrollView {
                    Text(match.plain).font(.system(size: size * 0.84, weight: .semibold))
                        .lineSpacing(size * 0.35).frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, height * 0.17)
                }
                .scrollIndicators(.hidden).mask(LyricsFade())
            } else {
                TimedLyrics(lines: match.lines, follow: true, delay: lyrics.delay, viewerSize: size)
                    .contentMargins(.vertical, height * 0.41, for: .scrollContent)
            }
        } else if !lyrics.enabled {
            ContentUnavailableView {
                Label("Show Lyrics", systemImage: "quote.bubble")
            } description: {
                Text("Choose a source or import a local file from Lyrics Options.")
            } actions: {
                Button("Choose Sources") { choosing = true }
            }
        } else if let message = lyrics.message {
            ContentUnavailableView {
                Label(message, systemImage: "quote.bubble")
            } actions: { Button("Try Again") { lyrics.reload() } }
        } else {
            ProgressView("Finding lyrics…")
        }
    }
}

struct LyricsFade: View {
    var body: some View {
        LinearGradient(stops: [.init(color: .clear, location: 0.1), .init(color: .black, location: 0.24),
                               .init(color: .black, location: 0.77), .init(color: .clear, location: 1)],
                       startPoint: .top, endPoint: .bottom)
    }
}

private struct LyricsPlayer: View {
    @Environment(MusicSession.self) private var session
    let song: CatalogItem
    let side: CGFloat

    var body: some View {
        VStack(spacing: 0) {
            Cover(item: song, radius: side * 0.045, grid: true)
                .frame(width: side, height: side)
                .shadow(color: .black.opacity(0.32), radius: 24, y: 14)
            VStack(alignment: .leading, spacing: 5) {
                Text(song.title).font(.system(size: min(29, max(19, side * 0.065)), weight: .bold))
                Text(song.subtitle).font(.system(size: min(22, max(15, side * 0.048)), weight: .medium))
                    .foregroundStyle(.white.opacity(0.7))
            }
            .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 24)
            MiniSeek(fill: .white).id(song.key).padding(.top, 14)
            HStack {
                Text(Playback.clock(session.playback.elapsed))
                Spacer()
                Text(Playback.clock(session.playback.duration))
            }
            .font(.callout.monospacedDigit()).foregroundStyle(.white.opacity(0.7))
            Transport(compact: false).buttonStyle(.plain).labelStyle(.iconOnly).padding(.top, 12)
        }
        .frame(width: side)
    }
}

private struct LyricsBackdrop: View {
    @Environment(MusicSession.self) private var session
    @State private var colors = [Color]()

    var body: some View {
        let artwork = session.artwork
        ZStack {
            if colors.count == 9 {
                MeshGradient(width: 3, height: 3, points: [
                    [0, 0], [0.5, 0], [1, 0],
                    [0, 0.5], [0.45, 0.56], [1, 0.5],
                    [0, 1], [0.5, 1], [1, 1]
                ], colors: colors)
                .saturation(1.25)
            } else {
                Rectangle().fill(artwork.tint.gradient)
            }
            LinearGradient(colors: [.black.opacity(0.38), .black.opacity(0.71)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        }
        .allowsHitTesting(false)
        .onChange(of: artwork.image, initial: true) { colors = palette(from: artwork.image) }
    }

    // Sample once per cover. No second download or full-screen blur pass.
    private func palette(from image: NSImage?) -> [Color] {
        guard let source = image?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return [] }
        var pixels = [UInt8](repeating: 0, count: 36)
        return pixels.withUnsafeMutableBytes { bytes in
            guard let context = CGContext(data: bytes.baseAddress, width: 3, height: 3, bitsPerComponent: 8,
                bytesPerRow: 12, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return [] }
            context.interpolationQuality = .high
            context.draw(source, in: CGRect(x: 0, y: 0, width: 3, height: 3))
            return stride(from: 0, to: 36, by: 4).map { offset in
                Color(red: Double(bytes[offset]) / 255, green: Double(bytes[offset + 1]) / 255,
                      blue: Double(bytes[offset + 2]) / 255)
            }
        }
    }
}

// SwiftUI can reuse a closed window. Consume each request once the window
// is visible, then follow any mode changes made with the green button.
private struct LyricsWindowBridge: NSViewRepresentable {
    let session: MusicSession
    @Binding var mode: LyricsViewerMode

    final class Hook: NSView {
        var bridge: LyricsWindowBridge?
        private var transitioning = false

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            let center = NotificationCenter.default
            center.removeObserver(self)
            transitioning = false
            guard let window else { return }
            center.addObserver(self, selector: #selector(becameKey(_:)), name: NSWindow.didBecomeKeyNotification, object: window)
            for name in [NSWindow.willEnterFullScreenNotification, NSWindow.willExitFullScreenNotification] {
                center.addObserver(self, selector: #selector(willChangeMode(_:)), name: name, object: window)
            }
            for name in [NSWindow.didEnterFullScreenNotification, NSWindow.didExitFullScreenNotification] {
                center.addObserver(self, selector: #selector(didChangeMode(_:)), name: name, object: window)
            }
            sync()
        }

        @objc private func becameKey(_ note: Notification) { sync() }
        @objc private func willChangeMode(_ note: Notification) { transitioning = true }
        @objc private func didChangeMode(_ note: Notification) {
            transitioning = false
            sync()
        }

        func sync() {
            DispatchQueue.main.async { [weak self] in
                guard let self, !transitioning, let bridge, let window, window.isVisible else { return }
                let actual: LyricsViewerMode = window.styleMask.contains(.fullScreen) ? .fullScreen : .windowed
                if bridge.mode != actual { bridge.mode = actual }
                guard let request = bridge.session.lyricsViewerRequest else { return }
                bridge.session.lyricsViewerRequest = nil
                if actual != request { window.toggleFullScreen(nil) }
            }
        }
    }

    func makeNSView(context: Context) -> Hook { Hook() }
    func updateNSView(_ nsView: Hook, context: Context) {
        nsView.bridge = self
        if session.lyricsViewerRequest != nil { nsView.sync() }
    }
}

import SwiftUI

struct LyricsPreferences: View {
    @Environment(MusicSession.self) private var session

    var body: some View {
        @Bindable var lyrics = session.lyrics
        VStack(alignment: .leading, spacing: 10) {
            Text("Lyrics Sources").font(.headline)
            Text("Visible lyrics use enabled services. Searches send title and artist, including alternate spellings. LRCLIB can also receive a selected record ID.")
            Toggle("LRCLIB", isOn: $lyrics.lrclib)
            Toggle("AMLL multilingual index", isOn: $lyrics.community)
            Text("Search public aliases on this Mac. GitHub provides the index and receives a matched catalog ID.")
                .font(.callout).foregroundStyle(.secondary)
            Toggle("AMLL via NetEase (网易云音乐)", isOn: $lyrics.amll)
            Text("NetEase finds the song. GitHub receives its NetEase ID for AMLL lyrics.")
                .font(.callout).foregroundStyle(.secondary)
            Toggle("lyrics.ovh · Plain text fallback", isOn: $lyrics.ovh)
            Divider()
            Toggle("Prefer AMLL word timing and translations", isOn: $lyrics.preferTimed)
                .disabled(!lyrics.amll && !lyrics.community)
            Toggle("Show available translations", isOn: $lyrics.translations)
            Toggle("Show lyrics in the menu bar", isOn: $lyrics.menu)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct LyricsSourcePopover: View {
    var body: some View {
        ScrollView { LyricsPreferences().padding(20) }
            .frame(width: 355, height: 410)
    }
}

struct LyricsView: View {
    @Environment(MusicSession.self) private var session
    @State private var choosing = false
    @State private var follow = true
    @State private var timing = false

    var body: some View {
        @Bindable var lyrics = session.lyrics
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Lyrics").font(.title2.bold())
                Spacer()
                if lyrics.match?.lines.isEmpty == false {
                    Toggle("Follow", isOn: $follow).toggleStyle(.button).controlSize(.small)
                }
                LyricsViewerButton()
                Button("Lyrics Sources", systemImage: "slider.horizontal.3") { choosing.toggle() }
                    .labelStyle(.iconOnly).buttonStyle(.borderless).help("Lyrics Sources")
                    .popover(isPresented: $choosing) { LyricsSourcePopover() }
                LyricTools()
            }.padding()
            Divider()
            if !lyrics.enabled && lyrics.match == nil {
                ContentUnavailableView {
                    Label("Show Lyrics", systemImage: "quote.bubble")
                } description: {
                    Text("Choose which services can receive the title and artist.")
                } actions: {
                    Button("Choose Sources") { choosing = true }.buttonStyle(.borderedProminent)
                }
            } else if session.queue.current == nil {
                ContentUnavailableView("Choose a Song", systemImage: "music.note")
            } else if let match = lyrics.match {
                if match.instrumental {
                    ContentUnavailableView("Instrumental", systemImage: "music.note")
                } else if !match.lines.isEmpty {
                    TimedLyrics(lines: match.lines, follow: follow, delay: lyrics.delay)
                } else {
                    ScrollView {
                        Text(match.plain).font(.title3.weight(.medium)).lineSpacing(6)
                            .frame(maxWidth: .infinity, alignment: .leading).padding()
                    }
                }
                Divider()
                HStack {
                    if let url = match.source.website {
                        Link("Lyrics from \(match.source.rawValue)", destination: url)
                    } else { Text("Local") }
                    Spacer()
                    if !match.lines.isEmpty {
                        Button("Adjust timing", systemImage: "clock") { timing.toggle() }
                            .labelStyle(.iconOnly).help("Adjust timing")
                            .popover(isPresented: $timing) {
                                VStack(spacing: 12) {
                                    Text("Lyrics delay for this song").font(.headline)
                                    Stepper("\(lyrics.delay, specifier: "%.2f") s", value: $lyrics.delay, in: -10...10, step: 0.25)
                                        .monospacedDigit()
                                    Button("Reset") { lyrics.delay = 0 }.disabled(lyrics.delay == 0)
                                }.padding().frame(width: 220)
                            }
                    }
                }.font(.caption).padding(12)
            } else if let message = lyrics.message {
                ContentUnavailableView {
                    Label(message, systemImage: "quote.bubble")
                } actions: { Button("Try Again") { lyrics.reload() } }
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onAppear { lyrics.panel = true }
        .onDisappear { lyrics.panel = false }
    }
}

struct HighlightedLine: View {
    @Environment(MusicSession.self) private var session
    let line: LyricLine
    var highlightColor = Color.accentColor

    var body: some View {
        if line.words.isEmpty {
            Text(line.text)
        } else {
            TimelineView(.animation(minimumInterval: 0.08, paused: !session.playback.playing)) { context in
                let drift = session.playback.playing ? min(0.75, max(0, context.date.timeIntervalSince(session.playbackDate))) : 0
                let time = session.playback.elapsed + drift - session.lyrics.delay
                Text(highlight(at: time))
            }
        }
    }

    private func highlight(at seconds: Double) -> AttributedString {
        var attributed = AttributedString(line.text)
        if let range = line.activeWord(at: seconds), let match = Range(range, in: attributed) {
            attributed[match].foregroundColor = highlightColor
        }
        return attributed
    }
}

struct TimedLyrics: View {
    @Environment(MusicSession.self) private var session
    let lines: [LyricLine]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let follow: Bool
    let delay: Double
    var viewerSize: CGFloat?
    @State private var browsing = false

    var body: some View {
        let active = lines.lastIndex { $0.time + delay <= session.playback.elapsed }
        let target = follow && !browsing ? (active ?? 0) : nil
        let large = viewerSize != nil
        let size = viewerSize ?? 18
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: large ? size * 0.8 : 14) {
                    ForEach(lines.indices, id: \.self) { index in
                        row(lines[index], active: index == active, size: size).id(index)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(large ? 4 : 16)
            }
            .scrollIndicators(large ? .hidden : .automatic)
            .mask { if large { LyricsFade() } else { Color.black } }
            .onScrollPhaseChange { _, phase in
                if large, phase == .interacting { browsing = true }
            }
            .onGeometryChange(for: CGSize.self) { large ? $0.size : .zero } action: { _ in
                // Resizing or hiding the player can rewrap a paused line.
                if large, let target { proxy.scrollTo(target, anchor: .center) }
            }
            .onChange(of: target, initial: true) { previous, current in
                if let current {
                    withAnimation(reduceMotion || previous == nil ? nil : .easeInOut(duration: large ? 0.42 : 0.25)) {
                        proxy.scrollTo(current, anchor: .center)
                    }
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if browsing {
                    Button("Resume Sync", systemImage: "scope") { browsing = false }
                        .buttonStyle(.bordered).padding(.bottom, 32)
                }
            }
        }
    }

    private func row(_ line: LyricLine, active: Bool, size: CGFloat) -> some View {
        let large = viewerSize != nil
        let target = max(0, line.time + delay)
        return Button {
            browsing = false
            session.perform(.seek, target)
        } label: {
            VStack(alignment: .leading, spacing: large ? 8 : 4) {
                if active {
                    HighlightedLine(line: line, highlightColor: large ? .white : .accentColor)
                        .foregroundStyle(large && !line.words.isEmpty ? Color.white.opacity(0.72) : Color.primary)
                } else { Text(line.text) }
                if session.lyrics.translations, let translation = line.translation {
                    Text(translation)
                        .font(large ? .system(size: size * 0.58, weight: .medium) : .callout)
                        .foregroundStyle(large ? Color.white.opacity(0.78) : Color.secondary)
                }
            }
            .font(large ? .system(size: size, weight: .bold) : .title2.bold())
            .multilineTextAlignment(.leading)
            .foregroundStyle(large || active ? Color.primary : Color.secondary)
            .opacity(large && !active ? 0.46 : 1)
            .animation(large && !reduceMotion ? .easeOut(duration: 0.3) : nil, value: active)
            .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help("Jump to \(Playback.clock(target))")
        .disabled(session.isLoading || target >= session.playback.duration)
    }
}

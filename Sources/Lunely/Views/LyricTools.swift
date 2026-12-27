import SwiftUI
import Translation
import UniformTypeIdentifiers

extension Lyrics {
    static func imported(_ data: Data, extension ext: String) -> LyricMatch? {
        guard data.count <= 2_000_000 else { return nil }
        let lines: [LyricLine]
        switch ext.lowercased() {
        case "lrc":
            guard let text = String(data: data, encoding: .utf8) else { return nil }
            lines = LyricLine.parse(text)
        case "ttml": lines = TimedText.parse(data)
        default: return nil
        }
        guard !lines.isEmpty, lines.count <= 5000 else { return nil }
        return LyricMatch(source: .local, lines: lines)
    }

    static func readFile(_ url: URL) async throws -> LyricMatch {
        let granted = url.startAccessingSecurityScopedResource()
        defer { if granted { url.stopAccessingSecurityScopedResource() } }
        guard try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        guard let data = try file.read(upToCount: 2_000_001),
              let result = imported(data, extension: url.pathExtension) else { throw CocoaError(.fileReadCorruptFile) }
        return result
    }
}

struct LyricTools: View {
    @Environment(MusicSession.self) private var session
    @State private var finding = false
    @State private var translating = false
    @State private var fileTicket: UUID?
    @State private var importing = false
    @State private var problem = false

    var body: some View {
        let lyrics = session.lyrics
        Menu("Lyrics Options", systemImage: "ellipsis.circle") {
            if let song = session.queue.current {
                Button("Find Other Lyrics…") { finding = true }
                Button("Import LRC or TTML…") { fileTicket = lyrics.revision; importing = true }
                if lyrics.match?.lines.isEmpty == false {
                    Button("Translate on This Mac…") { translating = true }
                }
                Divider()
                if lyrics.remembered {
                    Button("Forget Correction") { lyrics.forget() }
                } else if lyrics.match != nil && lyrics.canRemember {
                    Button("Remember for This Song") { lyrics.remember() }
                }
                Button("Mark as Instrumental") {
                    lyrics.use(LyricMatch(source: .local, instrumental: true), remember: true)
                }.disabled(song.kind != .song)
                Button("Use Automatic Match") { lyrics.forget() }
            }
        }
        .menuStyle(.borderlessButton).fixedSize().labelStyle(.iconOnly)
        .disabled(session.queue.current == nil)
        .sheet(isPresented: $finding) {
            if let song = session.queue.current { LyricPicker(song: song, lyrics: lyrics) }
        }
        .sheet(isPresented: $translating) {
            if let result = lyrics.match {
                TranslateLyrics(lines: result.lines, lyrics: lyrics, ticket: lyrics.revision)
            }
        }
        .onChange(of: lyrics.revision) { finding = false; translating = false }
        .fileImporter(isPresented: $importing,
                      allowedContentTypes: ["lrc", "ttml"].compactMap { UTType(filenameExtension: $0) }) {
            selection in
            guard case .success(let url) = selection, let ticket = fileTicket else { return }
            Task {
                let match = try? await Lyrics.readFile(url)
                guard lyrics.revision == ticket else { return }
                if let match { lyrics.use(match, remember: false) } else { problem = true }
            }
        }
        .alert("Choose a valid UTF-8 LRC or TTML file up to 2 MB.", isPresented: $problem) {}
    }
}

private struct LyricPicker: View {
    let song: CatalogItem
    let lyrics: LyricSession
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var artist = ""
    @State private var rows = [LyricRecord]()
    @State private var remember = false
    @State private var task: Task<Void, Never>?
    @State private var status = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Find Other Lyrics").font(.title2.bold())
            if lyrics.lrclib {
                Text("Search LRCLIB by title and artist. Check the duration before choosing a version.")
                    .foregroundStyle(.secondary)
                HStack {
                    TextField("Song", text: $title)
                    TextField("Artist", text: $artist)
                    Button("Search", action: search).keyboardShortcut(.defaultAction)
                        .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                List(Array(rows.enumerated()), id: \.offset) { _, record in
                    Button { choose(record) } label: {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(record.trackName).fontWeight(.medium)
                                Text([record.artistName, record.albumName].compactMap { $0 }.joined(separator: " · "))
                                    .font(.caption).foregroundStyle(.secondary)
                            }.lineLimit(1)
                            Spacer()
                            Text(record.hasWordSync == true ? "Words" : record.synced ? "Lines" :
                                record.instrumental ? "Instrumental" : "Plain").font(.caption)
                            Text(record.duration.map(Playback.clock) ?? "—").monospacedDigit()
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }.overlay { if rows.isEmpty && status.isEmpty { Text("Try another spelling or language.").foregroundStyle(.secondary) } }
                Text(status).font(.callout)
            } else {
                Text("Enable LRCLIB in Lyrics Sources to search by title and artist.")
            }
            HStack {
                Toggle("Remember for this song", isOn: $remember).disabled(!lyrics.hasOwner)
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(22).frame(width: 490, height: lyrics.lrclib ? 410 : 180)
        .onAppear { title = song.title; artist = song.subtitle }
        .onDisappear { task?.cancel() }
    }

    private func search() {
        task?.cancel()
        rows = []
        status = "Searching…"
        let query = CatalogItem(key: song.key, kind: .song, title: String(title.prefix(250)),
                                subtitle: String(artist.prefix(250)))
        task = Task {
            do {
                let found = try await Lyrics.records(query)
                guard !Task.isCancelled, lyrics.lrclib else { return }
                rows = found.filter(\.available)
                status = rows.isEmpty ? "No candidates found." : ""
            } catch {
                if !Task.isCancelled { status = "Search unavailable. Try again later." }
            }
        }
    }

    private func choose(_ record: LyricRecord) {
        task?.cancel()
        status = "Loading…"
        let ticket = lyrics.revision
        task = Task {
            var result = record.match
            if result == nil, let id = record.id { result = try? await Lyrics.byID(id) }
            guard !Task.isCancelled, lyrics.revision == ticket, lyrics.lrclib else { return }
            guard let result else { status = "Try a different version."; return }
            lyrics.use(result, remember: remember)
            dismiss()
        }
    }
}

private struct TranslateLyrics: View {
    let lines: [LyricLine]
    let lyrics: LyricSession
    let ticket: UUID
    @Environment(\.dismiss) private var dismiss
    @State private var language = Locale.current.language.languageCode?.identifier ?? "en"
    @State private var configuration: TranslationSession.Configuration?
    @State private var failure = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Translate Lyrics").font(.title2.bold())
            Text("Apple translates this song on your Mac. A language pack may need to download.")
                .foregroundStyle(.secondary)
            Picker("Translate to", selection: $language) {
                ForEach(Array(Set(["en", "zh-Hans", "zh-Hant", "ja", "ko", "fr", "es", "de", "it", "pt", "id",
                                   Locale.current.language.languageCode?.identifier ?? "en"])).sorted(), id: \.self) { code in
                    Text(Locale.current.localizedString(forIdentifier: code) ?? code).tag(code)
                }
            }.disabled(configuration != nil)
            if failure { Text("This language pair couldn’t be translated. Try another language.") }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                if configuration != nil { ProgressView().controlSize(.small) }
                else {
                    Button("Translate") {
                        failure = false
                        configuration = .init(source: nil, target: Locale.Language(identifier: language))
                    }.keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(22).frame(width: 370)
        .translationTask(configuration) { @Sendable translator in
            do {
                var values = Array(repeating: "", count: lines.count)
                for start in stride(from: 0, to: lines.count, by: 40) {
                    try Task.checkCancellation()
                    let requests = (start..<min(start + 40, lines.count)).map {
                        TranslationSession.Request(sourceText: lines[$0].text, clientIdentifier: String($0))
                    }
                    for response in try await translator.translations(from: requests) {
                        if let id = response.clientIdentifier, let i = Int(id), values.indices.contains(i) {
                            values[i] = response.targetText
                        }
                    }
                }
                try Task.checkCancellation()
                await MainActor.run {
                    lyrics.applyTranslations(values, to: ticket)
                    dismiss()
                }
            } catch {
                await MainActor.run { failure = true; configuration = nil }
            }
        }
    }
}

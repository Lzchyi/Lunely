import SwiftUI

struct AccountAvatar: View {
    let account: PlaybackAccount
    @State private var image: NSImage?

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().scaledToFill().accessibilityLabel("Profile picture")
            } else {
                Image(systemName: "person.crop.circle").resizable().foregroundStyle(.secondary)
            }
        }
        .frame(width: 22, height: 22).clipShape(Circle())
        .task(id: account.photo) {
            image = nil
            guard let url = account.photo else { return }
            let client = URLSession(configuration: .ephemeral)
            defer { client.invalidateAndCancel() }
            if let (data, _) = try? await client.data(from: url), !Task.isCancelled,
               data.count < 2_000_000, account.photo == url { image = NSImage(data: data) }
        }
    }
}

enum EditorTarget: Identifiable {
    case song(CatalogItem)
    case create
    case rename(CatalogItem)
    case remove(CatalogItem, CatalogItem)

    var id: String {
        switch self {
        case .song(let song): "song-" + song.key
        case .create: "new"
        case .rename(let list): "rename-" + list.key
        case .remove(let song, let list): "remove-" + list.key + song.key
        }
    }
}

struct MusicEditor: View {
    let target: EditorTarget
    let generation: UUID
    @Environment(MusicSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var info: EditResult?
    @State private var name = ""
    @State private var filter = ""
    @State private var busy = false
    @State private var message: String?
    @State private var issue: String?
    @State private var selection: EditResult.Option?
    @State private var creating = false

    var body: some View {
        VStack(alignment: .leading, spacing: 17) {
            HStack {
                AccountAvatar(account: session.account)
                VStack(alignment: .leading) {
                    Text(session.account.displayName).fontWeight(.medium).lineLimit(1)
                    Text("YouTube Music").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if busy { ProgressView().controlSize(.small) }
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction).disabled(busy)
            }
            Divider()
            Group {
                switch target {
                case .create: playlistForm(nil)
                case .rename(let list): playlistForm(nil, list: list)
                case .song(let song): songControls(song)
                case .remove(let song, let list):
                    Text("Remove “\(song.title)” from “\(list.title)”?").font(.title3.bold())
                    Button("Remove from Playlist", role: .destructive) {
                        guard let entry = song.playlistEntry else { return }
                        submit(.remove(song.key, entry: entry, from: String(list.key.dropFirst(2))))
                    }
                }
            }.disabled(busy)
            if let issue { Label(issue, systemImage: "exclamationmark.circle").foregroundStyle(.secondary) }
            else if let message { Label(message, systemImage: "checkmark.circle.fill").foregroundStyle(.green) }
        }
        .padding(22).frame(width: 440)
        .interactiveDismissDisabled(busy)
        .task {
            if case .rename(let item) = target { name = session.renamedPlaylists[item.key] ?? item.title }
            if case .song(let song) = target { await inspect(song) }
        }
        .onChange(of: session.account.generation) { dismiss() }
    }

    @ViewBuilder private func songControls(_ song: CatalogItem) -> some View {
        HStack(spacing: 12) {
            Cover(item: song).frame(width: 54, height: 54)
            VStack(alignment: .leading) {
                Text(song.title).font(.headline)
                Text(song.subtitle).foregroundStyle(.secondary)
            }.lineLimit(1)
            Spacer()
            SaveButton(item: song)
        }
        if let info {
            HStack {
                Button(info.liked == true ? "Unlike" : "Like", systemImage: info.liked == true ? "heart.fill" : "heart") {
                    submit(.like(song.key, info.liked != true), song: song)
                }
                if let saved = info.saved {
                    Button(saved ? "Remove from Library" : "Add to Library",
                           systemImage: saved ? "checkmark.circle.fill" : "plus.circle") {
                        submit(.library(song.key, !saved), song: song)
                    }
                } else {
                    Text("Library action unavailable").font(.callout).foregroundStyle(.secondary)
                }
            }.controlSize(.large)
            if creating {
                playlistForm(song)
                Button("Back to Playlists") { creating = false }
            } else {
                HStack {
                    Text("Add to Playlist").font(.headline)
                    Spacer()
                    Button("New Playlist…") { creating = true }
                }
                TextField("Filter playlists", text: $filter).textFieldStyle(.roundedBorder)
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach((info.playlists ?? []).filter { filter.isEmpty || $0.title.localizedCaseInsensitiveContains(filter) }) { list in
                            Button {
                                selection = list
                            } label: {
                                HStack {
                                    Image(systemName: "music.note.list")
                                    Text(list.title).lineLimit(1)
                                    Spacer()
                                    Image(systemName: list.contains ? "checkmark" : "plus")
                                }.padding(8).contentShape(Rectangle())
                            }.buttonStyle(.plain).disabled(list.contains)
                        }
                        if info.playlists?.isEmpty != false {
                            Text(info.playlists == nil ? "Couldn’t load playlists." : "No editable playlists found.")
                                .foregroundStyle(.secondary)
                        }
                    }
                }.frame(height: 162)
                .confirmationDialog("Add this song to “\(selection?.title ?? "")”?", isPresented: Binding(
                    get: { selection != nil }, set: { if !$0 { selection = nil } }
                ), titleVisibility: .visible, presenting: selection) { list in
                    Button("Add to Playlist") { submit(.add(song.key, to: list.id), song: song) }
                }
            }
        } else if !busy {
            Button("Refresh Song") { Task { await inspect(song) } }
        }
    }

    @ViewBuilder private func playlistForm(_ song: CatalogItem?, list: CatalogItem? = nil) -> some View {
        Text(list == nil ? "New Private Playlist" : "Rename Playlist").font(.title2.bold())
        TextField("Playlist name", text: $name).textFieldStyle(.roundedBorder)
        if song != nil { Text("Includes the selected song.").foregroundStyle(.secondary) }
        Button(list == nil ? "Create Private Playlist" : "Rename Playlist") {
            if let list { submit(.rename(String(list.key.dropFirst(2)), title: name)) }
            else { submit(.create(name, song: song?.key)) }
        }
        .buttonStyle(.borderedProminent)
        .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || name.utf16.count > 150 || name == list.map({ session.renamedPlaylists[$0.key] ?? $0.title }))
    }

    private func inspect(_ song: CatalogItem) async {
        busy = true
        issue = nil
        defer { busy = false }
        do {
            info = try await session.account.execute(.inspect(song.key), generation: generation)
        } catch {
            issue = (error as? EditError)?.localizedDescription ?? "Couldn’t load song controls."
        }
    }

    private func submit(_ action: MusicEdit, song: CatalogItem? = nil) {
        guard !busy else { return }
        busy = true
        message = nil
        issue = nil
        Task {
            defer { busy = false }
            do {
                _ = try await session.account.execute(action, generation: generation)
                if case .rename(let id, let newTitle) = action {
                    session.renamedPlaylists["VL" + id] = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                }
                session.libraryRevision += 1
                if let song {
                    message = "Updated on YouTube Music"
                    info = nil
                    await inspect(song)
                } else { dismiss() }
            } catch {
                issue = (error as? EditError ?? .unconfirmed).localizedDescription
            }
        }
    }
}

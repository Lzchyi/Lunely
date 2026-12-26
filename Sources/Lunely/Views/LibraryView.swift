import SwiftUI

struct LibraryView: View {
    @Environment(MusicSession.self) private var session
    let kind: ItemKind
    let browse: () -> Void
    @State private var filter = ""
    @State private var alphabetic = false

    var body: some View {
        let saved = session.library.items(kind)
        let matches = saved.filter {
            filter.isEmpty || $0.title.localizedCaseInsensitiveContains(filter)
                || $0.subtitle.localizedCaseInsensitiveContains(filter)
        }
        let items = alphabetic ? matches.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending } : matches
        VStack(spacing: 0) {
            HStack {
                Text(kind.rawValue).font(.largeTitle.bold())
                Spacer()
                if !saved.isEmpty {
                    TextField("Filter", text: $filter).textFieldStyle(.roundedBorder).frame(width: 150)
                    Menu("Sort", systemImage: "arrow.up.arrow.down") {
                        Picker("Sort", selection: $alphabetic) {
                            Text("Recently added").tag(false)
                            Text("Title").tag(true)
                        }
                    }.labelStyle(.iconOnly).fixedSize()
                }
            }.padding(.horizontal, 30).padding(.vertical, 18)
            if saved.isEmpty {
                ContentUnavailableView {
                    Label("No saved \(kind.rawValue.lowercased())", systemImage: kind.icon)
                } description: {
                    Text("Use the plus button to save music on this Mac.")
                } actions: {
                    Button("Explore Music", action: browse).buttonStyle(.borderedProminent)
                }
            } else if items.isEmpty {
                ContentUnavailableView.search(text: filter)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        if kind == .song { PlayActions(songs: items) }
                        ShelfItems(items: items)
                    }.padding(.horizontal, 30).padding(.bottom, 32)
                }
            }
        }
        .toolbar { ToolbarItem(placement: .navigation) { LayoutPicker() } }
    }
}

import SwiftUI

enum Appearance: String, CaseIterable {
    case system = "System", light = "Light", black = "Black"

    var scheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .black: .dark
        }
    }

    var background: Color { self == .black ? .black : .clear }
}

struct AppearancePicker: View {
    @Binding var selection: Appearance

    var body: some View {
        Picker("Appearance", selection: $selection) {
            ForEach(Appearance.allCases, id: \.self) { mode in
                Text(mode.rawValue).tag(mode)
            }
        }
    }
}

struct LunelySettings: View {
    @Binding var appearance: Appearance
    @AppStorage("onlineSuggestions") private var suggestions = false
    @AppStorage("miniEverywhere") private var everywhere = false
    @Environment(MusicSession.self) private var session

    var body: some View {
        TabView {
            Tab("General", systemImage: "gearshape") { general }
            Tab("Lyrics", systemImage: "quote.bubble") { ScrollView { LyricsPreferences().padding(24) } }
        }
        .background(appearance.background)
        .frame(width: 505, height: 480)
    }

    private var general: some View {
        @Bindable var session = session
        return Form {
            AppearancePicker(selection: $appearance).pickerStyle(.segmented)
            Toggle("Show Mini Player on all Spaces", isOn: $everywhere)
            Section {
                Toggle("Online search suggestions", isOn: $suggestions)
            } footer: {
                Text("Send partial searches to YouTube Music while typing. Local matches are always available.")
            }
            Section {
                Toggle("Restore song and Up Next on launch", isOn: $session.restoreEnabled)
                Toggle("Recover after unexpected shutdown", isOn: $session.recoverEnabled)
                    .disabled(!session.restoreEnabled)
            } footer: {
                Text("Saves this queue locally on Quit. Recovery also checkpoints changes every 15 seconds. Restores paused after verifying the profile.")
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(appearance == .black ? .hidden : .automatic)
    }
}

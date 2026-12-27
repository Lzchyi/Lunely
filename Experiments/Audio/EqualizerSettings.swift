import SwiftUI

struct EqualizerSettings: View {
    @Environment(MusicSession.self) private var session
    @State private var fine = false

    private var status: String {
        let hasEQ = !session.equalizer.activeGains.isEmpty
        if !session.normalizeVolume && !hasEQ {
            return session.equalizer.enabled ? "Flat · EQ bypassed" : "Original sound"
        }
        switch session.eqStatus {
        case .waiting: return "Waiting for playback"
        case .active:
            if !hasEQ { return "Leveling only" }
            return session.normalizeVolume ? "EQ and leveling active" : "EQ active"
        case .unavailable: return "Bypassed · unsupported player"
        }
    }

    var body: some View {
        @Bindable var session = session
        let custom = session.equalizer.enabled
        VStack(spacing: 16) {
            Picker("Equalizer", selection: $session.equalizer.enabled) {
                Text("Recommended").tag(false)
                Text("Custom").tag(true)
            }
            .labelsHidden().pickerStyle(.segmented)

            VStack(spacing: 12) {
                HStack {
                    Text(status).font(.callout).foregroundStyle(.secondary)
                    Spacer()
                    Menu("Presets") {
                        ForEach(Equalizer.Preset.allCases, id: \.self) { preset in
                            Button(preset.rawValue) { session.equalizer.apply(preset) }
                        }
                    }.fixedSize().disabled(!custom)
                }
                ToneGraph(equalizer: $session.equalizer, fine: fine)
                    .disabled(!custom)
                HStack {
                    Button(fine ? "Show Three Bands" : "Show Five Bands") { fine.toggle() }
                    Spacer()
                    Button("Reset", systemImage: "arrow.counterclockwise") { session.equalizer.apply(.flat) }
                        .disabled(!custom || session.equalizer.gains == Equalizer.Preset.flat.gains)
                }
                .buttonStyle(.link)
            }
            .padding(16)
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 14))
            Divider()
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Level louder songs")
                    Text("Gently lowers the volume on louder tracks.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Toggle("Level louder songs", isOn: $session.normalizeVolume)
                    .labelsHidden().toggleStyle(.switch)
            }
            Text("Applies only to compatible playback in Lunely.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 24)
    }
}

private struct ToneGraph: View {
    @Binding var equalizer: Equalizer
    let fine: Bool
    @FocusState private var focused: String?
    @State private var dragStart: Equalizer?

    private var bands: [Equalizer.Band] { fine ? Equalizer.fineBands : Equalizer.toneBands }
    private let margin: CGFloat = 13
    private var tint: Color { equalizer.enabled ? .accentColor : .secondary }

    private func gain(_ band: Equalizer.Band) -> Double {
        equalizer.enabled ? equalizer.gain(for: band) : 0
    }

    private func point(_ i: Int, in size: CGSize) -> CGPoint {
        let x = size.width * (CGFloat(i) + 0.5) / CGFloat(bands.count)
        let y = size.height / 2 - CGFloat(gain(bands[i])) / 6 * (size.height / 2 - margin)
        return CGPoint(x: x, y: y)
    }

    private func curve(in size: CGSize) -> Path {
        var path = Path()
        var current = point(0, in: size)
        path.move(to: CGPoint(x: 0, y: current.y))
        path.addLine(to: current)
        for i in bands.indices.dropFirst() {
            let end = point(i, in: size)
            let mid = (current.x + end.x) / 2
            path.addCurve(to: end, control1: CGPoint(x: mid, y: current.y),
                          control2: CGPoint(x: mid, y: end.y))
            current = end
        }
        path.addLine(to: CGPoint(x: size.width, y: current.y))
        return path
    }

    var body: some View {
        VStack(spacing: 8) {
            GeometryReader { proxy in
                let size = proxy.size
                let width = size.width / CGFloat(bands.count)
                ZStack(alignment: .topLeading) {
                    Path { path in
                        for y in [margin, size.height / 2, size.height - margin] {
                            path.move(to: CGPoint(x: 0, y: y))
                            path.addLine(to: CGPoint(x: size.width, y: y))
                        }
                    }.stroke(.secondary.opacity(0.24), style: StrokeStyle(lineWidth: 1, dash: [3, 4]))
                    curve(in: size).stroke(tint, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    ForEach(Array(bands.enumerated()), id: \.element.id) { i, band in
                        let p = point(i, in: size)
                        control(band, y: p.y, height: size.height)
                            .frame(width: width, height: size.height)
                            .position(x: p.x, y: size.height / 2)
                    }
                }
            }
            .frame(height: 146)
            HStack(spacing: 0) {
                ForEach(bands) { band in
                    VStack(spacing: 2) {
                        Text(band.id).fontWeight(.medium)
                        Text("\(gain(band), specifier: "%+.1f") dB")
                            .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                }
            }.accessibilityHidden(true)
        }
    }

    private func control(_ band: Equalizer.Band, y: CGFloat, height: CGFloat) -> some View {
        let value = Binding<Double>(get: { gain(band) }, set: { equalizer.set($0, for: band) })
        return ZStack {
            Rectangle().fill(.secondary.opacity(0.16)).frame(width: 1, height: height - 2 * margin)
            Circle().fill(.white).frame(width: 21, height: 21)
                .overlay(Circle().stroke(tint, lineWidth: focused == band.id ? 4 : 2))
                .shadow(color: .black.opacity(0.16), radius: 2, y: 1)
                .offset(y: y - height / 2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0).onChanged { event in
            if dragStart == nil { dragStart = equalizer }
            let raw = (height / 2 - event.location.y) * 12 / (height - margin * 2)
            var updated = dragStart ?? equalizer
            updated.set((Double(raw) * 2).rounded() / 2, for: band)
            if equalizer != updated { equalizer = updated }
        }.onEnded { _ in dragStart = nil })
        .focusable().focused($focused, equals: band.id).focusEffectDisabled()
        .onKeyPress(.upArrow) { value.wrappedValue += 0.5; return .handled }
        .onKeyPress(.downArrow) { value.wrappedValue -= 0.5; return .handled }
        .accessibilityRepresentation {
            Slider(value: value, in: -6...6, step: 0.5) { Text(band.id) }
                .accessibilityValue(Text("\(value.wrappedValue, specifier: "%.1f") dB"))
        }
        .help("Drag \(band.id) up or down, or use the arrow keys.")
    }
}

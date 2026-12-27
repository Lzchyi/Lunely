import Foundation

struct Equalizer: Equatable {
    enum Preset: String, CaseIterable {
        case flat = "Flat", bass = "Bass", vocal = "Vocals", bright = "Bright"

        var gains: [Double] {
            switch self {
            case .flat: [0, 0, 0, 0, 0]
            case .bass: [4, 2, 0, 0, 0]
            case .vocal: [-2, -1, 2, 3, 0]
            case .bright: [0, 0, 0, 2, 3]
            }
        }
    }

    static let frequencies = [80, 250, 1000, 4000, 12000]
    struct Band: Identifiable {
        let id: String
        let range: ClosedRange<Int>
    }
    static let toneBands = [Band(id: "Low", range: 0...1), Band(id: "Mid", range: 2...2),
                            Band(id: "High", range: 3...4)]
    static let fineBands = frequencies.enumerated().map { index, hz in
        Band(id: hz < 1000 ? "\(hz) Hz" : "\(hz / 1000) kHz", range: index...index)
    }
    var enabled: Bool
    private(set) var gains: [Double]

    init(defaults: UserDefaults = .standard) {
        enabled = defaults.bool(forKey: "equalizerEnabled")
        gains = Preset.flat.gains
        if let stored = defaults.array(forKey: "equalizerBands") as? [Double],
           stored.count == gains.count, stored.allSatisfy({ (-6...6).contains($0) }) {
            gains = stored
        }
    }

    mutating func apply(_ preset: Preset) { gains = preset.gains }

    mutating func set(_ value: Double, at index: Int) {
        guard value.isFinite, gains.indices.contains(index) else { return }
        gains[index] = min(6, max(-6, value))
    }

    func gain(for band: Band) -> Double {
        gains[band.range].reduce(0, +) / Double(band.range.count)
    }

    // The simple view moves a pair together. Preserve the existing difference
    // between them except where it would put either filter beyond ±6 dB.
    mutating func set(_ value: Double, for band: Band) {
        guard value.isFinite else { return }
        let target = min(6, max(-6, value))
        let average = gain(for: band)
        let headroom = 6 - abs(target)
        for index in band.range {
            let offset = min(headroom, max(-headroom, gains[index] - average))
            gains[index] = target + offset
        }
    }

    var activeGains: [Double] { enabled && gains != Preset.flat.gains ? gains : [] }

    func save(to defaults: UserDefaults = .standard) {
        defaults.set(enabled, forKey: "equalizerEnabled")
        defaults.set(gains, forKey: "equalizerBands")
    }
}

enum EqualizerStatus: String {
    case waiting, active, unavailable
}

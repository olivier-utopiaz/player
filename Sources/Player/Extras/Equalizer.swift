import SwiftUI

/// Égaliseur : 10 bandes réglables ou mode simple (graves, médiums, aigus), avec des préréglages.
/// Les réglages sont gardés dans les préférences et envoyés au traitement du son en direct.
@MainActor
final class Equalizer: ObservableObject {
    static let shared = Equalizer()
    static let range: ClosedRange<Double> = -12...12
    /// Étiquettes des 10 bandes (31 Hz à 16 kHz).
    static let labels = ["31", "62", "125", "250", "500", "1k", "2k", "4k", "8k", "16k"]

    enum Mode: String, CaseIterable, Identifiable {
        case simple, bands
        var id: String { rawValue }
        var title: LocalizedStringKey { self == .simple ? "Simple" : "10 bandes" }
    }

    struct Preset: Identifiable, Equatable {
        let id: String
        let name: LocalizedStringKey
        let gains: [Double]
        static func == (a: Preset, b: Preset) -> Bool { a.id == b.id }
    }

    static let presets: [Preset] = [
        Preset(id: "flat", name: "Neutre", gains: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]),
        Preset(id: "voice", name: "Voix (podcasts, radio parlée)", gains: [-6, -4, -2, 0, 1, 3, 4, 3, 1, -1]),
        Preset(id: "jazz", name: "Jazz", gains: [3, 2, 1, 2, -1, -1, 0, 1, 2, 3]),
        Preset(id: "classical", name: "Classique", gains: [3, 2, 1, 0, 0, 0, -1, 0, 2, 3]),
        Preset(id: "rock", name: "Rock", gains: [4, 3, 1, -1, -2, -1, 1, 3, 4, 4]),
        Preset(id: "pop", name: "Pop", gains: [-1, 0, 2, 3, 3, 1, 0, -1, -1, -1]),
        Preset(id: "electro", name: "Électro", gains: [5, 4, 1, 0, -1, 1, 0, 1, 3, 4]),
        Preset(id: "bass", name: "Graves renforcés", gains: [6, 5, 3, 1, 0, 0, 0, 0, 0, 0]),
        Preset(id: "soft", name: "Aigus adoucis", gains: [0, 0, 0, 0, 0, 0, -1, -3, -5, -6]),
        Preset(id: "small", name: "Petites enceintes", gains: [-8, -4, 3, 3, 1, 0, 1, 2, 1, 0]),
        Preset(id: "night", name: "Écoute à faible volume", gains: [5, 4, 2, 0, 0, 0, 0, 1, 3, 4]),
    ]

    /// Part de chaque bande prise par les curseurs du mode simple.
    private static let bassWeights: [Double] = [1, 1, 0.8, 0.4, 0.1, 0, 0, 0, 0, 0]
    private static let midWeights: [Double] = [0, 0, 0.1, 0.4, 0.8, 1, 0.8, 0.4, 0.1, 0]
    private static let trebleWeights: [Double] = [0, 0, 0, 0, 0, 0.1, 0.4, 0.8, 1, 1]

    private let d = UserDefaults.standard

    @Published var enabled: Bool { didSet { d.set(enabled, forKey: "eq-enabled"); apply() } }
    @Published var mode: Mode { didSet { d.set(mode.rawValue, forKey: "eq-mode"); apply() } }
    @Published private(set) var bands: [Double]
    @Published private(set) var bass: Double
    @Published private(set) var mid: Double
    @Published private(set) var treble: Double
    /// Préréglage choisi (nil = réglage personnel).
    @Published private(set) var presetID: String?

    private init() {
        enabled = d.bool(forKey: "eq-enabled")
        mode = Mode(rawValue: d.string(forKey: "eq-mode") ?? "") ?? .simple
        let saved = d.array(forKey: "eq-bands") as? [Double] ?? []
        bands = saved.count == 10 ? saved : Array(repeating: 0, count: 10)
        bass = d.double(forKey: "eq-bass")
        mid = d.double(forKey: "eq-mid")
        treble = d.double(forKey: "eq-treble")
        let preset = d.string(forKey: "eq-preset") ?? "flat"
        presetID = preset == "custom" ? nil : preset
        apply()
    }

    var preset: Preset? { Self.presets.first { $0.id == presetID } }

    /// Ce qui est vraiment appliqué, bande par bande.
    var effectiveGains: [Double] {
        guard mode == .simple else { return bands }
        return (0..<10).map { i in
            let g = bass * Self.bassWeights[i] + mid * Self.midWeights[i] + treble * Self.trebleWeights[i]
            return min(Self.range.upperBound, max(Self.range.lowerBound, g))
        }
    }

    func choose(_ p: Preset) {
        bands = p.gains
        // En mode simple, on donne aux trois curseurs la couleur du préréglage.
        bass = (p.gains[0] + p.gains[1] + p.gains[2]) / 3
        mid = (p.gains[4] + p.gains[5] + p.gains[6]) / 3
        treble = (p.gains[7] + p.gains[8] + p.gains[9]) / 3
        presetID = p.id
        if !enabled, p.id != "flat" { enabled = true }
        save()
    }

    func setBand(_ i: Int, _ value: Double) {
        guard bands.indices.contains(i) else { return }
        bands[i] = value.rounded()
        presetID = nil
        save()
    }

    func setSimple(bass: Double? = nil, mid: Double? = nil, treble: Double? = nil) {
        if let bass { self.bass = bass.rounded() }
        if let mid { self.mid = mid.rounded() }
        if let treble { self.treble = treble.rounded() }
        presetID = nil
        save()
    }

    func reset() { choose(Self.presets[0]) }

    private func save() {
        d.set(bands, forKey: "eq-bands")
        d.set(bass, forKey: "eq-bass")
        d.set(mid, forKey: "eq-mid")
        d.set(treble, forKey: "eq-treble")
        d.set(presetID ?? "custom", forKey: "eq-preset")
        apply()
    }

    private func apply() {
        AudioProcessor.shared.setEqualizer(enabled ? effectiveGains.map { Float($0) } : nil)
    }
}

/// Réglages de l'égaliseur, pour les Réglages du Mac et de l'iPhone.
struct EqualizerView: View {
    @ObservedObject var eq = Equalizer.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Toggle("Égaliseur", isOn: $eq.enabled)
            HStack {
                Picker("Préréglage", selection: Binding(
                    get: { eq.presetID ?? "custom" },
                    set: { id in if let p = Equalizer.presets.first(where: { $0.id == id }) { eq.choose(p) } }
                )) {
                    ForEach(Equalizer.presets) { p in Text(p.name).tag(p.id) }
                    if eq.presetID == nil { Text("Personnalisé").tag("custom") }
                }
                Spacer(minLength: 0)
                Button("Remettre à zéro") { eq.reset() }
            }
            Picker("Réglage", selection: $eq.mode) {
                ForEach(Equalizer.Mode.allCases) { m in Text(m.title).tag(m) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            Group {
                if eq.mode == .simple { simple } else { bands }
            }
            .disabled(!eq.enabled)
            .opacity(eq.enabled ? 1 : 0.5)
        }
    }

    private var simple: some View {
        VStack(spacing: 10) {
            row("Graves", value: eq.bass) { eq.setSimple(bass: $0) }
            row("Médiums", value: eq.mid) { eq.setSimple(mid: $0) }
            row("Aigus", value: eq.treble) { eq.setSimple(treble: $0) }
        }
    }

    private func row(_ title: LocalizedStringKey, value: Double, set: @escaping (Double) -> Void) -> some View {
        HStack {
            Text(title).frame(width: 80, alignment: .leading)
            Slider(value: Binding(get: { value }, set: set), in: Equalizer.range, step: 1)
            Text(Self.db(value)).monospacedDigit().frame(width: 52, alignment: .trailing)
        }
    }

    /// Dix curseurs verticaux, de 31 Hz à 16 kHz.
    private var bands: some View {
        HStack(alignment: .bottom, spacing: 4) {
            ForEach(0..<10, id: \.self) { i in
                VStack(spacing: 6) {
                    Text(Self.db(eq.bands[i])).font(.caption2).monospacedDigit().foregroundStyle(.secondary)
                    Slider(value: Binding(get: { eq.bands[i] }, set: { eq.setBand(i, $0) }), in: Equalizer.range, step: 1)
                        .frame(width: 150)
                        .rotationEffect(.degrees(-90))
                        .frame(width: 28, height: 150)
                        .accessibilityLabel(Text("\(Equalizer.labels[i]) Hz"))
                    Text(Equalizer.labels[i]).font(.caption2).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    private static func db(_ v: Double) -> String {
        let n = Int(v.rounded())
        return n > 0 ? "+\(n) dB" : "\(n) dB"
    }
}

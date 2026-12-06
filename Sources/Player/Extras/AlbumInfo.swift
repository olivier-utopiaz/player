import AVFoundation
import SwiftUI

// MARK: Informations techniques des morceaux (durée, codec, qualité)

struct TrackTech: Equatable {
    var duration: Double
    var codec: String
    var sampleRate: Double
    var bits: Int
    var bitrate: Double

    var isLossless: Bool { ["FLAC", "ALAC", "WAV", "AIFF"].contains(codec) }
    var isHiRes: Bool { isLossless && (sampleRate > 48_000 || bits > 16) }

    /// « FLAC · 24 bits · 96 kHz » ou « AAC · 256 kbit/s ».
    var quality: String {
        var parts = [codec]
        if isLossless {
            if bits > 0 { parts.append("\(bits) bits") }
            if sampleRate > 0 { parts.append(Self.khz(sampleRate)) }
        } else if bitrate > 0 {
            parts.append("\(Int((bitrate / 1000).rounded())) kbit/s")
        }
        return parts.joined(separator: " · ")
    }

    static func khz(_ rate: Double) -> String {
        let k = rate / 1000
        return (k == k.rounded() ? String(Int(k)) : String(format: "%.1f", k).replacingOccurrences(of: ".", with: Locale.app.decimalSeparator ?? ",")) + " kHz"
    }
}

/// Lit la durée et le format des morceaux, une fois, sans les télécharger quand ils sont dans le nuage.
@MainActor
final class TrackInspector: ObservableObject {
    static let shared = TrackInspector()
    @Published private(set) var info: [String: TrackTech] = [:]
    private var pending: Set<String> = []

    func inspect(_ items: [MediaItem]) {
        let todo = items.filter { info[$0.id] == nil && !pending.contains($0.id) }
        guard !todo.isEmpty else { return }
        todo.forEach { pending.insert($0.id) }
        Task {
            for item in todo {
                if let t = await Self.read(item, local: nil) { info[item.id] = t }
                pending.remove(item.id)
            }
        }
    }

    nonisolated private static func read(_ item: MediaItem, local: URL?) async -> TrackTech? {
        guard let url = local ?? URL(string: item.streamURL) else { return nil }
        let ext = url.pathExtension.lowercased()
        let fallback = TrackTech(duration: item.duration ?? 0, codec: codec(forExtension: ext), sampleRate: 0, bits: 0, bitrate: 0)
        // Fichier iCloud pas encore téléchargé : on ne le récupère pas juste pour ça.
        if url.isFileURL, let v = try? url.resourceValues(forKeys: [.isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey]),
           v.isUbiquitousItem == true, v.ubiquitousItemDownloadingStatus != .current {
            return fallback
        }
        let asset = AVURLAsset(url: url)
        var t = fallback
        if let d = try? await asset.load(.duration), d.seconds.isFinite, d.seconds > 0 { t.duration = d.seconds }
        guard let track = try? await asset.loadTracks(withMediaType: .audio).first else { return t }
        if let rate = try? await track.load(.estimatedDataRate), rate > 0 { t.bitrate = Double(rate) }
        if let f = (try? await track.load(.formatDescriptions))?.first {
            let sub = CMFormatDescriptionGetMediaSubType(f)
            if let name = codec(forSubtype: sub) { t.codec = name }
            if let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(f)?.pointee {
                t.sampleRate = asbd.mSampleRate
                if asbd.mBitsPerChannel > 0 {
                    t.bits = Int(asbd.mBitsPerChannel)
                } else if t.codec == "ALAC" || t.codec == "FLAC" {
                    // Profondeur des formats sans perte, codée dans les drapeaux.
                    t.bits = [1: 16, 2: 20, 3: 24, 4: 32][Int(asbd.mFormatFlags)] ?? 16
                }
            }
        }
        return t
    }

    nonisolated private static func codec(forSubtype s: FourCharCode) -> String? {
        switch s {
        case kAudioFormatMPEGLayer3: return "MP3"
        case kAudioFormatMPEG4AAC, kAudioFormatMPEG4AAC_HE, kAudioFormatMPEG4AAC_HE_V2: return "AAC"
        case kAudioFormatAppleLossless: return "ALAC"
        case kAudioFormatFLAC: return "FLAC"
        case kAudioFormatOpus: return "Opus"
        default: return nil
        }
    }

    nonisolated private static func codec(forExtension e: String) -> String {
        switch e {
        case "mp3": return "MP3"
        case "m4a", "aac", "m4b": return "AAC"
        case "flac": return "FLAC"
        case "wav": return "WAV"
        case "aif", "aiff": return "AIFF"
        case "alac": return "ALAC"
        default: return e.uppercased()
        }
    }
}


// MARK: Vignettes de style (Jazz, B.O, Classique…)

/// Une couleur et une icône par style de musique, pour des vignettes plus graphiques.
struct GenreStyle {
    let icon: String
    let colors: [Color]

    static func of(_ name: String) -> GenreStyle {
        let n = History.normalize(name)
        func c(_ a: (Double, Double, Double), _ b: (Double, Double, Double)) -> [Color] {
            [Color(red: a.0, green: a.1, blue: a.2), Color(red: b.0, green: b.1, blue: b.2)]
        }
        let table: [([String], String, [Color])] = [
            (["acid jazz"], "music.quarternote.3", c((0.78, 0.25, 0.95), (0.33, 0.12, 0.62))),
            (["jazz", "swing", "bebop"], "music.quarternote.3", c((0.98, 0.62, 0.15), (0.62, 0.2, 0.1))),
            (["blues"], "guitars.fill", c((0.15, 0.45, 0.95), (0.05, 0.15, 0.45))),
            (["rock", "alternative", "indie", "grunge", "punk"], "guitars.fill", c((0.95, 0.25, 0.25), (0.35, 0.05, 0.12))),
            (["metal", "hard"], "bolt.fill", c((0.35, 0.35, 0.38), (0.08, 0.08, 0.1))),
            (["b.o", "bo", "bande", "soundtrack", "film", "ost", "musique de film"], "film.fill", c((0.36, 0.4, 0.98), (0.12, 0.1, 0.4))),
            (["classique", "classical", "opera", "baroque"], "pianokeys", c((0.92, 0.78, 0.5), (0.45, 0.3, 0.15))),
            (["chanson", "variete", "francaise"], "music.mic", c((0.2, 0.8, 0.7), (0.05, 0.35, 0.45))),
            (["hip-hop", "hip hop", "rap", "trap"], "headphones", c((1.0, 0.8, 0.1), (0.85, 0.3, 0.05))),
            (["electro", "electronic", "techno", "house", "dance", "trance", "ambient"], "waveform", c((0.1, 0.85, 0.95), (0.35, 0.1, 0.85))),
            (["soul", "funk", "disco", "r&b", "rnb", "motown"], "music.note.list", c((0.95, 0.35, 0.6), (0.5, 0.1, 0.45))),
            (["reggae", "dub", "ska"], "sun.max.fill", c((0.15, 0.7, 0.3), (0.9, 0.75, 0.1))),
            (["pop"], "sparkles", c((1.0, 0.45, 0.7), (0.55, 0.3, 0.95))),
            (["world", "monde", "afro", "latin", "bossa", "salsa"], "globe.europe.africa.fill", c((0.95, 0.55, 0.2), (0.15, 0.55, 0.45))),
            (["folk", "country", "acoustique"], "leaf.fill", c((0.55, 0.75, 0.3), (0.25, 0.4, 0.15))),
            (["lounge", "chill", "downtempo", "trip"], "moon.stars.fill", c((0.35, 0.3, 0.7), (0.1, 0.1, 0.3))),
            (["enfant", "kids"], "teddybear.fill", c((1.0, 0.7, 0.4), (0.95, 0.4, 0.5))),
            (["live", "concert"], "music.mic.circle.fill", c((0.9, 0.2, 0.35), (0.3, 0.05, 0.2)))
        ]
        for (keys, icon, colors) in table where keys.contains(where: { n == $0 || n.hasPrefix($0 + " ") || n.contains($0) && $0.count > 3 }) {
            return GenreStyle(icon: icon, colors: colors)
        }
        // Couleur tirée du nom pour les autres dossiers.
        let base = Palette.tint(for: name)
        return GenreStyle(icon: "music.note", colors: [base, base.opacity(0.55)])
    }
}

/// Le visuel d'un dossier sans pochette : dégradé, halo lumineux et grande icône du style.
struct GenreArt: View {
    let name: String
    let side: CGFloat

    var body: some View {
        let style = GenreStyle.of(name)
        ZStack {
            LinearGradient(colors: style.colors, startPoint: .topLeading, endPoint: .bottomTrailing)
            RadialGradient(colors: [.white.opacity(0.35), .clear], center: .topLeading, startRadius: 2, endRadius: side * 0.9)
            Circle().fill(.white.opacity(0.08)).frame(width: side * 0.9).offset(x: side * 0.38, y: -side * 0.35)
            Image(systemName: style.icon)
                .font(.system(size: side * 0.52, weight: .bold))
                .foregroundStyle(.white.opacity(0.22))
                .rotationEffect(.degrees(-12))
                .offset(x: side * 0.24, y: side * 0.2)
            VStack(alignment: .leading) {
                Image(systemName: style.icon)
                    .font(.system(size: side * 0.17, weight: .semibold))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.2), radius: 4, y: 2)
                Spacer()
            }
            .padding(side * 0.09)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.white.opacity(0.12)))
    }
}

/// Couleur stable tirée d'un nom.
enum Palette {
    static func tint(for name: String) -> Color {
        let palette: [Color] = [.pink, .orange, .purple, .indigo, .teal, .red, .blue, .mint]
        let n = name.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF }
        return palette[n % palette.count]
    }
}

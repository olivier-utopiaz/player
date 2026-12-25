import AVFoundation
import SwiftUI

// MARK: Technical information about tracks (duration, codec, quality)

struct TrackTech: Equatable {
    var duration: Double
    var codec: String
    var sampleRate: Double
    var bits: Int
    var bitrate: Double

    var isLossless: Bool { ["FLAC", "ALAC", "WAV", "AIFF"].contains(codec) }
    var isHiRes: Bool { isLossless && (sampleRate > 48_000 || bits > 16) }

    /// "FLAC · 24 bits · 96 kHz" or "AAC · 256 kbit/s".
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

    /// In a word or two, for the car screen: "HD · 192 kbit/s", "Sans perte · FLAC". Nil when nothing is known.
    var label: String? {
        if isLossless { return (isHiRes ? "Hi‑Res" : "Sans perte".loc) + " · " + codec }
        let rate = Int((bitrate / 1000).rounded())
        guard rate > 0 else { return ["MP3", "AAC", "Opus"].contains(codec) ? codec : nil }
        // A file or a stream called "192" is often measured a little lower.
        if rate >= 180 { return "HD · \(rate) kbit/s" }
        return (rate < 90 ? "Basse définition".loc + " · " : "") + "\(rate) kbit/s"
    }

    /// Bitrate that a live stream gives in the header of its answer. Only the header is read.
    static func announcedBitrate(of url: URL) async -> Double? {
        guard ["http", "https"].contains(url.scheme ?? "") else { return nil }
        guard let (bytes, response) = try? await URLSession.shared.bytes(for: URLRequest(url: url, timeoutInterval: 8)) else { return nil }
        bytes.task.cancel()
        // "128", or "128, 128" on some servers.
        let first = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "icy-br")?.prefix { $0.isNumber }
        guard let first, let rate = Double(first), (8...2000).contains(rate) else { return nil }
        return rate * 1000
    }

    /// iOS does not tell the bitrate of an MP3 file: it is computed from its size, without the tag at the beginning,
    /// which often holds a large cover. Only the first bytes are read.
    static func averageBitrate(of item: MediaItem, duration: Double) async -> Double? {
        let local = await Downloads.shared.localURL(for: item.id)
        guard duration > 1, let url = local ?? URL(string: item.streamURL) else { return nil }
        let head: Data, size: Double
        if url.isFileURL {
            guard let file = try? FileHandle(forReadingFrom: url), let start = try? file.read(upToCount: 10),
                  let end = try? file.seekToEnd() else { return nil }
            (head, size) = (start, Double(end))
        } else {
            var request = URLRequest(url: url, timeoutInterval: 8)
            Nextcloud.headers(for: url)?.forEach { request.setValue($0.value, forHTTPHeaderField: $0.key) }
            request.setValue("bytes=0-9", forHTTPHeaderField: "Range")
            guard let (bytes, response) = try? await URLSession.shared.bytes(for: request) else { return nil }
            defer { bytes.task.cancel() }
            // "bytes 0-9/5242880". A server that sends the whole file instead is left alone.
            guard let http = response as? HTTPURLResponse, http.statusCode == 206,
                  let total = http.value(forHTTPHeaderField: "Content-Range")?.split(separator: "/").last.flatMap({ Double($0) }) else { return nil }
            var start = Data()
            do { for try await byte in bytes.prefix(10) { start.append(byte) } } catch { return nil }
            (head, size) = (start, total)
        }
        var tag = 0.0
        if head.count == 10, head.starts(with: Data("ID3".utf8)) {
            tag = 10 + Double(head.suffix(4).reduce(0) { $0 << 7 | Int($1 & 0x7F) })
        }
        let rate = (size - tag) * 8 / duration
        return (8000...2_000_000).contains(rate) ? rate : nil
    }

    static func codec(forSubtype s: FourCharCode) -> String? {
        switch s {
        case kAudioFormatMPEGLayer3: return "MP3"
        case kAudioFormatMPEG4AAC, kAudioFormatMPEG4AAC_HE, kAudioFormatMPEG4AAC_HE_V2: return "AAC"
        case kAudioFormatAppleLossless: return "ALAC"
        case kAudioFormatFLAC: return "FLAC"
        case kAudioFormatOpus: return "Opus"
        default: return nil
        }
    }

    static func khz(_ rate: Double) -> String {
        let k = rate / 1000
        return (k == k.rounded() ? String(Int(k)) : String(format: "%.1f", k).replacingOccurrences(of: ".", with: Locale.app.decimalSeparator ?? ",")) + " kHz"
    }
}

/// Reads the duration and format of tracks, once, without downloading them when they are in the cloud.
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
                let local = Downloads.shared.localURL(for: item.id)
                if let t = await Self.read(item, local: local) { info[item.id] = t }
                pending.remove(item.id)
            }
        }
    }

    nonisolated private static func read(_ item: MediaItem, local: URL?) async -> TrackTech? {
        guard let url = local ?? URL(string: item.streamURL) else { return nil }
        let ext = url.pathExtension.lowercased()
        let fallback = TrackTech(duration: item.duration ?? 0, codec: codec(forExtension: ext), sampleRate: 0, bits: 0, bitrate: 0)
        // iCloud file not downloaded yet: we do not fetch it just for this.
        if url.isFileURL, let v = try? url.resourceValues(forKeys: [.isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey]),
           v.isUbiquitousItem == true, v.ubiquitousItemDownloadingStatus != .current {
            return fallback
        }
        let asset: AVURLAsset
        if let h = Nextcloud.headers(for: url) {
            asset = AVURLAsset(url: url, options: ["AVURLAssetHTTPHeaderFieldsKey": h])
        } else {
            asset = AVURLAsset(url: url)
        }
        var t = fallback
        if let d = try? await asset.load(.duration), d.seconds.isFinite, d.seconds > 0 { t.duration = d.seconds }
        guard let track = try? await asset.loadTracks(withMediaType: .audio).first else { return t }
        if let rate = try? await track.load(.estimatedDataRate), rate > 0 { t.bitrate = Double(rate) }
        if let f = (try? await track.load(.formatDescriptions))?.first {
            let sub = CMFormatDescriptionGetMediaSubType(f)
            if let name = TrackTech.codec(forSubtype: sub) { t.codec = name }
            if let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(f)?.pointee {
                t.sampleRate = asbd.mSampleRate
                if asbd.mBitsPerChannel > 0 {
                    t.bits = Int(asbd.mBitsPerChannel)
                } else if t.codec == "ALAC" || t.codec == "FLAC" {
                    // Bit depth of lossless formats, encoded in the flags.
                    t.bits = [1: 16, 2: 20, 3: 24, 4: 32][Int(asbd.mFormatFlags)] ?? 16
                }
            }
        }
        return t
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

// MARK: Album header

/// Cover, title, artist, Play and Shuffle buttons, then the album's numbers.
struct AlbumHeader: View {
    let title: String
    let artist: String
    let detail: String?
    let artwork: String?
    let items: [MediaItem]
    @EnvironmentObject private var engine: AudioEngine
    @ObservedObject private var inspector = TrackInspector.shared
    @ObservedObject private var factsStore = AlbumFactsStore.shared

    /// Genre, then release year found online.
    private var detailLine: String {
        let year = factsStore.facts[AlbumFactsStore.key(artist, title)]?.year
        return [detail, year].compactMap { $0 }.filter { !$0.isEmpty }.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
            .joined(separator: " · ")
    }

    private var known: [TrackTech] { items.compactMap { inspector.info[$0.id] } }
    private var totalDuration: Double { known.reduce(0) { $0 + $1.duration } }

    /// The most common format in the album.
    private var mainFormat: TrackTech? {
        let groups = Dictionary(grouping: known.filter { !$0.codec.isEmpty }, by: \.quality)
        return groups.max { $0.value.count < $1.value.count }?.value.first
    }

    private var listened: Double { ListeningStats.shared.listened(album: title, artist: artist) }
    private var isCurrent: Bool { items.contains { $0.id == engine.current?.id } }

    var body: some View {
        VStack(spacing: 14) {
            CoverImage(url: artwork, size: 250, corner: 16, placeholder: "opticaldisc")
                .shadow(color: .black.opacity(0.35), radius: 22, y: 12)
                .padding(.top, 4)
            VStack(spacing: 3) {
                Text(title).font(.title2.weight(.bold)).multilineTextAlignment(.center).lineLimit(2)
                if !artist.isEmpty {
                    Text(artist).font(.title3).foregroundStyle(Color.accentColor).lineLimit(1)
                }
                if !detailLine.isEmpty {
                    Text(detailLine.uppercased()).font(.caption.weight(.semibold)).tracking(0.6).foregroundStyle(.secondary)
                }
            }
            stats
            HStack(spacing: 12) {
                Button { engine.play(items) } label: {
                    Label(isCurrent && engine.isPlaying ? "En cours" : "Lecture",
                          systemImage: isCurrent && engine.isPlaying ? "waveform" : "play.fill")
                }
                .buttonStyle(PillButtonStyle(prominent: true))
                Button { engine.play(items.shuffled()) } label: { Label("Aléatoire", systemImage: "shuffle") }
                    .buttonStyle(PillButtonStyle(prominent: false))
            }
            .disabled(items.isEmpty)
            .padding(.top, 2)
            WatchAlbumButton(title: title, artist: artist, artwork: artwork, items: items)
        }
        .frame(maxWidth: .infinity)
        .onAppear {
            inspector.inspect(items)
            factsStore.load(artist: artist, title: title)
        }
    }

    /// Number of tracks, duration, quality and listening time, as small chips.
    private var stats: some View {
        let count = items.count
        return VStack(spacing: 8) {
            HStack(spacing: 8) {
                StatChip(icon: "music.note.list", text: String(localized: "\(count) titre\(count > 1 ? "s" : "")"))
                if totalDuration > 0 {
                    StatChip(icon: "clock", text: shortDuration(totalDuration) + (known.count < count ? "+" : ""))
                }
                if listened >= 60 {
                    StatChip(icon: "headphones", text: String(localized: "Écouté \(ListeningStats.hours(listened))"))
                }
            }
            if let f = mainFormat {
                HStack(spacing: 6) {
                    Image(systemName: f.isLossless ? "waveform.badge.checkmark" : "waveform")
                    Text(f.isHiRes ? "Hi‑Res sans perte" : f.isLossless ? "Sans perte" : "Compressé")
                        .fontWeight(.semibold)
                    Text("·")
                    Text(f.quality)
                }
                .font(.caption)
                .foregroundStyle(f.isLossless ? Color.accentColor : .secondary)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background((f.isLossless ? Color.accentColor : Color.secondary).opacity(0.12), in: Capsule())
            }
        }
        .animation(.easeInOut, value: known.count)
    }
}

struct StatChip: View {
    let icon: String
    let text: String

    var body: some View {
        Label(text.loc, systemImage: icon)
            .font(.caption.weight(.medium).monospacedDigit())
            .foregroundStyle(.secondary)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(Color(.tertiarySystemFill), in: Capsule())
    }
}

/// Round buttons, as in Music: filled for "Play", subtle for "Shuffle".
struct PillButtonStyle: ButtonStyle {
    var prominent: Bool
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .labelStyle(.titleAndIcon)
            .frame(maxWidth: .infinity, minHeight: 50)
            .foregroundStyle(prominent ? Color.white : Color.accentColor)
            .background {
                if prominent {
                    Capsule().fill(LinearGradient(colors: [Color.accentColor, Color.accentColor.opacity(0.82)],
                                                  startPoint: .top, endPoint: .bottom))
                        .shadow(color: Color.accentColor.opacity(0.35), radius: 10, y: 5)
                } else {
                    Capsule().fill(Color(.tertiarySystemFill))
                }
            }
            .opacity(enabled ? 1 : 0.4)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

// MARK: Genre thumbnails (Jazz, B.O, Classical…)

/// One color and one icon per music genre, for more graphic thumbnails.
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
        // Color derived from the name for the other folders.
        let base = StationLogo.tint(for: name)
        return GenreStyle(icon: "music.note", colors: [base, base.opacity(0.55)])
    }
}

/// The visual of a folder without a cover: gradient, glowing halo and large genre icon.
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

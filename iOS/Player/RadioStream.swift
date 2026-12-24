import AVFoundation

// What a live stream needs, whatever plays it. Also compiled into the Apple Watch app.

struct TrackInfo: Equatable {
    var artist: String
    var title: String
    var coverURL: String?

    var searchQuery: String { "\(artist) \(title)" }
}

extension TrackInfo {
    /// Reads the title sent by the stream ("Artist - Title", with the variants seen on real stations).
    init?(icy raw: String, station: Station) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        var artist = "", title = ""
        if let r = text.range(of: #"text="[^"]*""#, options: .regularExpression) {
            // iHeart format (Power 105.1, Hot 97…): "Artist - text="Title" song_spot="M" …"
            title = String(text[r].dropFirst(6).dropLast())
            artist = String(text[..<r.lowerBound]).trimmingCharacters(in: .whitespaces)
            if artist.hasSuffix("-") { artist = String(artist.dropLast()) }
            if artist.isEmpty, let a = text.range(of: #"artist="[^"]+""#, options: .regularExpression) {
                artist = String(text[a].dropFirst(8).dropLast())
            }
        } else {
            let parts = text.components(separatedBy: " - ")
            if parts.count >= 2 {
                artist = parts[0]
                title = parts.dropFirst().joined(separator: " - ")
            }
        }
        artist = artist.trimmingCharacters(in: .whitespaces)
        title = title.trimmingCharacters(in: .whitespaces)
        let name = station.cleanTitle.lowercased()
        // No usable title (jingle, station name, ad): we show the station.
        guard !artist.isEmpty, !title.isEmpty, artist.lowercased() != name, title.lowercased() != name,
              !title.contains("=\""), !artist.contains("=\"") else { return nil }
        self.init(artist: artist.capitalizedIfShouting, title: title.capitalizedIfShouting, coverURL: nil)
    }
}

extension String {
    /// "THE BEACH BOYS" becomes "The Beach Boys".
    var capitalizedIfShouting: String { self == uppercased() && count > 3 ? localizedCapitalized : self }
}

/// Receives the stream's ICY metadata ("Artist - Title").
final class MetadataBridge: NSObject, AVPlayerItemMetadataOutputPushDelegate {
    var onTitle: ((String) -> Void)?

    func metadataOutput(_ output: AVPlayerItemMetadataOutput,
                        didOutputTimedMetadataGroups groups: [AVTimedMetadataGroup],
                        from track: AVPlayerItemTrack?) {
        for group in groups {
            for item in group.items {
                let isTitle = item.commonKey == .commonKeyTitle
                    || (item.identifier?.rawValue.lowercased().contains("streamtitle") ?? false)
                guard isTitle else { continue }
                Task {
                    if let value = try? await item.load(.stringValue), !value.isEmpty {
                        await MainActor.run { self.onTitle?(value) }
                    }
                }
            }
        }
    }
}

/// Turns a .pls / .m3u link into a direct stream link.
enum StreamResolver {
    static func resolve(_ link: String) async -> URL? {
        guard let url = URL(string: link) else { return nil }
        let ext = url.pathExtension.lowercased()
        guard ext == "pls" || ext == "m3u" else { return url }
        guard let data = await Net.download(link),
              let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else { return url }
        for line in text.components(separatedBy: .newlines) {
            var l = line.trimmingCharacters(in: .whitespaces)
            if let eq = l.firstIndex(of: "="), l.lowercased().hasPrefix("file") { l = String(l[l.index(after: eq)...]) }
            if l.hasPrefix("http"), let u = URL(string: l) { return u }
        }
        return url
    }
}

/// Current title of Radio France stations (FIP and its webradios, Mouv', Inter…).
enum RadioFrance {
    private static let ids: [String: Int] = [
        "franceinter": 1, "franceinfo": 2, "francemusique": 4, "franceculture": 5, "mouv": 6, "fip": 7,
        "fiprock": 64, "fipjazz": 65, "fipgroove": 66, "fipworld": 69, "fipnouveautes": 70, "fipreggae": 71,
        "fipelectro": 74, "fipmetal": 77, "fippop": 78, "fiphiphop": 95, "fipsacrefrancais": 96
    ]

    static func id(for streamURL: String) -> Int? {
        guard let r = streamURL.range(of: #"icecast\.radiofrance\.fr/[a-z]+-"#, options: .regularExpression) else { return nil }
        let key = streamURL[r].replacingOccurrences(of: "icecast.radiofrance.fr/", with: "").dropLast()
        return ids[String(key)]
    }

    struct Now { var track: TrackInfo?; var program: String?; var refresh: Double }

    static func now(id: Int) async -> Now {
        let src = "https://api.radiofrance.fr/livemeta/live/\(id)/transistor_musical_player"
        guard let data = await Net.download(src),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let now = json["now"] as? [String: Any] else { return Now(track: nil, program: nil, refresh: 30) }
        let refresh = min(max(((json["delayToRefresh"] as? Double) ?? 30000) / 1000, 15), 120)
        let second = now["secondLine"] as? String ?? ""
        let parts = second.components(separatedBy: " • ")
        if parts.count >= 2 {
            let cover = (now["cover"] as? String).map { "https://www.radiofrance.fr/pikapi/images/\($0)/400x400" }
            return Now(track: TrackInfo(artist: parts[0].capitalizedIfShouting,
                                        title: parts.dropFirst().joined(separator: " • "), coverURL: cover),
                       program: nil, refresh: refresh)
        }
        return Now(track: nil, program: second.isEmpty ? now["firstLine"] as? String : second, refresh: refresh)
    }
}

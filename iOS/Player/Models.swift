import Foundation

// Taken from the Mac version (Sources/Player/Radios): same formats, same rules,
// so that playlists move from one to the other without conversion.

/// A radio station, as described in the XSPF playlist (VLC's format).
struct Station: Identifiable, Hashable, Codable {
    var title: String
    var url: String
    var group: String
    var style: String
    var image: String

    var id: String { url }

    /// Name without the technical mention "(AAC 192k)", "(MP3 128k)"…
    var cleanTitle: String {
        title.replacingOccurrences(of: #"\s*\((AAC|MP3)[^)]*\)"#, with: "",
                                   options: [.regularExpression, .caseInsensitive])
    }

    /// Readable category: "Angleterre · Soul" or "FIP".
    var subtitle: String { style.isEmpty ? group : "\(group) · \(style)" }

    /// Initials for thumbnails without a logo.
    var initials: String {
        let words = cleanTitle.split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        let letters = words.prefix(2).compactMap { $0.first }.map { String($0) }
        return letters.joined().uppercased()
    }
}

/// Same rules as the Mac version for naming cached logos.
enum Naming {
    static func slug(_ s: String) -> String {
        let folded = String(String.UnicodeScalarView(
            s.decomposedStringWithCanonicalMapping.unicodeScalars.filter { !(0x300...0x36F).contains($0.value) }
        )).lowercased()
        let dashed = folded.replacingOccurrences(of: "[^a-z0-9]+", with: "-", options: .regularExpression)
        return dashed.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
    }

    /// djb2, identical to the Mac version.
    static func hash(_ s: String) -> String {
        var h: UInt32 = 5381
        for scalar in s.unicodeScalars {
            let v = scalar.value
            let code: UInt32 = v <= 0xFFFF ? v : 0xD800 + ((v - 0x10000) >> 10)
            h = UInt32(truncatingIfNeeded: UInt64(h) &* 33) ^ code
        }
        return String(h, radix: 36)
    }
}

// MARK: Worldwide radio-browser.info directory

struct RadioResult: Identifiable, Hashable {
    var id: String
    var name: String
    var url: String
    var favicon: String
    var country: String
    var tags: [String]
    var codec: String
    var bitrate: Int

    var station: Station {
        Station(title: name, url: url, group: "Mes ajouts", style: tags.first?.capitalized ?? "", image: favicon)
    }

    var details: String {
        var parts: [String] = []
        if !country.isEmpty { parts.append(country) }
        if !tags.isEmpty { parts.append(tags.prefix(3).joined(separator: ", ")) }
        if !codec.isEmpty { parts.append(bitrate > 0 ? "\(codec) \(bitrate)k" : codec) }
        return parts.joined(separator: " · ")
    }
}

enum RadioBrowser {
    private static let servers = ["de1", "nl1", "at1", "fi1"]

    static func search(_ query: String) async -> [RadioResult] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return [] }
        var results = await fetch(field: "name", value: q)
        if results.count < 10 {
            for r in await fetch(field: "tag", value: q.lowercased()) where !results.contains(where: { $0.url == r.url }) {
                results.append(r)
            }
        }
        return results
    }

    private static func fetch(field: String, value: String) async -> [RadioResult] {
        for host in servers {
            var c = URLComponents(string: "https://\(host).api.radio-browser.info/json/stations/search")!
            c.queryItems = [
                URLQueryItem(name: field, value: value), URLQueryItem(name: "limit", value: "40"),
                URLQueryItem(name: "hidebroken", value: "true"), URLQueryItem(name: "order", value: "clickcount"),
                URLQueryItem(name: "reverse", value: "true")
            ]
            guard let src = c.url?.absoluteString, let data = await Net.download(src),
                  let list = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { continue }
            return list.compactMap { d in
                guard let id = d["stationuuid"] as? String,
                      let name = (d["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else { return nil }
                let resolved = (d["url_resolved"] as? String) ?? ""
                let url = resolved.isEmpty ? ((d["url"] as? String) ?? "") : resolved
                guard !url.isEmpty else { return nil }
                let tags = ((d["tags"] as? String) ?? "").split(separator: ",")
                    .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                return RadioResult(id: id, name: name, url: url, favicon: (d["favicon"] as? String) ?? "",
                                   country: (d["country"] as? String) ?? "", tags: tags,
                                   codec: (d["codec"] as? String) ?? "", bitrate: (d["bitrate"] as? Int) ?? 0)
            }
        }
        return []
    }
}

enum Net {
    static func download(_ src: String) async -> Data? {
        guard let url = URL(string: src) else { return nil }
        var req = URLRequest(url: url, timeoutInterval: 15)
        req.setValue("Mozilla/5.0 (iPhone) Player/1.0", forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode ?? 200 < 400 else { return nil }
        return data
    }
}

// MARK: XSPF (VLC) and M3U playlists

enum PlaylistWriter {
    static func esc(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&#39;")
    }

    /// Same format as the Mac version: the "group · genre" annotation carries the classification.
    static func xspf(_ list: [Station], title: String) -> String {
        var x = """
        <?xml version="1.0" encoding="UTF-8"?>
        <playlist xmlns="http://xspf.org/ns/0/" version="1">
          <title>\(esc(title))</title>
          <trackList>

        """
        for s in list {
            x += "    <track>\n"
            x += "      <location>\(esc(s.url))</location>\n"
            x += "      <title>\(esc(s.title))</title>\n"
            // Logos picked from the photo library are file:// paths: keep them, this file is where they are saved.
            if !s.image.isEmpty { x += "      <image>\(esc(s.image))</image>\n" }
            x += "      <annotation>\(esc(s.subtitle))</annotation>\n"
            x += "    </track>\n"
        }
        x += "  </trackList>\n</playlist>\n"
        return x
    }
}

/// Minimal XSPF reader: location, title, annotation ("group · genre"), image.
final class XSPFParser: NSObject, XMLParserDelegate {
    private var result: [Station] = []
    private var current: [String: String]?
    private var text = ""
    private(set) var playlistTitle: String?

    static func parse(_ data: Data) -> (stations: [Station], title: String?) {
        let delegate = XSPFParser()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.parse()
        return (delegate.result, delegate.playlistTitle)
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        if elementName == "track" { current = [:] }
        text = ""
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        text += string
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?) {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if current == nil, elementName == "title", playlistTitle == nil, !value.isEmpty { playlistTitle = value }
        if current != nil, ["location", "title", "annotation", "image"].contains(elementName) {
            current?[elementName] = value
        }
        if elementName == "track", let c = current {
            let annotation = c["annotation"] ?? "Radios"
            var group = annotation, style = ""
            if let r = annotation.range(of: " · ", options: .backwards) {
                group = String(annotation[..<r.lowerBound])
                style = String(annotation[r.upperBound...])
            }
            if let url = c["location"], let title = c["title"], !url.isEmpty, !title.isEmpty {
                result.append(Station(title: title, url: url, group: group.isEmpty ? "Radios" : group,
                                      style: style, image: c["image"] ?? ""))
            }
            current = nil
        }
        text = ""
    }
}

/// Extended M3U reader: #EXTINF (title, tvg-logo, group-title) and #EXTGRP.
enum M3UParser {
    static func parse(_ text: String) -> [Station] {
        var out: [Station] = []
        var title = "", logo = "", group = "Importées"
        for raw in text.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("#EXTGRP:") {
                group = String(line.dropFirst(8))
            } else if line.hasPrefix("#EXTINF") {
                title = line.components(separatedBy: ",").dropFirst().joined(separator: ",").trimmingCharacters(in: .whitespaces)
                logo = ""
                if let r = line.range(of: #"tvg-logo="[^"]*""#, options: .regularExpression) {
                    logo = String(line[r].dropFirst(10).dropLast())
                }
                if let g = line.range(of: #"group-title="[^"]*""#, options: .regularExpression) {
                    group = String(line[g].dropFirst(13).dropLast())
                }
            } else if !line.isEmpty, !line.hasPrefix("#"), line.contains("://") {
                let parts = group.components(separatedBy: " / ")
                out.append(Station(title: title.isEmpty ? line : title, url: line, group: parts[0],
                                   style: parts.count > 1 ? parts[1] : "", image: logo))
                title = ""; logo = ""
            }
        }
        return out
    }
}

// MARK: Current title

struct TrackInfo: Equatable {
    var artist: String
    var title: String
    var coverURL: String?

    var searchQuery: String { "\(artist) \(title)" }
    var spotifyURL: URL? { Links.spotify(searchQuery) }
    var appleMusicURL: URL? { Links.appleMusic(searchQuery) }
}

enum Links {
    static func spotify(_ q: String) -> URL? {
        URL(string: "https://open.spotify.com/search/" + (q.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? ""))
    }
    static func appleMusic(_ q: String) -> URL? {
        URL(string: "https://music.apple.com/fr/search?term=" + (q.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""))
    }
    static let github = URL(string: "https://github.com/olivier-utopiaz/player")!
    static let issues = URL(string: "https://github.com/olivier-utopiaz/player/issues")!
    static let discord = URL(string: "https://discord.gg/ZUdKePDbz9")!
    /// Privacy policy on the app's website, in the app's language (required in the app by App Review guideline 5.1.1).
    static var privacy: URL {
        Bundle.main.preferredLocalizations.first == "fr"
            ? URL(string: "https://player.utopiaz.net/confidentialite/")!
            : URL(string: "https://player.utopiaz.net/en/privacy/")!
    }
    /// Terms of use on the app's website, at the section about driving.
    static var drivingTerms: URL {
        Bundle.main.preferredLocalizations.first == "fr"
            ? URL(string: "https://player.utopiaz.net/conditions-utilisation/#voiture")!
            : URL(string: "https://player.utopiaz.net/en/terms/#driving")!
    }
}

extension String {
    /// "THE BEACH BOYS" becomes "The Beach Boys".
    var capitalizedIfShouting: String { self == uppercased() && count > 3 ? localizedCapitalized : self }
}

// MARK: What the app can play

/// A live radio station, an album track (Plex) or a podcast episode.
enum MediaKind: String, Codable, Hashable { case radio, track, episode }

struct MediaItem: Identifiable, Hashable, Codable {
    var id: String
    var kind: MediaKind
    var title: String
    var subtitle: String
    var streamURL: String
    var artworkURL: String?
    var station: Station?
    var duration: Double?
    /// Notes of a podcast episode.
    var notes: String?
    /// Chapters of the episode, given by the feed or by a JSON file.
    var chapters: [Chapter]?
    var chaptersURL: String?

    static func radio(_ s: Station) -> MediaItem {
        MediaItem(id: s.url, kind: .radio, title: s.cleanTitle, subtitle: s.subtitle, streamURL: s.url,
                  artworkURL: s.image.isEmpty ? nil : s.image, station: s)
    }
}

/// Notifies the screens when an episode progresses or changes state (played, unplayed).
@MainActor
final class ProgressSignal: ObservableObject {
    static let shared = ProgressSignal()
    func changed() { objectWillChange.send() }
}

/// Playback position of episodes, to resume where we left off
/// and know which ones have already been played, as in the Podcasts app.
@MainActor
enum EpisodeProgress {
    private static let key = "episodeProgress"
    private static var all: [String: [Double]] {
        get { UserDefaults.standard.dictionary(forKey: key) as? [String: [Double]] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: key); ProgressSignal.shared.changed() }
    }
    static func position(for id: String) -> Double? {
        guard let v = all[id], v.last != -1 else { return nil }
        return v.first
    }
    static func fraction(for id: String) -> Double? {
        guard let v = all[id], v.count == 2, v[1] > 0 else { return nil }
        return min(1, v[0] / v[1])
    }
    /// Remaining time of a started episode.
    static func remaining(for id: String) -> Double? {
        guard let v = all[id], v.count == 2, v[1] > 0, v[0] > 0 else { return nil }
        return max(0, v[1] - v[0])
    }
    static func save(_ pos: Double, duration: Double, for id: String) {
        // Almost finished: we consider it played.
        if duration > 0, pos / duration > 0.97 { markPlayed(id); return }
        all[id] = [pos, duration]
    }
    static func markPlayed(_ id: String) { all[id] = [0, -1] }
    static func markPlayed(_ ids: [String]) {
        var a = all
        for id in ids { a[id] = [0, -1] }
        all = a
    }
    static func markUnplayed(_ id: String) { var a = all; a[id] = nil; all = a }
    static func isPlayed(_ id: String) -> Bool { all[id]?.last == -1 }
    static func duration(for id: String) -> Double? {
        guard let v = all[id], v.count == 2, v[1] > 0 else { return nil }
        return v[1]
    }
    static func isInProgress(_ id: String) -> Bool { remaining(for: id) != nil && !isPlayed(id) }
}

/// "45 min", "1 h 12", "12 min restantes".
func shortDuration(_ s: Double) -> String {
    let m = Int((s / 60).rounded())
    if m < 1 { return "< 1 min" }
    if m < 60 { return "\(m) min" }
    return m % 60 == 0 ? "\(m / 60) h" : "\(m / 60) h \(String(format: "%02d", m % 60))"
}

/// Episode date as in Podcasts: "AUJOURD'HUI", "HIER", "IL Y A 3 JOURS", "12 NOV.".
func episodeDate(_ d: Date) -> String {
    let cal = Calendar.current
    if cal.isDateInToday(d) { return "AUJOURD'HUI".loc }
    if cal.isDateInYesterday(d) { return "HIER".loc }
    let days = cal.dateComponents([.day], from: cal.startOfDay(for: d), to: cal.startOfDay(for: Date())).day ?? 0
    if days > 0 && days < 7 { return String(localized: "IL Y A \(days) JOURS") }
    let f = DateFormatter()
    f.locale = Locale.app
    f.setLocalizedDateFormatFromTemplate(cal.isDate(d, equalTo: Date(), toGranularity: .year) ? "d MMM" : "d MMM yyyy")
    return f.string(from: d).uppercased()
}

func formatTime(_ s: Double) -> String {
    guard s.isFinite, s >= 0 else { return "--:--" }
    let t = Int(s), h = t / 3600, m = (t % 3600) / 60, sec = t % 60
    return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
}

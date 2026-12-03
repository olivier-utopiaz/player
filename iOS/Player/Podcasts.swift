import Foundation

// Repris de la version Mac (Sources/Player/Podcasts) : même fichier OPML, même lecteur RSS.

struct Podcast: Identifiable, Hashable {
    var id: String { feedURL }
    var title: String
    var feedURL: String
    var author: String = ""
    var artwork: String?
    var episodes: [Episode] = []
    var loaded = false
}

struct Episode: Identifiable, Hashable {
    var id: String { audioURL }
    var title: String
    var audioURL: String
    var date: Date?
    var duration: Double?
    var summary: String
    var artwork: String?
    var podcastTitle: String

    var item: MediaItem {
        MediaItem(id: audioURL, kind: .episode, title: title, subtitle: podcastTitle,
                  streamURL: audioURL, artworkURL: artwork, duration: duration)
    }
}

/// Tes podcasts, rangés dans Fichiers › Sur mon iPhone › Player › podcasts.opml,
/// un format que toutes les apps de podcasts savent lire et exporter.
@MainActor
final class PodcastStore: ObservableObject {
    static let shared = PodcastStore()
    static let opml = StationStore.folder.appendingPathComponent("podcasts.opml")

    @Published private(set) var podcasts: [Podcast] = []
    @Published private(set) var loading = false
    @Published var message: String?

    /// Les épisodes récents de tous les abonnements, du plus récent au plus ancien.
    var latest: [Episode] {
        podcasts.flatMap { $0.episodes.prefix(5) }.sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
    }

    func load() async {
        guard let data = try? Data(contentsOf: Self.opml) else { podcasts = []; return }
        let list = OPMLParser.parse(data)
        if podcasts.isEmpty { podcasts = list }
        await refresh()
    }

    /// Recharge tous les flux.
    func refresh() async {
        guard !loading else { return }
        loading = true
        await withTaskGroup(of: (String, Podcast?).self) { group in
            for p in podcasts {
                group.addTask { (p.feedURL, await FeedLoader.load(p)) }
            }
            for await (url, updated) in group {
                if let updated, let i = podcasts.firstIndex(where: { $0.feedURL == url }) { podcasts[i] = updated }
            }
        }
        loading = false
    }

    func podcast(_ feedURL: String) -> Podcast? { podcasts.first { $0.feedURL == feedURL } }
    func isSubscribed(_ feedURL: String) -> Bool { podcasts.contains { $0.feedURL == feedURL } }

    // MARK: Abonnements

    func subscribe(title: String, feedURL: String, artwork: String? = nil) async {
        guard !isSubscribed(feedURL) else { return }
        podcasts.append(Podcast(title: title, feedURL: feedURL, artwork: artwork))
        saveOPML()
        await reload(feedURL)
    }

    func unsubscribe(_ p: Podcast) {
        podcasts.removeAll { $0.feedURL == p.feedURL }
        saveOPML()
    }

    /// Importe une liste OPML (exportée de Player Mac ou d'une autre app de podcasts).
    func importOPML(_ urls: [URL]) async {
        var fresh: [Podcast] = []
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            guard let data = try? Data(contentsOf: url) else { continue }
            for p in OPMLParser.parse(data) where !isSubscribed(p.feedURL) && !fresh.contains(where: { $0.feedURL == p.feedURL }) {
                fresh.append(p)
            }
        }
        message = fresh.isEmpty ? "Aucun nouveau podcast dans ce fichier."
            : fresh.count == 1 ? "1 podcast importé." : "\(fresh.count) podcasts importés."
        guard !fresh.isEmpty else { return }
        podcasts += fresh
        saveOPML()
        await refresh()
    }

    private func reload(_ feedURL: String) async {
        guard let p = podcast(feedURL), let fresh = await FeedLoader.load(p),
              let i = podcasts.firstIndex(where: { $0.feedURL == feedURL }) else { return }
        podcasts[i] = fresh
    }

    private func saveOPML() {
        var x = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<opml version=\"2.0\">\n  <head><title>Mes podcasts</title></head>\n  <body>\n"
        for p in podcasts {
            let t = PlaylistWriter.esc(p.title)
            x += "    <outline type=\"rss\" text=\"\(t)\" title=\"\(t)\" xmlUrl=\"\(PlaylistWriter.esc(p.feedURL))\"/>\n"
        }
        x += "  </body>\n</opml>\n"
        try? FileManager.default.createDirectory(at: StationStore.folder, withIntermediateDirectories: true)
        try? x.write(to: Self.opml, atomically: true, encoding: .utf8)
    }
}

enum FeedLoader {
    static func load(_ p: Podcast) async -> Podcast? {
        guard let data = await Net.download(p.feedURL) else { return nil }
        var out = RSSParser.parse(data, podcastTitle: p.title)
        // Le nom choisi (OPML) prime sur celui du flux.
        if !p.title.isEmpty, p.title != p.feedURL { out.title = p.title }
        if out.artwork == nil { out.artwork = p.artwork }
        out.feedURL = p.feedURL
        out.loaded = true
        return out
    }
}

final class OPMLParser: NSObject, XMLParserDelegate {
    private var list: [Podcast] = []
    static func parse(_ data: Data) -> [Podcast] {
        let d = OPMLParser(); let p = XMLParser(data: data); p.delegate = d; p.parse(); return d.list
    }
    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes a: [String: String] = [:]) {
        if elementName == "outline", let url = a["xmlUrl"] {
            list.append(Podcast(title: a["text"] ?? a["title"] ?? url, feedURL: url))
        }
    }
}

/// Lecteur RSS de podcast (RSS 2.0 + balises iTunes).
final class RSSParser: NSObject, XMLParserDelegate {
    private var podcast = Podcast(title: "", feedURL: "")
    private var item: [String: String]?
    private var text = ""
    private var inImage = false
    private var podcastTitle = ""

    static func parse(_ data: Data, podcastTitle: String) -> Podcast {
        let d = RSSParser(); d.podcastTitle = podcastTitle
        let p = XMLParser(data: data); p.delegate = d; p.parse()
        return d.podcast
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes a: [String: String] = [:]) {
        text = ""
        switch name {
        case "item": item = [:]
        case "image": inImage = item == nil
        case "enclosure": if item != nil, let u = a["url"] { item?["audio"] = u }
        case "itunes:image":
            if let h = a["href"] { if item != nil { item?["image"] = h } else if podcast.artwork == nil { podcast.artwork = h } }
        default: break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }
    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) { text += String(data: CDATABlock, encoding: .utf8) ?? "" }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName qName: String?) {
        let v = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if item != nil {
            switch name {
            case "title": item?["title"] = v
            case "pubDate": item?["date"] = v
            case "itunes:duration": item?["duration"] = v
            case "itunes:summary", "description": if item?["summary"] == nil { item?["summary"] = v }
            case "item":
                if let i = item, let audio = i["audio"] {
                    podcast.episodes.append(Episode(
                        title: i["title"] ?? "Épisode", audioURL: audio, date: Self.date(i["date"]),
                        duration: Self.duration(i["duration"]), summary: Self.plain(i["summary"] ?? ""),
                        artwork: i["image"] ?? podcast.artwork,
                        podcastTitle: podcast.title.isEmpty ? podcastTitle : podcast.title))
                }
                item = nil
            default: break
            }
        } else {
            switch name {
            case "title" where podcast.title.isEmpty && !inImage: podcast.title = v
            case "itunes:author": podcast.author = v
            case "url" where inImage && podcast.artwork == nil: podcast.artwork = v
            case "image": inImage = false
            default: break
            }
        }
        text = ""
    }

    private static let rfc822: [DateFormatter] = ["EEE, dd MMM yyyy HH:mm:ss Z", "EEE, dd MMM yyyy HH:mm:ss zzz", "dd MMM yyyy HH:mm:ss Z", "EEE, dd MMM yyyy HH:mm Z"].map {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = $0; return f
    }

    static func date(_ s: String?) -> Date? {
        guard let s else { return nil }
        for f in rfc822 { if let d = f.date(from: s) { return d } }
        return ISO8601DateFormatter().date(from: s)
    }

    static func duration(_ s: String?) -> Double? {
        guard let s, !s.isEmpty else { return nil }
        let parts = s.split(separator: ":").compactMap { Double($0) }
        return parts.reduce(0) { $0 * 60 + $1 }
    }

    static func plain(_ html: String) -> String {
        html.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "&nbsp;", with: " ").replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }
}

/// Un podcast trouvé dans l'annuaire d'Apple Podcasts.
struct PodcastResult: Identifiable, Hashable {
    var id: String { feedURL }
    var title: String
    var author: String
    var feedURL: String
    var artwork: String?
}

enum PodcastDirectory {
    static func search(_ query: String) async -> [PodcastResult] {
        var c = URLComponents(string: "https://itunes.apple.com/search")!
        c.queryItems = [URLQueryItem(name: "media", value: "podcast"), URLQueryItem(name: "country", value: "FR"),
                        URLQueryItem(name: "limit", value: "30"), URLQueryItem(name: "term", value: query)]
        guard let src = c.url?.absoluteString, let data = await Net.download(src),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = json["results"] as? [[String: Any]] else { return [] }
        return list.compactMap { d in
            guard let feed = d["feedUrl"] as? String, let title = d["collectionName"] as? String else { return nil }
            return PodcastResult(title: title, author: d["artistName"] as? String ?? "", feedURL: feed,
                                 artwork: (d["artworkUrl600"] as? String) ?? (d["artworkUrl100"] as? String))
        }
    }
}

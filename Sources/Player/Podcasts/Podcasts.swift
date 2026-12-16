import UserNotifications
import AppKit
import UniformTypeIdentifiers

struct Podcast: Identifiable, Hashable {
    var id: String { feedURL }
    var title: String
    var feedURL: String
    var author: String = ""
    var artwork: String?
    /// Serial show (itunes:type "serial"): episodes are meant to be heard in order, oldest first.
    var serial = false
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
    var chaptersURL: String? = nil
    var chapters: [Chapter]? = nil
}

/// Your podcasts, stored in an OPML file (Musique › Podcasts), readable by every podcast app.
@MainActor
final class PodcastStore: ObservableObject {
    /// The chosen file, otherwise podcasts.opml, otherwise the OPML already present in Musique › Podcasts.
    static var opml: URL {
        let d = UserDefaults.standard
        if let p = d.string(forKey: "podcasts-path") { return URL(fileURLWithPath: p) }
        let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Music/Podcasts", isDirectory: true)
        var chosen = folder.appendingPathComponent("podcasts.opml")
        if !FileManager.default.fileExists(atPath: chosen.path),
           let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path),
           let f = names.filter({ $0.hasSuffix(".opml") }).sorted().first {
            chosen = folder.appendingPathComponent(f)
        }
        d.set(chosen.path, forKey: "podcasts-path")
        return chosen
    }

    @Published private(set) var podcasts: [Podcast] = []
    @Published private(set) var loading = false
    @Published private(set) var error: String?
    /// The subscription list has been read (the sync waits for this moment).
    private(set) var listLoaded = false

    var latest: [Episode] {
        podcasts.flatMap { $0.episodes.prefix(3) }.sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
    }

    func load() async {
        DefaultSelection.installIfNeeded()
        // No subscriptions yet.
        guard let data = try? Data(contentsOf: Self.opml) else { podcasts = []; error = nil; listLoaded = true; return }
        podcasts = OPMLParser.parse(data).map(withCustomArtwork)
        listLoaded = true
        loading = true
        await withTaskGroup(of: (String, Podcast?).self) { group in
            for p in podcasts {
                group.addTask { (p.feedURL, await FeedLoader.load(p)) }
            }
            for await (url, updated) in group {
                if let updated, let i = podcasts.firstIndex(where: { $0.feedURL == url }) { podcasts[i] = withCustomArtwork(updated) }
            }
        }
        loading = false
        checkNewEpisodes()
        await repairArtwork()
    }

    // MARK: New episode alerts

    private static var knownFile: URL { LibraryPaths.support.appendingPathComponent("episodes-connus.json") }

    /// Compares with the episodes already known: one alert per new item. A podcast that was just added does not trigger any.
    func checkNewEpisodes() {
        var known = (try? Data(contentsOf: Self.knownFile)).flatMap { try? JSONDecoder().decode([String: [String]].self, from: $0) } ?? [:]
        let alerts = UserDefaults.standard.object(forKey: "episode-alerts") as? Bool ?? true
        for p in podcasts where p.loaded && !p.episodes.isEmpty {
            let ids = p.episodes.prefix(30).map(\.id)
            defer { known[p.feedURL] = ids }
            guard let before = known[p.feedURL], alerts else { continue }
            let old = Set(before)
            for e in p.episodes.prefix(5).filter({ !old.contains($0.id) }).prefix(2) {
                let c = UNMutableNotificationContent()
                c.title = p.title
                c.body = String(localized: "Nouvel épisode : \(e.title)")
                c.sound = .default
                c.threadIdentifier = p.feedURL
                c.userInfo = ["episode": e.id, "podcast": p.feedURL]
                UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "episode-" + Naming.hash(e.id), content: c, trigger: nil))
            }
        }
        known = known.filter { k, _ in podcasts.contains { $0.feedURL == k } }
        try? FileManager.default.createDirectory(at: LibraryPaths.support, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(known) { try? data.write(to: Self.knownFile, options: .atomic) }
    }

    // MARK: Subscriptions

    func subscribe(title: String, feedURL: String) async {
        guard !podcasts.contains(where: { $0.feedURL == feedURL }) else { return }
        podcasts.append(Podcast(title: title, feedURL: feedURL))
        saveOPML()
        await reload(feedURL)
        await repairArtwork()
    }

    func unsubscribe(_ p: Podcast) {
        podcasts.removeAll { $0.feedURL == p.feedURL }
        saveOPML()
    }

    func edit(_ p: Podcast, title: String, feedURL: String) async {
        guard let i = podcasts.firstIndex(where: { $0.feedURL == p.feedURL }) else { return }
        podcasts[i].title = title
        podcasts[i].feedURL = feedURL
        saveOPML()
        await reload(feedURL)
    }

    /// Subscriptions received from the other devices: keeps the feeds already loaded, loads the new ones.
    func applySync(_ list: [SyncPodcast]) async {
        let current = podcasts.map { SyncPodcast(title: $0.title, feedURL: $0.feedURL) }
        guard list != current else { return }
        var fresh: [String] = []
        podcasts = list.map { s in
            if var p = podcasts.first(where: { $0.feedURL == s.feedURL }) { p.title = s.title; return p }
            fresh.append(s.feedURL)
            return Podcast(title: s.title, feedURL: s.feedURL)
        }
        saveOPML()
        for f in fresh { await reload(f) }
        if !fresh.isEmpty { await repairArtwork() }
    }

    /// Imports an OPML list (exported from another podcast app).
    func importOPML() async {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = ["opml", "xml"].compactMap { UTType(filenameExtension: $0) }
        panel.prompt = "Importer".loc
        panel.message = "Choisis une liste de podcasts au format OPML.".loc
        guard panel.runModal() == .OK, let url = panel.url, let data = try? Data(contentsOf: url) else { return }
        let fresh = OPMLParser.parse(data).filter { p in !podcasts.contains { $0.feedURL == p.feedURL } }
        guard !fresh.isEmpty else { return }
        podcasts += fresh
        saveOPML()
        for p in fresh { await reload(p.feedURL) }
    }

    // MARK: Custom image

    private var customArtwork: [String: String] {
        get { UserDefaults.standard.dictionary(forKey: "podcast-artwork") as? [String: String] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: "podcast-artwork") }
    }

    /// Covers found online when the feed does not provide one, or its link no longer responds.
    private var foundArtwork: [String: String] {
        get { UserDefaults.standard.dictionary(forKey: "podcast-artwork-found") as? [String: String] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: "podcast-artwork-found") }
    }
    /// Feeds already checked during this session.
    private var checkedArtwork = Set<String>()

    /// Applies the chosen (or found) cover to the podcast and to the episodes that used the feed's cover.
    private func withCustomArtwork(_ p: Podcast) -> Podcast {
        guard let own = customArtwork[p.feedURL] ?? foundArtwork[p.feedURL] else { return p }
        var p = p
        let original = p.artwork
        p.artwork = own
        for i in p.episodes.indices where p.episodes[i].artwork == nil || p.episodes[i].artwork == original {
            p.episodes[i].artwork = own
        }
        return p
    }

    /// Image picked by hand; nil goes back to the feed's image.
    func setArtwork(_ p: Podcast, _ url: String?) {
        customArtwork[p.feedURL] = url
        if url == nil { foundArtwork[p.feedURL] = nil; checkedArtwork.insert(p.feedURL) }
        guard let i = podcasts.firstIndex(where: { $0.feedURL == p.feedURL }) else { return }
        if url != nil { podcasts[i] = withCustomArtwork(podcasts[i]) } else { Task { await reload(p.feedURL) } }
    }

    /// Feed without an image, or an image that no longer displays: Player looks for one in Apple Podcasts then Deezer.
    private func repairArtwork() async {
        for p in podcasts where p.loaded && customArtwork[p.feedURL] == nil && foundArtwork[p.feedURL] == nil
            && !checkedArtwork.contains(p.feedURL) {
            checkedArtwork.insert(p.feedURL)
            if let a = p.artwork, await Artwork.shared.remote(a) != nil { continue }
            guard let found = await PodcastArt.best(title: p.title) else { continue }
            foundArtwork[p.feedURL] = found
            if let i = podcasts.firstIndex(where: { $0.feedURL == p.feedURL }) { podcasts[i] = withCustomArtwork(podcasts[i]) }
        }
    }

    func isSubscribed(_ feedURL: String) -> Bool { podcasts.contains { $0.feedURL == feedURL } }

    private func reload(_ feedURL: String) async {
        guard let p = podcasts.first(where: { $0.feedURL == feedURL }), let fresh = await FeedLoader.load(p),
              let i = podcasts.firstIndex(where: { $0.feedURL == feedURL }) else { return }
        podcasts[i] = withCustomArtwork(fresh)
        saveOPML()
    }

    private func saveOPML() {
        var x = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<opml version=\"2.0\">\n  <head><title>Mes podcasts</title></head>\n  <body>\n"
        for p in podcasts {
            let t = PlaylistWriter.esc(p.title)
            x += "    <outline type=\"rss\" text=\"\(t)\" title=\"\(t)\" xmlUrl=\"\(PlaylistWriter.esc(p.feedURL))\"/>\n"
        }
        x += "  </body>\n</opml>\n"
        try? FileManager.default.createDirectory(at: Self.opml.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? x.write(to: Self.opml, atomically: true, encoding: .utf8)
        error = nil
    }

    /// The episode to play after `id`: the next unplayed one of the same podcast
    /// (older ones first, or newer ones first for a serial show). Nil when there is none left.
    func nextEpisode(after id: String) -> MediaItem? {
        Self.nextEpisode(after: id, in: podcasts, isPlayed: EpisodeProgress.isPlayed).flatMap { items([$0]).first }
    }

    static func nextEpisode(after id: String, in podcasts: [Podcast], isPlayed: (String) -> Bool) -> Episode? {
        guard let p = podcasts.first(where: { $0.episodes.contains { $0.id == id } }) else { return nil }
        // Newest first, whatever the order of the feed.
        let list = p.episodes.sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
        guard let i = list.firstIndex(where: { $0.id == id }) else { return nil }
        let newer = Array(list[..<i].reversed()), older = Array(list[(i + 1)...])
        let order = p.serial ? newer + older : older + newer
        return order.first { $0.id != id && !isPlayed($0.id) }
    }

    func items(_ episodes: [Episode]) -> [MediaItem] {
        episodes.map { e in
            MediaItem(id: e.audioURL, kind: .episode, title: e.title, subtitle: e.podcastTitle,
                      streamURL: e.audioURL, artworkURL: e.artwork, duration: e.duration,
                      chapters: e.chapters, chaptersURL: e.chaptersURL)
        }
    }
}

enum FeedLoader {
    static func load(_ p: Podcast) async -> Podcast? {
        guard let data = await Artwork.download(p.feedURL) else { return nil }
        var out = RSSParser.parse(data, podcastTitle: p.title)
        // The name chosen in the app (OPML) takes precedence over the feed's.
        if !p.title.isEmpty, p.title != p.feedURL { out.title = p.title }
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

/// Podcast RSS reader (RSS 2.0 + iTunes tags).
final class RSSParser: NSObject, XMLParserDelegate {
    fileprivate var chapters: [Chapter] = []
    private var podcast = Podcast(title: "", feedURL: "")
    private var item: [String: String]?
    private var text = ""
    private var inImage = false
    private var podcastTitle = ""

    static func parse(_ data: Data, podcastTitle: String) -> Podcast {
        let d = RSSParser(); d.podcastTitle = podcastTitle; d.chapters = []
        let p = XMLParser(data: data); p.delegate = d; p.parse()
        return d.podcast
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes a: [String: String] = [:]) {
        text = ""
        switch name {
        case "item": item = [:]; chapters = []
        case "podcast:chapters": if item != nil, let u = a["url"] { item?["chapters"] = u }
        case "psc:chapter":
            if item != nil, let start = Self.duration(a["start"]) {
                chapters.append(Chapter(start: start, title: a["title"] ?? "", image: a["image"], link: a["href"]))
            }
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
                        podcastTitle: podcast.title.isEmpty ? podcastTitle : podcast.title,
                        chaptersURL: i["chapters"], chapters: chapters.isEmpty ? nil : chapters))
                }
                item = nil
            default: break
            }
        } else {
            switch name {
            case "title" where podcast.title.isEmpty && !inImage: podcast.title = v
            case "itunes:author": podcast.author = v
            case "itunes:type": podcast.serial = v.lowercased() == "serial"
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

/// A podcast found in the Apple Podcasts directory.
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
        guard let src = c.url?.absoluteString, let data = await Artwork.download(src),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = json["results"] as? [[String: Any]] else { return [] }
        return list.compactMap { d in
            guard let feed = d["feedUrl"] as? String, let title = d["collectionName"] as? String else { return nil }
            return PodcastResult(title: title, author: d["artistName"] as? String ?? "", feedURL: feed,
                                 artwork: (d["artworkUrl600"] as? String) ?? (d["artworkUrl100"] as? String))
        }
    }
}

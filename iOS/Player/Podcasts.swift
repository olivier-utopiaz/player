import Foundation
import UserNotifications

// Taken from the Mac version (Sources/Player/Podcasts): same OPML file, same RSS reader.

struct Podcast: Identifiable, Hashable {
    var id: String { feedURL }
    var title: String
    var feedURL: String
    var author: String = ""
    var artwork: String?
    /// Category announced by the feed (itunes:category tag), usually in English.
    var category: String?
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

    var item: MediaItem {
        MediaItem(id: audioURL, kind: .episode, title: title, subtitle: podcastTitle,
                  streamURL: audioURL, artworkURL: artwork, duration: duration, notes: summary,
                  chapters: chapters, chaptersURL: chaptersURL)
    }
}

/// Your podcasts, stored in Files › On My iPhone › Player › podcasts.opml,
/// a format that every podcast app can read and export.
@MainActor
final class PodcastStore: ObservableObject {
    static let shared = PodcastStore()
    static let opml = StationStore.folder.appendingPathComponent("podcasts.opml")

    @Published private(set) var podcasts: [Podcast] = []
    @Published private(set) var loading = false
    @Published var message: String?
    /// The subscription list has been read (the sync waits for this moment).
    private(set) var listLoaded = false

    /// Recent episodes from all subscriptions, from newest to oldest.
    var latest: [Episode] {
        podcasts.flatMap { $0.episodes.prefix(5) }.sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
    }

    func load() async {
        DefaultSelection.installIfNeeded()
        guard let data = try? Data(contentsOf: Self.opml) else { podcasts = []; listLoaded = true; return }
        let list = OPMLParser.parse(data).map(dressed)
        if podcasts.isEmpty { podcasts = list }
        listLoaded = true
        await refresh()
    }

    /// Reloads all feeds.
    func refresh() async {
        guard !loading else { return }
        loading = true
        await withTaskGroup(of: (String, Podcast?).self) { group in
            for p in podcasts {
                group.addTask { (p.feedURL, await FeedLoader.load(p)) }
            }
            for await (url, updated) in group {
                if let updated, let i = podcasts.firstIndex(where: { $0.feedURL == url }) { podcasts[i] = dressed(updated) }
            }
        }
        loading = false
        checkNewEpisodes()
        syncAutoDownloads()
        await repairArtwork()
    }

    // MARK: Covers

    /// Covers picked by hand, per feed: kept even when the feed updates.
    @Published private(set) var customArtwork: [String: String] =
        UserDefaults.standard.dictionary(forKey: "podcast-artwork") as? [String: String] ?? [:]
    /// Covers found online when the feed does not provide one, or its link no longer responds.
    private var foundArtwork: [String: String] =
        UserDefaults.standard.dictionary(forKey: "podcast-artwork-found") as? [String: String] ?? [:]
    /// Feeds already checked during this session.
    private var checkedArtwork = Set<String>()

    /// Applies the chosen (or found) cover to the podcast and to the episodes that used the feed's cover.
    func dressed(_ p: Podcast) -> Podcast {
        guard let own = customArtwork[p.feedURL] ?? foundArtwork[p.feedURL] else { return p }
        var p = p
        let original = p.artwork
        p.artwork = own
        for i in p.episodes.indices where p.episodes[i].artwork == nil || p.episodes[i].artwork == original {
            p.episodes[i].artwork = own
        }
        return p
    }

    func hasOwnArtwork(_ p: Podcast) -> Bool { customArtwork[p.feedURL] != nil || foundArtwork[p.feedURL] != nil }

    /// Cover picked by hand; nil goes back to the feed's image.
    func setArtwork(_ url: String?, for p: Podcast) {
        customArtwork[p.feedURL] = url
        UserDefaults.standard.set(customArtwork, forKey: "podcast-artwork")
        if url == nil {
            foundArtwork[p.feedURL] = nil
            UserDefaults.standard.set(foundArtwork, forKey: "podcast-artwork-found")
            checkedArtwork.insert(p.feedURL)
        }
        guard let i = podcasts.firstIndex(where: { $0.feedURL == p.feedURL }) else { return }
        if url != nil {
            podcasts[i] = dressed(podcasts[i])
        } else {
            podcasts[i].artwork = nil
            Task { await reload(p.feedURL) }
        }
    }

    /// Feed without an image, or an image that no longer displays: Player looks for one in Apple Podcasts then Deezer.
    private func repairArtwork() async {
        for p in podcasts where p.loaded && !hasOwnArtwork(p) && !checkedArtwork.contains(p.feedURL) {
            checkedArtwork.insert(p.feedURL)
            if let a = p.artwork, await Artwork.shared.remote(a) != nil { continue }
            guard let found = await PodcastArt.best(title: p.title) else { continue }
            foundArtwork[p.feedURL] = found
            UserDefaults.standard.set(foundArtwork, forKey: "podcast-artwork-found")
            if let i = podcasts.firstIndex(where: { $0.feedURL == p.feedURL }) { podcasts[i] = dressed(podcasts[i]) }
        }
    }

    // MARK: New episodes: alerts and automatic download

    /// Podcasts whose new episodes download automatically.
    @Published private(set) var autoDownload: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "podcast-autodownload") ?? [])
    /// Podcasts we do not want alerts for.
    @Published private(set) var muted: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "podcast-muted") ?? [])
    /// Number of episodes kept on the iPhone, per podcast set to automatic download.
    @Published var keepCount: Int = UserDefaults.standard.object(forKey: "podcast-keep") as? Int ?? 3 {
        didSet { UserDefaults.standard.set(keepCount, forKey: "podcast-keep"); syncAutoDownloads() }
    }

    func setAutoDownload(_ on: Bool, for p: Podcast) {
        if on { autoDownload.insert(p.feedURL) } else { autoDownload.remove(p.feedURL) }
        UserDefaults.standard.set(Array(autoDownload), forKey: "podcast-autodownload")
        syncAutoDownloads()
    }

    func setAlerts(_ on: Bool, for p: Podcast) {
        if on { muted.remove(p.feedURL) } else { muted.insert(p.feedURL) }
        UserDefaults.standard.set(Array(muted), forKey: "podcast-muted")
        if on { NotificationPermission.request([.alert, .sound, .badge]) }
    }

    private static var knownFile: URL {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("episodes-connus.json")
    }

    /// Compares the episodes with the last known ones: alert for the new ones.
    /// A podcast that was just added triggers no alert.
    func checkNewEpisodes() {
        var known = (try? Data(contentsOf: Self.knownFile)).flatMap { try? JSONDecoder().decode([String: [String]].self, from: $0) } ?? [:]
        let alerts = UserDefaults.standard.object(forKey: "episode-alerts") as? Bool ?? true
        for p in podcasts where p.loaded && !p.episodes.isEmpty {
            let ids = p.episodes.prefix(30).map(\.id)
            defer { known[p.feedURL] = ids }
            guard let before = known[p.feedURL] else { continue }
            let old = Set(before)
            let fresh = p.episodes.prefix(5).filter { !old.contains($0.id) }
            guard alerts, !muted.contains(p.feedURL) else { continue }
            for e in fresh.prefix(2) { notify(e, podcast: p) }
        }
        known = known.filter { k, _ in podcasts.contains { $0.feedURL == k } }
        if let data = try? JSONEncoder().encode(known) { try? data.write(to: Self.knownFile, options: .atomic) }
    }

    private func notify(_ e: Episode, podcast p: Podcast) {
        let content = UNMutableNotificationContent()
        content.title = p.title
        content.body = String(localized: "Nouvel épisode : \(e.title)")
        content.sound = .default
        content.threadIdentifier = p.feedURL
        content.categoryIdentifier = NotificationRouter.episodeCategory
        content.userInfo = ["episode": e.id, "podcast": p.feedURL]
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "episode-" + Naming.hash(e.id), content: content, trigger: nil))
    }

    /// Keeps on the iPhone the latest unplayed episodes of podcasts set to automatic download,
    /// and removes those that have been played.
    func syncAutoDownloads() {
        let downloads = Downloads.shared
        for p in podcasts where autoDownload.contains(p.feedURL) && p.loaded {
            let wanted = p.episodes.filter { !EpisodeProgress.isPlayed($0.id) }.prefix(keepCount)
            downloads.download(wanted.map(\.item))
            let keep = Set(wanted.map(\.id))
            let played = p.episodes.filter { !keep.contains($0.id) && EpisodeProgress.isPlayed($0.id) && downloads.isDownloaded($0.id) }
            if !played.isEmpty { downloads.remove(played.map(\.id)) }
        }
    }

    /// Background refresh, when iOS allows it (a few times a day).
    func backgroundRefresh() async {
        if podcasts.isEmpty, let data = try? Data(contentsOf: Self.opml) { podcasts = OPMLParser.parse(data) }
        await refresh()
    }

    func podcast(_ feedURL: String) -> Podcast? { podcasts.first { $0.feedURL == feedURL } }

    // MARK: Play the next episode

    /// Plays the next episode automatically at the end of one (on by default).
    @Published var autoplayNext: Bool = UserDefaults.standard.object(forKey: "podcast-autoplay-next") as? Bool ?? true {
        didSet { UserDefaults.standard.set(autoplayNext, forKey: "podcast-autoplay-next") }
    }

    /// The episode to play after `id`: the next unplayed one of the same podcast (older ones first,
    /// or newer ones first for a serial show), then the newest unplayed episode of another podcast
    /// with the same topic. Nil when there is nothing left to play.
    func nextEpisode(after id: String) -> Episode? {
        guard let p = podcasts.first(where: { $0.episodes.contains { $0.id == id } }) else { return nil }
        let unplayed = { (e: Episode) in e.id != id && !EpisodeProgress.isPlayed(e.id) }
        // Newest first, whatever the order of the feed.
        let list = p.episodes.sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
        if let i = list.firstIndex(where: { $0.id == id }) {
            let newer = Array(list[..<i].reversed()), older = Array(list[(i + 1)...])
            let order = p.serial ? newer + older : older + newer
            if let e = order.first(where: unplayed) { return e }
        }
        let topic = theme(of: p)
        guard topic != "…" else { return nil }
        return podcasts
            .filter { $0.feedURL != p.feedURL && theme(of: $0) == topic }
            .flatMap { $0.episodes.filter(unplayed) }
            .max { ($0.date ?? .distantPast) < ($1.date ?? .distantPast) }
    }

    // MARK: Topics

    /// Topics picked by hand, per feed.
    @Published private(set) var themeOverrides: [String: String] =
        UserDefaults.standard.dictionary(forKey: "podcast-themes") as? [String: String] ?? [:]

    /// Topic of a podcast: the one picked by hand, otherwise the feed's (translated), otherwise "Autres".
    func theme(of p: Podcast) -> String {
        if let t = themeOverrides[p.feedURL], !t.isEmpty { return t }
        if let c = p.category { return Self.translate(c) }
        return p.loaded ? "Autres" : "…"
    }

    func setTheme(_ theme: String?, for p: Podcast) {
        themeOverrides[p.feedURL] = theme?.trimmingCharacters(in: .whitespaces).isEmpty == false ? theme : nil
        UserDefaults.standard.set(themeOverrides, forKey: "podcast-themes")
    }

    /// Topics present, in alphabetical order, "Autres" last.
    var themes: [String] {
        let all = Set(podcasts.map { theme(of: $0) }).subtracting(["…"])
        return all.sorted { a, b in
            if a == "Autres" { return false }
            if b == "Autres" { return true }
            return a.localizedCaseInsensitiveCompare(b) == .orderedAscending
        }
    }

    /// Apple Podcasts categories, in French.
    static let frenchCategories: [String: String] = [
        "Arts": "Arts", "Business": "Économie", "Comedy": "Humour", "Education": "Éducation", "Fiction": "Fiction",
        "Government": "Politique", "Health & Fitness": "Santé et forme", "History": "Histoire",
        "Kids & Family": "Enfants et famille", "Leisure": "Loisirs", "Music": "Musique", "News": "Actualités",
        "Religion & Spirituality": "Religion et spiritualité", "Science": "Sciences", "Society & Culture": "Société et culture",
        "Sports": "Sport", "Technology": "Tech", "True Crime": "Faits divers", "TV & Film": "Cinéma et séries",
        "Video Games": "Jeux vidéo", "Games & Hobbies": "Loisirs", "Society &amp; Culture": "Société et culture"
    ]

    static func translate(_ c: String) -> String {
        let clean = c.replacingOccurrences(of: "&amp;", with: "&")
        return frenchCategories[clean] ?? clean
    }

    /// Topics offered in the picker, in addition to those already used.
    static let suggestedThemes = ["Actualités", "Tech", "Musique", "Culture", "Humour", "Sciences", "Histoire",
                                  "Économie", "Sport", "Société et culture", "Cinéma et séries", "Jeux vidéo", "Faits divers"]
    func isSubscribed(_ feedURL: String) -> Bool { podcasts.contains { $0.feedURL == feedURL } }

    // MARK: Subscriptions

    func subscribe(title: String, feedURL: String, artwork: String? = nil) async {
        guard !isSubscribed(feedURL) else { return }
        podcasts.append(Podcast(title: title, feedURL: feedURL, artwork: artwork))
        saveOPML()
        await reload(feedURL)
        await repairArtwork()
    }

    func unsubscribe(_ p: Podcast) {
        podcasts.removeAll { $0.feedURL == p.feedURL }
        saveOPML()
    }

    /// Subscriptions received from the other devices: keeps the feeds already loaded, loads the new ones.
    func applySync(_ list: [SyncPodcast]) async {
        let current = podcasts.map { SyncPodcast(title: $0.title, feedURL: $0.feedURL) }
        guard list != current else { return }
        var fresh: [String] = []
        podcasts = list.map { s in
            if var p = podcast(s.feedURL) { p.title = s.title; return p }
            fresh.append(s.feedURL)
            return Podcast(title: s.title, feedURL: s.feedURL)
        }
        saveOPML()
        for f in fresh { await reload(f) }
        if !fresh.isEmpty { await repairArtwork() }
    }

    /// Imports an OPML list (exported from Player for Mac or another podcast app).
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
        message = fresh.isEmpty ? "Aucun nouveau podcast dans ce fichier.".loc
            : fresh.count == 1 ? "1 podcast importé.".loc : String(localized: "\(fresh.count) podcasts importés.")
        guard !fresh.isEmpty else { return }
        podcasts += fresh
        saveOPML()
        await refresh()
    }

    private func reload(_ feedURL: String) async {
        guard let p = podcast(feedURL), let fresh = await FeedLoader.load(p),
              let i = podcasts.firstIndex(where: { $0.feedURL == feedURL }) else { return }
        podcasts[i] = dressed(fresh)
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
        // The chosen name (OPML) takes precedence over the feed's.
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

/// Podcast RSS reader (RSS 2.0 + iTunes tags).
final class RSSParser: NSObject, XMLParserDelegate {
    private var podcast = Podcast(title: "", feedURL: "")
    private var item: [String: String]?
    private var text = ""
    private var inImage = false
    private var podcastTitle = ""
    private var chapters: [Chapter] = []

    static func parse(_ data: Data, podcastTitle: String) -> Podcast {
        let d = RSSParser(); d.podcastTitle = podcastTitle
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
        case "itunes:category":
            if item == nil, podcast.category == nil, let t = a["text"], !t.isEmpty { podcast.category = t }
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

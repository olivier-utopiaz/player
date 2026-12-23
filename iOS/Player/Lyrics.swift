import AVFoundation
import SwiftUI
#if canImport(Translation)
import Translation
#endif

// Lyrics of album tracks: synced (we follow the line being sung and tap a line to jump to it)
// or plain. Three sources, in order: the .lrc file placed next to the track, the lyrics embedded
// in the file, then LRCLIB (lrclib.net, a free and open database, with no account or key).
// This file is identical in the Mac version (Sources/Player/Extras) and iPhone/iPad version (iOS/Player).

/// A line of lyrics; `time` is empty for unsynced lyrics.
struct LyricLine: Identifiable, Hashable {
    var id: Int
    var time: Double?
    var text: String
}

struct Lyrics: Equatable {
    enum Source: String { case file, embedded, lrclib }
    var lines: [LyricLine]
    var source: Source
    var instrumental = false

    var synced: Bool { lines.contains { $0.time != nil } }
    var plainText: String { lines.map(\.text).joined(separator: "\n") }

    /// Line being sung at this position (slightly ahead, since the position only arrives twice per second).
    func currentIndex(at position: Double) -> Int? {
        guard synced else { return nil }
        return lines.lastIndex { ($0.time ?? .infinity) <= position + 0.3 }
    }

    var sourceLabel: String {
        switch source {
        case .file: return String(localized: "Paroles : fichier .lrc")
        case .embedded: return String(localized: "Paroles : inscrites dans le fichier")
        case .lrclib: return String(localized: "Paroles : LRCLIB")
        }
    }
}

// MARK: - LRC format

enum LRC {
    /// Reads an LRC text ("[01:23.45] lyrics"); without timestamps, we keep plain lyrics.
    /// Handles several timestamps on one line, the [offset:] tag, and word-by-word "enhanced" LRC (<01:23.45>).
    static func parse(_ raw: String) -> [LyricLine] {
        let stamp = try! NSRegularExpression(pattern: #"\[(\d{1,3}):(\d{1,2}(?:[.:]\d{1,3})?)\]"#)
        let word = try! NSRegularExpression(pattern: #"<\d{1,3}:\d{1,2}(?:[.:]\d{1,3})?>"#)
        let tag = try! NSRegularExpression(pattern: #"^\[([a-zA-Z#]+):(.*)\]\s*$"#)
        var offset = 0.0
        var timed: [(Double, String)] = []
        var plain: [String] = []

        for rawLine in raw.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            let ns = line as NSString
            let full = NSRange(location: 0, length: ns.length)
            // Header tags: [ar:…], [ti:…], [offset:+200]…
            if let m = tag.firstMatch(in: line, range: full) {
                if ns.substring(with: m.range(at: 1)).lowercased() == "offset",
                   let ms = Double(ns.substring(with: m.range(at: 2)).trimmingCharacters(in: .whitespaces)) {
                    offset = ms / 1000
                }
                continue
            }
            let stamps = stamp.matches(in: line, range: full)
            if stamps.isEmpty {
                plain.append(line)
                continue
            }
            var text = stamp.stringByReplacingMatches(in: line, range: full, withTemplate: "")
            text = word.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: (text as NSString).length), withTemplate: "")
            text = text.trimmingCharacters(in: .whitespaces)
            for m in stamps {
                let min = Double(ns.substring(with: m.range(at: 1))) ?? 0
                let sec = Double(ns.substring(with: m.range(at: 2)).replacingOccurrences(of: ":", with: ".")) ?? 0
                // A positive offset makes the lyrics arrive earlier.
                timed.append((max(0, min * 60 + sec - offset), text))
            }
        }

        if !timed.isEmpty {
            let sorted = timed.sorted { $0.0 < $1.0 }
            // Empty lines mark pauses: we keep only one in a row, and none at the start.
            var out: [LyricLine] = []
            for (t, text) in sorted {
                if text.isEmpty, out.last?.text.isEmpty ?? true { continue }
                out.append(LyricLine(id: out.count, time: t, text: text))
            }
            while out.last?.text.isEmpty == true { out.removeLast() }
            return out
        }
        // Plain lyrics: we remove the empty lines at the start and end.
        var lines = plain
        while lines.first?.isEmpty == true { lines.removeFirst() }
        while lines.last?.isEmpty == true { lines.removeLast() }
        return lines.enumerated().map { LyricLine(id: $0.offset, time: nil, text: $0.element) }
    }
}

// MARK: - Lyrics search

enum LyricsFinder {
    /// Online search allowed ("Search for lyrics on the internet" setting).
    static var onlineEnabled: Bool { UserDefaults.standard.object(forKey: "lyrics-online") as? Bool ?? true }

    /// Artist and album, taken from the tracks' "Artist · Album" subtitle.
    static func artistAlbum(_ item: MediaItem) -> (artist: String, album: String) {
        let parts = item.subtitle.components(separatedBy: " · ")
        if parts.count >= 2 { return (parts[0], parts.dropFirst().joined(separator: " · ")) }
        return ("", item.subtitle)
    }

    /// What we ask LRCLIB for.
    struct Query: Hashable {
        var artist: String
        var album: String
        var title: String
        /// Deduced from the names rather than read: the answer is checked more closely.
        var isGuess = false
    }

    /// Questions to ask in order, from folder and file names: first the names as they are, then the other usual
    /// ways of naming files ("Artist - Title", "Artist - Album", album directly in a genre folder).
    /// Those are guesses: we only make them when the duration is known, to reject another track's lyrics.
    static func queries(title: String, artist: String, album: String, hasDuration: Bool) -> [Query] {
        let names = Query(artist: artist, album: album, title: title)
        let inTitle = halves(title), inAlbum = halves(album)
        // "Artist - Title" with the artist we already know: the title is what follows.
        if let t = inTitle, !artist.isEmpty, same(t.0, artist), !isVersion(t.1) {
            return [Query(artist: artist, album: album, title: t.1)]
        }
        guard hasDuration else { return [names] }
        var out = [names]
        var realAlbum = album
        if let a = inAlbum {
            realAlbum = a.1
            // "1994 - Album": a year is not an artist.
            if a.0.range(of: #"^\d{4}$"#, options: .regularExpression) == nil, !same(a.0, artist) {
                let t = inTitle.flatMap { same($0.0, a.0) ? $0.1 : nil } ?? title
                out.append(Query(artist: a.0, album: realAlbum, title: t, isGuess: true))
            }
        }
        // "Title - Live" is not "Artist - Title".
        if let t = inTitle, !isVersion(t.1) {
            out.append(Query(artist: t.0, album: realAlbum, title: t.1, isGuess: true))
        }
        if !realAlbum.isEmpty { out.append(Query(artist: "", album: realAlbum, title: title, isGuess: true)) }
        var seen = Set<Query>()
        return out.filter { seen.insert($0).inserted }
    }

    /// "Left - Right", if both sides have something.
    private static func halves(_ s: String) -> (String, String)? {
        guard let r = s.range(of: " - ") else { return nil }
        let left = s[..<r.lowerBound].trimmingCharacters(in: .whitespaces)
        let right = s[r.upperBound...].trimmingCharacters(in: .whitespaces)
        return left.isEmpty || right.isEmpty ? nil : (left, right)
    }

    /// "Live", "Live at the Olympia", "2011 Remaster"… but not "Live Forever".
    private static func isVersion(_ s: String) -> Bool {
        let version = #"^(live|live (at|in|from|on|à|au|en)\b.*|(.*\s)?(remaster(ed)?|version|mix|remix|edit|demo|acoustic|acoustique|instrumental|mono|stereo|bonus|bonus track)(\s+\d{4})?)$"#
        return s.range(of: version, options: [.regularExpression, .caseInsensitive]) != nil
    }

    static func same(_ a: String, _ b: String) -> Bool {
        a.compare(b, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
    }

    /// Artist, album and title embedded in the file (local files only, as for embedded lyrics).
    static func tags(_ url: URL) async -> Query? {
        guard url.isFileURL, let items = try? await AVURLAsset(url: url).load(.commonMetadata) else { return nil }
        func text(_ id: AVMetadataIdentifier) async -> String {
            for it in AVMetadataItem.metadataItems(from: items, filteredByIdentifier: id) {
                if let s = try? await it.load(.stringValue) { return clean(s) }
            }
            return ""
        }
        let title = await text(.commonIdentifierTitle)
        guard !title.isEmpty else { return nil }
        return Query(artist: await text(.commonIdentifierArtist), album: await text(.commonIdentifierAlbumName), title: title)
    }

    /// Accents in file names can be stored in two pieces (e + ^), which LRCLIB does not recognize.
    static func clean(_ s: String) -> String {
        s.precomposedStringWithCanonicalMapping.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// `retry`: asked by hand, so a "nothing found" kept in cache does not count.
    static func find(for item: MediaItem, duration: Double, retry: Bool = false) async -> Lyrics? {
        let url = URL(string: item.streamURL)
        var fallback: Lyrics?

        if let url, url.isFileURL {
            if let text = await sidecar(for: url) {
                let lines = LRC.parse(text)
                if !lines.isEmpty {
                    let l = Lyrics(lines: lines, source: .file)
                    if l.synced { return l }
                    fallback = l
                }
            }
        }
        if let url {
            if let text = await embedded(url) {
                let lines = LRC.parse(text)
                if !lines.isEmpty {
                    let l = Lyrics(lines: lines, source: .embedded)
                    if l.synced { return l }
                    fallback = fallback ?? l
                }
            }
        }
        if onlineEnabled, let online = await LRCLib.lyrics(for: item, duration: duration, retry: retry) {
            if online.synced || online.instrumental || fallback == nil { return online }
        }
        return fallback
    }

    /// "Track.lrc" file next to "Track.flac" (iCloud Drive: we download it if needed).
    static func sidecar(for url: URL) async -> String? {
        await Task.detached(priority: .utility) { () -> String? in
            let base = url.deletingPathExtension()
            for ext in ["lrc", "LRC", "txt"] {
                let candidate = base.appendingPathExtension(ext)
                // Coordinated read: a file still in iCloud is brought down before being read.
                var text: String?
                var error: NSError?
                NSFileCoordinator().coordinate(readingItemAt: candidate, options: [], error: &error) { u in
                    if let data = try? Data(contentsOf: u) {
                        text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1)
                    }
                }
                if let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    // A .txt is only kept if it contains timestamps.
                    if ext == "txt", !text.contains("[0") { continue }
                    return text
                }
            }
            return nil
        }.value
    }

    /// Lyrics embedded in the file (MP3: USLT, M4A: ©lyr, FLAC/Ogg: LYRICS).
    static func embedded(_ url: URL) async -> String? {
        // Local files only: no point downloading a remote track for this.
        guard url.isFileURL else { return nil }
        let asset = AVURLAsset(url: url)
        guard let items = try? await asset.load(.metadata) else { return nil }
        let ids: Set<AVMetadataIdentifier> = [.iTunesMetadataLyrics, .id3MetadataUnsynchronizedLyric]
        for it in items {
            let key = (it.key as? String)?.lowercased() ?? ""
            let id = it.identifier
            guard (id.map { ids.contains($0) } ?? false) || key.contains("lyrics") else { continue }
            if let s = try? await it.load(.stringValue), !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return s }
        }
        return nil
    }
}

// MARK: - LRCLIB

enum LRCLib {
    private struct Record: Decodable {
        var trackName: String?
        var artistName: String?
        var albumName: String?
        var duration: Double?
        var instrumental: Bool?
        var plainLyrics: String?
        var syncedLyrics: String?

        var hasLyrics: Bool { syncedLyrics?.isEmpty == false || plainLyrics?.isEmpty == false || instrumental == true }
    }

    /// Response kept in cache, even "nothing found", so as not to ask again on every play.
    struct Cached: Codable {
        var synced: String?
        var plain: String?
        var instrumental: Bool
        var date: Date
        /// How the search was done; empty before 1.13.4, which missed lyrics that LRCLIB has.
        var search: Int?

        /// "Nothing found" is retried after a week (LRCLIB grows on its own), when asked by hand,
        /// or when it comes from an older way of searching.
        func isUsable(retry: Bool, now: Date = Date()) -> Bool {
            if synced != nil || plain != nil || instrumental { return true }
            return !retry && search == LRCLib.searchVersion && now.timeIntervalSince(date) < 7 * 86400
        }
    }

    static let searchVersion = 2

    static let userAgent = "Player (https://github.com/olivier-utopiaz/player)"

    private static let folder: URL = {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("Player/Paroles", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    /// Beyond this, we ask nothing more: the user is waiting.
    private static let patience: TimeInterval = 20

    static func lyrics(for item: MediaItem, duration: Double, retry: Bool = false) async -> Lyrics? {
        let names = LyricsFinder.artistAlbum(item)
        let artist = LyricsFinder.clean(names.artist), album = LyricsFinder.clean(names.album)
        let title = LyricsFinder.clean(item.title)
        guard !title.isEmpty else { return nil }
        // The tags embedded in the file are more reliable than its name.
        var tags: LyricsFinder.Query?
        if let url = URL(string: item.streamURL), var t = await LyricsFinder.tags(url) {
            if t.artist.isEmpty { t.artist = artist }
            if t.album.isEmpty { t.album = album }
            tags = t
        }
        let shown = tags ?? LyricsFinder.Query(artist: artist, album: album, title: title)
        let file = folder.appendingPathComponent(key(shown.artist + "|" + shown.album + "|" + shown.title) + ".json")

        var cached: Cached?
        if let data = try? Data(contentsOf: file), let c = try? JSONDecoder().decode(Cached.self, from: data),
           c.isUsable(retry: retry) {
            cached = c
        }
        if cached == nil {
            var queries = LyricsFinder.queries(title: title, artist: artist, album: album, hasDuration: duration > 0)
            if let tags {
                queries.removeAll { $0 == tags }
                queries.insert(tags, at: 0)
            }
            var record: Record?
            var failed = false
            let start = Date()
            for q in queries {
                // The track has changed, or the server is too slow.
                if Task.isCancelled || Date().timeIntervalSince(start) > patience { failed = true; break }
                guard let answer = await fetch(q, duration: duration) else { failed = true; continue }
                if let answer, answer.hasLyrics { record = answer; break }
            }
            // Network error: we keep nothing, and will try again.
            if record == nil, failed { return nil }
            // Without the duration, the search was not complete: "nothing found" will not be kept.
            let c = Cached(synced: record?.syncedLyrics, plain: record?.plainLyrics,
                           instrumental: record?.instrumental ?? false, date: Date(), search: duration > 0 ? searchVersion : nil)
            if let data = try? JSONEncoder().encode(c) { try? data.write(to: file, options: .atomic) }
            cached = c
        }
        guard let c = cached else { return nil }
        if c.instrumental { return Lyrics(lines: [], source: .lrclib, instrumental: true) }
        for text in [c.synced, c.plain].compactMap({ $0 }) {
            let lines = LRC.parse(text)
            if !lines.isEmpty { return Lyrics(lines: lines, source: .lrclib) }
        }
        return nil
    }

    /// `nil`: network error; `.some(nil)`: LRCLIB does not know this track.
    private static func fetch(_ query: LyricsFinder.Query, duration: Double) async -> Record?? {
        let artist = query.artist, album = query.album, title = query.title
        // 1. Exact match (artist, title, album, duration within ±2 s).
        if !artist.isEmpty {
            var q = [URLQueryItem(name: "artist_name", value: artist), URLQueryItem(name: "track_name", value: title)]
            if !album.isEmpty { q.append(URLQueryItem(name: "album_name", value: album)) }
            if duration >= 1, duration <= 3600 { q.append(URLQueryItem(name: "duration", value: String(Int(duration.rounded())))) }
            switch await get("get", q) {
            case .none: return nil
            case .some(let data?):
                if let r = try? JSONDecoder().decode(Record.self, from: data), r.hasLyrics { return .some(r) }
            case .some(nil): break
            }
        }
        // 2. Broader search, without "(Remastered 2011)" or "- Live": we keep the best answer.
        let short = cleaned(title)
        var q = [URLQueryItem(name: "track_name", value: short)]
        if !artist.isEmpty { q.append(URLQueryItem(name: "artist_name", value: artist)) }
        else if !album.isEmpty { q.append(URLQueryItem(name: "album_name", value: album)) }
        guard let result = await get("search", q) else { return nil }
        guard let data = result, let list = try? JSONDecoder().decode([Record].self, from: data) else { return .some(nil) }
        let near = list.filter { r in
            if query.isGuess {
                guard let d = r.duration, abs(d - duration) <= 2 else { return false }
                // Without the artist, the album must be the right one.
                return !artist.isEmpty || LyricsFinder.same(cleaned(r.albumName ?? ""), cleaned(album))
            }
            guard duration > 0, let d = r.duration else { return true }
            return abs(d - duration) <= 4
        }
        let best = near.first { $0.syncedLyrics?.isEmpty == false }
            ?? near.first { $0.plainLyrics?.isEmpty == false || $0.instrumental == true }
        return .some(best)
    }

    /// `nil`: network error; `.some(nil)`: not found (404).
    private static func get(_ path: String, _ query: [URLQueryItem]) async -> Data?? {
        var c = URLComponents(string: "https://lrclib.net/api/" + path)!
        c.queryItems = query
        guard let url = c.url else { return nil }
        var req = URLRequest(url: url, timeoutInterval: 12)
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              let status = (resp as? HTTPURLResponse)?.statusCode else { return nil }
        if status == 404 { return .some(nil) }
        return status < 400 ? .some(data) : nil
    }

    static func cleaned(_ title: String) -> String {
        var t = title.replacingOccurrences(of: #"\s*[\(\[][^\)\]]*[\)\]]"#, with: "", options: .regularExpression)
        if let r = t.range(of: " - ") { t = String(t[..<r.lowerBound]) }
        t = t.trimmingCharacters(in: .whitespaces)
        return t.isEmpty ? title : t
    }

    private static func key(_ s: String) -> String {
        var h: UInt64 = 5381
        for b in s.lowercased().utf8 { h = (h &* 33) ^ UInt64(b) }
        return String(h, radix: 36)
    }
}

// MARK: - Lyrics of the current track

/// Keeps the lyrics of the current track, so they are not searched again every time the panel opens.
@MainActor
final class LyricsModel: ObservableObject {
    static let shared = LyricsModel()

    enum State: Equatable { case idle, loading, loaded(Lyrics), none }

    @Published private(set) var state: State = .idle
    private var itemID: String?
    private var search: Task<Void, Never>?
    private let find: (MediaItem, Double, Bool) async -> Lyrics?

    init(find: @escaping (MediaItem, Double, Bool) async -> Lyrics? = { await LyricsFinder.find(for: $0, duration: $1, retry: $2) }) {
        self.find = find
    }

    func load(_ item: MediaItem?, engine: AudioEngine) async {
        await load(item, retry: false) { engine.duration }
    }

    func load(_ item: MediaItem?, retry: Bool, currentDuration: @escaping @MainActor () -> Double) async {
        guard let item, item.kind == .track else { search?.cancel(); itemID = nil; state = .idle; return }
        if itemID == item.id, state != .idle { return }
        itemID = item.id
        state = .loading
        // In a task of its own: closing the panel cancels the view's task, and an interrupted search
        // would pass for "no lyrics". Only another search stops it.
        search?.cancel()
        let task = Task {
            // The exact duration helps LRCLIB find the right version: we wait a few seconds for it.
            var duration = item.duration ?? 0
            for _ in 0..<10 where duration <= 0 {
                try? await Task.sleep(nanoseconds: 300_000_000)
                // Another track has started: this duration is no longer ours.
                guard !Task.isCancelled else { return }
                duration = currentDuration()
            }
            let found = await find(item, duration, retry)
            guard !Task.isCancelled, itemID == item.id else { return }
            if let found { state = .loaded(found) } else { state = .none }
        }
        search = task
        await task.value
    }

    /// New attempt (after a network outage, or a .lrc added since).
    func reload(_ item: MediaItem?, engine: AudioEngine) async {
        itemID = nil
        await load(item, retry: true) { engine.duration }
    }
}

// MARK: - Display

/// Lyrics that scroll with the music; tap a line to go to it.
struct LyricsView: View {
    @EnvironmentObject private var engine: AudioEngine
    @ObservedObject var clock: PlaybackClock
    @ObservedObject private var model = LyricsModel.shared
    var fontSize: CGFloat = 24
    var alignment: HorizontalAlignment = .leading
    /// White over the artwork's colors, or the color of a display (Retro 2000, Hi-fi 80).
    var color: Color = .white
    @State private var translating = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            switch model.state {
            case .idle, .loading:
                ProgressView().tint(color).frame(maxWidth: .infinity, maxHeight: .infinity)
            case .none:
                message("Pas de paroles trouvées pour ce morceau.",
                        detail: LyricsFinder.onlineEnabled
                            ? "Réessaie plus tard : de nouvelles paroles sont ajoutées régulièrement."
                            : "Active la recherche des paroles sur Internet dans les réglages, ou ajoute un fichier .lrc du même nom à côté du morceau.",
                        retry: true)
            case .loaded(let l) where l.instrumental:
                message("Morceau instrumental", detail: nil, retry: false)
            case .loaded(let l):
                lines(l)
            }
        }
        .task(id: engine.current?.id) { await model.load(engine.current, engine: engine) }
    }

    private func lines(_ l: Lyrics) -> some View {
        let current = l.currentIndex(at: clock.position)
        return ScrollViewReader { proxy in
            ScrollView(showsIndicators: false) {
                VStack(alignment: alignment, spacing: fontSize * 0.7) {
                    ForEach(l.lines) { line in
                        lineView(line, current: current, synced: l.synced).id(line.id)
                    }
                    footer(l).padding(.top, 12)
                }
                .padding(.vertical, l.synced ? 120 : 16)
                .padding(.horizontal, 4)
                .frame(maxWidth: .infinity, alignment: Alignment(horizontal: alignment, vertical: .center))
            }
            .onAppear { if let current { proxy.scrollTo(current, anchor: .center) } }
            .onChange(of: current) { _, i in
                guard let i else { return }
                // With Reduce Motion, jump to the current line instead of scrolling to it.
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.45)) { proxy.scrollTo(i, anchor: .center) }
            }
        }
        .modifier(TranslateLyrics(text: l.plainText, isPresented: $translating))
    }

    @ViewBuilder private func lineView(_ line: LyricLine, current: Int?, synced: Bool) -> some View {
        let isCurrent = line.id == current
        let past = (current ?? -1) > line.id
        if line.text.isEmpty {
            // Instrumental break: three subtle dots.
            Text("• • •").font(.system(size: fontSize * 0.7, weight: .bold))
                .foregroundStyle(color.opacity(isCurrent ? 0.9 : 0.3))
        } else if synced, let t = line.time {
            Button {
                engine.seek(to: t)
                if !engine.isPlaying { engine.togglePlay() }
            } label: {
                Text(line.text)
                    .font(.system(size: fontSize, weight: .bold))
                    .multilineTextAlignment(alignment == .center ? .center : .leading)
                    .foregroundStyle(color.opacity(isCurrent ? 1 : (past ? 0.4 : 0.5)))
                    .scaleEffect(isCurrent || reduceMotion ? 1 : 0.97, anchor: alignment == .center ? .center : .leading)
                    .animation(reduceMotion ? .easeOut(duration: 0.15) : .spring(duration: 0.35), value: isCurrent)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(Text("Aller à \(formatTime(t))"))
        } else {
            Text(line.text)
                .font(.system(size: fontSize * 0.75, weight: .semibold))
                .multilineTextAlignment(alignment == .center ? .center : .leading)
                .foregroundStyle(color.opacity(0.85))
                .textSelection(.enabled)
        }
    }

    private func footer(_ l: Lyrics) -> some View {
        HStack(spacing: 14) {
            Text(l.sourceLabel)
            if TranslateLyrics.available {
                Button { translating = true } label: { Label("Traduire", systemImage: "translate") }
                    .buttonStyle(.plain)
            }
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(color.opacity(0.5))
    }

    private func message(_ title: String, detail: String?, retry: Bool) -> some View {
        VStack(spacing: 10) {
            Image(systemName: "quote.bubble").scaledFont(size: 30).foregroundStyle(color.opacity(0.5))
            Text(title.loc).font(.headline).foregroundStyle(color)
            if let detail {
                Text(detail.loc).font(.callout).foregroundStyle(color.opacity(0.6)).multilineTextAlignment(.center)
            }
            if retry {
                Button("Réessayer") { Task { await model.reload(engine.current, engine: engine) } }
                    .buttonStyle(.bordered).tint(color).padding(.top, 4)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Lyrics translation by the system (macOS 14.4 and iOS 17.4 or later), without sending anything to Player.
struct TranslateLyrics: ViewModifier {
    let text: String
    @Binding var isPresented: Bool

    static var available: Bool {
        #if canImport(Translation)
        if #available(macOS 14.4, iOS 17.4, *) { return true }
        #endif
        return false
    }

    @ViewBuilder func body(content: Content) -> some View {
        #if canImport(Translation)
        if #available(macOS 14.4, iOS 17.4, *) {
            content.translationPresentation(isPresented: $isPresented, text: text)
        } else {
            content
        }
        #else
        content
        #endif
    }
}

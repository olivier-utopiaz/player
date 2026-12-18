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

    static func find(for item: MediaItem, duration: Double) async -> Lyrics? {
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
        if onlineEnabled, let online = await LRCLib.lyrics(for: item, duration: duration) {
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
        var duration: Double?
        var instrumental: Bool?
        var plainLyrics: String?
        var syncedLyrics: String?
    }

    /// Response kept in cache, even "nothing found", so as not to ask again on every play.
    private struct Cached: Codable {
        var synced: String?
        var plain: String?
        var instrumental: Bool
        var date: Date
    }

    static let userAgent = "Player (https://github.com/olivier-utopiaz/player)"

    private static let folder: URL = {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("Player/Paroles", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    static func lyrics(for item: MediaItem, duration: Double) async -> Lyrics? {
        let (artist, album) = LyricsFinder.artistAlbum(item)
        let title = item.title.trimmingCharacters(in: .whitespaces)
        guard !title.isEmpty else { return nil }
        let file = folder.appendingPathComponent(key(artist + "|" + album + "|" + title) + ".json")

        var cached: Cached?
        if let data = try? Data(contentsOf: file), let c = try? JSONDecoder().decode(Cached.self, from: data) {
            // "Nothing found" is retried after a week: LRCLIB grows on its own.
            if c.synced != nil || c.plain != nil || c.instrumental || Date().timeIntervalSince(c.date) < 7 * 86400 {
                cached = c
            }
        }
        if cached == nil {
            guard let record = await fetch(artist: artist, album: album, title: title, duration: duration) else {
                // Network error: we keep nothing, and will try again.
                return nil
            }
            let c = Cached(synced: record?.syncedLyrics, plain: record?.plainLyrics,
                           instrumental: record?.instrumental ?? false, date: Date())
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
    private static func fetch(artist: String, album: String, title: String, duration: Double) async -> Record?? {
        // 1. Exact match (artist, title, album, duration within ±2 s).
        if !artist.isEmpty {
            var q = [URLQueryItem(name: "artist_name", value: artist), URLQueryItem(name: "track_name", value: title)]
            if !album.isEmpty { q.append(URLQueryItem(name: "album_name", value: album)) }
            if duration >= 1, duration <= 3600 { q.append(URLQueryItem(name: "duration", value: String(Int(duration.rounded())))) }
            switch await get("get", q) {
            case .none: return nil
            case .some(let data?):
                if let r = try? JSONDecoder().decode(Record.self, from: data) { return .some(r) }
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

    func load(_ item: MediaItem?, engine: AudioEngine) async {
        guard let item, item.kind == .track else { itemID = nil; state = .idle; return }
        if itemID == item.id, state != .idle { return }
        itemID = item.id
        state = .loading
        // The exact duration helps LRCLIB find the right version: we wait a few seconds for it.
        var duration = item.duration ?? 0
        for _ in 0..<10 where duration <= 0 {
            try? await Task.sleep(nanoseconds: 300_000_000)
            duration = engine.duration
        }
        let found = await LyricsFinder.find(for: item, duration: duration)
        guard itemID == item.id else { return }
        if let found { state = .loaded(found) } else { state = .none }
    }

    /// New attempt (after a network outage, or a .lrc added since).
    func reload(_ item: MediaItem?, engine: AudioEngine) async {
        itemID = nil
        await load(item, engine: engine)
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
    @State private var translating = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            switch model.state {
            case .idle, .loading:
                ProgressView().tint(.white).frame(maxWidth: .infinity, maxHeight: .infinity)
            case .none:
                message("Pas de paroles trouvées pour ce morceau.",
                        detail: "Ajoute un fichier .lrc du même nom à côté du morceau, ou réessaie plus tard.", retry: true)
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
                .foregroundStyle(.white.opacity(isCurrent ? 0.9 : 0.3))
        } else if synced, let t = line.time {
            Button {
                engine.seek(to: t)
                if !engine.isPlaying { engine.togglePlay() }
            } label: {
                Text(line.text)
                    .font(.system(size: fontSize, weight: .bold))
                    .multilineTextAlignment(alignment == .center ? .center : .leading)
                    .foregroundStyle(.white.opacity(isCurrent ? 1 : (past ? 0.4 : 0.5)))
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
                .foregroundStyle(.white.opacity(0.85))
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
        .foregroundStyle(.white.opacity(0.5))
    }

    private func message(_ title: String, detail: String?, retry: Bool) -> some View {
        VStack(spacing: 10) {
            Image(systemName: "quote.bubble").scaledFont(size: 30).foregroundStyle(.white.opacity(0.5))
            Text(title.loc).font(.headline).foregroundStyle(.white)
            if let detail {
                Text(detail.loc).font(.callout).foregroundStyle(.white.opacity(0.6)).multilineTextAlignment(.center)
            }
            if retry {
                Button("Réessayer") { Task { await model.reload(engine.current, engine: engine) } }
                    .buttonStyle(.bordered).tint(.white).padding(.top, 4)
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

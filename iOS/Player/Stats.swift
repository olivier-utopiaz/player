import SwiftUI

/// Temps d'écoute, rangé par jour. Tout reste dans l'iPhone : Player n'envoie rien.
struct ListenEntry: Codable, Hashable {
    var day: Date
    var kind: MediaKind
    /// Radio, album ou podcast.
    var name: String
    /// Artiste (morceau d'album, ou titre entendu à la radio).
    var artist: String
    var artwork: String?
    var seconds: Double
}

@MainActor
final class ListeningStats: ObservableObject {
    static let shared = ListeningStats()

    @Published private(set) var entries: [String: ListenEntry] = [:]

    nonisolated private static var file: URL {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("ecoute.json")
    }
    private var dirty = false
    private var lastSave = Date()

    private init() {
        if let data = try? Data(contentsOf: Self.file),
           let list = try? JSONDecoder().decode([String: ListenEntry].self, from: data) { entries = list }
    }

    /// Ajoute du temps d'écoute à l'élément en cours.
    func add(_ seconds: Double, item: MediaItem, track: TrackInfo?) {
        let day = Calendar.current.startOfDay(for: Date())
        var name = item.title, artist = "", art = item.artworkURL
        switch item.kind {
        case .radio:
            artist = track?.artist ?? ""
            art = item.station?.image.isEmpty == false ? item.station?.image : nil
        case .track:
            // « Artiste · Album »
            let parts = item.subtitle.components(separatedBy: " · ")
            artist = parts.count > 1 ? parts[0] : ""
            name = parts.count > 1 ? parts.dropFirst().joined(separator: " · ") : item.subtitle
        case .episode:
            name = item.subtitle
        }
        let key = "\(Int(day.timeIntervalSince1970))|\(item.kind.rawValue)|\(name)|\(artist)"
        if entries[key] == nil {
            entries[key] = ListenEntry(day: day, kind: item.kind, name: name, artist: artist, artwork: art, seconds: 0)
        }
        entries[key]?.seconds += seconds
        if entries[key]?.artwork == nil { entries[key]?.artwork = art }
        dirty = true
        if Date().timeIntervalSince(lastSave) > 60 { save() }
    }

    func save() {
        guard dirty else { return }
        dirty = false; lastSave = Date()
        let data = try? JSONEncoder().encode(entries)
        let file = Self.file
        Task.detached(priority: .utility) { try? data?.write(to: file, options: .atomic) }
    }

    func reset() {
        entries = [:]; dirty = true; save()
    }

    // MARK: Lecture des chiffres

    enum Period: String, CaseIterable, Identifiable {
        case week = "7 jours", month = "Ce mois", year = "Cette année"
        var id: String { rawValue }

        var start: Date {
            let cal = Calendar.current, now = Date()
            switch self {
            case .week: return cal.date(byAdding: .day, value: -6, to: cal.startOfDay(for: now))!
            case .month: return cal.dateInterval(of: .month, for: now)!.start
            case .year: return cal.dateInterval(of: .year, for: now)!.start
            }
        }
    }

    struct Rank: Identifiable {
        var name: String
        var detail: String
        var artwork: String?
        var seconds: Double
        var id: String { name + "|" + detail }
    }

    struct Bucket: Identifiable {
        var date: Date
        var label: String
        var kind: MediaKind
        var hours: Double
        var id: String { "\(date.timeIntervalSince1970)\(kind.rawValue)" }
    }

    func list(_ p: Period) -> [ListenEntry] { entries.values.filter { $0.day >= p.start } }

    func total(_ p: Period) -> Double { list(p).reduce(0) { $0 + $1.seconds } }

    func total(_ p: Period, kind: MediaKind) -> Double {
        list(p).filter { $0.kind == kind }.reduce(0) { $0 + $1.seconds }
    }

    /// Jours différents où tu as écouté quelque chose.
    func activeDays(_ p: Period) -> Int { Set(list(p).map(\.day)).count }

    func top(_ kind: MediaKind, _ p: Period, limit: Int = 5) -> [Rank] {
        var out: [String: Rank] = [:]
        for e in list(p) where e.kind == kind {
            let detail = kind == .track ? e.artist : ""
            let key = e.name + "|" + detail
            out[key, default: Rank(name: e.name, detail: detail, artwork: e.artwork, seconds: 0)].seconds += e.seconds
            if out[key]?.artwork == nil { out[key]?.artwork = e.artwork }
        }
        return Array(out.values.sorted { $0.seconds > $1.seconds }.prefix(limit))
    }

    /// Temps passé sur un album, depuis toujours.
    func listened(album: String, artist: String) -> Double {
        entries.values.filter { $0.kind == .track && $0.name == album && (artist.isEmpty || $0.artist == artist) }
            .reduce(0) { $0 + $1.seconds }
    }

    /// Artistes : morceaux des albums, et titres entendus à la radio.
    func topArtists(_ p: Period, limit: Int = 5) -> [Rank] {
        var out: [String: Rank] = [:]
        for e in list(p) where !e.artist.isEmpty && e.kind != .episode {
            let key = History.normalize(e.artist)
            out[key, default: Rank(name: e.artist, detail: "", artwork: nil, seconds: 0)].seconds += e.seconds
            if e.kind == .track, out[key]?.artwork == nil { out[key]?.artwork = e.artwork }
        }
        return Array(out.values.sorted { $0.seconds > $1.seconds }.prefix(limit))
    }

    /// Heures d'écoute par jour (semaine), par semaine (mois) ou par mois (année), par type.
    func buckets(_ p: Period) -> [Bucket] {
        let cal = Calendar.current
        let f = DateFormatter(); f.locale = Locale.app
        var starts: [Date] = []
        var unit: Calendar.Component = .day
        switch p {
        case .week:
            f.dateFormat = "EEE"
            starts = (0..<7).map { cal.date(byAdding: .day, value: $0, to: p.start)! }
        case .month:
            f.setLocalizedDateFormatFromTemplate("dMMM")
            unit = .weekOfYear
            var d = cal.dateInterval(of: .weekOfYear, for: p.start)!.start
            let end = cal.dateInterval(of: .month, for: Date())!.end
            while d < end { starts.append(d); d = cal.date(byAdding: .weekOfYear, value: 1, to: d)! }
        case .year:
            f.dateFormat = "MMM"
            unit = .month
            starts = (0..<12).map { cal.date(byAdding: .month, value: $0, to: p.start)! }
        }
        let entries = list(p)
        var out: [Bucket] = []
        for s in starts {
            let e = cal.date(byAdding: unit, value: 1, to: s)!
            for kind in [MediaKind.radio, .track, .episode] {
                let h = entries.filter { $0.kind == kind && $0.day >= s && $0.day < e }.reduce(0) { $0 + $1.seconds } / 3600
                out.append(Bucket(date: s, label: f.string(from: s).capitalized, kind: kind, hours: h))
            }
        }
        return out
    }

    static func hours(_ seconds: Double) -> String {
        let m = Int(seconds / 60)
        if m < 60 { return "\(m) min" }
        let h = Double(m) / 60
        return h < 10 ? String(format: "%.1f h", h).replacingOccurrences(of: ".", with: Locale.app.decimalSeparator ?? ",") : "\(Int(h.rounded())) h"
    }
}

extension MediaKind {
    var statsLabel: String {
        switch self {
        case .radio: return "Radios"
        case .track: return "Albums"
        case .episode: return "Podcasts"
        }
    }

    var statsColor: Color {
        switch self {
        case .radio: return Color(red: 1.0, green: 0.27, blue: 0.36)
        case .track: return Color(red: 0.55, green: 0.38, blue: 1.0)
        case .episode: return Color(red: 0.98, green: 0.62, blue: 0.18)
        }
    }
}

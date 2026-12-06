import Foundation
import SwiftUI

// Pochettes, date de sortie et crédits d'un album, depuis trois bases en ligne gratuites et sans compte :
// l'annuaire d'Apple Music, Deezer, et MusicBrainz avec Cover Art Archive (la base libre de référence).

// MARK: Noms de dossiers nettoyés

enum NameCleaner {
    /// « Guardians.of.the.Galaxy.Deluxe [FLAC] (2014) » devient « Guardians of the Galaxy ».
    static func album(_ s: String) -> String {
        var t = s
        if !t.contains(" "), t.contains(".") || t.contains("_") {
            t = t.replacingOccurrences(of: ".", with: " ").replacingOccurrences(of: "_", with: " ")
        }
        for pattern in [#"\[[^\]]*\]"#, #"\((?:19|20)\d\d\)"#, #"\((?:CD|Disc|Disque)\s*\d+\)"#,
                        #"(?i)\b(deluxe|remaster(ed)?|edition|expanded|flac|mp3|320|24bit|hi-?res|web)\b.*$"#] {
            t = t.replacingOccurrences(of: pattern, with: "", options: .regularExpression)
        }
        t = t.replacingOccurrences(of: #"^\d{4}\s*[-–]\s*"#, with: "", options: .regularExpression)
        return t.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: " -–()"))
    }

    /// « B.O », « OST », « Soundtrack » ne sont pas des artistes : on cherche alors par titre seul.
    static func isSoundtrack(_ artist: String) -> Bool {
        let n = History.normalize(artist).replacingOccurrences(of: ".", with: "")
        return ["bo", "ost", "soundtrack", "bande originale", "bande son", "musique de film", "b o", "compilation", "various", "various artists", "va"].contains(n)
    }

    static func artist(_ s: String) -> String { isSoundtrack(s) ? "" : s }
}

/// Deux titres désignent-ils le même album ?
func sameTitle(_ a: String, _ b: String) -> Bool {
    let x = History.normalize(NameCleaner.album(a)), y = History.normalize(NameCleaner.album(b))
    return !x.isEmpty && (x == y || x.contains(y) || y.contains(x))
}

// MARK: Pochettes

struct CoverCandidate: Identifiable, Hashable {
    var image: String
    var thumb: String
    var source: String
    var title: String
    var artist: String
    var year: String
    var id: String { image }
}

enum CoverSearch {
    /// Toutes les propositions des trois bases, pour le choix manuel.
    static func candidates(artist: String, album: String) async -> [CoverCandidate] {
        let a = NameCleaner.artist(artist), t = NameCleaner.album(album)
        async let apple = Self.apple(a, t)
        async let deezer = Self.deezer(a, t)
        async let mb = Self.musicBrainz(a, t)
        let all = await apple + deezer + mb
        var seen = Set<String>()
        return all.filter { seen.insert($0.image).inserted }
    }

    /// La meilleure pochette trouvée automatiquement : un titre qui correspond, dans l'ordre Apple, Deezer, MusicBrainz.
    static func best(artist: String, album: String) async -> String? {
        let a = NameCleaner.artist(artist), t = NameCleaner.album(album)
        for source in [apple, deezer, musicBrainz] as [(String, String) async -> [CoverCandidate]] {
            if let c = await source(a, t).first(where: { sameTitle($0.title, t) }) { return c.image }
        }
        return nil
    }

    static func apple(_ artist: String, _ album: String) async -> [CoverCandidate] {
        var c = URLComponents(string: "https://itunes.apple.com/search")!
        c.queryItems = [URLQueryItem(name: "term", value: "\(artist) \(album)".trimmingCharacters(in: .whitespaces)),
                        URLQueryItem(name: "entity", value: "album"), URLQueryItem(name: "country", value: "fr"),
                        URLQueryItem(name: "limit", value: "6")]
        guard let src = c.url?.absoluteString, let data = await Net.download(src),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = json["results"] as? [[String: Any]] else { return [] }
        return list.compactMap { r in
            guard let art = r["artworkUrl100"] as? String else { return nil }
            return CoverCandidate(image: art.replacingOccurrences(of: "100x100", with: "1200x1200"),
                                  thumb: art.replacingOccurrences(of: "100x100", with: "300x300"), source: "Apple Music",
                                  title: r["collectionName"] as? String ?? "", artist: r["artistName"] as? String ?? "",
                                  year: String((r["releaseDate"] as? String ?? "").prefix(4)))
        }
    }

    static func deezer(_ artist: String, _ album: String) async -> [CoverCandidate] {
        var c = URLComponents(string: "https://api.deezer.com/search/album")!
        c.queryItems = [URLQueryItem(name: "q", value: artist.isEmpty ? album : "artist:\"\(artist)\" album:\"\(album)\""),
                        URLQueryItem(name: "limit", value: "6")]
        guard let src = c.url?.absoluteString, let data = await Net.download(src),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = json["data"] as? [[String: Any]] else { return [] }
        return list.compactMap { r in
            guard let xl = r["cover_xl"] as? String, !xl.isEmpty else { return nil }
            return CoverCandidate(image: xl, thumb: r["cover_medium"] as? String ?? xl, source: "Deezer",
                                  title: r["title"] as? String ?? "",
                                  artist: (r["artist"] as? [String: Any])?["name"] as? String ?? "", year: "")
        }
    }

    static func musicBrainz(_ artist: String, _ album: String) async -> [CoverCandidate] {
        let releases = await MusicBrainz.shared.searchReleases(artist: artist, album: album, limit: 5)
        return releases.map { r in
            CoverCandidate(image: "https://coverartarchive.org/release/\(r.id)/front-1200",
                           thumb: "https://coverartarchive.org/release/\(r.id)/front-250", source: "MusicBrainz",
                           title: r.title, artist: r.artist, year: String(r.date.prefix(4)))
        }
    }
}

// MARK: MusicBrainz

/// MusicBrainz demande une requête par seconde au plus, et un nom d'application identifiable.
actor MusicBrainz {
    static let shared = MusicBrainz()
    private var last = Date.distantPast

    struct Release { var id: String; var title: String; var artist: String; var date: String; var score: Int }

    private func get(_ path: String, _ query: [URLQueryItem]) async -> [String: Any]? {
        let wait = 1.1 - Date().timeIntervalSince(last)
        if wait > 0 { try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000)) }
        last = Date()
        var c = URLComponents(string: "https://musicbrainz.org/ws/2/" + path)!
        c.queryItems = query + [URLQueryItem(name: "fmt", value: "json")]
        guard let url = c.url else { return nil }
        var req = URLRequest(url: url, timeoutInterval: 20)
        req.setValue("Player/0.2 ( https://github.com/olivier-utopiaz/player )", forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    func searchReleases(artist: String, album: String, limit: Int) async -> [Release] {
        func esc(_ s: String) -> String { s.replacingOccurrences(of: "\"", with: "") }
        var q = "release:\"\(esc(album))\""
        if artist.isEmpty { q += " AND secondarytype:soundtrack" } else { q += " AND artist:\"\(esc(artist))\"" }
        guard let json = await get("release", [URLQueryItem(name: "query", value: q), URLQueryItem(name: "limit", value: String(limit))]),
              let list = json["releases"] as? [[String: Any]] else { return [] }
        return list.compactMap { r in
            guard let id = r["id"] as? String else { return nil }
            let credit = (r["artist-credit"] as? [[String: Any]])?.compactMap { $0["name"] as? String }.joined(separator: ", ") ?? ""
            return Release(id: id, title: r["title"] as? String ?? "", artist: credit, date: r["date"] as? String ?? "", score: r["score"] as? Int ?? 0)
        }
    }

    func lookup(_ id: String) async -> [String: Any]? {
        await get("release/\(id)", [URLQueryItem(name: "inc", value: "artist-credits+labels+recordings+artist-rels+recording-level-rels+work-rels+work-level-rels+release-groups")])
    }
}

// MARK: Date de sortie et crédits

struct Credit: Codable, Hashable, Identifiable {
    var group: String
    var role: String
    var name: String
    /// Numéros des morceaux concernés ; vide pour tout l'album.
    var tracks: [Int]
    var id: String { group + role + name }
}

struct AlbumFacts: Codable {
    var releaseDate: String?
    var label: String?
    var musicBrainzID: String?
    var credits: [Credit] = []
    var fetched = Date()

    /// « 16 février 2018 », ou l'année seule.
    var releaseText: String? {
        guard let d = releaseDate, !d.isEmpty else { return nil }
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
        if d.count >= 10, let date = f.date(from: String(d.prefix(10))) {
            return date.formatted(.dateTime.day().month(.wide).year().locale(Locale.app))
        }
        return String(d.prefix(4))
    }
    var year: String? { releaseDate.map { String($0.prefix(4)) } }
}

@MainActor
final class AlbumFactsStore: ObservableObject {
    static let shared = AlbumFactsStore()
    @Published private(set) var facts: [String: AlbumFacts] = [:]
    @Published private(set) var loading: Set<String> = []

    nonisolated private static var file: URL {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("albums-infos.json")
    }

    private init() {
        if let data = try? Data(contentsOf: Self.file), let d = try? JSONDecoder().decode([String: AlbumFacts].self, from: data) { facts = d }
    }

    static func key(_ artist: String, _ title: String) -> String { History.normalize(artist) + "|" + History.normalize(title) }

    func load(artist: String, title: String, force: Bool = false) {
        let k = Self.key(artist, title)
        if !force, let f = facts[k], f.musicBrainzID != nil || Date().timeIntervalSince(f.fetched) < 7 * 86_400 { return }
        guard !loading.contains(k) else { return }
        loading.insert(k)
        Task {
            let result = await Self.fetch(artist: artist, title: title)
            facts[k] = result
            loading.remove(k)
            let all = facts, file = Self.file
            Task.detached(priority: .utility) { try? JSONEncoder().encode(all).write(to: file, options: .atomic) }
        }
    }

    private static func fetch(artist: String, title: String) async -> AlbumFacts {
        let a = NameCleaner.artist(artist), t = NameCleaner.album(title)
        var out = AlbumFacts()
        let releases = await MusicBrainz.shared.searchReleases(artist: a, album: t, limit: 8)
        // La sortie la plus ancienne parmi les bonnes correspondances : date d'origine.
        let good = releases.filter { $0.score >= 80 && sameTitle($0.title, t) }
        let ordered = good.sorted { ($0.date.isEmpty ? "9999" : $0.date) < ($1.date.isEmpty ? "9999" : $1.date) }
        out.releaseDate = ordered.first?.date
        // Pour les crédits, on interroge les sorties dans l'ordre, jusqu'à en trouver une renseignée.
        for r in (good.sorted { $0.score > $1.score }).prefix(3) {
            guard let json = await MusicBrainz.shared.lookup(r.id) else { continue }
            let credits = parseCredits(json)
            if out.musicBrainzID == nil || !credits.isEmpty {
                out.musicBrainzID = r.id
                out.label = ((json["label-info"] as? [[String: Any]])?.first?["label"] as? [String: Any])?["name"] as? String
                if let first = (json["release-group"] as? [String: Any])?["first-release-date"] as? String, !first.isEmpty { out.releaseDate = first }
            }
            if !credits.isEmpty { out.credits = credits; break }
        }
        if out.releaseDate == nil || out.releaseDate?.isEmpty == true {
            // Sinon, la date de l'annuaire d'Apple Music.
            out.releaseDate = await appleDate(a, t)
        }
        return out
    }

    private static func appleDate(_ artist: String, _ album: String) async -> String? {
        var c = URLComponents(string: "https://itunes.apple.com/search")!
        c.queryItems = [URLQueryItem(name: "term", value: "\(artist) \(album)"), URLQueryItem(name: "entity", value: "album"),
                        URLQueryItem(name: "limit", value: "3")]
        guard let src = c.url?.absoluteString, let data = await Net.download(src),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let r = (json["results"] as? [[String: Any]])?.first(where: { sameTitle($0["collectionName"] as? String ?? "", album) }) else { return nil }
        return (r["releaseDate"] as? String).map { String($0.prefix(10)) }
    }

    // Lecture des relations MusicBrainz : production, son, musiciens, écriture, pochette.

    private static func parseCredits(_ json: [String: Any]) -> [Credit] {
        var map: [String: Credit] = [:]
        var trackCount = 0
        func add(_ rel: [String: Any], track: Int?) {
            guard let type = rel["type"] as? String, let artist = (rel["artist"] as? [String: Any])?["name"] as? String,
                  let tr = translate(type, attributes: rel["attributes"] as? [String] ?? []) else { return }
            let (group, role) = tr
            let k = group + role + artist
            var c = map[k] ?? Credit(group: group, role: role, name: artist, tracks: [])
            if let track, !c.tracks.contains(track) { c.tracks.append(track) } else if track == nil { c.tracks = [-1] }
            map[k] = c
        }
        for rel in json["relations"] as? [[String: Any]] ?? [] { add(rel, track: nil) }
        for medium in json["media"] as? [[String: Any]] ?? [] {
            for tr in medium["tracks"] as? [[String: Any]] ?? [] {
                trackCount += 1
                let n = trackCount
                guard let rec = tr["recording"] as? [String: Any] else { continue }
                for rel in rec["relations"] as? [[String: Any]] ?? [] {
                    if rel["target-type"] as? String == "work", let work = rel["work"] as? [String: Any] {
                        for w in work["relations"] as? [[String: Any]] ?? [] { add(w, track: n) }
                    } else {
                        add(rel, track: n)
                    }
                }
            }
        }
        // Un crédit présent sur tous les morceaux vaut pour tout l'album.
        let list = map.values.map { c -> Credit in
            var c = c
            if c.tracks.contains(-1) || (trackCount > 1 && c.tracks.count == trackCount) { c.tracks = [] } else { c.tracks.sort() }
            return c
        }
        return list.sorted { ($0.groupOrder, $0.tracks.isEmpty ? 0 : 1, -$0.tracks.count, $0.name) < ($1.groupOrder, $1.tracks.isEmpty ? 0 : 1, -$1.tracks.count, $1.name) }
    }

    /// Relation MusicBrainz → (rubrique, rôle en français).
    private static func translate(_ type: String, attributes: [String]) -> (String, String)? {
        let attr = attributes.filter { !["additional", "guest", "solo", "co", "assistant", "executive"].contains($0) }
        let prefix = attributes.contains("assistant") ? "Assistant ".loc : attributes.contains("co") ? "Co‑" : attributes.contains("executive") ? "" : ""
        switch type {
        case "producer": return ("Production", attributes.contains("executive") ? "Production exécutive".loc : prefix + "Production".loc)
        case "engineer": return ("Son", prefix + "Ingénieur du son".loc)
        case "recording": return ("Son", "Enregistrement".loc)
        case "mix": return ("Son", prefix + "Mixage".loc)
        case "mastering": return ("Son", "Mastering".loc)
        case "audio": return ("Son", "Ingénieur audio".loc)
        case "sound": return ("Son", "Son".loc)
        case "programming": return ("Musiciens", "Programmation".loc)
        case "instrument": return ("Musiciens", attr.isEmpty ? "Instruments".loc : attr.map(instrument).joined(separator: ", "))
        case "vocal": return ("Musiciens", attr.isEmpty ? "Voix".loc : attr.map(instrument).joined(separator: ", "))
        case "performer": return ("Musiciens", "Interprète".loc)
        case "performing orchestra": return ("Musiciens", "Orchestre".loc)
        case "conductor": return ("Musiciens", "Direction".loc)
        case "chorus master": return ("Musiciens", "Chef de chœur".loc)
        case "composer": return ("Écriture", "Composition".loc)
        case "lyricist": return ("Écriture", "Paroles".loc)
        case "writer": return ("Écriture", "Écriture".loc)
        case "arranger", "instrument arranger", "vocal arranger": return ("Écriture", "Arrangements".loc)
        case "orchestrator": return ("Écriture", "Orchestration".loc)
        case "art direction": return ("Pochette", "Direction artistique".loc)
        case "design", "design/illustration", "graphic design": return ("Pochette", "Design".loc)
        case "photography": return ("Pochette", "Photographie".loc)
        case "illustration": return ("Pochette", "Illustration".loc)
        default: return nil
        }
    }

    private static func instrument(_ s: String) -> String {
        let fr: [String: String] = [
            "guitar": "guitare", "electric guitar": "guitare électrique", "acoustic guitar": "guitare acoustique",
            "bass guitar": "basse", "electric bass guitar": "basse électrique", "double bass": "contrebasse", "bass": "basse",
            "drums (drum set)": "batterie", "drums": "batterie", "percussion": "percussions", "piano": "piano",
            "keyboard": "claviers", "synthesizer": "synthétiseur", "organ": "orgue", "Hammond organ": "orgue Hammond",
            "saxophone": "saxophone", "tenor saxophone": "saxophone ténor", "alto saxophone": "saxophone alto",
            "trumpet": "trompette", "trombone": "trombone", "flute": "flûte", "clarinet": "clarinette",
            "violin": "violon", "viola": "alto", "cello": "violoncelle", "strings": "cordes", "horn": "cor", "harp": "harpe",
            "lead vocals": "chant principal", "background vocals": "chœurs", "choir vocals": "chœur", "spoken vocals": "voix parlée",
            "rap": "rap", "vocals": "voix", "turntable(s)": "platines", "drum machine": "boîte à rythmes", "sampler": "échantillonneur",
            "harmonica": "harmonica", "banjo": "banjo", "mandolin": "mandoline", "ukulele": "ukulélé", "vibraphone": "vibraphone",
            "accordion": "accordéon", "programming": "programmation"
        ]
        return fr[s]?.loc ?? s
    }
}

extension Credit {
    var groupOrder: Int { ["Production": 0, "Écriture": 1, "Musiciens": 2, "Son": 3, "Pochette": 4][group] ?? 5 }

    /// « Titres 1, 3 et 5 », ou rien pour tout l'album.
    var tracksText: String? {
        guard !tracks.isEmpty else { return nil }
        let list = tracks.map(String.init)
        if list.count == 1 { return String(localized: "Titre \(list[0])") }
        if list.count > 6 { return String(localized: "\(list.count) titres") }
        return String(localized: "Titres \(list.dropLast().joined(separator: ", ")) et \(list.last!)")
    }
}

// MARK: Écrans

/// Sortie de l'album et crédits, sous la liste des morceaux.
struct AlbumCreditsSection: View {
    let artist: String
    let title: String
    @ObservedObject private var store = AlbumFactsStore.shared
    @Environment(\.openURL) private var openURL
    @State private var expanded = false

    private var key: String { AlbumFactsStore.key(artist, title) }

    var body: some View {
        let facts = store.facts[key]
        Section {
            if let facts {
                if let date = facts.releaseText {
                    LabeledContent { Text(date) } label: { Label("Sortie", systemImage: "calendar") }
                }
                if let label = facts.label {
                    LabeledContent { Text(label).multilineTextAlignment(.trailing) } label: { Label("Label", systemImage: "building.columns") }
                }
                if facts.credits.isEmpty {
                    Text(facts.musicBrainzID == nil
                         ? "Album introuvable dans MusicBrainz. Vérifie le nom du dossier (Artiste › Album)."
                         : "Pas encore de crédits détaillés pour cet album dans MusicBrainz. La base est collaborative : tu peux les y ajouter.")
                        .font(.footnote).foregroundStyle(.secondary)
                } else {
                    let visible = expanded ? facts.credits : Array(facts.credits.prefix(12))
                    let groups = Dictionary(grouping: visible, by: \.group).sorted { $0.value[0].groupOrder < $1.value[0].groupOrder }
                    ForEach(groups, id: \.key) { entry in
                        VStack(alignment: .leading, spacing: 10) {
                            Text(entry.key.uppercased()).font(.caption.weight(.bold)).tracking(0.8).foregroundStyle(.secondary)
                            ForEach(entry.value) { c in CreditRow(credit: c) }
                        }
                        .padding(.vertical, 4)
                    }
                    if !expanded && facts.credits.count > 12 {
                        Button("Voir les \(facts.credits.count) crédits") { withAnimation { expanded = true } }
                    }
                }
                if let id = facts.musicBrainzID, let u = URL(string: "https://musicbrainz.org/release/\(id)") {
                    Button { openURL(u) } label: { Label("Voir sur MusicBrainz", systemImage: "arrow.up.right.square") }
                        .font(.footnote)
                }
            } else {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Recherche de la date de sortie et des crédits…").font(.footnote).foregroundStyle(.secondary)
                }
            }
        } header: {
            Text("Crédits").font(.title3.weight(.bold)).foregroundStyle(.primary).textCase(nil)
        }
        .onAppear { store.load(artist: artist, title: title) }
    }
}

struct CreditRow: View {
    let credit: Credit

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            ZStack {
                Circle().fill(StationLogo.tint(for: credit.name).gradient)
                Text(Self.initials(credit.name)).font(.system(size: 13, weight: .bold, design: .rounded)).foregroundStyle(.white)
            }
            .frame(width: 34, height: 34)
            .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 5 }
            VStack(alignment: .leading, spacing: 1) {
                Text(credit.name).font(.body.weight(.semibold))
                Text([credit.role.prefix(1).uppercased() + credit.role.dropFirst(), credit.tracksText].compactMap { $0 }.joined(separator: " · "))
                    .font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }

    static func initials(_ s: String) -> String {
        s.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined().uppercased()
    }
}

/// Choix manuel de la pochette parmi Apple Music, Deezer et MusicBrainz.
struct CoverPickerView: View {
    let artist: String
    let title: String
    /// Image choisie, et s'il faut l'enregistrer dans le dossier de l'album.
    let onPick: (CoverCandidate, Bool) async -> Bool
    var canSave = true
    @Environment(\.dismiss) private var dismiss
    @State private var candidates: [CoverCandidate]?
    @State private var query = ""
    @State private var saving: CoverCandidate?
    @AppStorage("cover-save-to-folder") private var saveToFolder = true
    @State private var error: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if canSave {
                        Toggle(isOn: $saveToFolder) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Enregistrer dans le dossier de l'album").font(.subheadline.weight(.semibold))
                                Text("Ajoute cover.jpg : ton Mac, Plex et tes autres lecteurs en profitent.").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .padding(14)
                        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    if let error {
                        Label(error, systemImage: "exclamationmark.triangle.fill").font(.footnote).foregroundStyle(.orange)
                    }
                    if let candidates {
                        if candidates.isEmpty {
                            Text("Aucune pochette trouvée. Essaie une autre recherche.").font(.subheadline).foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity).padding(.top, 30)
                        }
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 14)], spacing: 18) {
                            ForEach(candidates) { c in
                                Button { choose(c) } label: {
                                    VStack(alignment: .leading, spacing: 4) {
                                        GeometryReader { geo in
                                            ZStack {
                                                CoverImage(url: c.thumb, size: geo.size.width, corner: 10)
                                                if saving == c { ProgressView().tint(.white).padding(10).background(.black.opacity(0.5), in: Circle()) }
                                            }
                                        }
                                        .aspectRatio(1, contentMode: .fit)
                                        Text(c.title).font(.footnote.weight(.semibold)).lineLimit(1)
                                        Text([c.artist, c.year].filter { !$0.isEmpty }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                        Text(c.source).font(.caption2.weight(.bold)).foregroundStyle(Color.accentColor)
                                    }
                                }
                                .buttonStyle(.plain)
                                .disabled(saving != nil)
                            }
                        }
                    } else {
                        ProgressView("Recherche dans Apple Music, Deezer et MusicBrainz…").frame(maxWidth: .infinity).padding(.top, 40)
                    }
                }
                .padding(20)
            }
            .searchable(text: $query, prompt: "Artiste et album")
            .onSubmit(of: .search) { Task { await search(query) } }
            .navigationTitle("Choisir la pochette")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } } }
            .task { await search(nil) }
        }
    }

    private func search(_ text: String?) async {
        candidates = nil
        if let text, !text.trimmingCharacters(in: .whitespaces).isEmpty {
            candidates = await CoverSearch.candidates(artist: "", album: text)
        } else {
            candidates = await CoverSearch.candidates(artist: artist, album: title)
        }
    }

    private func choose(_ c: CoverCandidate) {
        saving = c
        error = nil
        Task {
            let ok = await onPick(c, canSave && saveToFolder)
            saving = nil
            if ok { dismiss() } else { error = "Impossible d'enregistrer cette pochette. Vérifie ta connexion.".loc }
        }
    }
}

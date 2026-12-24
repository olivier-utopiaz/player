import Foundation
import SwiftUI

/// The user's radio stations, saved in Files › On My iPhone › Player › radios.xspf.
/// On first launch, it contains the default selection (Resources/Defaults), which everyone changes to their liking.
@MainActor
final class StationStore: ObservableObject {
    static let shared = StationStore()
    @Published private(set) var stations: [Station] = []
    /// Favorite radio stations, in the chosen order.
    @Published private(set) var favorites: [String] = []
    @Published var message: String?
    private var playlistTitle = "Mes radios"

    static let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    static let file = folder.appendingPathComponent("radios.xspf")

    private var didLoad = false

    private init() {
        favorites = UserDefaults.standard.stringArray(forKey: "favorites") ?? []
    }

    /// Groups in playlist order.
    var groups: [String] {
        var seen: [String] = []
        for s in stations where !seen.contains(s.group) { seen.append(s.group) }
        return seen
    }

    /// Group given to the stations the user adds.
    nonisolated static let ownGroup = "Mes ajouts"

    /// Groups as shown on screen: the user's own additions first. Display only: `groups` also
    /// decides the order in which the playlist is saved, which must not change.
    var displayGroups: [String] { Self.ownGroupFirst(groups) }

    nonisolated static func ownGroupFirst(_ groups: [String]) -> [String] {
        groups.filter { $0 == ownGroup } + groups.filter { $0 != ownGroup }
    }

    /// Same order for the stations themselves: next/previous and the Retro 2000 list follow the screen.
    nonisolated static func ownStationsFirst(_ list: [Station]) -> [Station] {
        list.filter { $0.group == ownGroup } + list.filter { $0.group != ownGroup }
    }

    var favoriteStations: [Station] { favorites.compactMap { url in stations.first { $0.url == url } } }

    /// Another station of the same style, for when `station` does not answer: favorites first, then the closest styles,
    /// then stations hosted elsewhere, which are less likely to be down too. Stations without a style stay in their group.
    /// Without any match, a favorite.
    func replacement(for station: Station, excluding tried: [String]) -> Station? {
        let host = URL(string: station.url)?.host
        let words = Self.styleWords(station.style)
        var best: (station: Station, score: Int)?
        for s in stations where s.url != station.url && !tried.contains(s.url) {
            let common: Int
            if words.isEmpty {
                // These groups say where a station comes from, not what it plays.
                guard s.group == station.group, s.style.isEmpty, ![Self.ownGroup, "Radios", "Importées"].contains(s.group) else { continue }
                common = 1
            } else {
                common = words.intersection(Self.styleWords(s.style)).count
            }
            guard common > 0 else { continue }
            let score = common * 4 + (favorites.contains(s.url) ? 100 : 0) + (URL(string: s.url)?.host != host ? 1 : 0)
            if score > best?.score ?? 0 { best = (s, score) }
        }
        return best?.station ?? favoriteStations.first { $0.url != station.url && !tried.contains($0.url) }
    }

    /// "Rock, Alternative" and "Rock et pop alternatifs" have "rock" in common.
    nonisolated static func styleWords(_ style: String) -> Set<String> {
        let folded = style.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        let words = folded.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { $0.count >= 3 }
        return Set(words).subtracting(["and", "the", "music", "musique", "radio"])
    }

    /// Loads the radio stations only once (useful when Siri starts a station without opening the app).
    func loaded() -> StationStore {
        if !didLoad { load() }
        return self
    }

    func load() {
        didLoad = true
        // Very first launch: the default selection of radio stations and podcasts is copied.
        DefaultSelection.installIfNeeded()
        guard let data = try? Data(contentsOf: Self.file) else { stations = []; return }
        let parsed = XSPFParser.parse(data)
        var seen = Set<String>()
        stations = parsed.stations.filter { seen.insert($0.url).inserted }
        if let t = parsed.title { playlistTitle = t }
    }

    func contains(_ url: String) -> Bool { stations.contains { $0.url == url } }

    // MARK: Add, edit, delete

    func add(_ s: Station) {
        stations.removeAll { $0.url == s.url }
        stations.append(s)
        save()
    }

    func update(_ old: Station, with new: Station) {
        guard let i = stations.firstIndex(where: { $0.url == old.url }) else { add(new); return }
        stations[i] = new
        if old.url != new.url, let f = favorites.firstIndex(of: old.url) { favorites[f] = new.url; saveFavorites() }
        save()
    }

    func delete(_ s: Station) {
        stations.removeAll { $0.url == s.url }
        if favorites.contains(s.url) { favorites.removeAll { $0 == s.url }; saveFavorites() }
        save()
    }

    /// Replaces the whole list (sync with the other devices).
    func replaceAll(_ list: [Station]) {
        guard list != stations else { return }
        stations = list
        save()
    }

    /// Favorites received from the other devices.
    func setFavorites(_ list: [String]) {
        guard list != favorites else { return }
        favorites = list
        saveFavorites()
    }

    func toggleFavorite(_ s: Station) {
        if favorites.contains(s.url) { favorites.removeAll { $0 == s.url } } else { favorites.append(s.url) }
        saveFavorites()
    }

    func isFavorite(_ s: Station) -> Bool { favorites.contains(s.url) }

    /// Reorder favorites (drag in the list).
    func moveFavorites(from source: IndexSet, to destination: Int) {
        var list = favoriteStations.map(\.url)
        list.move(fromOffsets: source, toOffset: destination)
        favorites = list
        saveFavorites()
    }

    func removeFavorites(at offsets: IndexSet) {
        var list = favoriteStations.map(\.url)
        list.remove(atOffsets: offsets)
        favorites = list
        saveFavorites()
    }

    private func saveFavorites() {
        UserDefaults.standard.set(favorites, forKey: "favorites")
    }

    // MARK: Import

    /// Imports playlists (.xspf from VLC or Player for Mac, .m3u, .m3u8). Returns the number of stations added.
    @discardableResult
    func importFiles(_ urls: [URL]) -> Int {
        var added = 0
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            guard let data = try? Data(contentsOf: url) else { continue }
            let list: [Station]
            if url.pathExtension.lowercased() == "xspf" {
                list = XSPFParser.parse(data).stations
            } else {
                let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) ?? ""
                list = M3UParser.parse(text)
            }
            for s in list where !contains(s.url) {
                stations.append(s)
                added += 1
            }
        }
        if added > 0 { save() }
        message = added == 0 ? "Aucune nouvelle radio dans ce fichier.".loc
            : added == 1 ? "1 radio importée.".loc : String(localized: "\(added) radios importées.")
        return added
    }

    /// Rewrites the playlist, with stations grouped by category then genre (same format as Player for Mac).
    private func save() {
        var ordered: [Station] = []
        for g in groups {
            let inGroup = stations.filter { $0.group == g }
            var styles: [String] = []
            for s in inGroup where !styles.contains(s.style) { styles.append(s.style) }
            for st in styles { ordered += inGroup.filter { $0.style == st } }
        }
        stations = ordered
        do {
            try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
            try PlaylistWriter.xspf(ordered, title: playlistTitle).write(to: Self.file, atomically: true, encoding: .utf8)
        } catch {
            message = String(localized: "Impossible d'enregistrer tes radios : \(error.localizedDescription)")
        }
    }
}

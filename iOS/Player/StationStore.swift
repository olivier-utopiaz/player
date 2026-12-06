import Foundation
import SwiftUI

/// Les radios de l'utilisateur, enregistrées dans Fichiers › Sur mon iPhone › Player › radios.xspf.
/// Au premier lancement, elle contient la sélection par défaut (Resources/Defaults), que chacun modifie à son goût.
@MainActor
final class StationStore: ObservableObject {
    static let shared = StationStore()
    @Published private(set) var stations: [Station] = []
    /// Radios favorites, dans l'ordre choisi.
    @Published private(set) var favorites: [String] = []
    @Published var message: String?
    private var playlistTitle = "Mes radios"

    static let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    static let file = folder.appendingPathComponent("radios.xspf")

    private var didLoad = false

    private init() {
        favorites = UserDefaults.standard.stringArray(forKey: "favorites") ?? []
    }

    /// Groupes dans l'ordre de la playlist.
    var groups: [String] {
        var seen: [String] = []
        for s in stations where !seen.contains(s.group) { seen.append(s.group) }
        return seen
    }

    var favoriteStations: [Station] { favorites.compactMap { url in stations.first { $0.url == url } } }

    /// Charge les radios une seule fois (utile quand Siri lance une radio sans ouvrir l'app).
    func loaded() -> StationStore {
        if !didLoad { load() }
        return self
    }

    func load() {
        didLoad = true
        // Tout premier lancement : la sélection de radios et de podcasts par défaut est copiée.
        DefaultSelection.installIfNeeded()
        guard let data = try? Data(contentsOf: Self.file) else { stations = []; return }
        let parsed = XSPFParser.parse(data)
        var seen = Set<String>()
        stations = parsed.stations.filter { seen.insert($0.url).inserted }
        if let t = parsed.title { playlistTitle = t }
    }

    func contains(_ url: String) -> Bool { stations.contains { $0.url == url } }

    // MARK: Ajouter, modifier, supprimer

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

    /// Remplace toute la liste (synchro avec les autres appareils).
    func replaceAll(_ list: [Station]) {
        guard list != stations else { return }
        stations = list
        save()
    }

    /// Favoris reçus des autres appareils.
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

    /// Réordonner les favoris (glisser dans la liste).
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

    // MARK: Importer

    /// Importe des playlists (.xspf de VLC ou de Player Mac, .m3u, .m3u8). Renvoie le nombre de radios ajoutées.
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

    /// Réécrit la playlist, stations regroupées par catégorie puis style (même format que Player Mac).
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

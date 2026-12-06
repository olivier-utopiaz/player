import Foundation

/// Sélection de radios et de podcasts proposée au tout premier lancement (Resources/Defaults,
/// commune à Player Mac, iPhone/iPad et à la version Flutter). Chacun la modifie ensuite à son goût.
/// Fichier identique dans Sources/Player/Core et iOS/Player.
@MainActor
enum DefaultSelection {
    private static let doneKey = "selection-par-defaut-traitee"
    private static let stationsKey = "selection-par-defaut-radios"
    private static let podcastsKey = "selection-par-defaut-podcasts"

    /// Vrai si la sélection vient d'être copiée pendant ce lancement : l'app vient d'être installée.
    private(set) static var installedThisLaunch = false

    #if os(macOS)
    private static var radiosFile: URL { Paths.playlist }
    private static var podcastsFile: URL { PodcastStore.opml }
    #else
    private static var radiosFile: URL { StationStore.file }
    private static var podcastsFile: URL { PodcastStore.opml }
    #endif

    /// À appeler avant de lire les radios ou les podcasts. Ne fait quelque chose qu'une seule fois,
    /// et seulement si l'appareil n'a encore ni radios ni podcasts : jamais par-dessus des données existantes.
    static func installIfNeeded() {
        let d = UserDefaults.standard
        guard !d.bool(forKey: doneKey) else { return }
        d.set(true, forKey: doneKey)
        #if os(macOS)
        // Mac déjà utilisé (accueil vu) : même avec des listes vides, on n'ajoute rien.
        guard !d.bool(forKey: "onboarded") else { return }
        #endif
        let fm = FileManager.default
        let radios = radiosFile, podcasts = podcastsFile
        guard !fm.fileExists(atPath: radios.path), !fm.fileExists(atPath: podcasts.path),
              let r = Bundle.main.url(forResource: "radios", withExtension: "xspf"),
              let p = Bundle.main.url(forResource: "podcasts", withExtension: "opml") else { return }
        do {
            try fm.createDirectory(at: radios.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fm.createDirectory(at: podcasts.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fm.copyItem(at: r, to: radios)
            try fm.copyItem(at: p, to: podcasts)
        } catch {
            try? fm.removeItem(at: radios)
            try? fm.removeItem(at: podcasts)
            return
        }
        d.set(links(in: r, tag: #"<location>([^<]*)</location>"#), forKey: stationsKey)
        d.set(links(in: p, tag: #"xmlUrl="([^"]*)""#), forKey: podcastsKey)
        installedThisLaunch = true
    }

    /// Les listes sont encore exactement la sélection par défaut (rien ajouté, retiré ni mis en favori).
    /// À la première synchro, un tel appareil compte comme vide : il récupère les listes des autres
    /// appareils sans y mêler la sélection par défaut.
    static func isUntouched(_ s: SyncSnapshot) -> Bool {
        let d = UserDefaults.standard
        guard let st = d.stringArray(forKey: stationsKey), let po = d.stringArray(forKey: podcastsKey) else { return false }
        return s.favorites.isEmpty
            && Set(s.stations.map(\.url)) == Set(st)
            && Set(s.podcasts.map(\.feedURL)) == Set(po)
    }

    private static func links(in file: URL, tag: String) -> [String] {
        guard let text = try? String(contentsOf: file, encoding: .utf8),
              let re = try? NSRegularExpression(pattern: tag) else { return [] }
        let ns = text as NSString
        return re.matches(in: text, range: NSRange(location: 0, length: ns.length)).map {
            ns.substring(with: $0.range(at: 1))
                .replacingOccurrences(of: "&quot;", with: "\"").replacingOccurrences(of: "&#39;", with: "'")
                .replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">")
                .replacingOccurrences(of: "&amp;", with: "&")
        }
    }
}

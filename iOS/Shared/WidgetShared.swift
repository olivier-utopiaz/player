import AppIntents
import Foundation

/// Ce que l'app partage avec ses widgets : favoris (avec leur logo) et lecture en cours.
/// Les deux se retrouvent dans un dossier commun (groupe d'apps).
enum WidgetBridge {
    static let group = "group.net.utopiaz.player"

    struct Favorite: Codable, Hashable {
        var title: String
        var url: String
        /// Nom du fichier du logo, dans le dossier commun.
        var logo: String?
        /// Couleur de secours (teinte 0…1), quand il n'y a pas de logo.
        var hue: Double
    }

    struct NowPlaying: Codable, Hashable {
        var title: String
        var subtitle: String
        var kind: String
        var isPlaying: Bool
        var progress: Double?
        var remaining: Double?
        var art: String?
    }

    struct Snapshot: Codable {
        var favorites: [Favorite] = []
        var now: NowPlaying?
    }

    static var folder: URL? { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) }

    static func read() -> Snapshot {
        guard let f = folder, let data = try? Data(contentsOf: f.appendingPathComponent("widget.json")),
              let s = try? JSONDecoder().decode(Snapshot.self, from: data) else { return Snapshot() }
        return s
    }

    static func write(_ s: Snapshot) {
        guard let f = folder, let data = try? JSONEncoder().encode(s) else { return }
        try? data.write(to: f.appendingPathComponent("widget.json"), options: .atomic)
    }
}

/// Lance une radio depuis un widget, sans ouvrir l'app.
struct WidgetPlayStationIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Écouter une radio favorite"
    static let isDiscoverable = false

    @Parameter(title: "Adresse")
    var url: String

    init() {}
    init(url: String) { self.url = url }

    func perform() async throws -> some IntentResult {
        #if !WIDGET
        await MainActor.run {
            let store = StationStore.shared.loaded()
            let engine = AudioEngine.shared
            engine.stations = store.stations
            if let s = store.stations.first(where: { $0.url == url }) {
                if engine.station?.url == url, engine.isPlaying { engine.stop() } else { engine.play(s) }
            }
        }
        #endif
        return .result()
    }
}

/// Lecture ou pause depuis un widget.
struct WidgetTogglePlayIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Lecture ou pause"
    static let isDiscoverable = false

    init() {}

    func perform() async throws -> some IntentResult {
        #if !WIDGET
        await MainActor.run {
            let engine = AudioEngine.shared
            if engine.current == nil {
                let store = StationStore.shared.loaded()
                engine.stations = store.stations
                engine.restoreLastStation()
            }
            engine.togglePlay()
        }
        #endif
        return .result()
    }
}

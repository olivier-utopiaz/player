import AppIntents
import Foundation

/// What the app shares with its widgets: favorites (with their logo) and what is playing.
/// Both are found in a shared folder (app group).
enum WidgetBridge {
    static let group = "group.net.utopiaz.player"

    struct Favorite: Codable, Hashable {
        var title: String
        var url: String
        /// Name of the logo file, in the shared folder.
        var logo: String?
        /// Fallback color (hue 0…1), when there is no logo.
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

/// Starts a radio station from a widget, without opening the app.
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

/// Play or pause from a widget.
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

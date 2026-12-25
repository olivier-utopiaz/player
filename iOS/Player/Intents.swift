import AppIntents

// Siri and the Shortcuts app: "Hey Siri, play FIP in Player".
// These actions work without opening the app, thanks to background playback.

struct StationEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Radio"
    static let defaultQuery = StationQuery()

    var id: String
    var name: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }

    init(_ s: Station) {
        id = s.url
        name = s.cleanTitle
    }
}

struct StationQuery: EntityStringQuery {
    func entities(for identifiers: [String]) async throws -> [StationEntity] {
        await MainActor.run {
            let store = StationStore.shared.loaded()
            return identifiers.compactMap { id in store.stations.first { $0.url == id }.map(StationEntity.init) }
        }
    }

    func entities(matching string: String) async throws -> [StationEntity] {
        await MainActor.run {
            let store = StationStore.shared.loaded()
            let q = string.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            return store.stations.filter {
                $0.cleanTitle.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current).contains(q)
            }
            .map(StationEntity.init)
        }
    }

    /// Favorites first, then the other radio stations. In a very long list, the last ones are found by typing their name.
    func suggestedEntities() async throws -> [StationEntity] {
        await MainActor.run {
            let store = StationStore.shared.loaded()
            let favorites = store.favoriteStations
            let others = store.stations.filter { !store.isFavorite($0) }
            return (favorites + others).prefix(SiriNames.stationLimit).map(StationEntity.init)
        }
    }
}

struct PlayStationIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Écouter une radio"
    static let description = IntentDescription("Lance une de tes radios dans Player.")

    @Parameter(title: "Radio")
    var station: StationEntity

    init() {}
    init(station: StationEntity) { self.station = station }

    static var parameterSummary: some ParameterSummary {
        Summary("Écouter \(\.$station)")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        let store = StationStore.shared.loaded()
        guard let s = store.stations.first(where: { $0.url == station.id }) else {
            throw $station.needsValueError("Quelle radio veux‑tu écouter ?")
        }
        let engine = AudioEngine.shared
        engine.stations = store.stations
        engine.play(s)
        return .result()
    }
}

struct ResumeIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Reprendre la lecture"
    static let description = IntentDescription("Reprend la dernière radio écoutée, ou l'épisode en cours.")

    @MainActor
    func perform() async throws -> some IntentResult {
        let store = StationStore.shared.loaded()
        let engine = AudioEngine.shared
        engine.stations = store.stations
        engine.restoreLastStation()
        if !engine.isPlaying { engine.togglePlay() }
        return .result()
    }
}

struct StopIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Arrêter la lecture"

    @MainActor
    func perform() async throws -> some IntentResult {
        AudioEngine.shared.pause()
        return .result()
    }
}

struct NextStationIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Radio suivante"

    @MainActor
    func perform() async throws -> some IntentResult {
        let store = StationStore.shared.loaded()
        let engine = AudioEngine.shared
        engine.stations = store.stations
        engine.next()
        return .result()
    }
}

struct PlayerShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: PlayStationIntent(),
            phrases: [
                "Écoute \(\.$station) dans \(.applicationName)",
                "Mets \(\.$station) sur \(.applicationName)",
                "Lance \(\.$station) dans \(.applicationName)"
            ],
            shortTitle: "Écouter une radio",
            systemImageName: "dot.radiowaves.left.and.right"
        )
        AppShortcut(
            intent: PlayAlbumIntent(),
            phrases: ["Écoute l'album \(\.$album) dans \(.applicationName)", "Écoute un album dans \(.applicationName)"],
            shortTitle: "Écouter un album",
            systemImageName: "opticaldisc"
        )
        AppShortcut(
            intent: PlayArtistIntent(),
            phrases: [
                "Écoute l'artiste \(\.$artist) dans \(.applicationName)",
                "Écoute \(\.$artist) dans \(.applicationName)",
                "Écoute un artiste dans \(.applicationName)"
            ],
            shortTitle: "Écouter un artiste",
            systemImageName: "music.mic"
        )
        AppShortcut(
            intent: ResumeIntent(),
            phrases: ["Reprends \(.applicationName)", "Remets la radio dans \(.applicationName)"],
            shortTitle: "Reprendre",
            systemImageName: "play.fill"
        )
        AppShortcut(
            intent: StopIntent(),
            phrases: ["Arrête \(.applicationName)", "Coupe \(.applicationName)"],
            shortTitle: "Arrêter",
            systemImageName: "stop.fill"
        )
        AppShortcut(
            intent: NextStationIntent(),
            phrases: ["Radio suivante dans \(.applicationName)", "Change de radio dans \(.applicationName)"],
            shortTitle: "Radio suivante",
            systemImageName: "forward.fill"
        )
    }
}

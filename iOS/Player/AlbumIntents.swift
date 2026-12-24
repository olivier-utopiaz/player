import AppIntents

// "Hey Siri, play the album Discovery in Player": the way to find an album in a car without touching the screen.

/// An album of one of the three sources.
enum LibraryAlbum {
    case folder(FolderAlbum), plex(PlexAlbum), subsonic(SubsonicAlbum)

    var id: String {
        switch self {
        case .folder(let a): return "folder " + a.id
        case .plex(let a): return "plex " + a.id
        case .subsonic(let a): return "subsonic " + a.id
        }
    }

    var title: String {
        switch self {
        case .folder(let a): return a.title
        case .plex(let a): return a.title
        case .subsonic(let a): return a.title
        }
    }

    var artist: String {
        switch self {
        case .folder(let a): return a.artist
        case .plex(let a): return a.artist
        case .subsonic(let a): return a.artist
        }
    }

    @MainActor func tracks() async -> [MediaItem] {
        switch self {
        case .folder(let a): return FolderLibrary.shared.items(for: a)
        case .plex(let a): return await PlexLibrary.shared.playableItems(of: a)
        case .subsonic(let a): return await SubsonicLibrary.shared.playableItems(of: a)
        }
    }

    /// The albums known now, once each: the ones added to "My library" first.
    @MainActor static func all() -> [LibraryAlbum] {
        let plex = PlexLibrary.shared, subsonic = SubsonicLibrary.shared
        var seen = Set<String>()
        return (plex.saved.map(LibraryAlbum.plex) + subsonic.saved.map(LibraryAlbum.subsonic)
            + FolderLibrary.shared.albums.map(LibraryAlbum.folder)
            + plex.albums.map(LibraryAlbum.plex) + subsonic.albums.map(LibraryAlbum.subsonic))
            .filter { seen.insert($0.id).inserted }
    }

    /// Siri can start Player for this alone: the servers have not been asked for anything yet.
    @MainActor static func connect() async {
        let plex = PlexLibrary.shared, subsonic = SubsonicLibrary.shared
        let plexAsleep = plex.isSignedIn && plex.state == .signedOut
        let subsonicAsleep = subsonic.isConfigured && subsonic.state == .signedOut
        async let first: Void = plexAsleep ? plex.start() : ()
        async let second: Void = subsonicAsleep ? subsonic.start() : ()
        _ = await (first, second)
        // Already on its way, when the car has just started Player.
        for _ in 0..<8 where plex.state == .connecting || subsonic.state == .connecting { try? await Task.sleep(for: .seconds(1)) }
    }
}

/// Siri only listens for 1000 sentences per app, one per name: radio stations come first, then albums and artists share
/// the rest. The others are found by asking for "an album" or "an artist": Siri then asks which one.
@MainActor
enum SiriNames {
    static let stationLimit = 250
    static var limit: Int { (950 - 3 * min(stationLimit, StationStore.shared.loaded().stations.count)) / 3 }

    /// The albums played last come first.
    static func albums() -> [LibraryAlbum] {
        let recent = Dictionary(RecentAlbums.names.enumerated().map { ($1, $0) }, uniquingKeysWith: min)
        func rank(_ a: LibraryAlbum) -> Int { recent[a.artist.isEmpty ? a.title : a.artist + " · " + a.title] ?? .max }
        return LibraryAlbum.all().enumerated()
            .sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }
            .map(\.element)
    }

    static func artists() -> [String] {
        var seen = Set<String>()
        return albums().map(\.artist).filter { !$0.isEmpty && seen.insert(CarIndex.key($0)).inserted }
    }

    /// Names that hold what was said, the closest first.
    static func matching<T>(_ said: String, in list: [T], name: (T) -> String) -> [T] {
        let q = CarIndex.key(said)
        guard !q.isEmpty else { return [] }
        let found = list.map { ($0, CarIndex.key(name($0))) }.filter { $0.1.contains(q) }
        return (found.filter { $0.1 == q } + found.filter { $0.1 != q }).map(\.0)
    }
}

enum AlbumIntentError: Error, CustomLocalizedStringResourceConvertible {
    case unreadable
    var localizedStringResource: LocalizedStringResource {
        "Player n'a pas pu lire les morceaux de cet album. Vérifie ta connexion, puis réessaie."
    }
}

// MARK: Albums

struct AlbumEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Album"
    static let defaultQuery = AlbumQuery()

    var id: String
    var title: String
    var artist: String

    var displayRepresentation: DisplayRepresentation {
        artist.isEmpty ? DisplayRepresentation(title: "\(title)") : DisplayRepresentation(title: "\(title)", subtitle: "\(artist)")
    }

    init(_ a: LibraryAlbum) {
        id = a.id
        title = a.title
        artist = a.artist
    }
}

struct AlbumQuery: EntityStringQuery {
    @MainActor
    func entities(for identifiers: [String]) async throws -> [AlbumEntity] {
        let wanted = Set(identifiers)
        var found = LibraryAlbum.all().filter { wanted.contains($0.id) }
        if found.count < wanted.count {
            await LibraryAlbum.connect()
            found = LibraryAlbum.all().filter { wanted.contains($0.id) }
        }
        return found.map(AlbumEntity.init)
    }

    @MainActor
    func entities(matching string: String) async throws -> [AlbumEntity] {
        await LibraryAlbum.connect()
        return SiriNames.matching(string, in: SiriNames.albums(), name: \.title).prefix(20).map(AlbumEntity.init)
    }

    @MainActor
    func suggestedEntities() async throws -> [AlbumEntity] {
        SiriNames.albums().prefix(SiriNames.limit).map(AlbumEntity.init)
    }
}

struct PlayAlbumIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Écouter un album"
    static let description = IntentDescription("Lance un album de ta bibliothèque dans Player.")

    @Parameter(title: "Album", requestValueDialog: "Quel album veux-tu écouter ?")
    var album: AlbumEntity

    static var parameterSummary: some ParameterSummary { Summary("Écouter \(\.$album)") }

    @MainActor
    func perform() async throws -> some IntentResult {
        await LibraryAlbum.connect()
        guard let items = await LibraryAlbum.all().first(where: { $0.id == album.id })?.tracks(), !items.isEmpty else {
            throw AlbumIntentError.unreadable
        }
        AudioEngine.shared.play(items)
        return .result()
    }
}

// MARK: Artists

struct ArtistEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Artiste"
    static let defaultQuery = ArtistQuery()

    /// The name itself: the same artist can be in several sources.
    var id: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(id)") }
}

struct ArtistQuery: EntityStringQuery {
    func entities(for identifiers: [String]) async throws -> [ArtistEntity] { identifiers.map(ArtistEntity.init) }

    @MainActor
    func entities(matching string: String) async throws -> [ArtistEntity] {
        await LibraryAlbum.connect()
        return SiriNames.matching(string, in: SiriNames.artists(), name: { $0 }).prefix(20).map(ArtistEntity.init)
    }

    @MainActor
    func suggestedEntities() async throws -> [ArtistEntity] {
        SiriNames.artists().prefix(SiriNames.limit).map(ArtistEntity.init)
    }
}

struct PlayArtistIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Écouter un artiste"
    static let description = IntentDescription("Lance les albums d'un artiste de ta bibliothèque dans Player.")

    @Parameter(title: "Artiste", requestValueDialog: "Quel artiste veux-tu écouter ?")
    var artist: ArtistEntity

    static var parameterSummary: some ParameterSummary { Summary("Écouter \(\.$artist)") }

    /// A few albums one after the other, in another order each time.
    @MainActor
    func perform() async throws -> some IntentResult {
        await LibraryAlbum.connect()
        let key = CarIndex.key(artist.id)
        var items: [MediaItem] = []
        // Siri does not wait for long.
        let start = Date()
        for album in LibraryAlbum.all().filter({ CarIndex.key($0.artist) == key }).shuffled().prefix(8) {
            items += await album.tracks()
            if !items.isEmpty, Date().timeIntervalSince(start) > 6 { break }
        }
        guard !items.isEmpty else { throw AlbumIntentError.unreadable }
        AudioEngine.shared.play(items)
        return .result()
    }
}

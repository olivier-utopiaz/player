import Foundation

// Albums copied from the iPhone to the Apple Watch. Compiled into both apps.

struct WatchTrack: Codable, Hashable, Identifiable {
    var album: String
    /// Place in the album, from 0.
    var index: Int
    var title: String
    var artist: String
    var albumTitle: String
    var file: String

    var id: String { "\(album)/\(index)" }
}

/// What travels with each file sent to the watch: a track, or the cover of the album.
struct WatchFile: Codable {
    var album: String
    var albumTitle: String
    var artist: String
    /// Number of tracks in the album.
    var count: Int
    /// Nil for the cover.
    var index: Int?
    var title = ""

    static let key = "file"
    /// Key of the list of tracks that the watch has, for each album.
    static let presentKey = "albums"

    /// Same album, same key, wherever it comes from.
    static func album(title: String, artist: String) -> String {
        let name = artist + "|" + title
        return Naming.hash(name) + "-" + String(name.count)
    }

    var metadata: [String: Any]? { (try? JSONEncoder().encode(self)).map { [Self.key: $0] } }

    init(album: String, albumTitle: String, artist: String, count: Int, index: Int? = nil, title: String = "") {
        self.album = album
        self.albumTitle = albumTitle
        self.artist = artist
        self.count = count
        self.index = index
        self.title = title
    }

    init?(metadata: [String: Any]?) {
        guard let data = metadata?[Self.key] as? Data, let file = try? JSONDecoder().decode(WatchFile.self, from: data) else { return nil }
        self = file
    }
}

/// Room on the watch, in bytes. Measured by the watch; the iPhone only knows what Player takes.
struct WatchStorage: Codable, Equatable {
    /// Key of `used`, next to the list of tracks.
    static let key = "storage"

    var free: Int64
    /// Taken by the albums and the episodes of Player.
    var used: Int64

    /// Less than a few albums.
    var isLow: Bool { free < 500_000_000 }
    var freeText: String { Self.text(free) }
    var usedText: String { Self.text(used) }

    static func text(_ bytes: Int64) -> String {
        max(0, bytes).formatted(.byteCount(style: .file).locale(.app))
    }
}

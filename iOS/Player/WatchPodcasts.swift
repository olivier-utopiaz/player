import Foundation

// Podcasts exchanged by the iPhone and the Apple Watch. Compiled into both apps.

/// An episode, with what the watch needs to show it and play it.
struct WatchEpisode: Codable, Hashable, Identifiable {
    /// Address of the audio: the identifier of the episode on the iPhone too.
    var id: String
    var title: String
    var show: String
    var date: Date?
    var duration: Double?
    var artwork: String?
}

struct WatchShow: Codable, Hashable, Identifiable {
    var id: String
    var title: String
    var artwork: String?
    /// Newest first.
    var episodes: [WatchEpisode]
}

/// How far an episode has been played, and when: the most recent mark wins, wherever it comes from.
struct EpisodeMark: Codable, Hashable {
    var position: Double
    /// 0 when it is not known.
    var duration: Double
    var isPlayed = false
    var date: Date
}

/// What the iPhone sends: the podcasts, the marks of their episodes and the playback speed.
struct WatchPodcasts: Codable, Equatable {
    var shows: [WatchShow] = []
    var marks: [String: EpisodeMark] = [:]
    var rate: Float = 1

    /// Key of the encoded podcasts, next to the radio stations.
    static let key = "podcasts"
    /// Key of the marks sent by the watch.
    static let marksKey = "marks"
    /// Episodes sent per podcast: as many as fit in the message.
    private static let depths = [20, 12, 8, 5, 3, 1]

    init(shows: [WatchShow], marks: [String: EpisodeMark], rate: Float) {
        self.shows = shows
        self.marks = marks
        self.rate = rate
    }

    init?(dictionary: [String: Any]) {
        guard let list = Self.unpack(WatchPodcasts.self, from: dictionary[Self.key]) else { return nil }
        self = list
    }

    /// Compressed podcasts, with fewer episodes when they take more room than `limit`.
    func encoded(limit: Int) -> Data? {
        for depth in Self.depths {
            var copy = self
            copy.shows = shows.map { show in
                var show = show
                show.episodes = Array(show.episodes.prefix(depth))
                return show
            }
            let sent = Set(copy.shows.flatMap { $0.episodes.map(\.id) })
            copy.marks = marks.filter { sent.contains($0.key) }
            if let data = Self.pack(copy), data.count <= limit { return data }
        }
        return nil
    }

    static func pack(_ value: some Encodable) -> Data? {
        guard let data = try? JSONEncoder().encode(value) else { return nil }
        return try? (data as NSData).compressed(using: .zlib) as Data
    }

    static func unpack<T: Decodable>(_ type: T.Type, from value: Any?) -> T? {
        guard let packed = value as? Data, let data = try? (packed as NSData).decompressed(using: .zlib) as Data else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
}

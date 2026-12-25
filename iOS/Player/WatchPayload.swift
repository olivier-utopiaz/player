import Foundation

/// What the iPhone sends to the Apple Watch: the radio stations and the favorites.
/// Compiled into both apps.
struct WatchPayload: Codable, Equatable {
    /// Addresses of the favorite stations, in the chosen order.
    var favorites: [String]
    var stations: [Station]

    /// Key of the encoded payload in the dictionaries exchanged by WatchConnectivity.
    static let key = "stations"
    /// Message by which the watch asks for the list.
    static let request = "request"
    /// WatchConnectivity refuses messages over 64 KB: some room is left.
    static let maxSize = 50_000
    /// The stations and the podcasts together.
    static let maxMessage = 62_000

    var dictionary: [String: Any]? { encoded().map { [Self.key: $0] } }

    init(favorites: [String], stations: [Station]) {
        self.favorites = favorites
        self.stations = stations
    }

    init?(dictionary: [String: Any]) {
        guard let packed = dictionary[Self.key] as? Data,
              let data = try? (packed as NSData).decompressed(using: .zlib) as Data,
              let payload = try? JSONDecoder().decode(WatchPayload.self, from: data) else { return nil }
        self = payload
    }

    /// Compressed list. A huge imported playlist is shortened just enough, the favorites last.
    func encoded() -> Data? {
        let starred = Set(favorites)
        let byPriority = stations.filter { starred.contains($0.url) } + stations.filter { !starred.contains($0.url) }
        guard let all = packed(byPriority) else { return nil }
        if all.count <= Self.maxSize { return all }
        // The largest number of stations that fits.
        var best: Data?
        var low = 0, high = byPriority.count - 1
        while low <= high {
            let middle = (low + high) / 2
            guard let data = packed(byPriority.prefix(middle)) else { return nil }
            if data.count <= Self.maxSize { best = data; low = middle + 1 } else { high = middle - 1 }
        }
        return best
    }

    private func packed(_ kept: some Sequence<Station>) -> Data? {
        // Back to the order of the playlist, which the watch shows.
        let urls = Set(kept.map(\.url))
        let payload = WatchPayload(favorites: favorites.filter(urls.contains),
                                   stations: stations.filter { urls.contains($0.url) }.map(Self.portable))
        guard let data = try? JSONEncoder().encode(payload) else { return nil }
        return try? (data as NSData).compressed(using: .zlib) as Data
    }

    /// A logo picked from the photo library is a file of the iPhone: the watch cannot read it.
    private static func portable(_ s: Station) -> Station {
        guard !s.image.hasPrefix("http") else { return s }
        var copy = s
        copy.image = ""
        return copy
    }
}

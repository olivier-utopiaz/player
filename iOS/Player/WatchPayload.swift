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

    /// Compressed list. A huge imported playlist is shortened, never the favorites unless they alone are too big.
    func encoded() -> Data? {
        let order = Dictionary(favorites.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        let starred = stations.filter { order[$0.url] != nil }.sorted { order[$0.url]! < order[$1.url]! }
        var kept = starred + stations.filter { order[$0.url] == nil }
        while true {
            // Back to the order of the playlist, which the watch shows.
            let urls = Set(kept.map(\.url))
            let payload = WatchPayload(favorites: favorites.filter(urls.contains),
                                       stations: stations.filter { urls.contains($0.url) }.map(Self.portable))
            guard let data = try? JSONEncoder().encode(payload),
                  let packed = try? (data as NSData).compressed(using: .zlib) as Data else { return nil }
            if packed.count <= Self.maxSize { return packed }
            kept = Array(kept.prefix(kept.count / 2))
        }
    }

    /// A logo picked from the photo library is a file of the iPhone: the watch cannot read it.
    private static func portable(_ s: Station) -> Station {
        guard !s.image.hasPrefix("http") else { return s }
        var copy = s
        copy.image = ""
        return copy
    }
}

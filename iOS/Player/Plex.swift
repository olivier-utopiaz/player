import Foundation
import Security
import UIKit

// Taken from the Mac version (Sources/Player/Albums/Plex.swift).

struct PlexAlbum: Identifiable, Hashable, Codable {
    var id: String          // ratingKey
    var title: String
    var artist: String
    var year: Int?
    var thumb: String?
    var genres: [String]? = nil
    var addedAt: Double? = nil
}

struct PlexTrack: Identifiable, Hashable {
    var id: String
    var title: String
    var artist: String
    var index: Int?
    var duration: Double?
    var partKey: String?
}

/// Your Plex music library.
/// Sign-in with a code (like a TV): no password in the app.
@MainActor
final class PlexLibrary: ObservableObject {
    static let shared = PlexLibrary()
    enum State: Equatable { case signedOut, waitingForCode(String), connecting, ready, failed(String) }

    @Published private(set) var state: State = .signedOut
    @Published private(set) var serverName = ""
    @Published private(set) var albums: [PlexAlbum] = []
    @Published private(set) var loading = false
    /// "My library": the albums you add, kept on your iPhone.
    @Published private(set) var saved: [PlexAlbum] = []
    /// Covers picked by hand (web or file), per album.
    @Published private(set) var customCovers: [String: String] =
        UserDefaults.standard.dictionary(forKey: "plex-custom-covers") as? [String: String] ?? [:]

    private var token: String? {
        get { Keychain.read("plex-token") }
        set { if let newValue { Keychain.write("plex-token", newValue) } else { Keychain.delete("plex-token") } }
    }
    private var server: String? {
        get { UserDefaults.standard.string(forKey: "plex-server") }
        set { UserDefaults.standard.set(newValue, forKey: "plex-server") }
    }
    private var serverToken: String? {
        get { Keychain.read("plex-server-token") }
        set { if let newValue { Keychain.write("plex-server-token", newValue) } }
    }
    private let clientID: String = {
        if let id = UserDefaults.standard.string(forKey: "plex-client-id") { return id }
        let id = UUID().uuidString
        UserDefaults.standard.set(id, forKey: "plex-client-id")
        return id
    }()

    /// Tracks of the "My library" albums, to listen to them offline without the server.
    @Published private(set) var cachedItems: [String: [MediaItem]] = [:]

    private init() {
        if let data = UserDefaults.standard.data(forKey: "plex-cached-items"),
           let list = try? JSONDecoder().decode([String: [MediaItem]].self, from: data) { cachedItems = list }
        if let data = UserDefaults.standard.data(forKey: "plex-saved"),
           let list = try? JSONDecoder().decode([PlexAlbum].self, from: data) { saved = list }
    }

    var isSignedIn: Bool { token != nil }

    // MARK: Connection

    func start() async {
        guard token != nil else { state = .signedOut; return }
        state = .connecting
        var ok = false
        if let s = server { ok = await reachable(s) }
        if !ok { await findServer() }
        if server != nil { state = .ready; await loadAlbums() }
    }

    func signIn() async {
        guard let pin = await plexTV("/api/v2/pins?strong=true", method: "POST"),
              let id = pin["id"] as? Int, let code = pin["code"] as? String else {
            state = .failed("Impossible de joindre plex.tv.".loc); return
        }
        var comps = URLComponents(string: "https://app.plex.tv/auth")!
        comps.fragment = "?clientID=\(clientID)&code=\(code)&context%5Bdevice%5D%5Bproduct%5D=Player"
        if let url = comps.url { _ = await UIApplication.shared.open(url) }
        state = .waitingForCode(code)
        for _ in 0..<90 {
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            if let p = await plexTV("/api/v2/pins/\(id)"), let t = p["authToken"] as? String, !t.isEmpty {
                token = t
                await start()
                return
            }
        }
        state = .failed("La connexion à Plex n'a pas été validée à temps.".loc)
    }

    func signOut() {
        token = nil; server = nil
        albums = []; state = .signedOut
    }

    private func findServer() async {
        guard let token, let list = await plexTVArray("/api/v2/resources?includeHttps=1&includeRelay=1", token: token) else {
            state = .failed("Impossible de lister tes serveurs Plex.".loc); return
        }
        let servers = list.filter { ($0["provides"] as? String ?? "").contains("server") }
        for s in servers {
            let conns = (s["connections"] as? [[String: Any]] ?? [])
                .sorted { (($0["local"] as? Bool) ?? false) && !(($1["local"] as? Bool) ?? false) }
            for c in conns {
                guard let uri = c["uri"] as? String else { continue }
                serverToken = s["accessToken"] as? String ?? token
                if await reachable(uri) {
                    server = uri
                    serverName = s["name"] as? String ?? "Plex"
                    UserDefaults.standard.set(serverName, forKey: "plex-server-name")
                    return
                }
            }
        }
        server = nil
        state = .failed("Aucun serveur Plex joignable. Vérifie que ton serveur Plex est allumé.".loc)
    }

    private func reachable(_ uri: String) async -> Bool {
        serverName = UserDefaults.standard.string(forKey: "plex-server-name") ?? serverName
        return await get(uri + "/identity", timeout: 4) != nil
    }

    // MARK: Music

    func loadAlbums() async {
        guard let server else { return }
        loading = true; defer { loading = false }
        guard let sections = await get(server + "/library/sections")?.container["Directory"] as? [[String: Any]] else { return }
        var result: [PlexAlbum] = []
        for sec in sections where (sec["type"] as? String) == "artist" {
            guard let key = sec["key"] as? String,
                  let items = await get(server + "/library/sections/\(key)/all?type=9")?.container["Metadata"] as? [[String: Any]] else { continue }
            result += items.compactMap { m in
                guard let id = m["ratingKey"] as? String, let title = m["title"] as? String else { return nil }
                return PlexAlbum(id: id, title: title, artist: m["parentTitle"] as? String ?? "",
                                 year: m["year"] as? Int, thumb: m["thumb"] as? String,
                                 genres: (m["Genre"] as? [[String: Any]])?.compactMap { $0["tag"] as? String },
                                 addedAt: m["addedAt"] as? Double)
            }
        }
        albums = result.sorted { ($0.artist, $0.title) < ($1.artist, $1.title) }
        if albums.isEmpty { state = .failed(String(localized: "Aucune bibliothèque musicale trouvée sur \(serverName).")) }
    }

    func tracks(of album: PlexAlbum) async -> [PlexTrack] {
        guard let server,
              let items = await get(server + "/library/metadata/\(album.id)/children")?.container["Metadata"] as? [[String: Any]] else { return [] }
        return items.compactMap { m in
            guard let id = m["ratingKey"] as? String, let title = m["title"] as? String else { return nil }
            let part = ((m["Media"] as? [[String: Any]])?.first?["Part"] as? [[String: Any]])?.first?["key"] as? String
            return PlexTrack(id: id, title: title, artist: m["originalTitle"] as? String ?? album.artist,
                             index: m["index"] as? Int, duration: (m["duration"] as? Double).map { $0 / 1000 }, partKey: part)
        }
    }

    /// The tracks of an album ready to play: from the server, or those kept on the device when it does not answer.
    func playableItems(of album: PlexAlbum) async -> [MediaItem] {
        let fresh = items(for: album, tracks: await tracks(of: album))
        guard !fresh.isEmpty else { return cachedItems[album.id] ?? [] }
        if isSaved(album) { remember(fresh, for: album) }
        return fresh
    }

    func items(for album: PlexAlbum, tracks: [PlexTrack]) -> [MediaItem] {
        tracks.compactMap { t in
            guard let s = streamURL(t) else { return nil }
            return MediaItem(id: "plex-\(t.id)", kind: .track, title: t.title, subtitle: "\(t.artist) · \(album.title)",
                             streamURL: s, artworkURL: artworkURL(album, size: 600), duration: t.duration)
        }
    }

    /// Keeps the track list of an album, to find it without a network.
    func remember(_ items: [MediaItem], for album: PlexAlbum) {
        guard !items.isEmpty else { return }
        cachedItems[album.id] = items
        if let data = try? JSONEncoder().encode(cachedItems) { UserDefaults.standard.set(data, forKey: "plex-cached-items") }
    }

    func streamURL(_ t: PlexTrack) -> String? {
        guard let server, let key = t.partKey, let tk = serverToken ?? token else { return nil }
        return server + key + "?X-Plex-Token=" + tk
    }

    func artworkURL(_ a: PlexAlbum, size: Int = 400) -> String? {
        if let custom = customCovers[a.id] { return custom }
        guard let server, let thumb = a.thumb, let tk = serverToken ?? token,
              let enc = thumb.addingPercentEncoding(withAllowedCharacters: .alphanumerics) else { return nil }
        return server + "/photo/:/transcode?width=\(size)&height=\(size)&minSize=1&url=\(enc)&X-Plex-Token=\(tk)"
    }

    func setCover(_ url: String?, for a: PlexAlbum) {
        customCovers[a.id] = url
        UserDefaults.standard.set(customCovers, forKey: "plex-custom-covers")
    }

    // MARK: My library

    func isSaved(_ a: PlexAlbum) -> Bool { saved.contains { $0.id == a.id } }

    func toggleSaved(_ a: PlexAlbum) {
        if isSaved(a) { saved.removeAll { $0.id == a.id } } else { saved.append(a) }
        if let data = try? JSONEncoder().encode(saved) { UserDefaults.standard.set(data, forKey: "plex-saved") }
    }

    // MARK: Network

    private var headers: [String: String] {
        ["Accept": "application/json", "X-Plex-Product": "Player", "X-Plex-Version": "1.0",
         "X-Plex-Client-Identifier": clientID, "X-Plex-Platform": "iOS", "X-Plex-Device-Name": "Player (iPhone)"]
    }

    private struct Reply { var container: [String: Any] }

    private func get(_ url: String, timeout: TimeInterval = 15) async -> Reply? {
        guard let u = URL(string: url) else { return nil }
        var req = URLRequest(url: u, timeoutInterval: timeout)
        headers.forEach { req.setValue($1, forHTTPHeaderField: $0) }
        if let tk = serverToken ?? token { req.setValue(tk, forHTTPHeaderField: "X-Plex-Token") }
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode ?? 500 < 400 else { return nil }
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        return Reply(container: json?["MediaContainer"] as? [String: Any] ?? [:])
    }

    private func plexTV(_ path: String, method: String = "GET") async -> [String: Any]? {
        guard let u = URL(string: "https://plex.tv" + path) else { return nil }
        var req = URLRequest(url: u, timeoutInterval: 15)
        req.httpMethod = method
        headers.forEach { req.setValue($1, forHTTPHeaderField: $0) }
        guard let (data, _) = try? await URLSession.shared.data(for: req) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    private func plexTVArray(_ path: String, token: String) async -> [[String: Any]]? {
        guard let u = URL(string: "https://plex.tv" + path) else { return nil }
        var req = URLRequest(url: u, timeoutInterval: 15)
        headers.forEach { req.setValue($1, forHTTPHeaderField: $0) }
        req.setValue(token, forHTTPHeaderField: "X-Plex-Token")
        guard let (data, _) = try? await URLSession.shared.data(for: req) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]]
    }
}

/// Small vault for the Plex token (iPhone keychain).
enum Keychain {
    private static let service = "net.utopiaz.player"

    static func read(_ key: String) -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: key, kSecReturnData as String: true]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }

    static func write(_ key: String, _ value: String) {
        delete(key)
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: key, kSecValueData as String: Data(value.utf8),
                                // Kept on this iPhone only: not copied into backups or to another device.
                                kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        SecItemAdd(q as CFDictionary, nil)
    }

    static func delete(_ key: String) {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: key]
        SecItemDelete(q as CFDictionary)
    }
}

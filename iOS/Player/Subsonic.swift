import CryptoKit
import Foundation

// Subsonic client: Bandcamp (your purchased collection, since July 2026),
// Navidrome, Gonic, Airsonic… The same file is used by the Mac and the iPhone.
//
// Bandcamp quirks, measured on the real server
// (https://github.com/cenobitedk/bandcamp-subsonic-spec):
// - token authentication only (t = md5(password + salt));
// - "ping" does not check the password: we test with getMusicFolders;
// - a wrong username gives an empty HTTP 500 error;
// - the .view suffix is required for getPlaylist;
// - IDs have a prefix (a: album, t: single track, pl: playlist);
// - the stream is an MP3 served through a redirect, and so is the cover.

struct SubsonicAlbum: Identifiable, Hashable, Codable {
    var id: String
    var title: String
    var artist: String
    var year: Int?
    var coverArt: String?
    var genre: String?
    var songCount: Int?
}

struct SubsonicTrack: Identifiable, Hashable {
    var id: String
    var title: String
    var artist: String
    var album: String
    var index: Int?
    var duration: Double?
    var coverArt: String?
}

struct SubsonicPlaylist: Identifiable, Hashable, Codable {
    var id: String
    var name: String
    var songCount: Int
    var coverArt: String?
}

@MainActor
final class SubsonicLibrary: ObservableObject {
    static let shared = SubsonicLibrary()
    static let bandcampServer = "https://bandcamp.com/api/subsonic"
    /// Bandcamp fan settings page, where the Subsonic credentials are created.
    static let bandcampSettings = URL(string: "https://bandcamp.com/settings?pane=fan")!

    enum State: Equatable { case signedOut, connecting, ready, failed(String) }

    @Published private(set) var state: State = .signedOut
    @Published private(set) var albums: [SubsonicAlbum] = []
    @Published private(set) var playlists: [SubsonicPlaylist] = []
    @Published private(set) var loading = false
    /// Albums added to "My library".
    @Published private(set) var saved: [SubsonicAlbum] = []
    /// Covers picked by hand, per album.
    @Published private(set) var customCovers: [String: String] =
        UserDefaults.standard.dictionary(forKey: "subsonic-custom-covers") as? [String: String] ?? [:]

    private(set) var server: String {
        get { UserDefaults.standard.string(forKey: "subsonic-server") ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: "subsonic-server") }
    }
    private(set) var username: String {
        get { UserDefaults.standard.string(forKey: "subsonic-user") ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: "subsonic-user") }
    }
    private var password: String? {
        get { Keychain.read("subsonic-password") }
        set { if let newValue { Keychain.write("subsonic-password", newValue) } else { Keychain.delete("subsonic-password") } }
    }
    /// One salt per launch: cover URLs stay the same and get cached.
    private var salt = SubsonicLibrary.newSalt()
    /// Some servers (LDAP) refuse the token: we then fall back to the hex-encoded password.
    private var plainAuth = UserDefaults.standard.bool(forKey: "subsonic-plain-auth")

    private init() {
        if let data = UserDefaults.standard.data(forKey: "subsonic-saved"),
           let list = try? JSONDecoder().decode([SubsonicAlbum].self, from: data) { saved = list }
    }

    var isConfigured: Bool { !server.isEmpty && !username.isEmpty && password != nil }
    var isBandcamp: Bool { URL(string: server)?.host?.hasSuffix("bandcamp.com") ?? false }
    /// Display name: "Bandcamp", or the server name (Navidrome…).
    var displayName: String {
        if isBandcamp { return "Bandcamp" }
        return URL(string: server)?.host ?? String(localized: "Serveur Subsonic")
    }

    // MARK: Connection

    /// Saves the credentials then connects. Returns an error message, or nil if all is well.
    @discardableResult
    func connect(server raw: String, username: String, password: String) async -> String? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if !s.isEmpty, !s.contains("://") { s = "https://" + s }
        while s.hasSuffix("/") { s.removeLast() }
        if s.hasSuffix("/rest") { s.removeLast(5) }
        guard URL(string: s)?.host != nil else { return String(localized: "Adresse du serveur invalide.") }
        self.server = s
        self.username = username.trimmingCharacters(in: .whitespaces)
        self.password = password
        plainAuth = false
        UserDefaults.standard.set(false, forKey: "subsonic-plain-auth")
        salt = Self.newSalt()
        await start()
        if case .failed(let msg) = state { return msg }
        return nil
    }

    func start() async {
        guard isConfigured else { state = .signedOut; return }
        state = .connecting
        // ping does not check the password on Bandcamp: getMusicFolders does.
        switch await call("getMusicFolders") {
        case .success:
            state = .ready
            async let a: Void = loadAlbums()
            async let p: Void = loadPlaylists()
            _ = await (a, p)
        case .failure(let e):
            state = .failed(e.message(server: displayName))
        }
    }

    func signOut() {
        password = nil
        username = ""
        albums = []; playlists = []
        state = .signedOut
    }

    // MARK: Albums and playlists

    func loadAlbums() async {
        loading = true; defer { loading = false }
        var result: [SubsonicAlbum] = [], seen = Set<String>()
        var offset = 0
        let page = 500
        while offset < 20_000 {
            guard case .success(let r) = await call("getAlbumList2", ["type": "alphabeticalByArtist", "size": "\(page)", "offset": "\(offset)"])
            else { break }
            let rows = Self.list((r["albumList2"] as? [String: Any])?["album"])
            for m in rows {
                guard let a = Self.album(m), seen.insert(a.id).inserted else { continue }
                result.append(a)
            }
            if rows.count < page { break }
            offset += page
        }
        albums = result
    }

    func loadPlaylists() async {
        guard case .success(let r) = await call("getPlaylists") else { return }
        playlists = Self.list((r["playlists"] as? [String: Any])?["playlist"]).compactMap { m in
            guard let id = Self.string(m["id"]) else { return nil }
            return SubsonicPlaylist(id: id, name: Self.string(m["name"]) ?? "Playlist",
                                    songCount: Self.int(m["songCount"]) ?? 0, coverArt: Self.string(m["coverArt"]))
        }
    }

    func tracks(of album: SubsonicAlbum) async -> [SubsonicTrack] {
        guard case .success(let r) = await call("getAlbum", ["id": album.id]) else { return [] }
        let a = r["album"] as? [String: Any] ?? [:]
        return Self.list(a["song"]).compactMap { Self.track($0, album: album) }
    }

    func tracks(of playlist: SubsonicPlaylist) async -> [SubsonicTrack] {
        guard case .success(let r) = await call("getPlaylist", ["id": playlist.id]) else { return [] }
        let p = r["playlist"] as? [String: Any] ?? [:]
        return Self.list(p["entry"]).compactMap { Self.track($0, album: nil) }
    }

    func items(_ tracks: [SubsonicTrack]) -> [MediaItem] {
        tracks.compactMap { t in
            guard let s = streamURL(t) else { return nil }
            let cover = t.coverArt.flatMap { coverURL($0, size: 600) }
            return MediaItem(id: "sub-\(t.id)", kind: .track, title: t.title,
                             subtitle: t.album.isEmpty ? t.artist : "\(t.artist) · \(t.album)",
                             streamURL: s, artworkURL: cover, duration: t.duration)
        }
    }

    func streamURL(_ t: SubsonicTrack) -> String? { url("stream", ["id": t.id], json: false)?.absoluteString }

    func coverURL(_ id: String, size: Int = 400) -> String? {
        url("getCoverArt", ["id": id, "size": "\(size)"], json: false)?.absoluteString
    }

    func artworkURL(_ a: SubsonicAlbum, size: Int = 400) -> String? {
        if let custom = customCovers[a.id] { return custom }
        return coverURL(a.coverArt ?? a.id, size: size)
    }

    func setCover(_ url: String?, for a: SubsonicAlbum) {
        customCovers[a.id] = url
        UserDefaults.standard.set(customCovers, forKey: "subsonic-custom-covers")
    }

    /// Bandcamp page of the album (search on Bandcamp: the API does not give the page address).
    /// There is no purchase API: we open the page, and the purchase happens on Bandcamp.
    static func bandcampPage(artist: String, album: String) -> URL? {
        var c = URLComponents(string: "https://bandcamp.com/search")!
        c.queryItems = [URLQueryItem(name: "q", value: "\(artist) \(album)"), URLQueryItem(name: "item_type", value: "a")]
        return c.url
    }

    // MARK: My library

    func isSaved(_ a: SubsonicAlbum) -> Bool { saved.contains { $0.id == a.id } }

    func toggleSaved(_ a: SubsonicAlbum) {
        if isSaved(a) { saved.removeAll { $0.id == a.id } } else { saved.append(a) }
        if let data = try? JSONEncoder().encode(saved) { UserDefaults.standard.set(data, forKey: "subsonic-saved") }
    }

    // MARK: Network

    enum CallError: Error {
        case badLogin, unreachable, server(Int, String), unsupported

        func message(server: String) -> String {
            switch self {
            case .badLogin: return String(localized: "\(server) refuse l'identifiant ou le mot de passe.")
            case .unreachable: return String(localized: "Impossible de joindre \(server). Vérifie l'adresse et ta connexion.")
            case .server(_, let m): return "\(server) : \(m)"
            case .unsupported: return String(localized: "\(server) ne connaît pas cette fonction.")
            }
        }
    }

    private func url(_ method: String, _ params: [String: String] = [:], json: Bool = true) -> URL? {
        guard let password, var c = URLComponents(string: server + "/rest/\(method).view") else { return nil }
        var q = [URLQueryItem(name: "u", value: username), URLQueryItem(name: "v", value: "1.16.1"),
                 URLQueryItem(name: "c", value: "Player")]
        if plainAuth, URL(string: server)?.scheme?.lowercased() == "https" {
            q.append(URLQueryItem(name: "p", value: "enc:" + Data(password.utf8).map { String(format: "%02x", $0) }.joined()))
        } else {
            let token = Insecure.MD5.hash(data: Data((password + salt).utf8)).map { String(format: "%02x", $0) }.joined()
            q += [URLQueryItem(name: "t", value: token), URLQueryItem(name: "s", value: salt)]
        }
        if json { q.append(URLQueryItem(name: "f", value: "json")) }
        q += params.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        c.queryItems = q
        return c.url
    }

    private func call(_ method: String, _ params: [String: String] = [:], retry: Bool = true) async -> Result<[String: Any], CallError> {
        guard let u = url(method, params) else { return .failure(.badLogin) }
        guard let (data, resp) = try? await URLSession.shared.data(for: URLRequest(url: u, timeoutInterval: 30)) else {
            return .failure(.unreachable)
        }
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        guard let body = json?["subsonic-response"] as? [String: Any] else {
            // Bandcamp: empty HTTP 500 = wrong credentials; {"error": true} = missing feature.
            if code == 401 || code == 403 || (code >= 500 && data.isEmpty) { return .failure(.badLogin) }
            if json?["error"] != nil { return .failure(.unsupported) }
            return .failure(.unreachable)
        }
        if (body["status"] as? String) == "ok" { return .success(body) }
        let err = body["error"] as? [String: Any]
        let errCode = Self.int(err?["code"]) ?? 0
        // 41: the server does not accept tokens. We retry with the encoded password, which is
        // reversible: only over HTTPS, so that someone on the network cannot fake this answer to read it.
        if errCode == 41, retry, !plainAuth, URL(string: server)?.scheme?.lowercased() == "https" {
            plainAuth = true
            UserDefaults.standard.set(true, forKey: "subsonic-plain-auth")
            return await call(method, params, retry: false)
        }
        if errCode == 40 { return .failure(.badLogin) }
        return .failure(.server(errCode, Self.string(err?["message"]) ?? String(localized: "erreur inconnue")))
    }

    // MARK: JSON parsing (servers do not all return the same types)

    private static func newSalt() -> String {
        (0..<8).map { _ in String("0123456789abcdef".randomElement()!) }.joined()
    }

    /// A Subsonic list can be an array, or a single object on some servers.
    static func list(_ any: Any?) -> [[String: Any]] {
        if let a = any as? [[String: Any]] { return a }
        if let d = any as? [String: Any] { return [d] }
        return []
    }

    static func string(_ any: Any?) -> String? {
        if let s = any as? String { return s }
        if let n = any as? NSNumber { return n.stringValue }
        return nil
    }

    static func double(_ any: Any?) -> Double? {
        if let n = any as? NSNumber { return n.doubleValue }
        if let s = any as? String { return Double(s) }
        return nil
    }

    static func int(_ any: Any?) -> Int? { double(any).map { Int($0) } }

    private static func album(_ m: [String: Any]) -> SubsonicAlbum? {
        guard let id = string(m["id"]) else { return nil }
        return SubsonicAlbum(id: id, title: string(m["name"]) ?? string(m["title"]) ?? string(m["album"]) ?? String(localized: "Sans titre"),
                             artist: string(m["artist"]) ?? "", year: int(m["year"]),
                             coverArt: string(m["coverArt"]), genre: string(m["genre"]), songCount: int(m["songCount"]))
    }

    private static func track(_ m: [String: Any], album: SubsonicAlbum?) -> SubsonicTrack? {
        guard let id = string(m["id"]), (m["isDir"] as? Bool) != true else { return nil }
        return SubsonicTrack(id: id, title: string(m["title"]) ?? String(localized: "Sans titre"),
                             artist: string(m["artist"]) ?? album?.artist ?? "",
                             album: string(m["album"]) ?? album?.title ?? "",
                             index: int(m["track"]), duration: double(m["duration"]),
                             coverArt: string(m["coverArt"]) ?? album?.coverArt)
    }
}

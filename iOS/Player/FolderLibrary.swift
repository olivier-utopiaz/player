import Foundation

/// Un dossier de musique choisi dans l'app Fichiers : iCloud Drive, Nextcloud, kDrive, Google Drive, OneDrive…
/// Player garde un signet pour y revenir à chaque lancement, sans redemander.
struct MusicFolder: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var bookmark: Data
    /// Dossier Nextcloud lu en direct : son adresse WebDAV, et le compte utilisé.
    var remote: String?
    var account: String?

    var isRemote: Bool { remote != nil }
}

struct FolderTrack: Codable, Hashable {
    /// Chemin relatif au dossier choisi, par exemple « Artiste/Album/01 Titre.mp3 ».
    var path: String
    var title: String
}

/// Un élément d'un dossier : sous-dossier, morceau ou image.
struct FolderEntry: Codable, Hashable {
    var name: String
    var isDir: Bool
    var ext: String { (name as NSString).pathExtension.lowercased() }
    var isAudio: Bool { FolderLibrary.audioExtensions.contains(ext) }
    var isImage: Bool { FolderLibrary.imageExtensions.contains(ext) }
}

/// Un endroit dans un dossier de musique, pour la navigation.
struct FolderPath: Hashable {
    var rootID: String
    var rel: String
    var title: String
}

struct SavedListings: Codable {
    var listings: [String: [FolderEntry]]
    var covers: [String: String]
}

/// Un album = un dossier qui contient des morceaux. Rangement attendu : Style › Artiste › Album
/// (ou simplement Artiste › Album).
struct FolderAlbum: Codable, Hashable, Identifiable {
    var rootID: String
    var path: String
    var title: String
    var artist: String
    /// Style de musique : le dossier au-dessus de l'artiste (Hip-Hop, Jazz, Reggae…).
    var genre: String?
    var tracks: [FolderTrack]
    /// Image trouvée dans le dossier de l'album (cover.jpg, folder.jpg…), en chemin relatif.
    var cover: String?
    /// Pochette trouvée en ligne quand le dossier n'en a pas.
    var onlineCover: String?

    var id: String { rootID + "/" + path }
}

@MainActor
final class FolderLibrary: ObservableObject {
    static let shared = FolderLibrary()

    @Published private(set) var folders: [MusicFolder] = []
    @Published private(set) var albums: [FolderAlbum] = []
    @Published private(set) var scanning = false
    @Published var message: String?

    private var roots: [String: URL] = [:]

    nonisolated static let audioExtensions: Set<String> = ["mp3", "m4a", "aac", "flac", "wav", "aiff", "aif", "alac", "caf", "m4b"]
    nonisolated static let imageExtensions: Set<String> = ["jpg", "jpeg", "png", "webp", "heic"]

    private static var cacheFile: URL {
        Downloads.folder.deletingLastPathComponent().appendingPathComponent("mes-dossiers.json")
    }

    private init() {
        if let data = UserDefaults.standard.data(forKey: "music-folders"),
           let list = try? JSONDecoder().decode([MusicFolder].self, from: data) { folders = list }
        if let data = try? Data(contentsOf: Self.cacheFile),
           let list = try? JSONDecoder().decode([FolderAlbum].self, from: data) { albums = list }
        loadListings()
        resolveRoots()
    }

    /// Rouvre l'accès aux dossiers choisis (signets de sécurité d'iOS).
    private func resolveRoots() {
        var changed = false
        for (i, f) in folders.enumerated() {
            if let r = f.remote { roots[f.id] = URL(string: r); continue }
            var stale = false
            guard let url = try? URL(resolvingBookmarkData: f.bookmark, options: [], relativeTo: nil, bookmarkDataIsStale: &stale) else { continue }
            _ = url.startAccessingSecurityScopedResource()
            roots[f.id] = url
            if stale, let fresh = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) {
                folders[i].bookmark = fresh
                changed = true
            }
        }
        if changed { saveFolders() }
    }

    var isEmpty: Bool { folders.isEmpty }

    // MARK: Ajouter, retirer

    func add(_ url: URL) async {
        guard url.startAccessingSecurityScopedResource() else {
            message = "Player n'a pas pu ouvrir ce dossier.".loc
            return
        }
        guard let bookmark = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) else {
            message = "Player n'a pas pu mémoriser ce dossier.".loc
            return
        }
        if folders.contains(where: { roots[$0.id]?.standardizedFileURL == url.standardizedFileURL }) { return }
        let f = MusicFolder(id: UUID().uuidString, name: url.lastPathComponent, bookmark: bookmark)
        folders.append(f)
        roots[f.id] = url
        saveFolders()
        // Le dossier s'ouvre tout de suite ; l'indexation pour la recherche se fait en arrière-plan.
        await list(f.id, "")
        Task { await scan() }
    }

    /// Ajoute un dossier de Nextcloud, lu en direct.
    func addRemote(account: NextcloudAccount, rel: String) async {
        guard let base = account.davRoot else { return }
        let url = rel.isEmpty ? base : base.appendingPathComponent(rel)
        if folders.contains(where: { $0.remote == url.absoluteString }) { return }
        let name = rel.isEmpty ? "Nextcloud" : (rel as NSString).lastPathComponent
        let f = MusicFolder(id: UUID().uuidString, name: name, bookmark: Data(), remote: url.absoluteString, account: account.id)
        folders.append(f)
        roots[f.id] = url
        saveFolders()
        await list(f.id, "")
        Task { await scan() }
    }

    func isRemote(_ rootID: String) -> Bool { folders.first { $0.id == rootID }?.isRemote ?? false }

    func remove(_ f: MusicFolder) {
        if let acc = f.account, !folders.contains(where: { $0.id != f.id && $0.account == acc }),
           let a = Nextcloud.accounts.first(where: { $0.id == acc }) { Nextcloud.forget(a) }
        roots[f.id]?.stopAccessingSecurityScopedResource()
        roots[f.id] = nil
        folders.removeAll { $0.id == f.id }
        albums.removeAll { $0.rootID == f.id }
        listings = listings.filter { !$0.key.hasPrefix(f.id + "/") }
        saveFolders()
        saveCache()
        saveListings()
    }

    // MARK: Navigation dossier par dossier (instantanée)

    /// Contenu des dossiers déjà ouverts, gardé en mémoire et sur le disque : rouvrir un dossier est immédiat.
    @Published private(set) var listings: [String: [FolderEntry]] = [:]
    /// Pochettes trouvées pour un dossier d'album (fichier du dossier ou annuaire en ligne).
    @Published private(set) var folderCovers: [String: String] = [:]
    private var coverLookups: Set<String> = []

    private static var listingsFile: URL {
        Downloads.folder.deletingLastPathComponent().appendingPathComponent("mes-dossiers-listes.json")
    }

    private func loadListings() {
        if let data = try? Data(contentsOf: Self.listingsFile),
           let saved = try? JSONDecoder().decode(SavedListings.self, from: data) {
            listings = saved.listings
            folderCovers = saved.covers
        }
    }

    private var saveListingsTask: Task<Void, Never>?
    private func saveListings() {
        saveListingsTask?.cancel()
        saveListingsTask = Task {
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard !Task.isCancelled else { return }
            let saved = SavedListings(listings: self.listings, covers: self.folderCovers)
            let file = Self.listingsFile
            await Task.detached { if let data = try? JSONEncoder().encode(saved) { try? data.write(to: file) } }.value
        }
    }

    func rootURL(_ rootID: String) -> URL? { roots[rootID] }

    private func url(_ rootID: String, _ rel: String) -> URL? {
        guard let root = roots[rootID] else { return nil }
        return rel.isEmpty ? root : root.appendingPathComponent(rel)
    }

    func cached(_ rootID: String, _ rel: String) -> [FolderEntry]? { listings[rootID + "/" + rel] }

    /// Liste un seul dossier (sans descendre dans les sous-dossiers).
    @discardableResult
    func list(_ rootID: String, _ rel: String, refresh: Bool = false) async -> [FolderEntry] {
        let key = rootID + "/" + rel
        if !refresh, let c = listings[key] { return c }
        guard let dir = url(rootID, rel) else { return [] }
        let entries: [FolderEntry]
        if isRemote(rootID) {
            // Nextcloud injoignable : on garde ce qu'on connaissait déjà.
            guard let fresh = await Nextcloud.list(dir) else {
                if listings[key] == nil { message = "Ton Nextcloud ne répond pas. Vérifie ta connexion.".loc }
                return listings[key] ?? []
            }
            entries = fresh
        } else {
            entries = await Task.detached { Self.listDirectory(dir) }.value
        }
        listings[key] = entries
        saveListings()
        return entries
    }

    nonisolated static func listDirectory(_ dir: URL) -> [FolderEntry] {
        guard let items = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isDirectoryKey], options: []) else { return [] }
        var out: [FolderEntry] = []
        for item in items {
            var name = item.lastPathComponent
            // iCloud Drive : un fichier pas encore téléchargé s'appelle « .Titre.mp3.icloud ».
            if name.hasPrefix("."), name.hasSuffix(".icloud") { name = String(name.dropFirst().dropLast(7)) }
            else if name.hasPrefix(".") { continue }
            let isDir = (try? item.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            let ext = (name as NSString).pathExtension.lowercased()
            if isDir || audioExtensions.contains(ext) || imageExtensions.contains(ext) {
                out.append(FolderEntry(name: name, isDir: isDir))
            }
        }
        return out.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Fabrique l'album correspondant à un dossier qui contient des morceaux.
    func album(_ rootID: String, _ rel: String, entries: [FolderEntry]) -> FolderAlbum {
        var a = Self.newAlbum(rootID: rootID, relative: rel, rootName: roots[rootID]?.lastPathComponent ?? "")
        let prefix = rel.isEmpty ? "" : rel + "/"
        a.tracks = entries.filter { !$0.isDir && $0.isAudio }.map { FolderTrack(path: prefix + $0.name, title: Self.trackTitle($0.name)) }
        let pics = entries.filter { !$0.isDir && $0.isImage }.map(\.name)
        if !pics.isEmpty {
            let preferred = pics.first { n in ["cover", "folder", "front", "album"].contains { n.lowercased().contains($0) } }
            a.cover = prefix + (preferred ?? pics[0])
        }
        a.onlineCover = folderCovers[rootID + "/" + rel].flatMap { $0.hasPrefix("http") ? $0 : nil }
        return a
    }

    /// Pochette d'un dossier affiché en vignette : on ouvre ce seul dossier, au moment où la vignette apparaît.
    func cover(_ rootID: String, _ rel: String) -> String? {
        let key = rootID + "/" + rel
        if let c = folderCovers[key] { return c.isEmpty ? nil : c }
        guard !coverLookups.contains(key) else { return nil }
        coverLookups.insert(key)
        Task {
            let entries = await list(rootID, rel)
            var found = ""
            if let pic = entries.first(where: { !$0.isDir && $0.isImage }), let u = url(rootID, rel) {
                found = u.appendingPathComponent(pic.name).absoluteString
            } else if entries.contains(where: { !$0.isDir && $0.isAudio }) {
                let a = Self.newAlbum(rootID: rootID, relative: rel, rootName: "")
                found = await AlbumCoverFinder.cover(artist: a.artist, album: a.title) ?? ""
            }
            folderCovers[key] = found
            saveListings()
        }
        return nil
    }

    // MARK: Indexation (pour la recherche et « Tous les albums »)

    @Published private(set) var scanStatus: String?

    /// Parcourt tous les dossiers en arrière-plan, style par style : les albums apparaissent au fur et à mesure.
    /// Les morceaux ne sont pas téléchargés pour ça.
    func scan() async {
        guard !scanning else { return }
        scanning = true
        defer { scanning = false; scanStatus = nil }
        for f in folders {
            guard let root = roots[f.id] else { continue }
            let id = f.id
            let top = await list(id, "", refresh: true)
            // Morceaux posés directement dans le dossier choisi.
            if top.contains(where: { !$0.isDir && $0.isAudio }) {
                replace(rootID: id, prefix: "", with: [album(id, "", entries: top)], onlyRoot: true)
            }
            for entry in top where entry.isDir {
                scanStatus = String(localized: "Indexation : \(entry.name)…")
                let dir = root.appendingPathComponent(entry.name)
                let found = f.isRemote
                    ? await Self.scanRemoteTree(rootID: id, dir: dir, relative: entry.name)
                    : await Task.detached { Self.scanTree(rootID: id, dir: dir, relative: entry.name) }.value
                replace(rootID: id, prefix: entry.name, with: found, onlyRoot: false)
            }
            // Dossiers disparus.
            let names = Set(top.filter(\.isDir).map(\.name))
            albums.removeAll { a in
                guard a.rootID == id, let first = a.path.split(separator: "/").first else { return false }
                return !names.contains(String(first))
            }
        }
        saveCache()
        if !folders.isEmpty, albums.isEmpty {
            message = "Aucun album trouvé. Vérifie que le dossier contient des morceaux, rangés par style, artiste puis album.".loc
        }
        await findOnlineCovers()
    }

    /// Remplace les albums d'une branche par ceux qui viennent d'être trouvés, et met l'écran à jour tout de suite.
    private func replace(rootID: String, prefix: String, with found: [FolderAlbum], onlyRoot: Bool) {
        let previous = Dictionary(albums.map { ($0.id, $0.onlineCover) }, uniquingKeysWith: { a, _ in a })
        albums.removeAll { a in
            guard a.rootID == rootID else { return false }
            return onlyRoot ? a.path.isEmpty : (a.path == prefix || a.path.hasPrefix(prefix + "/"))
        }
        albums += found.map { a in var a = a; if a.onlineCover == nil { a.onlineCover = previous[a.id] ?? nil }; return a }
        albums.sort { ($0.artist.lowercased(), $0.title.lowercased()) < ($1.artist.lowercased(), $1.title.lowercased()) }
        saveCache()
    }

    nonisolated private static func scanTree(rootID: String, dir: URL, relative: String) -> [FolderAlbum] {
        var albums: [FolderAlbum] = []
        func walk(_ url: URL, rel: String, depth: Int) {
            guard depth < 6 else { return }
            let entries = listDirectory(url)
            if entries.contains(where: { !$0.isDir && $0.isAudio }) {
                var a = newAlbum(rootID: rootID, relative: rel, rootName: "")
                a.tracks = entries.filter { !$0.isDir && $0.isAudio }.map { FolderTrack(path: rel + "/" + $0.name, title: trackTitle($0.name)) }
                let pics = entries.filter { !$0.isDir && $0.isImage }.map(\.name)
                if !pics.isEmpty {
                    let preferred = pics.first { n in ["cover", "folder", "front", "album"].contains { n.lowercased().contains($0) } }
                    a.cover = rel + "/" + (preferred ?? pics[0])
                }
                albums.append(a)
            }
            for e in entries where e.isDir {
                walk(url.appendingPathComponent(e.name), rel: rel + "/" + e.name, depth: depth + 1)
            }
        }
        walk(dir, rel: relative, depth: 1)
        return albums
    }

    /// Même parcours, sur Nextcloud : une requête par dossier, sans rien télécharger.
    nonisolated private static func scanRemoteTree(rootID: String, dir: URL, relative: String) async -> [FolderAlbum] {
        var albums: [FolderAlbum] = []
        var stack: [(URL, String, Int)] = [(dir, relative, 1)]
        while let next = stack.popLast() {
            let (url, rel, depth) = next
            guard depth < 6, let entries = await Nextcloud.list(url) else { continue }
            if entries.contains(where: { !$0.isDir && $0.isAudio }) {
                var a = newAlbum(rootID: rootID, relative: rel, rootName: "")
                a.tracks = entries.filter { !$0.isDir && $0.isAudio }.map { FolderTrack(path: rel + "/" + $0.name, title: trackTitle($0.name)) }
                let pics = entries.filter { !$0.isDir && $0.isImage }.map(\.name)
                if !pics.isEmpty {
                    let preferred = pics.first { n in ["cover", "folder", "front", "album"].contains { n.lowercased().contains($0) } }
                    a.cover = rel + "/" + (preferred ?? pics[0])
                }
                albums.append(a)
            }
            for e in entries.reversed() where e.isDir {
                stack.append((url.appendingPathComponent(e.name), rel + "/" + e.name, depth + 1))
            }
        }
        return albums
    }

    /// Style › Artiste › Album › (CD 1) : on lit le classement à partir du dossier de l'album.
    nonisolated static func newAlbum(rootID: String, relative: String, rootName: String) -> FolderAlbum {
        var parts = relative.split(separator: "/").map(String.init)
        var title = parts.popLast() ?? rootName
        // Album en plusieurs disques : « Album/CD 1 » devient « Album (CD 1) ».
        if title.range(of: #"^(cd|disc|disque|disk)\s*\d+$"#, options: [.regularExpression, .caseInsensitive]) != nil,
           let album = parts.popLast() {
            title = "\(album) (\(title))"
        }
        let artist = parts.popLast() ?? ""
        let genre = parts.popLast()
        return FolderAlbum(rootID: rootID, path: relative, title: title, artist: artist, genre: genre, tracks: [])
    }

    /// Les styles présents, dans l'ordre alphabétique.
    var genres: [String] {
        Array(Set(albums.compactMap(\.genre))).sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    /// « 01 - Titre.mp3 » devient « Titre ».
    nonisolated static func trackTitle(_ file: String) -> String {
        let base = (file as NSString).deletingPathExtension
        let cleaned = base.replacingOccurrences(of: #"^\d{1,3}([\s._-]+|$)"#, with: "", options: .regularExpression)
        return cleaned.trimmingCharacters(in: .whitespaces).isEmpty ? base : cleaned
    }

    /// Pochettes manquantes : on les cherche dans l'annuaire d'Apple Music.
    private func findOnlineCovers() async {
        let missing = albums.filter { $0.cover == nil && $0.onlineCover == nil }.prefix(60)
        for a in missing {
            guard let src = await AlbumCoverFinder.cover(artist: a.artist, album: a.title),
                  let i = albums.firstIndex(where: { $0.id == a.id }) else { continue }
            albums[i].onlineCover = src
        }
        if !missing.isEmpty { saveCache() }
    }

    // MARK: Lecture

    /// Pochettes choisies à la main, par album.
    @Published private(set) var coverOverrides: [String: String] =
        UserDefaults.standard.dictionary(forKey: "cover-overrides") as? [String: String] ?? [:]

    func artworkURL(_ a: FolderAlbum) -> String? {
        if let o = coverOverrides[a.id] { return o }
        if let c = a.cover, let root = roots[a.rootID] { return root.appendingPathComponent(c).absoluteString }
        return a.onlineCover
    }

    func items(for a: FolderAlbum) -> [MediaItem] {
        guard let root = roots[a.rootID] else { return [] }
        let art = artworkURL(a)
        let subtitle = a.artist.isEmpty ? a.title : "\(a.artist) · \(a.title)"
        return a.tracks.map { t in
            MediaItem(id: "dossier-" + Naming.hash(a.rootID + "/" + t.path) + "-" + String(t.path.count),
                      kind: .track, title: t.title, subtitle: subtitle,
                      streamURL: root.appendingPathComponent(t.path).absoluteString, artworkURL: art)
        }
    }

    /// Récupère un fichier depuis le nuage (iCloud, Nextcloud, Drive…) avant de le lire ou de le copier.
    /// Pour iCloud Drive, on demande explicitement le téléchargement et on attend qu'il soit terminé.
    nonisolated static func materialize(_ url: URL, timeout: TimeInterval = 300) -> URL? {
        let keys: Set<URLResourceKey> = [.isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey]
        if let v = try? url.resourceValues(forKeys: keys), v.isUbiquitousItem == true,
           v.ubiquitousItemDownloadingStatus != .current {
            try? FileManager.default.startDownloadingUbiquitousItem(at: url)
            let deadline = Date().addingTimeInterval(timeout)
            while Date() < deadline {
                Thread.sleep(forTimeInterval: 0.4)
                var fresh = url
                fresh.removeAllCachedResourceValues()
                if (try? fresh.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey]))?.ubiquitousItemDownloadingStatus == .current { break }
            }
        }
        // Les autres services (Nextcloud, kDrive, Drive, OneDrive) se téléchargent pendant cette lecture coordonnée.
        var result: URL?
        var error: NSError?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &error) { ready in
            if FileManager.default.isReadableFile(atPath: ready.path) { result = ready }
        }
        return result
    }

    nonisolated static func read(_ url: URL) -> Data? {
        guard let ready = materialize(url, timeout: 60) else { return nil }
        return try? Data(contentsOf: ready)
    }

    /// Pochette choisie dans « Changer la pochette » : gardée pour Player, et si demandé enregistrée en cover.jpg dans le dossier.
    func setCover(_ src: String, for a: FolderAlbum, saveToFolder: Bool) async -> Bool {
        var shown = src
        if saveToFolder, let dir = url(a.rootID, a.path) {
            guard let data = await Net.download(src), !data.isEmpty else { return false }
            let dest = dir.appendingPathComponent("cover.jpg")
            let ok: Bool
            if isRemote(a.rootID) {
                ok = await Nextcloud.upload(data, to: dest)
            } else {
                ok = await Task.detached { () -> Bool in
                    var written = false
                    var err: NSError?
                    NSFileCoordinator().coordinate(writingItemAt: dest, options: .forReplacing, error: &err) { u in
                        written = (try? data.write(to: u, options: .atomic)) != nil
                    }
                    return written
                }.value
            }
            guard ok else { return false }
            shown = dest.absoluteString
            await Artwork.shared.forget(shown)
            let key = a.rootID + "/" + a.path
            if var entries = listings[key], !entries.contains(where: { $0.name == "cover.jpg" }) {
                entries.append(FolderEntry(name: "cover.jpg", isDir: false))
                listings[key] = entries
            }
            if let i = albums.firstIndex(where: { $0.id == a.id }) { albums[i].cover = a.path.isEmpty ? "cover.jpg" : a.path + "/cover.jpg" }
            saveCache()
        }
        coverOverrides[a.id] = shown
        folderCovers[a.rootID + "/" + a.path] = shown
        UserDefaults.standard.set(coverOverrides, forKey: "cover-overrides")
        saveListings()
        return true
    }

    // MARK: Enregistrement

    private func saveFolders() {
        if let data = try? JSONEncoder().encode(folders) { UserDefaults.standard.set(data, forKey: "music-folders") }
    }

    private func saveCache() {
        if let data = try? JSONEncoder().encode(albums) { try? data.write(to: Self.cacheFile) }
    }
}

/// Pochette d'un album : Apple Music, puis Deezer, puis MusicBrainz (Cover Art Archive).
enum AlbumCoverFinder {
    static func cover(artist: String, album: String) async -> String? {
        await CoverSearch.best(artist: artist, album: album)
    }
}

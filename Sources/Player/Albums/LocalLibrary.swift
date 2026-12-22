import AppKit
import AVFoundation

/// A track found in a music folder (a NAS, a Raspberry Pi, a disk…).
struct LocalTrack: Codable, Hashable, Identifiable {
    var id: String { path }
    var path: String
    var title: String
    var artist: String
    var album: String
    var albumArtist: String
    var year: Int?
    var track: Int?
    var disc: Int?
    var duration: Double?
    var cover: String?
    var modified: Double
    var genre: String? = nil
    /// Scan version: tracks read by an older version are read again.
    var v: Int? = nil
}

struct LocalAlbum: Identifiable, Hashable {
    var id: String
    var title: String
    var artist: String
    var year: Int?
    var tracks: [LocalTrack]
    var cover: String?
    var genre: String?
    /// Date of the most recent file: used for the "recently added" sort.
    var added: Double = 0
}

enum OfflineState: Equatable { case none, copying(Double), partial, ready }

/// Albums from the music folders, scanned once then kept in cache.
@MainActor
final class LocalLibrary: ObservableObject {
    @Published private(set) var folders: [String]
    @Published private(set) var albums: [LocalAlbum] = []
    @Published private(set) var scanning = false
    @Published private(set) var status = ""
    @Published private(set) var saved: Set<String>
    @Published var serverAddress: String { didSet { UserDefaults.standard.set(serverAddress, forKey: "music-server") } }
    /// At least one music folder is reachable.
    @Published private(set) var serverOnline = false

    // Offline copies of the "My library" albums, on the external SSD.
    @Published var offlineEnabled: Bool {
        didSet {
            UserDefaults.standard.set(offlineEnabled, forKey: "offline-enabled")
            if offlineEnabled { Task { await syncOffline() } }
        }
    }
    @Published var offlineFolder: String { didSet { UserDefaults.standard.set(offlineFolder, forKey: "offline-folder") } }
    @Published private(set) var offline: [String: String] = [:]
    @Published private(set) var copying: [String: Double] = [:]
    @Published private(set) var offlineMessage = ""
    /// Covers found online for albums that have none ("": nothing found).
    @Published private(set) var onlineCovers: [String: String] = [:]
    /// Covers picked by hand (web or file), taking priority over everything else.
    @Published private(set) var customCovers: [String: String] =
        UserDefaults.standard.dictionary(forKey: "local-custom-covers") as? [String: String] ?? [:]
    private var fetchingCovers = false
    private static var onlineCoversFile: URL { LibraryPaths.support.appendingPathComponent("pochettes-en-ligne.json") }

    private var index: [String: LocalTrack] = [:]
    private var observers: [NSObjectProtocol] = []
    static let defaultOfflineFolder = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Music/Player Hors ligne").path
    private static var offlineFile: URL { LibraryPaths.support.appendingPathComponent("hors-ligne.json") }

    private static var indexFile: URL { LibraryPaths.support.appendingPathComponent("bibliotheque.json") }

    init() {
        let d = UserDefaults.standard
        folders = d.stringArray(forKey: "music-folders") ?? []
        saved = Set(d.stringArray(forKey: "local-saved") ?? [])
        serverAddress = d.string(forKey: "music-server") ?? ""
        offlineEnabled = d.object(forKey: "offline-enabled") as? Bool ?? false
        offlineFolder = d.string(forKey: "offline-folder") ?? Self.defaultOfflineFolder
        if let data = try? Data(contentsOf: Self.offlineFile),
           let map = try? JSONDecoder().decode([String: String].self, from: data) { offline = map }
        if let data = try? Data(contentsOf: Self.onlineCoversFile),
           let map = try? JSONDecoder().decode([String: String].self, from: data) { onlineCovers = map }
        if let data = try? Data(contentsOf: Self.indexFile),
           let list = try? JSONDecoder().decode([LocalTrack].self, from: data) {
            index = Dictionary(list.map { ($0.path, $0) }, uniquingKeysWith: { a, _ in a })
        }
        rebuild()
        // Opens the picked folders again (needed in the App Store sandbox, see FolderAccess).
        FolderAccess.restore()
        refreshAvailability()
        if serverAddress.isEmpty { for f in folders { learnServer(from: URL(fileURLWithPath: f)) } }
        // A disk was mounted or unmounted (network share, SSD): we refresh on our own.
        let nc = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification] {
            observers.append(nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in await self?.volumesChanged() }
            })
        }
        Task { await fetchMissingCovers() }
    }

    private func refreshAvailability() {
        serverOnline = folders.contains { isAvailable($0) }
    }

    private func volumesChanged() async {
        let wasOnline = serverOnline
        FolderAccess.restore()
        refreshAvailability()
        await Artwork.shared.retryFailures()
        if serverOnline && !wasOnline {
            await scan()
            await syncOffline()
        }
    }

    func isAvailable(_ folder: String) -> Bool { FileManager.default.fileExists(atPath: folder) }

    // MARK: Folders

    func addFolder(startingAt start: String? = nil) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = "Ajouter".loc
        panel.message = "Choisis ton dossier de musique : sur ce Mac, un disque, ou le partage de ton serveur une fois connecté dans le Finder.".loc
        if let start { panel.directoryURL = URL(fileURLWithPath: start); panel.message = "Choisis ton dossier de musique sur Nextcloud.".loc }
        else if let first = folders.first { panel.directoryURL = URL(fileURLWithPath: first) }
        else { panel.directoryURL = URL(fileURLWithPath: "/Volumes") }
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            // Also for a folder already listed: picking it again gives back its access (App Sandbox).
            FolderAccess.remember(url)
            guard !folders.contains(url.path) else { continue }
            folders.append(url.path)
            learnServer(from: url)
        }
        UserDefaults.standard.set(folders, forKey: "music-folders")
        refreshAvailability()
        Task { await scan() }
    }

    /// Whether the App Sandbox keeps this folder out of reach until the user picks it again.
    /// This happens to folders carried over from the GitHub version: macOS moves its settings
    /// into the App Store version, but not the permission to read the folders they list.
    func needsAccess(_ folder: String) -> Bool {
        #if APP_STORE
        return !FolderAccess.isRemembered(folder)
        #else
        return false
        #endif
    }

    /// Folders of the library waiting for the user's permission (App Store version).
    var foldersNeedingAccess: [String] { folders.filter(needsAccess) }

    /// Whether the offline copies folder is waiting for the user's permission (App Store version).
    var offlineNeedsAccess: Bool { offlineFolder != Self.defaultOfflineFolder && needsAccess(offlineFolder) }

    /// Asks the user to pick a folder again, to give Player back the permission to read it.
    func grantAccess(to folder: String) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.directoryURL = URL(fileURLWithPath: folder)
        panel.prompt = "Autoriser".loc
        panel.message = String(localized: "Pour lire « \(URL(fileURLWithPath: folder).lastPathComponent) », Player a besoin de ton accord : sélectionne ce dossier, puis clique sur Autoriser.")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        // If another folder was picked, nothing is granted for this one: it keeps asking.
        FolderAccess.remember(url)
        objectWillChange.send()
        refreshAvailability()
        Task {
            await scan()
            await syncOffline()
        }
    }

    func removeFolder(_ folder: String) {
        folders.removeAll { $0 == folder }
        if folder != offlineFolder && !offline.values.contains(where: { $0.hasPrefix(folder + "/") }) {
            FolderAccess.forget(folder)
        }
        UserDefaults.standard.set(folders, forKey: "music-folders")
        index = Self.without([folder], keeping: folders, in: index)
        refreshAvailability()
        rebuild()
        saveIndex()
    }

    /// The tracks (by path) without those of the removed folders, unless a folder still listed holds them.
    nonisolated static func without<T>(_ removed: [String], keeping kept: [String], in tracks: [String: T]) -> [String: T] {
        // With the separator, so that removing "Music" leaves "Music 2" alone.
        func holds(_ folder: String, _ path: String) -> Bool { path.hasPrefix(folder.hasSuffix("/") ? folder : folder + "/") }
        return tracks.filter { path, _ in
            !removed.contains { holds($0, path) } || kept.contains { holds($0, path) }
        }
    }

    /// Remembers the network share address of a folder (smb://…), so it can be remounted later.
    private func learnServer(from folder: URL) {
        guard serverAddress.isEmpty,
              let v = try? folder.resourceValues(forKeys: [.volumeURLForRemountingKey]),
              let remote = v.volumeURLForRemounting else { return }
        serverAddress = remote.absoluteString
    }

    /// Mounts the network share in the Finder.
    func connectServer() {
        let address = serverAddress.trimmingCharacters(in: .whitespaces)
        guard !address.isEmpty, let url = URL(string: address) else {
            // No address yet: we open the network in the Finder.
            NSWorkspace.shared.open(URL(fileURLWithPath: "/Volumes"))
            return
        }
        NSWorkspace.shared.open(url)
    }

    // MARK: Scan

    func scan() async {
        guard !scanning else { return }
        refreshAvailability()
        let roots = folders.filter { isAvailable($0) }
        guard !roots.isEmpty else {
            status = folders.isEmpty ? "" : "Le serveur de musique n'est pas connecté.".loc
            return
        }
        scanning = true
        status = "Recherche des morceaux…".loc
        let files = await Task.detached { LocalScanner.audioFiles(in: roots) }.value

        var fresh: [String: LocalTrack] = [:]
        var todo: [(String, Double)] = []
        for (path, modified) in files {
            if let known = index[path], known.modified == modified, known.v == LocalScanner.version { fresh[path] = known } else { todo.append((path, modified)) }
        }
        // Tracks from disconnected folders stay in the library.
        for (path, t) in index where fresh[path] == nil && !roots.contains(where: { path.hasPrefix($0) }) {
            fresh[path] = t
        }

        var done = 0
        var start = 0
        while start < todo.count {
            let slice = Array(todo[start..<min(start + 12, todo.count)])
            start += slice.count
            let tracks = await withTaskGroup(of: LocalTrack?.self) { group -> [LocalTrack] in
                for (path, modified) in slice {
                    group.addTask { await LocalScanner.read(path: path, modified: modified) }
                }
                var out: [LocalTrack] = []
                for await t in group { if let t { out.append(t) } }
                return out
            }
            for t in tracks { fresh[t.path] = t }
            done += slice.count
            status = String(localized: "Lecture des morceaux : \(done) sur \(todo.count)")
            if done % 120 == 0 { index = stillListed(fresh, scanned: roots); rebuild() }
        }
        index = stillListed(fresh, scanned: roots)
        rebuild()
        saveIndex()
        status = ""
        scanning = false
        Task { await fetchMissingCovers() }
        await syncOffline()
    }

    /// A folder removed during the scan must not come back with its result.
    private func stillListed(_ tracks: [String: LocalTrack], scanned roots: [String]) -> [String: LocalTrack] {
        let removed = roots.filter { !folders.contains($0) }
        return removed.isEmpty ? tracks : Self.without(removed, keeping: folders, in: tracks)
    }

    private func rebuild() {
        var groups: [String: [LocalTrack]] = [:]
        for t in index.values {
            let artist = t.albumArtist.isEmpty ? t.artist : t.albumArtist
            groups[(artist + "|" + t.album).lowercased(), default: []].append(t)
        }
        albums = groups.map { key, tracks in
            let sorted = tracks.sorted {
                ($0.disc ?? 1, $0.track ?? 999, $0.path) < ($1.disc ?? 1, $1.track ?? 999, $1.path)
            }
            let first = sorted[0]
            let artists = Set(sorted.map(\.artist))
            let artist = !first.albumArtist.isEmpty ? first.albumArtist : (artists.count > 1 ? "Artistes divers" : first.artist)
            return LocalAlbum(id: key, title: first.album, artist: artist, year: sorted.compactMap(\.year).first,
                              tracks: sorted, cover: sorted.compactMap(\.cover).first,
                              genre: sorted.compactMap(\.genre).first,
                              added: sorted.map(\.modified).max() ?? 0)
        }
        .sorted { ($0.artist.lowercased(), $0.year ?? 0, $0.title.lowercased()) < ($1.artist.lowercased(), $1.year ?? 0, $1.title.lowercased()) }
    }

    private func saveIndex() {
        try? FileManager.default.createDirectory(at: LibraryPaths.support, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(Array(index.values)) { try? data.write(to: Self.indexFile) }
    }

    // MARK: My library and playback

    func isSaved(_ a: LocalAlbum) -> Bool { saved.contains(a.id) }

    func toggleSaved(_ a: LocalAlbum) {
        if saved.contains(a.id) {
            saved.remove(a.id)
            removeOffline(a)
        } else {
            saved.insert(a.id)
            if offlineEnabled { Task { await makeOffline(a) } }
        }
        UserDefaults.standard.set(Array(saved), forKey: "local-saved")
    }

    // MARK: Covers

    /// Cover to display: the one from the folder or the file, otherwise the one found online.
    func coverURL(_ a: LocalAlbum) -> String? {
        if let custom = customCovers[a.id] { return custom }
        if let c = a.cover { return URL(fileURLWithPath: c).absoluteString }
        if let online = onlineCovers[a.id], !online.isEmpty { return online }
        return nil
    }

    /// Looks online for missing covers, without exceeding the services' limits.
    func fetchMissingCovers() async {
        guard !fetchingCovers else { return }
        fetchingCovers = true
        defer { fetchingCovers = false }
        for a in albums where a.cover == nil && onlineCovers[a.id] == nil && !a.title.isEmpty {
            let found = await CoverService.find(artist: a.artist == "Artistes divers" ? "" : a.artist, album: a.title)
            onlineCovers[a.id] = found ?? ""
            saveOnlineCovers()
            try? await Task.sleep(nanoseconds: 3_200_000_000)
        }
    }

    func setCover(_ url: String?, for a: LocalAlbum) {
        customCovers[a.id] = url
        UserDefaults.standard.set(customCovers, forKey: "local-custom-covers")
        // Option: the chosen cover is also saved as cover.jpg next to the tracks.
        guard let url, UserDefaults.standard.object(forKey: "cover-save-to-folder") as? Bool ?? true,
              let first = a.tracks.first else { return }
        let dest = URL(fileURLWithPath: first.path).deletingLastPathComponent().appendingPathComponent("cover.jpg")
        Task {
            let data: Data?
            if url.hasPrefix("file://"), let u = URL(string: url) { data = try? Data(contentsOf: u) }
            else { data = await Artwork.download(url) }
            guard let data, !data.isEmpty else { return }
            let jpeg = NSBitmapImageRep(data: data)?.representation(using: .jpeg, properties: [.compressionFactor: 0.9]) ?? data
            if (try? jpeg.write(to: dest, options: .atomic)) != nil {
                customCovers[a.id] = dest.absoluteString
                UserDefaults.standard.set(customCovers, forKey: "local-custom-covers")
            }
        }
    }

    /// Forgets searches that found nothing, to try again.
    func retryCovers() {
        onlineCovers = onlineCovers.filter { !$0.value.isEmpty }
        saveOnlineCovers()
        Task { await fetchMissingCovers() }
    }

    private func saveOnlineCovers() {
        try? FileManager.default.createDirectory(at: LibraryPaths.support, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(onlineCovers) { try? data.write(to: Self.onlineCoversFile) }
    }

    // MARK: Offline

    func offlineState(_ a: LocalAlbum) -> OfflineState {
        if let p = copying[a.id] { return .copying(p) }
        let n = a.tracks.reduce(0) { $0 + (offline[$1.path] != nil ? 1 : 0) }
        if n == 0 { return .none }
        return n == a.tracks.count ? .ready : .partial
    }

    /// The album can be played now: server reachable, or complete offline copy.
    func isPlayable(_ a: LocalAlbum) -> Bool {
        serverOnline || (offlineState(a) == .ready && FileManager.default.fileExists(atPath: offlineFolder))
    }

    private func playablePath(_ t: LocalTrack) -> String {
        if let copy = offline[t.path], FileManager.default.fileExists(atPath: copy) { return copy }
        return t.path
    }

    /// Copies the library albums that have not been copied yet.
    func syncOffline() async {
        guard offlineEnabled, serverOnline else { return }
        for a in albums where saved.contains(a.id) && offlineState(a) != .ready {
            await makeOffline(a)
        }
    }

    func makeOffline(_ a: LocalAlbum) async {
        guard copying[a.id] == nil, serverOnline else { return }
        let root = URL(fileURLWithPath: offlineFolder, isDirectory: true)
        let volume = root.deletingLastPathComponent().path
        guard FileManager.default.fileExists(atPath: volume) else {
            offlineMessage = String(localized: "Le disque de la copie hors ligne (\(volume)) n'est pas branché.")
            return
        }
        offlineMessage = ""
        let dir = root.appendingPathComponent(Self.safeName(a.artist), isDirectory: true)
            .appendingPathComponent(Self.safeName(a.title), isDirectory: true)
        let jobs: [(String, String)] = a.tracks.compactMap { t in
            if let copy = offline[t.path], FileManager.default.fileExists(atPath: copy) { return nil }
            return (t.path, dir.appendingPathComponent(URL(fileURLWithPath: t.path).lastPathComponent).path)
        }
        guard !jobs.isEmpty else { return }
        copying[a.id] = 0
        var done = 0
        for (src, dst) in jobs {
            let ok = await Task.detached { OfflineCopier.copy(src, to: dst) }.value
            if ok { offline[src] = dst }
            done += 1
            copying[a.id] = Double(done) / Double(jobs.count)
        }
        copying[a.id] = nil
        saveOffline()
    }

    func removeOffline(_ a: LocalAlbum) {
        let fm = FileManager.default
        var dirs = Set<String>()
        for t in a.tracks {
            if let copy = offline.removeValue(forKey: t.path) {
                try? fm.removeItem(atPath: copy)
                dirs.insert(URL(fileURLWithPath: copy).deletingLastPathComponent().path)
            }
        }
        for d in dirs where (try? fm.contentsOfDirectory(atPath: d))?.isEmpty ?? false {
            try? fm.removeItem(atPath: d)
            let parent = URL(fileURLWithPath: d).deletingLastPathComponent().path
            if (try? fm.contentsOfDirectory(atPath: parent))?.isEmpty ?? false { try? fm.removeItem(atPath: parent) }
        }
        saveOffline()
    }

    /// Deletes all copies and turns off offline copies.
    func clearOffline() {
        let fm = FileManager.default
        for copy in offline.values { try? fm.removeItem(atPath: copy) }
        offline = [:]
        saveOffline()
        offlineEnabled = false
    }

    func chooseOfflineFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Choisir".loc
        panel.message = "Où ranger les copies hors ligne des albums de ta bibliothèque ?".loc
        panel.directoryURL = URL(fileURLWithPath: "/Volumes")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        // The previous folder keeps its access: copies made there are still listed and can be deleted.
        FolderAccess.remember(url)
        offlineFolder = url.path
        Task { await syncOffline() }
    }

    /// Space used by the copies, in bytes.
    func offlineUsage() async -> Int64 {
        let paths = Array(offline.values)
        return await Task.detached {
            paths.reduce(Int64(0)) { sum, p in
                sum + ((try? FileManager.default.attributesOfItem(atPath: p)[.size] as? Int64) ?? 0)
            }
        }.value
    }

    private func saveOffline() {
        try? FileManager.default.createDirectory(at: LibraryPaths.support, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(offline) { try? data.write(to: Self.offlineFile) }
    }

    private static func safeName(_ s: String) -> String {
        let cleaned = s.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "Sans titre" : String(cleaned.prefix(120))
    }

    func album(id: String) -> LocalAlbum? { albums.first { $0.id == id } }

    func items(_ a: LocalAlbum) -> [MediaItem] {
        a.tracks.map { t in
            MediaItem(id: "local-\(t.path)", kind: .track, title: t.title, subtitle: "\(t.artist) · \(a.title)",
                      streamURL: URL(fileURLWithPath: playablePath(t)).absoluteString,
                      artworkURL: t.cover.map { URL(fileURLWithPath: $0).absoluteString } ?? coverURL(a), duration: t.duration)
        }
    }
}

enum LibraryPaths {
    static let support = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Player", isDirectory: true)
    static var covers: URL { support.appendingPathComponent("Pochettes", isDirectory: true) }
}

/// Reads the files, off the main thread.
enum LocalScanner {
    static let version = 3
    static let extensions: Set<String> = ["mp3", "m4a", "aac", "flac", "wav", "aif", "aiff", "caf", "alac", "mp4"]
    private static let coverNames = ["cover.jpg", "folder.jpg", "front.jpg", "cover.png", "folder.png", "front.png",
                                     "albumart.jpg", "album.jpg", "cover.jpeg", "folder.jpeg"]

    static func audioFiles(in roots: [String]) -> [(String, Double)] {
        var out: [(String, Double)] = []
        let keys: [URLResourceKey] = [.isRegularFileKey, .contentModificationDateKey]
        for root in roots {
            guard let e = FileManager.default.enumerator(at: URL(fileURLWithPath: root), includingPropertiesForKeys: keys,
                                                         options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { continue }
            while let url = e.nextObject() as? URL {
                guard extensions.contains(url.pathExtension.lowercased()),
                      let v = try? url.resourceValues(forKeys: Set(keys)), v.isRegularFile == true else { continue }
                out.append((url.path, v.contentModificationDate?.timeIntervalSince1970 ?? 0))
            }
        }
        return out
    }

    static func read(path: String, modified: Double) async -> LocalTrack? {
        let url = URL(fileURLWithPath: path)
        let asset = AVURLAsset(url: url)
        var title = "", artist = "", album = "", albumArtist = ""
        var year: Int?, track: Int?, disc: Int?
        var genre: String?
        var artwork: Data?

        if let items = try? await asset.load(.metadata) {
            for item in items {
                let id = item.identifier
                switch item.commonKey {
                case .commonKeyTitle?: if title.isEmpty { title = await string(item) ?? "" }
                case .commonKeyArtist?: if artist.isEmpty { artist = await string(item) ?? "" }
                case .commonKeyAlbumName?: if album.isEmpty { album = await string(item) ?? "" }
                case .commonKeyCreationDate?: if year == nil { year = firstNumber(await string(item), digits: 4) }
                case .commonKeyArtwork?: if artwork == nil { artwork = try? await item.load(.dataValue) }
                default: break
                }
                if id == .id3MetadataBand || id == .iTunesMetadataAlbumArtist {
                    if albumArtist.isEmpty { albumArtist = await string(item) ?? "" }
                }
                if id == .id3MetadataTrackNumber, track == nil { track = firstNumber(await string(item)) }
                if id == .id3MetadataPartOfASet, disc == nil { disc = firstNumber(await string(item)) }
                if id == .iTunesMetadataTrackNumber, track == nil, let d = try? await item.load(.dataValue), d.count >= 4 {
                    track = Int(d[d.startIndex + 3])
                }
                if id == .iTunesMetadataDiscNumber, disc == nil, let d = try? await item.load(.dataValue), d.count >= 4 {
                    disc = Int(d[d.startIndex + 3])
                }
                if id == .id3MetadataContentType || id == .iTunesMetadataUserGenre || id == .quickTimeMetadataGenre {
                    if genre == nil, let g = await string(item) {
                        let clean = g.replacingOccurrences(of: #"^\(\d+\)"#, with: "", options: .regularExpression)
                            .trimmingCharacters(in: .whitespaces)
                        if !clean.isEmpty { genre = clean }
                    }
                }
                if id == .id3MetadataYear || id == .id3MetadataRecordingTime || id == .iTunesMetadataReleaseDate {
                    if year == nil { year = firstNumber(await string(item), digits: 4) }
                }
            }
        }

        // What is missing is inferred from the path: …/Artist/Album/01 Title.mp3
        let folder = url.deletingLastPathComponent()
        let name = url.deletingPathExtension().lastPathComponent
        if track == nil { track = firstNumber(name) }
        if title.isEmpty {
            title = name.replacingOccurrences(of: #"^\d+[\s.\-_]*"#, with: "", options: .regularExpression)
            if title.isEmpty { title = name }
        }
        if album.isEmpty { album = folder.lastPathComponent }
        if artist.isEmpty { artist = folder.deletingLastPathComponent().lastPathComponent }

        let duration = (try? await asset.load(.duration)).map { $0.seconds }.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        return LocalTrack(path: path, title: title, artist: artist, album: album, albumArtist: albumArtist,
                          year: year, track: track, disc: disc, duration: duration,
                          cover: cover(in: folder, embedded: artwork), modified: modified, genre: genre, v: version)
    }

    private static func string(_ item: AVMetadataItem) async -> String? {
        guard let v = try? await item.load(.stringValue) else { return nil }
        return v
    }

    private static func firstNumber(_ s: String?, digits: Int? = nil) -> Int? {
        guard let s else { return nil }
        let pattern = digits.map { "\\d{\($0)}" } ?? "\\d+"
        guard let r = s.range(of: pattern, options: .regularExpression) else { return nil }
        return Int(s[r])
    }

    /// Folder cover (cover.jpg…), otherwise the one embedded in the file, copied into the cache.
    private static func cover(in folder: URL, embedded: Data?) -> String? {
        let fm = FileManager.default
        if let names = try? fm.contentsOfDirectory(atPath: folder.path) {
            let lower = Dictionary(names.map { ($0.lowercased(), $0) }, uniquingKeysWith: { a, _ in a })
            for c in coverNames {
                guard let real = lower[c] else { continue }
                // Copied into the cache, like the radio logos: visible even with the server unplugged.
                let src = folder.appendingPathComponent(real)
                let cached = LibraryPaths.covers.appendingPathComponent(Naming.hash(src.path) + "." + src.pathExtension.lowercased())
                if fm.fileExists(atPath: cached.path) { return cached.path }
                try? fm.createDirectory(at: LibraryPaths.covers, withIntermediateDirectories: true)
                if (try? fm.copyItem(at: src, to: cached)) != nil { return cached.path }
                return src.path
            }
        }
        guard let embedded, !embedded.isEmpty else { return nil }
        let file = LibraryPaths.covers.appendingPathComponent(Naming.hash(folder.path) + ".img")
        if !fm.fileExists(atPath: file.path) {
            try? fm.createDirectory(at: LibraryPaths.covers, withIntermediateDirectories: true)
            try? embedded.write(to: file)
        }
        return file.path
    }
}

/// Copies a file to the offline folder, without leaving a half-copied file behind.
enum OfflineCopier {
    static func copy(_ src: String, to dst: String) -> Bool {
        let fm = FileManager.default
        let size = { (p: String) -> Int64? in (try? fm.attributesOfItem(atPath: p)[.size] as? Int64) ?? nil }
        if fm.fileExists(atPath: dst), let a = size(src), a == size(dst) { return true }
        guard fm.fileExists(atPath: src) else { return false }
        let target = URL(fileURLWithPath: dst)
        let temp = target.deletingLastPathComponent().appendingPathComponent("." + target.lastPathComponent + ".partiel")
        do {
            try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? fm.removeItem(at: temp)
            try fm.copyItem(at: URL(fileURLWithPath: src), to: temp)
            try? fm.removeItem(at: target)
            try fm.moveItem(at: temp, to: target)
            return true
        } catch {
            try? fm.removeItem(at: temp)
            return false
        }
    }
}

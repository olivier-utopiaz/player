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
    /// Folders reachable at the last check.
    private var reachable: Set<String> = []
    /// Folders covered by the running scan. One that is removed or goes away leaves the set.
    private var scanned: Set<String> = []
    /// A folder is not covered by the running scan: another one follows.
    private var scanAgain = false
    private var observers: [NSObjectProtocol] = []
    static let defaultOfflineFolder = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Music/Player Hors ligne").path
    private static var offlineFile: URL { LibraryPaths.support.appendingPathComponent("hors-ligne.json") }

    private nonisolated static var indexFile: URL { LibraryPaths.support.appendingPathComponent("bibliotheque.json") }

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
        reachable = Set(folders.filter { isAvailable($0) })
        serverOnline = !reachable.isEmpty
        scanned.formIntersection(reachable)
    }

    private func volumesChanged() async {
        let before = reachable
        FolderAccess.restore()
        refreshAvailability()
        await Artwork.shared.retryFailures()
        if !reachable.isSubset(of: before) {
            await scan()
            await syncOffline()
        }
    }

    func isAvailable(_ folder: String) -> Bool { FileManager.default.fileExists(atPath: folder) }

    // MARK: Folders

    /// Returns false if the user cancelled.
    @discardableResult
    func addFolder(startingAt start: String? = nil) -> Bool {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = "Ajouter".loc
        panel.message = "Choisis ton dossier de musique : sur ce Mac, un disque, ou le partage de ton serveur une fois connecté dans le Finder.".loc
        if let start { panel.directoryURL = URL(fileURLWithPath: start); panel.message = "Choisis ton dossier de musique sur Nextcloud.".loc }
        else if let first = folders.first { panel.directoryURL = URL(fileURLWithPath: first) }
        else { panel.directoryURL = URL(fileURLWithPath: "/Volumes") }
        guard panel.runModal() == .OK else { return false }
        for url in panel.urls {
            // Also for a folder already listed: picking it again gives back its access (App Sandbox).
            FolderAccess.remember(url)
            scanned.remove(url.path)
            guard !folders.contains(url.path) else { continue }
            folders.append(url.path)
            learnServer(from: url)
        }
        UserDefaults.standard.set(folders, forKey: "music-folders")
        refreshAvailability()
        Task { await scan() }
        return true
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
        // Listed without permission by a running scan: another one follows.
        scanned.remove(folder)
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
        guard !scanning else {
            refreshAvailability()
            if !reachable.isSubset(of: scanned) { scanAgain = true }
            return
        }
        scanning = true
        repeat {
            scanAgain = false
            await scanOnce()
        } while scanAgain
        scanning = false
        Task { await fetchMissingCovers() }
        await syncOffline()
    }

    /// Lists and reads the folders together, one folder of tracks at a time: on a slow share
    /// (Nextcloud), albums show up as they are read. The index is saved along the way, so an
    /// interrupted scan resumes where it stopped.
    private func scanOnce() async {
        refreshAvailability()
        let roots = folders.filter { reachable.contains($0) }
        guard !roots.isEmpty else {
            status = folders.isEmpty ? "" : "Le serveur de musique n'est pas connecté.".loc
            return
        }
        scanned = Set(roots)
        defer { scanned = [] }
        status = "Recherche des morceaux…".loc

        var seen = Set<String>()
        var listed: [String] = []
        var unread: [String] = []
        var added = 0
        var unshown = false
        var unsaved = false
        var nextRebuild = Date.distantPast
        var nextSave = Date().addingTimeInterval(30)
        for await step in LocalScanner.steps(in: roots) {
            // A folder was removed or went away: starts again with the others.
            guard scanned.isSuperset(of: roots) else { scanAgain = true; break }
            guard case .files(let root, let files, let cover) = step else {
                if case .end(let root, let failed) = step { listed.append(root); unread += failed }
                continue
            }
            seen.formUnion(files.map(\.path))
            let todo = files.filter { f in
                guard let known = index[f.path] else { return true }
                // Same date to the millisecond: it does not always come from the same system call.
                return abs(known.modified - f.modified) > 0.001 || known.v != LocalScanner.version
            }
            for start in stride(from: 0, to: todo.count, by: 12) {
                let tracks = await LocalScanner.read(Array(todo[start..<min(start + 12, todo.count)]), cover: cover)
                guard scanned.contains(root) else { break }
                for t in tracks { index[t.path] = t }
                added += tracks.count
                if !tracks.isEmpty { unshown = true; unsaved = true }
                status = String(localized: "Import en cours : \(added) morceaux lus. Les albums prêts s'écoutent déjà.")
                if unshown, Date() >= nextRebuild {
                    let began = Date()
                    rebuild(seen: seen)
                    unshown = false
                    // A big library takes longer to group: refreshed less often.
                    nextRebuild = Date().addingTimeInterval(max(2, Date().timeIntervalSince(began) * 20))
                }
                if unsaved, Date() >= nextSave {
                    unsaved = false
                    await saveProgress()
                    nextSave = Date().addingTimeInterval(30)
                }
            }
            // Folders already known bring no new track: what was just read must still show up.
            if unshown, Date() >= nextRebuild {
                rebuild(seen: seen)
                unshown = false
            }
        }
        // Deleted files leave the library; tracks from disconnected folders, or from folders
        // that could not be listed this time, stay.
        index = LocalScanner.pruned(index, seen: seen, listed: listed, unread: unread)
        rebuild()
        saveIndex()
        status = ""
    }

    /// Saves the index off the main thread during a scan.
    private func saveProgress() async {
        let before = folders
        let list = Array(index.values)
        await Task.detached { Self.writeIndex(list) }.value
        // A folder removed meanwhile must not come back with this older list.
        if folders != before { saveIndex() }
    }

    /// During a scan, `seen` holds the files found so far: a track read again from a renamed
    /// folder hides its former copy, which leaves the index at the end of the scan.
    private func rebuild(seen: Set<String>? = nil) {
        var groups: [String: [LocalTrack]] = [:]
        for t in index.values {
            let artist = t.albumArtist.isEmpty ? t.artist : t.albumArtist
            groups[(artist + "|" + t.album).lowercased(), default: []].append(t)
        }
        if let seen { groups = groups.mapValues { LocalScanner.withoutFormerCopies($0, seen: seen) } }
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
        Self.writeIndex(Array(index.values))
    }

    private nonisolated static func writeIndex(_ list: [LocalTrack]) {
        try? FileManager.default.createDirectory(at: LibraryPaths.support, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(list) { try? data.write(to: indexFile, options: .atomic) }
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
        // An import can add tracks to the album during the copy.
        if offlineEnabled, let now = album(id: a.id), now.tracks.count > a.tracks.count, saved.contains(a.id) { await makeOffline(now) }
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

    struct File: Hashable, Sendable {
        let path: String
        let modified: Double
    }

    enum Step: Sendable {
        /// Tracks of one folder found under this root, and its picture (cover.jpg…).
        case files(root: String, [File], cover: String?)
        /// This root is done; `unread` holds the paths in it that could not be listed.
        case end(root: String, unread: [String])
    }

    /// Walks the folders off the main thread and hands over the tracks folder by folder.
    static func steps(in roots: [String]) -> AsyncStream<Step> {
        AsyncStream { continuation in
            let task = Task.detached {
                for root in roots where !Task.isCancelled { walk(root) { continuation.yield($0) } }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Lists names first, then asks for the details of folders and tracks only: FileManager's
    /// enumerator asks for those of every file up front, which takes about a minute per folder on Nextcloud.
    private static func walk(_ root: String, found: (Step) -> Void) {
        let fm = FileManager.default
        let pictures: Set<String> = ["jpg", "jpeg", "png", "webp", "gif"]
        var unread: [String] = []
        var folders = [root]
        while let folder = folders.popLast() {
            if Task.isCancelled { return }
            guard let names = try? fm.contentsOfDirectory(atPath: folder) else { unread.append(folder); continue }
            var files: [File] = []
            var inside: [String] = []
            for name in names.sorted() where !name.hasPrefix(".") {
                if Task.isCancelled { return }
                let ext = (name as NSString).pathExtension.lowercased()
                if pictures.contains(ext) { continue }
                let path = folder.hasSuffix("/") ? folder + name : folder + "/" + name
                var info = stat()
                guard lstat(path, &info) == 0 else { unread.append(path); continue }
                guard info.st_flags & UInt32(UF_HIDDEN) == 0 else { continue }
                switch info.st_mode & S_IFMT {
                case S_IFDIR:
                    // An app or a project (GarageBand…) is not a music folder.
                    if !ext.isEmpty, (try? URL(fileURLWithPath: path).resourceValues(forKeys: [.isPackageKey]))?.isPackage == true { continue }
                    inside.append(path)
                case S_IFREG where extensions.contains(ext):
                    files.append(File(path: path, modified: Double(info.st_mtimespec.tv_sec) + Double(info.st_mtimespec.tv_nsec) / 1e9))
                default: break
                }
            }
            if !files.isEmpty { found(.files(root: root, files, cover: coverPath(in: folder, names: names))) }
            folders += inside.reversed()
        }
        // A share that went away can end the listing without an error.
        found(.end(root: root, unread: fm.fileExists(atPath: root) ? unread : [root]))
    }

    /// The index without the tracks that are gone from the listed folders.
    static func pruned(_ index: [String: LocalTrack], seen: Set<String>, listed: [String], unread: [String]) -> [String: LocalTrack] {
        func inside(_ path: String, _ folder: String) -> Bool {
            path == folder || path.hasPrefix(folder.hasSuffix("/") ? folder : folder + "/")
        }
        return index.filter { path, _ in
            seen.contains(path) || !listed.contains { inside(path, $0) } || unread.contains { inside(path, $0) }
        }
    }

    /// Tracks of an album without those not found yet that are the same file as one just found:
    /// same name, title and date, which a renamed folder keeps (unlike "01 Intro" on two discs).
    static func withoutFormerCopies(_ tracks: [LocalTrack], seen: Set<String>) -> [LocalTrack] {
        func key(_ t: LocalTrack) -> String { "\((t.path as NSString).lastPathComponent)|\(Int(t.modified))|\(t.title)" }
        let found = Set(tracks.filter { seen.contains($0.path) }.map(key))
        return tracks.filter { seen.contains($0.path) || !found.contains(key($0)) }
    }

    /// Reads tracks of one folder. Its cover is copied once, before them.
    static func read(_ files: [File], cover: String?) async -> [LocalTrack] {
        let folderCover = cover.map(cachedCover)
        return await withTaskGroup(of: LocalTrack?.self) { group in
            for f in files { group.addTask { await read(path: f.path, modified: f.modified, folderCover: folderCover) } }
            var out: [LocalTrack] = []
            for await t in group { if let t { out.append(t) } }
            return out
        }
    }

    static func read(path: String, modified: Double, folderCover: String?) async -> LocalTrack? {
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
        } else if !FileManager.default.fileExists(atPath: path) {
            // The share went away: left for the next scan rather than kept without its tags.
            return nil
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
                          cover: folderCover ?? embeddedCover(in: folder, artwork), modified: modified, genre: genre, v: version)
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

    /// The folder's picture (cover.jpg…), from the names of its files.
    static func coverPath(in folder: String, names: [String]) -> String? {
        let lower = Dictionary(names.map { ($0.lowercased(), $0) }, uniquingKeysWith: { a, _ in a })
        return coverNames.lazy.compactMap { lower[$0] }.first.map { URL(fileURLWithPath: folder, isDirectory: true).appendingPathComponent($0).path }
    }

    /// Copied into the cache, like the radio logos: visible even with the server unplugged.
    private static func cachedCover(_ path: String) -> String {
        let fm = FileManager.default
        let src = URL(fileURLWithPath: path)
        let cached = LibraryPaths.covers.appendingPathComponent(Naming.hash(src.path) + "." + src.pathExtension.lowercased())
        if fm.fileExists(atPath: cached.path) { return cached.path }
        try? fm.createDirectory(at: LibraryPaths.covers, withIntermediateDirectories: true)
        return (try? fm.copyItem(at: src, to: cached)) != nil ? cached.path : src.path
    }

    /// Cover embedded in a file, copied into the cache.
    private static func embeddedCover(in folder: URL, _ embedded: Data?) -> String? {
        let fm = FileManager.default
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

import Combine
import Foundation
import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
import UniformTypeIdentifiers
#endif

// Sync of radio stations, favorites and podcasts between the Mac, the iPhone and the iPad.
// Identical file in Sources/Player/Core (Mac) and iOS/Player (iPhone, iPad).
//
// Today: a JSON file in an iCloud Drive folder chosen once on each device
// (no developer subscription needed). The merge does not depend on where the file lives:
// another "SyncBackend" (CloudKit, server…) can replace the folder without touching the rest.

// MARK: - Synced content

struct SyncPodcast: Codable, Hashable {
    var title: String
    var feedURL: String
}

/// What travels from one device to another. Never music or files: only lists.
struct SyncSnapshot: Codable, Equatable {
    var format = 1
    var stations: [Station] = []
    /// URLs of the favorite radio stations, in the chosen order.
    var favorites: [String] = []
    var podcasts: [SyncPodcast] = []
    var updated: Date?
    var device: String?

    init(stations: [Station] = [], favorites: [String] = [], podcasts: [SyncPodcast] = []) {
        self.stations = stations
        self.favorites = favorites
        self.podcasts = podcasts
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        format = try c.decodeIfPresent(Int.self, forKey: .format) ?? 1
        stations = try c.decodeIfPresent([Station].self, forKey: .stations) ?? []
        favorites = try c.decodeIfPresent([String].self, forKey: .favorites) ?? []
        podcasts = try c.decodeIfPresent([SyncPodcast].self, forKey: .podcasts) ?? []
        updated = try c.decodeIfPresent(Date.self, forKey: .updated)
        device = try c.decodeIfPresent(String.self, forKey: .device)
    }

    var isEmpty: Bool { stations.isEmpty && podcasts.isEmpty }

    func sameContent(as o: SyncSnapshot) -> Bool {
        stations == o.stations && favorites == o.favorites && podcasts == o.podcasts
    }

    /// Logos picked from a device's files do not travel: only web links do.
    func portable() -> SyncSnapshot {
        var s = self
        s.stations = stations.map { st in
            var st = st
            if !st.image.lowercased().hasPrefix("http") { st.image = "" }
            return st
        }
        return s
    }
}

// MARK: - Merge

/// Three-way merge: what the device has, what the shared file has, and the common state at the last sync.
/// An addition or deletion made on one side only is kept; if both sides changed the same
/// item, the device keeps its version, and a modification wins over a deletion.
/// With no common state (the device's very first sync), the two lists are combined without deleting anything.
enum SyncMerge {
    static func merge(local: SyncSnapshot, remote: SyncSnapshot, base: SyncSnapshot?) -> SyncSnapshot {
        var out = local
        out.stations = list(local.stations, remote.stations, base?.stations) { $0.url }
        let urls = Set(out.stations.map(\.url))
        out.favorites = list(local.favorites, remote.favorites, base?.favorites) { $0 }.filter { urls.contains($0) }
        out.podcasts = list(local.podcasts, remote.podcasts, base?.podcasts) { $0.feedURL }
        return out
    }

    static func list<T: Equatable>(_ l: [T], _ r: [T], _ b: [T]?, key: (T) -> String) -> [T] {
        let L = index(l, key), R = index(r, key)
        guard let b else {
            var seen = Set<String>()
            return (l + r).filter { seen.insert(key($0)).inserted }
        }
        let B = index(b, key)
        var kept: [String: T] = [:]
        for k in Set(L.keys).union(R.keys).union(B.keys) {
            let lv = L[k], rv = R[k], bv = B[k]
            let localChanged = lv != bv, remoteChanged = rv != bv
            let v: T? = localChanged ? (lv ?? (remoteChanged ? rv : nil)) : rv
            if let v { kept[k] = v }
        }
        // The order from the side that changed it, then the items added on the other side.
        let lKeys = unique(l.map(key)), rKeys = unique(r.map(key))
        let localFirst = lKeys != unique(b.map(key))
        var order: [String] = []
        var placed = Set<String>()
        for k in (localFirst ? lKeys + rKeys : rKeys + lKeys) where kept[k] != nil && placed.insert(k).inserted {
            order.append(k)
        }
        return order.compactMap { kept[$0] }
    }

    private static func index<T>(_ list: [T], _ key: (T) -> String) -> [String: T] {
        var d: [String: T] = [:]
        for x in list where d[key(x)] == nil { d[key(x)] = x }
        return d
    }

    private static func unique(_ keys: [String]) -> [String] {
        var seen = Set<String>()
        return keys.filter { seen.insert($0).inserted }
    }
}

// MARK: - Where the shared data lives

enum SyncError: LocalizedError {
    case notDownloaded
    case noAccess

    var errorDescription: String? {
        switch self {
        case .notDownloaded: return String(localized: "iCloud Drive n'a pas encore téléchargé le fichier de synchro.")
        case .noAccess: return String(localized: "Player n'a plus accès au dossier de synchro. Choisis‑le à nouveau.")
        }
    }
}

/// A place shared by all devices. Today an iCloud Drive folder; tomorrow, maybe CloudKit.
protocol SyncBackend: Sendable {
    /// Stable identifier, to find the state of the last sync with this place.
    var id: String { get }
    /// Name shown in the settings.
    var name: String { get }
    /// All the versions present (several if iCloud kept conflicting copies).
    func read() async throws -> [SyncSnapshot]
    /// Replaces the shared content with the merged version, and cleans up the conflicting copies.
    func write(_ snapshot: SyncSnapshot) async throws
}

/// A "Player-synchro.json" file in a folder chosen by the user, for example iCloud Drive › Player.
struct FolderSyncBackend: SyncBackend {
    static let fileName = "Player-synchro.json"
    let folder: URL

    var id: String { "folder:" + folder.standardizedFileURL.path }
    var name: String { folder.lastPathComponent }
    private var file: URL { folder.appendingPathComponent(Self.fileName) }

    /// The remembered folder, if there is one.
    static func restore() -> FolderSyncBackend? {
        guard let data = UserDefaults.standard.data(forKey: "sync-folder") else { return nil }
        var stale = false
        #if os(macOS)
        // Security-scoped on the Mac: required by the App Sandbox (Mac App Store build).
        let resolve: URL.BookmarkResolutionOptions = .withSecurityScope
        #else
        let resolve: URL.BookmarkResolutionOptions = []
        #endif
        // Falls back to a plain resolution for folders remembered before the bookmarks were security-scoped.
        guard let url = (try? URL(resolvingBookmarkData: data, options: resolve, relativeTo: nil, bookmarkDataIsStale: &stale))
                ?? (try? URL(resolvingBookmarkData: data, options: [], relativeTo: nil, bookmarkDataIsStale: &stale)) else { return nil }
        if stale { remember(url) }
        return FolderSyncBackend(folder: url)
    }

    /// Remembers the chosen folder (bookmark, to get back to it after a restart).
    @discardableResult
    static func remember(_ url: URL) -> Bool {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        #if os(macOS)
        let options: URL.BookmarkCreationOptions = .withSecurityScope
        #else
        let options: URL.BookmarkCreationOptions = .minimalBookmark
        #endif
        guard let data = try? url.bookmarkData(options: options, includingResourceValuesForKeys: nil, relativeTo: nil) else { return false }
        UserDefaults.standard.set(data, forKey: "sync-folder")
        return true
    }

    static func forget() { UserDefaults.standard.removeObject(forKey: "sync-folder") }

    func read() async throws -> [SyncSnapshot] {
        let folder = folder, file = file
        return try await Task.detached(priority: .utility) {
            let scoped = folder.startAccessingSecurityScopedResource()
            defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
            let fm = FileManager.default
            guard let names = try? fm.contentsOfDirectory(atPath: folder.path) else { throw SyncError.noAccess }
            // File present in iCloud but not yet on this device: we wait, so as not to overwrite anything.
            let placeholders = names.filter { $0.hasPrefix(".") && $0.hasSuffix(".icloud") }
                .map { String($0.dropFirst().dropLast(".icloud".count)) }
                .filter(Self.isSyncFile)
            if !placeholders.isEmpty {
                for n in placeholders { try? fm.startDownloadingUbiquitousItem(at: folder.appendingPathComponent(n)) }
                throw SyncError.notDownloaded
            }
            var out: [SyncSnapshot] = []
            for n in names.filter(Self.isSyncFile).sorted() {
                if let s = try Self.decode(Self.coordinatedRead(folder.appendingPathComponent(n))) { out.append(s) }
            }
            // Conflicting versions kept by iCloud for the main file.
            for v in NSFileVersion.unresolvedConflictVersionsOfItem(at: file) ?? [] {
                if let s = Self.decode(try? Data(contentsOf: v.url)) { out.append(s) }
            }
            return out
        }.value
    }

    func write(_ snapshot: SyncSnapshot) async throws {
        let folder = folder, file = file
        let data = try Self.encoder.encode(snapshot)
        try await Task.detached(priority: .utility) {
            let scoped = folder.startAccessingSecurityScopedResource()
            defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
            var err: NSError?, inner: Error?
            NSFileCoordinator().coordinate(writingItemAt: file, options: .forReplacing, error: &err) { url in
                do { try data.write(to: url, options: .atomic) } catch { inner = error }
            }
            if let err { throw err }
            if let inner { throw inner }
            // Everything has been merged: the conflicting copies are no longer needed.
            for v in NSFileVersion.unresolvedConflictVersionsOfItem(at: file) ?? [] { v.isResolved = true }
            try? NSFileVersion.removeOtherVersionsOfItem(at: file)
            let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
            for n in names where Self.isSyncFile(n) && n != Self.fileName {
                let url = folder.appendingPathComponent(n)
                NSFileCoordinator().coordinate(writingItemAt: url, options: .forDeleting, error: nil) { u in
                    try? FileManager.default.removeItem(at: u)
                }
            }
        }.value
    }

    /// "Player-synchro.json", and the "Player-synchro 2.json" copies that iCloud sometimes creates.
    private static func isSyncFile(_ name: String) -> Bool {
        name.hasPrefix("Player-synchro") && name.hasSuffix(".json")
    }

    private static func coordinatedRead(_ url: URL) throws -> Data? {
        var result: Data?, err: NSError?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &err) { u in
            result = try? Data(contentsOf: u)
        }
        if let err { throw err }
        return result
    }

    private static func decode(_ data: Data?) -> SyncSnapshot? {
        guard let data else { return nil }
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return try? d.decode(SyncSnapshot.self, from: data)
    }

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        e.dateEncodingStrategy = .iso8601
        return e
    }()
}

// MARK: - The app's data

/// What the sync reads and changes in the app. One version for the Mac, one for the iPhone and iPad.
@MainActor
protocol SyncSource: AnyObject {
    /// The lists are loaded: before that, an empty list would mean "everything deleted".
    var isReady: Bool { get }
    func snapshot() -> SyncSnapshot
    func apply(_ snapshot: SyncSnapshot)
    /// Reports each local change.
    var changes: AnyPublisher<Void, Never> { get }
}

#if os(macOS)
@MainActor
final class AppSyncSource: SyncSource {
    let store: StationStore
    let podcasts: PodcastStore
    let settings: AppSettings

    init(store: StationStore, podcasts: PodcastStore, settings: AppSettings) {
        self.store = store; self.podcasts = podcasts; self.settings = settings
    }

    var isReady: Bool { podcasts.listLoaded }

    func snapshot() -> SyncSnapshot {
        SyncSnapshot(stations: store.stations, favorites: settings.favorites,
                     podcasts: podcasts.podcasts.map { SyncPodcast(title: $0.title, feedURL: $0.feedURL) })
    }

    func apply(_ s: SyncSnapshot) {
        store.replaceAll(SyncCenter.keepingLocalLogos(s.stations, local: store.stations))
        settings.setFavorites(s.favorites)
        Task { await podcasts.applySync(s.podcasts) }
    }

    var changes: AnyPublisher<Void, Never> {
        Publishers.Merge3(store.$stations.map { _ in () }, settings.$favorites.map { _ in () },
                          podcasts.$podcasts.map { _ in () }).eraseToAnyPublisher()
    }
}
#else
@MainActor
final class AppSyncSource: SyncSource {
    var isReady: Bool { PodcastStore.shared.listLoaded }

    func snapshot() -> SyncSnapshot {
        let store = StationStore.shared.loaded()
        return SyncSnapshot(stations: store.stations, favorites: store.favorites,
                            podcasts: PodcastStore.shared.podcasts.map { SyncPodcast(title: $0.title, feedURL: $0.feedURL) })
    }

    func apply(_ s: SyncSnapshot) {
        let store = StationStore.shared
        store.replaceAll(SyncCenter.keepingLocalLogos(s.stations, local: store.stations))
        store.setFavorites(s.favorites)
        Task { await PodcastStore.shared.applySync(s.podcasts) }
    }

    var changes: AnyPublisher<Void, Never> {
        Publishers.Merge3(StationStore.shared.$stations.map { _ in () }, StationStore.shared.$favorites.map { _ in () },
                          PodcastStore.shared.$podcasts.map { _ in () }).eraseToAnyPublisher()
    }
}
#endif

// MARK: - Conductor

@MainActor
final class SyncCenter: ObservableObject {
    static let shared = SyncCenter()

    enum State: Equatable {
        case off, syncing, waiting
        case done(Date)
        case failed(String)
    }

    @Published private(set) var state: State = .off
    /// Name of the chosen folder, nil if sync is turned off.
    @Published private(set) var place: String?

    private var backend: SyncBackend?
    private var source: SyncSource?
    private var running = false, again = false
    private var bag: Set<AnyCancellable> = []
    private var timer: Timer?

    /// Started once, when the app has loaded its lists.
    func start(source: SyncSource) {
        guard self.source == nil else { return }
        self.source = source
        use(FolderSyncBackend.restore())
        source.changes
            .debounce(for: .seconds(3), scheduler: RunLoop.main)
            .sink { [weak self] in MainActor.assumeIsolated { self?.schedule() } }
            .store(in: &bag)
        #if os(macOS)
        let active = NSApplication.didBecomeActiveNotification
        #else
        let active = UIApplication.didBecomeActiveNotification
        #endif
        NotificationCenter.default.publisher(for: active)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.schedule() } }
            .store(in: &bag)
        // To see changes from the other devices arrive while the app is open.
        timer = Timer.scheduledTimer(withTimeInterval: 90, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.schedule() }
        }
    }

    /// Chooses the shared folder, then syncs right away.
    func choose(_ url: URL) {
        guard FolderSyncBackend.remember(url) else { state = .failed(SyncError.noAccess.localizedDescription); return }
        use(FolderSyncBackend.restore())
    }

    func stop() {
        FolderSyncBackend.forget()
        use(nil)
    }

    func schedule() { Task { await syncNow() } }

    func syncNow() async {
        guard let backend, let source, source.isReady else { return }
        if running { again = true; return }
        running = true
        defer {
            running = false
            if again { again = false; schedule() }
        }
        state = .syncing
        do {
            let remotes = try await backend.read()
            let local = source.snapshot().portable()
            // An empty device (new install) gets everything, without erasing anything elsewhere.
            let base = local.isEmpty ? nil : loadBase(backend.id)
            var merged = local
            // First sync of a device that only has the default selection, never modified:
            // it counts as empty and takes the lists from the other devices, without adding the selection to them.
            if base == nil, remotes.contains(where: { !$0.isEmpty }), DefaultSelection.isUntouched(local) {
                merged = SyncSnapshot()
            }
            for r in remotes { merged = SyncMerge.merge(local: merged, remote: r, base: base) }
            if !merged.sameContent(as: local) { source.apply(merged) }
            if remotes.count != 1 || !remotes[0].sameContent(as: merged) {
                merged.updated = Date()
                merged.device = Self.deviceName
                try await backend.write(merged)
            }
            saveBase(merged, backend.id)
            state = .done(Date())
        } catch SyncError.notDownloaded {
            state = .waiting
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    private func use(_ b: SyncBackend?) {
        backend = b
        place = b?.name
        state = b == nil ? .off : state
        if b != nil { schedule() }
    }

    /// Logos taken from the device's files stay in place when the station arrives from elsewhere without a logo.
    static func keepingLocalLogos(_ list: [Station], local: [Station]) -> [Station] {
        let mine = Dictionary(local.map { ($0.url, $0.image) }, uniquingKeysWith: { a, _ in a })
        return list.map { s in
            var s = s
            if s.image.isEmpty, let own = mine[s.url], !own.isEmpty, !own.lowercased().hasPrefix("http") { s.image = own }
            return s
        }
    }

    // MARK: State of the last sync

    private static var baseFile: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        #if os(macOS)
        return support.appendingPathComponent("Player/synchro-derniere.json")
        #else
        return support.appendingPathComponent("synchro-derniere.json")
        #endif
    }

    private struct Base: Codable {
        var place: String
        var snapshot: SyncSnapshot
    }

    private func loadBase(_ place: String) -> SyncSnapshot? {
        guard let data = try? Data(contentsOf: Self.baseFile),
              let b = try? JSONDecoder().decode(Base.self, from: data), b.place == place else { return nil }
        return b.snapshot
    }

    private func saveBase(_ s: SyncSnapshot, _ place: String) {
        try? FileManager.default.createDirectory(at: Self.baseFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(Base(place: place, snapshot: s)) { try? data.write(to: Self.baseFile, options: .atomic) }
    }

    static var deviceName: String {
        #if os(macOS)
        return Host.current().localizedName ?? "Mac"
        #else
        return UIDevice.current.name
        #endif
    }

    /// Readable state, for the settings.
    var stateText: String {
        switch state {
        case .off: return String(localized: "Désactivée")
        case .syncing: return String(localized: "Synchronisation…")
        case .waiting: return String(localized: "En attente d'iCloud Drive")
        case .done(let d): return String(localized: "À jour (\(d.formatted(date: .omitted, time: .shortened)))")
        case .failed(let e): return e
        }
    }
}

// MARK: - Settings

/// Choice of the shared folder and sync state.
struct SyncSettingsSection: View {
    @ObservedObject private var sync = SyncCenter.shared

    var body: some View {
        Section {
            if let place = sync.place {
                LabeledContent("Dossier", value: place)
                LabeledContent("État", value: sync.stateText)
                Button { sync.schedule() } label: { Label("Synchroniser maintenant", systemImage: "arrow.triangle.2.circlepath") }
                    .disabled(sync.state == .syncing)
                Button { choose() } label: { Label("Changer de dossier", systemImage: "folder") }
                Button(role: .destructive) { sync.stop() } label: { Label("Arrêter la synchro", systemImage: "icloud.slash") }
            } else {
                Button { choose() } label: { Label("Choisir le dossier de synchro", systemImage: "icloud") }
            }
        } header: {
            Text("Synchro iCloud Drive")
        } footer: {
            Text("Tes radios, tes favoris et tes podcasts se retrouvent sur ton Mac, ton iPhone et ton iPad. Choisis le même dossier d'iCloud Drive sur chaque appareil, par exemple iCloud Drive › Player. La première fois, les listes de chaque appareil sont réunies, sans rien perdre ni créer de doublons.")
        }
    }

    private func choose() {
        #if os(macOS)
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = String(localized: "Choisir")
        panel.message = String(localized: "Choisis le dossier de synchro, le même sur chaque appareil (par exemple iCloud Drive › Player).")
        let icloud = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs", isDirectory: true)
        if FileManager.default.fileExists(atPath: icloud.path) {
            let player = icloud.appendingPathComponent("Player", isDirectory: true)
            try? FileManager.default.createDirectory(at: player, withIntermediateDirectories: true)
            panel.directoryURL = player
        }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        sync.choose(url)
        #else
        // Presented directly by UIKit: when placed in a SwiftUI sheet, the Files picker
        // crashed on iPad. A .fileImporter is not possible here, the settings already have one.
        FolderPicker.present { sync.choose($0) }
        #endif
    }
}

#if os(iOS)
/// Folder picker from the Files app (iCloud Drive, On My iPhone…), presented on top of
/// the visible screen, full screen on iPhone and in a window on iPad.
@MainActor
enum FolderPicker {
    private static var current: Coordinator?

    static func present(onPick: @escaping @MainActor (URL) -> Void) {
        guard let top = topController() else { return }
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder])
        let coordinator = Coordinator(onPick: onPick)
        current = coordinator
        picker.delegate = coordinator
        picker.modalPresentationStyle = .formSheet
        top.present(picker, animated: true)
    }

    private static func topController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = scenes.flatMap(\.windows).first { $0.isKeyWindow } ?? scenes.first?.windows.first
        var top = window?.rootViewController
        while let next = top?.presentedViewController, !next.isBeingDismissed { top = next }
        return top
    }

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: @MainActor (URL) -> Void
        init(onPick: @escaping @MainActor (URL) -> Void) { self.onPick = onPick }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            let url = urls.first
            Task { @MainActor in
                if let url { onPick(url) }
                FolderPicker.current = nil
            }
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            Task { @MainActor in FolderPicker.current = nil }
        }
    }
}
#endif

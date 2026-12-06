import Combine
import Foundation
import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
import UniformTypeIdentifiers
#endif

// Synchronisation des radios, des favoris et des podcasts entre le Mac, l'iPhone et l'iPad.
// Fichier identique dans Sources/Player/Core (Mac) et iOS/Player (iPhone, iPad).
//
// Aujourd'hui : un fichier JSON dans un dossier iCloud Drive choisi une fois sur chaque appareil
// (aucun abonnement développeur nécessaire). La fusion ne dépend pas de l'endroit où vit le fichier :
// un autre « SyncBackend » (CloudKit, serveur…) pourra remplacer le dossier sans toucher au reste.

// MARK: - Contenu synchronisé

struct SyncPodcast: Codable, Hashable {
    var title: String
    var feedURL: String
}

/// Ce qui voyage d'un appareil à l'autre. Jamais de musique ni de fichiers : seulement des listes.
struct SyncSnapshot: Codable, Equatable {
    var format = 1
    var stations: [Station] = []
    /// Adresses des radios favorites, dans l'ordre choisi.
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

    /// Les logos choisis dans les fichiers d'un appareil ne voyagent pas : seuls les liens web passent.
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

// MARK: - Fusion

/// Fusion à trois : ce qu'a l'appareil, ce qu'a le fichier partagé, et l'état commun lors de la dernière synchro.
/// Un ajout ou une suppression faits d'un seul côté sont repris ; si les deux côtés ont changé le même
/// élément, l'appareil garde sa version, et une modification l'emporte sur une suppression.
/// Sans état commun (toute première synchro de l'appareil), les deux listes sont réunies sans rien supprimer.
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
        // L'ordre du côté qui l'a changé, puis les éléments ajoutés de l'autre côté.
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

// MARK: - Où vivent les données partagées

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

/// Un endroit partagé par tous les appareils. Aujourd'hui un dossier iCloud Drive ; demain, peut‑être CloudKit.
protocol SyncBackend: Sendable {
    /// Identifiant stable, pour retrouver l'état de la dernière synchro avec cet endroit.
    var id: String { get }
    /// Nom affiché dans les réglages.
    var name: String { get }
    /// Toutes les versions présentes (plusieurs si iCloud a gardé des copies en conflit).
    func read() async throws -> [SyncSnapshot]
    /// Remplace le contenu partagé par la version fusionnée, et range les copies en conflit.
    func write(_ snapshot: SyncSnapshot) async throws
}

/// Un fichier « Player-synchro.json » dans un dossier choisi par l'utilisateur, par exemple iCloud Drive › Player.
struct FolderSyncBackend: SyncBackend {
    static let fileName = "Player-synchro.json"
    let folder: URL

    var id: String { "folder:" + folder.standardizedFileURL.path }
    var name: String { folder.lastPathComponent }
    private var file: URL { folder.appendingPathComponent(Self.fileName) }

    /// Le dossier mémorisé, s'il y en a un.
    static func restore() -> FolderSyncBackend? {
        guard let data = UserDefaults.standard.data(forKey: "sync-folder") else { return nil }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: data, options: [], relativeTo: nil, bookmarkDataIsStale: &stale) else { return nil }
        if stale { remember(url) }
        return FolderSyncBackend(folder: url)
    }

    /// Mémorise le dossier choisi (signet, pour y revenir après un redémarrage).
    @discardableResult
    static func remember(_ url: URL) -> Bool {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        #if os(macOS)
        let options: URL.BookmarkCreationOptions = []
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
            // Fichier présent dans iCloud mais pas encore sur cet appareil : on attend, pour ne rien écraser.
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
            // Versions en conflit gardées par iCloud pour le fichier principal.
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
            // Tout a été fusionné : les copies en conflit n'ont plus lieu d'être.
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

    /// « Player-synchro.json », et les copies « Player-synchro 2.json » qu'iCloud crée parfois.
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

// MARK: - Les données de l'app

/// Ce que la synchro lit et modifie dans l'app. Une version pour le Mac, une pour l'iPhone et l'iPad.
@MainActor
protocol SyncSource: AnyObject {
    /// Les listes sont chargées : avant, une liste vide voudrait dire « tout supprimé ».
    var isReady: Bool { get }
    func snapshot() -> SyncSnapshot
    func apply(_ snapshot: SyncSnapshot)
    /// Signale chaque changement local.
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

// MARK: - Chef d'orchestre

@MainActor
final class SyncCenter: ObservableObject {
    static let shared = SyncCenter()

    enum State: Equatable {
        case off, syncing, waiting
        case done(Date)
        case failed(String)
    }

    @Published private(set) var state: State = .off
    /// Nom du dossier choisi, nil si la synchro est désactivée.
    @Published private(set) var place: String?

    private var backend: SyncBackend?
    private var source: SyncSource?
    private var running = false, again = false
    private var bag: Set<AnyCancellable> = []
    private var timer: Timer?

    /// Lancé une fois, quand l'app a chargé ses listes.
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
        // Pour voir arriver les changements des autres appareils pendant que l'app est ouverte.
        timer = Timer.scheduledTimer(withTimeInterval: 90, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.schedule() }
        }
    }

    /// Choisit le dossier partagé, puis synchronise aussitôt.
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
            // Un appareil vide (nouvelle installation) récupère tout, sans rien effacer ailleurs.
            let base = local.isEmpty ? nil : loadBase(backend.id)
            var merged = local
            // Première synchro d'un appareil qui n'a que la sélection par défaut, jamais modifiée :
            // il compte comme vide et prend les listes des autres appareils, sans y ajouter la sélection.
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

    /// Les logos pris dans les fichiers de l'appareil restent en place quand la radio arrive d'ailleurs sans logo.
    static func keepingLocalLogos(_ list: [Station], local: [Station]) -> [Station] {
        let mine = Dictionary(local.map { ($0.url, $0.image) }, uniquingKeysWith: { a, _ in a })
        return list.map { s in
            var s = s
            if s.image.isEmpty, let own = mine[s.url], !own.isEmpty, !own.lowercased().hasPrefix("http") { s.image = own }
            return s
        }
    }

    // MARK: État de la dernière synchro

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

    /// État lisible, pour les réglages.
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

// MARK: - Réglages

/// Choix du dossier partagé et état de la synchro.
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
        // Présenté directement par UIKit : glissé dans une feuille SwiftUI, le sélecteur de Fichiers
        // plantait sur iPad. Un .fileImporter n'est pas possible ici, les réglages en ont déjà un.
        FolderPicker.present { sync.choose($0) }
        #endif
    }
}

#if os(iOS)
/// Sélecteur de dossier de l'app Fichiers (iCloud Drive, Sur mon iPhone…), présenté par-dessus
/// l'écran visible, en plein écran sur iPhone et en fenêtre sur iPad.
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

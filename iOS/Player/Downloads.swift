import Foundation

/// Morceaux et épisodes copiés dans l'iPhone, pour les écouter sans réseau.
/// Les fichiers sont rangés dans l'app (pas dans iCloud) ; l'index retient lequel correspond à quoi.
@MainActor
final class Downloads: ObservableObject {
    static let shared = Downloads()

    /// id du média → nom du fichier.
    @Published private(set) var files: [String: String] = [:]
    /// id du média → avancement (0…1) des téléchargements en cours.
    @Published private(set) var progress: [String: Double] = [:]
    @Published private(set) var lastError: String?

    private let key = "downloads-index"
    private var tasks: [String: Task<Void, Never>] = [:]

    static let folder: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        var url = base.appendingPathComponent("Hors ligne", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        // Pas de sauvegarde iCloud pour ces fichiers : ils se retéléchargent.
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
        return url
    }()

    private init() {
        files = UserDefaults.standard.dictionary(forKey: key) as? [String: String] ?? [:]
        // Oublie les fichiers disparus.
        files = files.filter { FileManager.default.fileExists(atPath: Self.folder.appendingPathComponent($0.value).path) }
    }

    func localURL(for id: String) -> URL? {
        guard let name = files[id] else { return nil }
        let url = Self.folder.appendingPathComponent(name)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func isDownloaded(_ id: String) -> Bool { localURL(for: id) != nil }
    func isDownloading(_ id: String) -> Bool { progress[id] != nil }

    /// Télécharge une liste (un album, un épisode), un fichier après l'autre.
    func download(_ items: [MediaItem]) {
        let todo = items.filter { $0.kind != .radio && !isDownloaded($0.id) && !isDownloading($0.id) }
        for item in todo { progress[item.id] = 0 }
        guard !todo.isEmpty else { return }
        let job = Task {
            for item in todo {
                guard !Task.isCancelled, progress[item.id] != nil else { continue }
                await fetch(item)
            }
        }
        for item in todo { tasks[item.id] = job }
    }

    private func fetch(_ item: MediaItem) async {
        defer { progress[item.id] = nil; tasks[item.id] = nil }
        guard let url = URL(string: item.streamURL) else { return }
        if url.isFileURL {
            // Morceau d'un dossier (iCloud Drive, Nextcloud…) : on le récupère puis on le copie dans l'app.
            let name = Naming.hash(item.id) + "-" + String(item.id.count) + "." + (url.pathExtension.isEmpty ? "mp3" : url.pathExtension)
            let dest = Self.folder.appendingPathComponent(name)
            let ok = await Task.detached { () -> Bool in
                guard let ready = FolderLibrary.materialize(url) else { return false }
                try? FileManager.default.removeItem(at: dest)
                return (try? FileManager.default.copyItem(at: ready, to: dest)) != nil
            }.value
            if ok { files[item.id] = name; save() } else { lastError = String(localized: "Impossible de copier \(item.title) dans l'iPhone.") }
            return
        }
        do {
            var req = URLRequest(url: url)
            Nextcloud.headers(for: url)?.forEach { req.setValue($1, forHTTPHeaderField: $0) }
            let (temp, response) = try await URLSession.shared.download(for: req)
            guard (response as? HTTPURLResponse)?.statusCode ?? 200 < 400 else {
                lastError = String(localized: "Téléchargement refusé pour \(item.title).")
                return
            }
            var ext = url.pathExtension
            if ext.isEmpty || ext.count > 5 { ext = response.suggestedFilename.map { ($0 as NSString).pathExtension } ?? "mp3" }
            if ext.isEmpty { ext = "mp3" }
            let name = Naming.hash(item.id) + "-" + String(item.id.count) + "." + ext
            let dest = Self.folder.appendingPathComponent(name)
            try? FileManager.default.removeItem(at: dest)
            try FileManager.default.moveItem(at: temp, to: dest)
            files[item.id] = name
            save()
        } catch {
            if !(error is CancellationError) { lastError = String(localized: "Impossible de télécharger \(item.title).") }
        }
    }

    func clearError() { lastError = nil }

    func cancel(_ ids: [String]) {
        for id in ids { progress[id] = nil }
    }

    func remove(_ ids: [String]) {
        for id in ids {
            if let name = files[id] { try? FileManager.default.removeItem(at: Self.folder.appendingPathComponent(name)) }
            files[id] = nil
        }
        save()
    }

    /// Place occupée par les fichiers hors ligne, en octets.
    var totalSize: Int64 {
        files.values.reduce(0) { total, name in
            let attrs = try? FileManager.default.attributesOfItem(atPath: Self.folder.appendingPathComponent(name).path)
            return total + ((attrs?[.size] as? NSNumber)?.int64Value ?? 0)
        }
    }

    func removeAll() {
        remove(Array(files.keys))
    }

    private func save() {
        UserDefaults.standard.set(files, forKey: key)
    }
}

import UIKit

/// Logos des radios et pochettes des titres : téléchargés une fois,
/// gardés en mémoire et dans le cache de l'app.
actor Artwork {
    static let shared = Artwork()
    private var memory: [String: UIImage] = [:]
    private var failed: Set<String> = []

    static let cacheFolder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Pochettes", isDirectory: true)

    func image(for station: Station) async -> UIImage? {
        await remote(station.image)
    }

    func remote(_ src: String) async -> UIImage? {
        if let img = memory[src] { return img }
        if failed.contains(src) { return nil }
        // Image d'un dossier de musique (iCloud Drive, Nextcloud…) : lue via l'app Fichiers.
        if src.hasPrefix("file://"), var url = URL(string: src) {
            // Image choisie dans Player (photothèque, Fichiers) : après une réinstallation depuis Xcode,
            // le dossier de l'app change d'adresse, on la retrouve donc par son nom.
            if src.contains("/Pochettes%20perso/") || src.contains("/Pochettes perso/") {
                url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                    .appendingPathComponent("Pochettes perso", isDirectory: true)
                    .appendingPathComponent(url.lastPathComponent)
            }
            let data = await Task.detached { FolderLibrary.read(url) }.value
            guard let data, let img = UIImage(data: data) else { failed.insert(src); return nil }
            memory[src] = img
            return img
        }
        guard src.hasPrefix("http") else { return nil }
        let file = Self.cacheFolder.appendingPathComponent(Naming.hash(src) + "-" + String(src.count) + ".img")
        var img: UIImage?
        if let data = try? Data(contentsOf: file), let cached = UIImage(data: data) {
            img = cached
        } else if let url = URL(string: src), Nextcloud.owns(url),
                  let data = await Nextcloud.download(url), let fresh = UIImage(data: data) {
            img = fresh
            try? FileManager.default.createDirectory(at: Self.cacheFolder, withIntermediateDirectories: true)
            try? data.write(to: file)
        } else if let data = await Net.download(src), let fresh = UIImage(data: data) {
            img = fresh
            try? FileManager.default.createDirectory(at: Self.cacheFolder, withIntermediateDirectories: true)
            try? data.write(to: file)
        }
        guard let img else { failed.insert(src); return nil }
        if memory.count > 300 { memory.removeAll(keepingCapacity: true) }
        memory[src] = img
        return img
    }

    func retryFailures() { failed.removeAll() }

    /// Oublie une image remplacée (nouvelle pochette enregistrée au même endroit).
    func forget(_ src: String) {
        memory[src] = nil
        failed.remove(src)
        let file = Self.cacheFolder.appendingPathComponent(Naming.hash(src) + "-" + String(src.count) + ".img")
        try? FileManager.default.removeItem(at: file)
    }
}

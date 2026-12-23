import UIKit

/// Radio logos and track artwork: downloaded once,
/// kept in memory and in the app's cache.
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
        // Image from a music folder (iCloud Drive, Nextcloud…): read through the Files app.
        if src.hasPrefix("file://"), var url = URL(string: src) {
            // Image picked in Player (photo library, Files): after a reinstall from Xcode,
            // the app's folder changes address, so we find the image by its name.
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
        guard let img else {
            // A request given up because its view went away says nothing about the image.
            if !Task.isCancelled { failed.insert(src) }
            return nil
        }
        if memory.count > 300 { memory.removeAll(keepingCapacity: true) }
        memory[src] = img
        return img
    }

    func retryFailures() { failed.removeAll() }

    /// Forgets a replaced image (new cover saved at the same place).
    func forget(_ src: String) {
        memory[src] = nil
        failed.remove(src)
        let file = Self.cacheFolder.appendingPathComponent(Naming.hash(src) + "-" + String(src.count) + ".img")
        try? FileManager.default.removeItem(at: file)
    }
}

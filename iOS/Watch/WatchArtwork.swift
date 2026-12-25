import ImageIO
import UIKit

/// Logos of the radio stations and covers, reduced to the size of the watch and kept in its cache.
actor WatchArtwork {
    static let shared = WatchArtwork()
    private var memory: [String: UIImage] = [:]
    private var failed: Set<String> = []

    /// Pixels: enough for the player screen, the largest place where a logo is shown.
    private static let side = 240
    private static let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Logos", isDirectory: true)

    func image(_ src: String) async -> UIImage? {
        if let img = memory[src] { return img }
        // Cover of an album kept on the watch.
        if src.hasPrefix("file:"), let url = URL(string: src) {
            guard let data = try? Data(contentsOf: url), let img = Self.thumbnail(data) else { return nil }
            remember(img, for: src)
            return img
        }
        guard src.hasPrefix("http"), !failed.contains(src) else { return nil }
        let file = Self.folder.appendingPathComponent(Naming.hash(src) + "-" + String(src.count) + ".png")
        if let data = try? Data(contentsOf: file), let img = UIImage(data: data) {
            remember(img, for: src)
            return img
        }
        guard let data = await Net.download(src), let img = Self.thumbnail(data) else {
            // A request given up because its row went away says nothing about the image.
            if !Task.isCancelled { failed.insert(src) }
            return nil
        }
        try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        try? img.pngData()?.write(to: file)
        remember(img, for: src)
        return img
    }

    /// The watch has little memory: the files stay in the cache folder.
    private func remember(_ img: UIImage, for src: String) {
        if memory.count >= 60 { memory.removeAll(keepingCapacity: true) }
        memory[src] = img
    }

    func retryFailures() { failed.removeAll() }

    /// Decoded straight at the small size: some logos are several thousand pixels wide.
    private static func thumbnail(_ data: Data) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                       kCGImageSourceThumbnailMaxPixelSize: side] as [CFString: Any]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary).map { UIImage(cgImage: $0) }
    }
}

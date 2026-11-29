import AppKit

/// Pochettes des stations : réutilise le cache Music/Radios/logos de la webapp,
/// télécharge ce qui manque et garde tout en mémoire.
actor Artwork {
    static let shared = Artwork()
    private var memory: [String: NSImage] = [:]
    private var failed: Set<String> = []

    func image(for station: Station) async -> NSImage? {
        let src = station.image
        guard !src.isEmpty else { return nil }
        if let img = memory[src] { return img }
        if failed.contains(src) { return nil }

        var img: NSImage?
        if src.hasPrefix("file://"), let url = URL(string: src) {
            img = NSImage(contentsOf: url)
        } else if src.hasPrefix("http") {
            let file = Paths.logos.appendingPathComponent(
                "\(Naming.slug(station.title))-\(Naming.hash(src)).img")
            if let data = try? Data(contentsOf: file), let cached = NSImage(data: data) {
                img = cached
            } else if let data = await Self.download(src), let fresh = NSImage(data: data) {
                img = fresh
                try? FileManager.default.createDirectory(at: Paths.logos, withIntermediateDirectories: true)
                try? data.write(to: file)
            }
        }
        if let img { memory[src] = img } else { failed.insert(src) }
        return img
    }

    /// Image distante (pochettes d'albums Plex, de podcasts, de titres) ou locale,
    /// gardée en mémoire et sur disque comme les logos des radios.
    func remote(_ src: String) async -> NSImage? {
        if let img = memory[src] { return img }
        if failed.contains(src) { return nil }
        var img: NSImage?
        if src.hasPrefix("file://") {
            if let url = URL(string: src) { img = NSImage(contentsOf: url) }
        } else {
            let file = Self.imageCache.appendingPathComponent(Naming.hash(src) + "-" + String(src.count) + ".img")
            if let data = try? Data(contentsOf: file), let cached = NSImage(data: data) {
                img = cached
            } else if let data = await Self.download(src), let fresh = NSImage(data: data) {
                img = fresh
                try? FileManager.default.createDirectory(at: Self.imageCache, withIntermediateDirectories: true)
                try? data.write(to: file)
            }
        }
        guard let img else { failed.insert(src); return nil }
        if memory.count > 600 { memory.removeAll(keepingCapacity: true) }
        memory[src] = img
        return img
    }

    /// Oublie un échec, pour réessayer (serveur de nouveau connecté).
    func retryFailures() { failed.removeAll() }

    static let imageCache = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("net.utopiaz.player/Pochettes", isDirectory: true)

    static func download(_ src: String) async -> Data? {
        guard let url = URL(string: src) else { return nil }
        var req = URLRequest(url: url, timeoutInterval: 15)
        req.setValue("Mozilla/5.0 (Macintosh) Player/1.0", forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode ?? 200 < 400 else { return nil }
        return data
    }
}

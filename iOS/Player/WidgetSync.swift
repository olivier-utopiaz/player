import SwiftUI
import UIKit
import WidgetKit

/// Tient les widgets à jour : favoris, logo, lecture en cours.
@MainActor
final class WidgetSync {
    static let shared = WidgetSync()
    private var pending: Task<Void, Never>?
    private var lastWritten: WidgetBridge.Snapshot?

    /// Regroupe les changements rapprochés en une seule mise à jour.
    func update() {
        pending?.cancel()
        pending = Task {
            try? await Task.sleep(nanoseconds: 800_000_000)
            guard !Task.isCancelled else { return }
            await write()
        }
    }

    private func write() async {
        guard let folder = WidgetBridge.folder else { return }
        let store = StationStore.shared
        let engine = AudioEngine.shared
        var snap = WidgetBridge.Snapshot()

        for s in store.favoriteStations.prefix(8) {
            let name = "logo-" + Naming.hash(s.url) + ".png"
            let file = folder.appendingPathComponent(name)
            var logo: String?
            if FileManager.default.fileExists(atPath: file.path) {
                logo = name
            } else if let img = await Artwork.shared.image(for: s), let png = Self.thumbnail(img, side: 160)?.pngData() {
                try? png.write(to: file)
                logo = name
            }
            snap.favorites.append(.init(title: s.cleanTitle, url: s.url, logo: logo, hue: Self.hue(for: s.title)))
        }

        if let c = engine.current {
            var art: String?
            if let img = engine.cover, let jpg = Self.thumbnail(img, side: 300)?.jpegData(compressionQuality: 0.85) {
                art = "pochette.jpg"
                try? jpg.write(to: folder.appendingPathComponent("pochette.jpg"))
            }
            let progress = c.kind == .radio || engine.duration <= 0 ? nil : min(1, engine.position / engine.duration)
            snap.now = .init(title: engine.track?.title ?? c.title,
                             subtitle: engine.track?.artist ?? c.subtitle,
                             kind: c.kind.rawValue, isPlaying: engine.isPlaying, progress: progress,
                             remaining: progress == nil ? nil : max(0, engine.duration - engine.position), art: art)
        }
        guard snap.favorites != lastWritten?.favorites || snap.now != lastWritten?.now else { return }
        lastWritten = snap
        WidgetBridge.write(snap)
        WidgetCenter.shared.reloadAllTimelines()
    }

    private static func thumbnail(_ img: UIImage, side: CGFloat) -> UIImage? {
        let size = CGSize(width: side, height: side)
        let r = UIGraphicsImageRenderer(size: size)
        return r.image { _ in
            let scale = max(side / img.size.width, side / img.size.height)
            let w = img.size.width * scale, h = img.size.height * scale
            img.draw(in: CGRect(x: (side - w) / 2, y: (side - h) / 2, width: w, height: h))
        }
    }

    /// Même teinte que les vignettes sans logo de l'app.
    private static func hue(for name: String) -> Double {
        let hues: [Double] = [0.93, 0.08, 0.78, 0.66, 0.5, 0.0, 0.6, 0.42]
        let n = name.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF }
        return hues[n % hues.count]
    }
}

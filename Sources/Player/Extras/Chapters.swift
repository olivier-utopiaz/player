import AVFoundation
import SwiftUI

/// An episode chapter: start (in seconds), title, and optional image and link.
struct Chapter: Codable, Hashable, Identifiable {
    var start: Double
    var title: String
    var image: String?
    var link: String?
    var id: Double { start }
}

enum Chapters {
    /// Chapters of an episode: those from the feed (Podlove or Podcasting 2.0), otherwise those from the file.
    static func load(for item: MediaItem, asset: AVAsset?) async -> [Chapter] {
        if let list = item.chapters, !list.isEmpty { return list }
        if let src = item.chaptersURL, let data = await Artwork.download(src), let list = parseJSON(data), !list.isEmpty { return list }
        if let asset { return await embedded(asset) }
        return []
    }

    /// Podcasting 2.0 JSON format: {"chapters": [{"startTime": 0, "title": "…", "img": "…", "url": "…"}]}
    static func parseJSON(_ data: Data) -> [Chapter]? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = json["chapters"] as? [[String: Any]] else { return nil }
        return list.compactMap { c in
            guard let start = (c["startTime"] as? Double) ?? (c["startTime"] as? Int).map(Double.init) else { return nil }
            if c["toc"] as? Bool == false { return nil }
            return Chapter(start: start, title: c["title"] as? String ?? "", image: c["img"] as? String, link: c["url"] as? String)
        }
        .sorted { $0.start < $1.start }
    }

    /// Chapters written in the file (AAC, M4A).
    static func embedded(_ asset: AVAsset) async -> [Chapter] {
        guard let locales = try? await asset.load(.availableChapterLocales), !locales.isEmpty,
              let groups = try? await asset.loadChapterMetadataGroups(withTitleLocale: locales[0], containingItemsWithCommonKeys: [.commonKeyTitle])
        else { return [] }
        var out: [Chapter] = []
        for g in groups {
            var title = ""
            if let t = g.items.first(where: { $0.commonKey == .commonKeyTitle }), let v = try? await t.load(.stringValue) {
                title = v
            }
            out.append(Chapter(start: g.timeRange.start.seconds, title: title))
        }
        return out
    }

    static func current(in list: [Chapter], at position: Double) -> Chapter? {
        list.last { $0.start <= position + 0.5 }
    }
}


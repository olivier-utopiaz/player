import Foundation

/// Podcast covers found online: the Apple Podcasts directory first, then Deezer.
/// Two free sources with no key; large images are requested directly (1400 px at Apple).
enum PodcastArt {
    /// All the suggestions, for manual selection.
    static func candidates(_ query: String) async -> [CoverResult] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return [] }
        async let a = apple(q)
        async let d = deezer(q)
        return await (a + d).map { r in
            CoverResult(url: r.image, thumb: r.thumb, label: [r.title, r.author].filter { !$0.isEmpty }.joined(separator: " · ") + " (\(r.source))")
        }
    }

    /// The best image found automatically: a matching name, Apple then Deezer.
    static func best(title: String) async -> String? {
        for source in [apple, deezer] as [(String) async -> [Hit]] {
            if let h = await source(title).first(where: { sameTitle($0.title, title) }) { return h.image }
        }
        return nil
    }

    struct Hit {
        let image: String
        let thumb: String
        let title: String
        let author: String
        let source: String
    }

    static func apple(_ q: String) async -> [Hit] {
        var c = URLComponents(string: "https://itunes.apple.com/search")!
        c.queryItems = [URLQueryItem(name: "term", value: q), URLQueryItem(name: "media", value: "podcast"),
                        URLQueryItem(name: "country", value: "FR"), URLQueryItem(name: "limit", value: "16")]
        guard let src = c.url?.absoluteString, let data = await Artwork.download(src),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = json["results"] as? [[String: Any]] else { return [] }
        return list.compactMap { r in
            guard let art = (r["artworkUrl600"] as? String) ?? (r["artworkUrl100"] as? String) else { return nil }
            return Hit(image: sized(art, 1400), thumb: sized(art, 300), title: r["collectionName"] as? String ?? "",
                       author: r["artistName"] as? String ?? "", source: "Apple Podcasts")
        }
    }

    static func deezer(_ q: String) async -> [Hit] {
        var c = URLComponents(string: "https://api.deezer.com/search/podcast")!
        c.queryItems = [URLQueryItem(name: "q", value: q), URLQueryItem(name: "limit", value: "8")]
        guard let src = c.url?.absoluteString, let data = await Artwork.download(src),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = json["data"] as? [[String: Any]] else { return [] }
        return list.compactMap { r in
            guard let xl = (r["picture_xl"] as? String) ?? (r["picture_big"] as? String), !xl.isEmpty else { return nil }
            return Hit(image: xl, thumb: r["picture_medium"] as? String ?? xl, title: r["title"] as? String ?? "",
                       author: "", source: "Deezer")
        }
    }

    /// Apple images exist in several sizes: just change "600x600bb" in the URL.
    static func sized(_ url: String, _ side: Int) -> String {
        url.replacingOccurrences(of: #"/\d+x\d+(bb)?\.(jpg|png|webp)$"#, with: "/\(side)x\(side)bb.jpg", options: .regularExpression)
    }
}

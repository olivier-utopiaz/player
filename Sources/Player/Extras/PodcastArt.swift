import Foundation

/// Pochettes de podcasts trouvées en ligne : l'annuaire Apple Podcasts d'abord, puis Deezer.
/// Deux sources gratuites et sans clé ; les grandes images sont demandées directement (1400 px chez Apple).
enum PodcastArt {
    /// Toutes les propositions, pour le choix manuel.
    static func candidates(_ query: String) async -> [CoverResult] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return [] }
        async let a = apple(q)
        async let d = deezer(q)
        return await (a + d).map { r in
            CoverResult(url: r.image, thumb: r.thumb, label: [r.title, r.author].filter { !$0.isEmpty }.joined(separator: " · ") + " (\(r.source))")
        }
    }

    /// La meilleure image trouvée toute seule : un nom qui correspond, Apple puis Deezer.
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

    /// Les images d'Apple existent en plusieurs tailles : il suffit de changer « 600x600bb » dans l'adresse.
    static func sized(_ url: String, _ side: Int) -> String {
        url.replacingOccurrences(of: #"/\d+x\d+(bb)?\.(jpg|png|webp)$"#, with: "/\(side)x\(side)bb.jpg", options: .regularExpression)
    }
}

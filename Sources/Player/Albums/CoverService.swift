import Foundation

/// Va chercher en ligne la pochette d'un album qui n'en a pas :
/// d'abord dans l'annuaire d'Apple Music, puis dans MusicBrainz (Cover Art Archive).
enum CoverService {
    static func find(artist: String, album: String) async -> String? {
        // Apple Music, Deezer puis MusicBrainz, avec des noms nettoyés (B.O, [FLAC], Deluxe…).
        if let url = await CoverCascade.best(artist: artist, album: album) { return url }
        if let url = await itunes(artist: artist, album: album) { return url }
        return await musicBrainz(artist: artist, album: album)
    }

    /// Compare sans accents, sans casse et sans ponctuation.
    static func fold(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR"))
            .replacingOccurrences(of: "[^a-z0-9]+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }

    private static func itunes(artist: String, album: String) async -> String? {
        var c = URLComponents(string: "https://itunes.apple.com/search")!
        c.queryItems = [URLQueryItem(name: "term", value: "\(artist) \(album)"), URLQueryItem(name: "entity", value: "album"),
                        URLQueryItem(name: "limit", value: "10"), URLQueryItem(name: "country", value: "FR")]
        guard let src = c.url?.absoluteString, let data = await Artwork.download(src),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let results = json["results"] as? [[String: Any]] else { return nil }
        let a = fold(artist), t = fold(album)
        let match = results.first { r in
            let ra = fold(r["artistName"] as? String ?? ""), rt = fold(r["collectionName"] as? String ?? "")
            let artistOK = a.isEmpty || ra.contains(a) || a.contains(ra)
            let albumOK = rt.contains(t) || t.contains(rt)
            return artistOK && albumOK && !rt.isEmpty
        }
        guard let art = match?["artworkUrl100"] as? String else { return nil }
        return art.replacingOccurrences(of: "100x100", with: "600x600")
    }

    private static func musicBrainz(artist: String, album: String) async -> String? {
        let q = "releasegroup:\"\(album)\" AND artist:\"\(artist)\""
        var c = URLComponents(string: "https://musicbrainz.org/ws/2/release-group/")!
        c.queryItems = [URLQueryItem(name: "query", value: q), URLQueryItem(name: "fmt", value: "json"),
                        URLQueryItem(name: "limit", value: "3")]
        guard let src = c.url?.absoluteString, let data = await Artwork.download(src),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let groups = json["release-groups"] as? [[String: Any]] else { return nil }
        for g in groups {
            guard let id = g["id"] as? String, (g["score"] as? Int ?? 0) >= 90 else { continue }
            let url = "https://coverartarchive.org/release-group/\(id)/front-500"
            if await Artwork.shared.remote(url) != nil { return url }
        }
        return nil
    }
}

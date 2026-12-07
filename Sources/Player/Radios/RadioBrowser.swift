import Foundation

/// A radio station found in the worldwide radio-browser.info directory.
struct RadioResult: Identifiable, Hashable {
    var id: String
    var name: String
    var url: String
    var favicon: String
    var country: String
    var tags: [String]
    var codec: String
    var bitrate: Int

    var station: Station {
        Station(title: name, url: url, group: "Mes ajouts", style: tags.first?.capitalized ?? "", image: favicon)
    }

    var details: String {
        var parts: [String] = []
        if !country.isEmpty { parts.append(country) }
        if !tags.isEmpty { parts.append(tags.prefix(3).joined(separator: ", ")) }
        if !codec.isEmpty { parts.append(bitrate > 0 ? "\(codec) \(bitrate)k" : codec) }
        return parts.joined(separator: " · ")
    }
}

enum RadioBrowser {
    private static let servers = ["de1", "nl1", "at1", "fi1"]

    static func search(_ query: String) async -> [RadioResult] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return [] }
        var results = await fetch(field: "name", value: q)
        if results.count < 10 {
            for r in await fetch(field: "tag", value: q.lowercased()) where !results.contains(where: { $0.url == r.url }) {
                results.append(r)
            }
        }
        return results
    }

    private static func fetch(field: String, value: String) async -> [RadioResult] {
        for host in servers {
            var c = URLComponents(string: "https://\(host).api.radio-browser.info/json/stations/search")!
            c.queryItems = [
                URLQueryItem(name: field, value: value), URLQueryItem(name: "limit", value: "40"),
                URLQueryItem(name: "hidebroken", value: "true"), URLQueryItem(name: "order", value: "clickcount"),
                URLQueryItem(name: "reverse", value: "true")
            ]
            guard let src = c.url?.absoluteString, let data = await Artwork.download(src),
                  let list = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { continue }
            return list.compactMap { d in
                guard let id = d["stationuuid"] as? String,
                      let name = (d["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else { return nil }
                let resolved = (d["url_resolved"] as? String) ?? ""
                let url = resolved.isEmpty ? ((d["url"] as? String) ?? "") : resolved
                guard !url.isEmpty else { return nil }
                let tags = ((d["tags"] as? String) ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                return RadioResult(id: id, name: name, url: url, favicon: (d["favicon"] as? String) ?? "",
                                   country: (d["country"] as? String) ?? "", tags: tags,
                                   codec: (d["codec"] as? String) ?? "", bitrate: (d["bitrate"] as? Int) ?? 0)
            }
        }
        return []
    }
}

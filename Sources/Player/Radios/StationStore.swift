import AppKit
import UniformTypeIdentifiers

/// Lit la playlist XSPF de VLC (et de la webapp) pour en tirer les stations.
@MainActor
final class StationStore: ObservableObject {
    @Published private(set) var stations: [Station] = []
    @Published private(set) var loadError: String?
    @Published private(set) var saveError: String?
    /// Nom de la playlist, repris du fichier (VLC l'affiche).
    private var playlistTitle = "Mes radios"

    /// Groupes dans l'ordre de la playlist.
    var groups: [String] {
        var seen: [String] = []
        for s in stations where !seen.contains(s.group) { seen.append(s.group) }
        return seen
    }

    /// Un groupe « pays » a des styles (ex. Angleterre · Soul).
    func isCountry(_ group: String) -> Bool {
        stations.contains { $0.group == group && !$0.style.isEmpty }
    }

    func styles(in group: String, among list: [Station]) -> [String] {
        var seen: [String] = []
        for s in list where s.group == group && !seen.contains(s.style) { seen.append(s.style) }
        return seen
    }

    func load() {
        // Tout premier lancement : la sélection de radios et de podcasts par défaut est copiée.
        DefaultSelection.installIfNeeded()
        // Pas de playlist (sélection par défaut absente ou déjà traitée) : la liste est vide.
        guard FileManager.default.fileExists(atPath: Paths.playlist.path) else {
            stations = []; loadError = nil; return
        }
        do {
            let data = try Data(contentsOf: Paths.playlist)
            if let text = String(data: data, encoding: .utf8),
               let r = text.range(of: #"<title>([^<]*)</title>"#, options: .regularExpression) {
                let t = String(text[r]).replacingOccurrences(of: "<title>", with: "").replacingOccurrences(of: "</title>", with: "")
                if !t.isEmpty { playlistTitle = t.replacingOccurrences(of: "&#39;", with: "'").replacingOccurrences(of: "&amp;", with: "&") }
            }
            var seen = Set<String>()
            let parsed = XSPFParser.parse(data).filter { seen.insert($0.url).inserted }
            stations = parsed
            loadError = nil
        } catch {
            loadError = String(localized: "Impossible de lire \(Paths.playlist.path)")
        }
    }

    // MARK: Ajouter, modifier, supprimer

    func add(_ s: Station) {
        stations.removeAll { $0.url == s.url }
        stations.append(s)
        save()
    }

    func update(_ old: Station, with new: Station) {
        guard let i = stations.firstIndex(where: { $0.url == old.url }) else { add(new); return }
        stations[i] = new
        if old.url != new.url { AppSettings.shared.renameFavorite(from: old.url, to: new.url) }
        save()
    }

    func delete(_ s: Station) {
        stations.removeAll { $0.url == s.url }
        save()
    }

    /// Remplace toute la liste (synchro avec les autres appareils).
    func replaceAll(_ list: [Station]) {
        guard list != stations else { return }
        stations = list
        save()
    }

    /// Importe une playlist de radios (.xspf de VLC, .m3u ou .m3u8). Renvoie le nombre de radios ajoutées.
    @discardableResult
    func importPlaylist() -> Int {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = ["xspf", "m3u", "m3u8"].compactMap { UTType(filenameExtension: $0) }
        panel.allowsMultipleSelection = true
        panel.prompt = "Importer".loc
        panel.message = "Choisis une playlist de radios : .xspf (VLC), .m3u ou .m3u8.".loc
        guard panel.runModal() == .OK else { return 0 }
        var added = 0
        for url in panel.urls {
            guard let data = try? Data(contentsOf: url) else { continue }
            let list: [Station]
            if url.pathExtension.lowercased() == "xspf" {
                list = XSPFParser.parse(data)
            } else {
                let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) ?? ""
                list = M3UParser.parse(text)
            }
            for s in list where !stations.contains(where: { $0.url == s.url }) {
                stations.append(s)
                added += 1
            }
        }
        if added > 0 { save() }
        return added
    }

    /// Réécrit la playlist XSPF (VLC, webapp) et la M3U, stations regroupées par catégorie puis style.
    private func save() {
        var ordered: [Station] = []
        for g in groups {
            let inGroup = stations.filter { $0.group == g }
            var styles: [String] = []
            for s in inGroup where !styles.contains(s.style) { styles.append(s.style) }
            for st in styles { ordered += inGroup.filter { $0.style == st } }
        }
        stations = ordered
        let fm = FileManager.default
        try? fm.createDirectory(at: Paths.playlist.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fm.fileExists(atPath: Paths.playlist.path), !fm.fileExists(atPath: Paths.backup.path) {
            try? fm.copyItem(at: Paths.playlist, to: Paths.backup)
        }
        do {
            try PlaylistWriter.xspf(ordered, title: playlistTitle).write(to: Paths.playlist, atomically: true, encoding: .utf8)
            try PlaylistWriter.m3u(ordered, title: playlistTitle).write(to: Paths.m3u, atomically: true, encoding: .utf8)
            saveError = nil
        } catch {
            saveError = String(localized: "Impossible d'enregistrer la playlist : \(error.localizedDescription)")
        }
    }
}

/// Écrit les playlists dans le même format que celles d'origine.
enum PlaylistWriter {
    static func esc(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&#39;")
    }

    private static func blocks(_ list: [Station]) -> [(group: String, style: String, items: [(Int, Station)])] {
        var out: [(group: String, style: String, items: [(Int, Station)])] = []
        for (i, s) in list.enumerated() {
            if let last = out.last, last.group == s.group, last.style == s.style {
                out[out.count - 1].items.append((i, s))
            } else {
                out.append((s.group, s.style, [(i, s)]))
            }
        }
        return out
    }

    static func xspf(_ list: [Station], title: String) -> String {
        let vlc = "http://www.videolan.org/vlc/playlist/0"
        var x = """
        <?xml version="1.0" encoding="UTF-8"?>
        <playlist xmlns="http://xspf.org/ns/0/" xmlns:vlc="http://www.videolan.org/vlc/playlist/ns/0/" version="1">
          <title>\(esc(title))</title>
          <trackList>

        """
        for (i, s) in list.enumerated() {
            let note = s.style.isEmpty ? s.group : "\(s.group) · \(s.style)"
            x += "    <track>\n"
            x += "      <location>\(esc(s.url))</location>\n"
            x += "      <title>\(esc(s.title))</title>\n"
            if !s.image.isEmpty { x += "      <image>\(esc(s.image))</image>\n" }
            x += "      <annotation>\(esc(note))</annotation>\n"
            x += "      <extension application=\"\(vlc)\"><vlc:id>\(i)</vlc:id></extension>\n"
            x += "    </track>\n"
        }
        x += "  </trackList>\n  <extension application=\"\(vlc)\">\n"
        var groups: [String] = []
        for s in list where !groups.contains(s.group) { groups.append(s.group) }
        let all = blocks(list)
        for g in groups {
            x += "    <vlc:node title=\"\(esc(g))\">\n"
            for b in all where b.group == g {
                let items = b.items.map { "<vlc:item tid=\"\($0.0)\"/>" }.joined()
                x += b.style.isEmpty ? "      \(items)\n" : "      <vlc:node title=\"\(esc(b.style))\">\(items)</vlc:node>\n"
            }
            x += "    </vlc:node>\n"
        }
        x += "  </extension>\n</playlist>\n"
        return x
    }

    static func m3u(_ list: [Station], title: String) -> String {
        var m = "#EXTM3U\n#PLAYLIST:\(title)\n"
        for b in blocks(list) {
            m += "\n#EXTGRP:\(b.style.isEmpty ? b.group : "\(b.group) / \(b.style)")\n"
            for (_, s) in b.items {
                let logo = s.image.isEmpty ? "" : " tvg-logo=\"\(s.image)\""
                m += "#EXTINF:-1\(logo),\(s.title)\n\(s.url)\n"
            }
        }
        return m
    }
}

/// Lecteur XSPF minimal : location, title, annotation (« groupe · style »), image.
final class XSPFParser: NSObject, XMLParserDelegate {
    private var result: [Station] = []
    private var current: [String: String]?
    private var text = ""

    static func parse(_ data: Data) -> [Station] {
        let delegate = XSPFParser()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.parse()
        return delegate.result
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        if elementName == "track" { current = [:] }
        text = ""
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        text += string
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?) {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if current != nil, ["location", "title", "annotation", "image"].contains(elementName) {
            current?[elementName] = value
        }
        if elementName == "track", let c = current {
            let annotation = c["annotation"] ?? "Radios"
            var group = annotation, style = ""
            if let r = annotation.range(of: " · ", options: .backwards) {
                group = String(annotation[..<r.lowerBound])
                style = String(annotation[r.upperBound...])
            }
            if let url = c["location"], let title = c["title"], !url.isEmpty, !title.isEmpty {
                result.append(Station(title: title, url: url, group: group, style: style, image: c["image"] ?? ""))
            }
            current = nil
        }
        text = ""
    }
}

/// Lecteur M3U étendu : #EXTINF (titre, tvg-logo, group-title) et #EXTGRP.
enum M3UParser {
    static func parse(_ text: String) -> [Station] {
        var out: [Station] = []
        var title = "", logo = "", group = "Importées"
        for raw in text.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("#EXTGRP:") {
                group = String(line.dropFirst(8))
            } else if line.hasPrefix("#EXTINF") {
                title = line.components(separatedBy: ",").dropFirst().joined(separator: ",").trimmingCharacters(in: .whitespaces)
                logo = ""
                if let r = line.range(of: #"tvg-logo="[^"]*""#, options: .regularExpression) {
                    logo = String(line[r].dropFirst(10).dropLast())
                }
                if let g = line.range(of: #"group-title="[^"]*""#, options: .regularExpression) {
                    group = String(line[g].dropFirst(13).dropLast())
                }
            } else if !line.isEmpty, !line.hasPrefix("#"), line.contains("://") {
                let parts = group.components(separatedBy: " / ")
                out.append(Station(title: title.isEmpty ? line : title, url: line, group: parts[0],
                                   style: parts.count > 1 ? parts[1] : "", image: logo))
                title = ""; logo = ""
            }
        }
        return out
    }
}

import Foundation

/// Une station de radio, telle que décrite dans la playlist XSPF (format de VLC).
struct Station: Identifiable, Hashable, Codable {
    var title: String
    var url: String
    var group: String
    var style: String
    var image: String

    var id: String { url }

    /// Nom sans la mention technique « (AAC 192k) », « (MP3 128k) »…
    var cleanTitle: String {
        title.replacingOccurrences(of: #"\s*\((AAC|MP3)[^)]*\)"#, with: "",
                                   options: [.regularExpression, .caseInsensitive])
    }

    /// Nom court pour les vignettes sans pochette.
    var shortTitle: String {
        cleanTitle.replacingOccurrences(of: "France Musique - ", with: "")
    }
}

/// Emplacements des radios, partagés avec VLC (Musique › Radios).
enum Paths {
    static let radios = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Music/Radios", isDirectory: true)
    static var logos: URL { radios.appendingPathComponent("logos", isDirectory: true) }
    static var m3u: URL { playlist.deletingPathExtension().appendingPathExtension("m3u") }
    static var backup: URL {
        playlist.deletingLastPathComponent()
            .appendingPathComponent(playlist.deletingPathExtension().lastPathComponent + ".avant-player.xspf")
    }

    /// La playlist utilisée : celle choisie, sinon radios.xspf, sinon la playlist XSPF déjà présente
    /// dans Musique › Radios. Au tout premier lancement, radios.xspf reçoit la sélection par défaut.
    static var playlist: URL {
        let d = UserDefaults.standard
        if let p = d.string(forKey: "playlist-path") { return URL(fileURLWithPath: p) }
        let fm = FileManager.default
        var chosen = radios.appendingPathComponent("radios.xspf")
        if !fm.fileExists(atPath: chosen.path), let names = try? fm.contentsOfDirectory(atPath: radios.path) {
            let found = names.filter { $0.hasSuffix(".xspf") && !$0.contains("sauvegarde") && !$0.contains("avant-player") }.sorted()
            if let f = found.first { chosen = radios.appendingPathComponent(f) }
        }
        d.set(chosen.path, forKey: "playlist-path")
        return chosen
    }
}

/// Mêmes règles que la webapp, pour réutiliser les logos déjà téléchargés dans Music/Radios/logos.
enum Naming {
    static func slug(_ s: String) -> String {
        let folded = String(String.UnicodeScalarView(
            s.decomposedStringWithCanonicalMapping.unicodeScalars.filter { !(0x300...0x36F).contains($0.value) }
        )).lowercased()
        let dashed = folded.replacingOccurrences(of: "[^a-z0-9]+", with: "-", options: .regularExpression)
        return dashed.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
    }

    /// djb2 identique à la fonction hsh() de la webapp.
    static func hash(_ s: String) -> String {
        var h: UInt32 = 5381
        for scalar in s.unicodeScalars {
            let v = scalar.value
            let code: UInt32 = v <= 0xFFFF ? v : 0xD800 + ((v - 0x10000) >> 10)
            h = UInt32(truncatingIfNeeded: UInt64(h) &* 33) ^ code
        }
        return String(h, radix: 36)
    }
}

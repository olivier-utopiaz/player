import Foundation

/// A radio station, as described in the XSPF playlist (VLC's format).
struct Station: Identifiable, Hashable, Codable {
    var title: String
    var url: String
    var group: String
    var style: String
    var image: String

    var id: String { url }

    /// Name without the technical mention "(AAC 192k)", "(MP3 128k)"…
    var cleanTitle: String {
        title.replacingOccurrences(of: #"\s*\((AAC|MP3)[^)]*\)"#, with: "",
                                   options: [.regularExpression, .caseInsensitive])
    }

    /// Short name for thumbnails without artwork.
    var shortTitle: String {
        cleanTitle.replacingOccurrences(of: "France Musique - ", with: "")
    }
}

/// Radio station locations, shared with VLC (Musique › Radios).
enum Paths {
    static let radios = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Music/Radios", isDirectory: true)
    static var logos: URL { radios.appendingPathComponent("logos", isDirectory: true) }
    static var m3u: URL { playlist.deletingPathExtension().appendingPathExtension("m3u") }
    static var backup: URL {
        playlist.deletingLastPathComponent()
            .appendingPathComponent(playlist.deletingPathExtension().lastPathComponent + ".avant-player.xspf")
    }

    /// The playlist in use: the chosen one, otherwise radios.xspf, otherwise the XSPF playlist already present
    /// in Musique › Radios. On the very first launch, radios.xspf receives the default selection.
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

/// Same rules as the webapp, to reuse the logos already downloaded in Music/Radios/logos.
enum Naming {
    static func slug(_ s: String) -> String {
        let folded = String(String.UnicodeScalarView(
            s.decomposedStringWithCanonicalMapping.unicodeScalars.filter { !(0x300...0x36F).contains($0.value) }
        )).lowercased()
        let dashed = folded.replacingOccurrences(of: "[^a-z0-9]+", with: "-", options: .regularExpression)
        return dashed.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
    }

    /// djb2, identical to the webapp's hsh() function.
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

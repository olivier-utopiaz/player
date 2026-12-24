import Foundation

// Also compiled into the Apple Watch app.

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

    /// Readable category: "Angleterre · Soul" or "FIP".
    var subtitle: String { style.isEmpty ? group : "\(group) · \(style)" }

    /// Initials for thumbnails without a logo.
    var initials: String {
        let words = cleanTitle.split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        let letters = words.prefix(2).compactMap { $0.first }.map { String($0) }
        return letters.joined().uppercased()
    }
}

/// Same rules as the Mac version for naming cached logos.
enum Naming {
    static func slug(_ s: String) -> String {
        let folded = String(String.UnicodeScalarView(
            s.decomposedStringWithCanonicalMapping.unicodeScalars.filter { !(0x300...0x36F).contains($0.value) }
        )).lowercased()
        let dashed = folded.replacingOccurrences(of: "[^a-z0-9]+", with: "-", options: .regularExpression)
        return dashed.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
    }

    /// djb2, identical to the Mac version.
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

enum Net {
    static func download(_ src: String) async -> Data? {
        guard let url = URL(string: src) else { return nil }
        var req = URLRequest(url: url, timeoutInterval: 15)
        req.setValue("Mozilla/5.0 (iPhone) Player/1.0", forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode ?? 200 < 400 else { return nil }
        return data
    }
}

/// Minimal XSPF reader: location, title, annotation ("group · genre"), image.
final class XSPFParser: NSObject, XMLParserDelegate {
    private var result: [Station] = []
    private var current: [String: String]?
    private var text = ""
    private(set) var playlistTitle: String?

    static func parse(_ data: Data) -> (stations: [Station], title: String?) {
        let delegate = XSPFParser()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.parse()
        return (delegate.result, delegate.playlistTitle)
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
        if current == nil, elementName == "title", playlistTitle == nil, !value.isEmpty { playlistTitle = value }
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
                result.append(Station(title: title, url: url, group: group.isEmpty ? "Radios" : group,
                                      style: style, image: c["image"] ?? ""))
            }
            current = nil
        }
        text = ""
    }
}

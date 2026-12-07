import Foundation

/// Selection of radio stations and podcasts offered on the very first launch (Resources/Defaults,
/// shared by Player for Mac, iPhone/iPad and the Flutter version). Everyone then changes it to their liking.
/// Identical file in Sources/Player/Core and iOS/Player.
@MainActor
enum DefaultSelection {
    private static let doneKey = "selection-par-defaut-traitee"
    private static let stationsKey = "selection-par-defaut-radios"
    private static let podcastsKey = "selection-par-defaut-podcasts"

    /// True if the selection was just copied during this launch: the app has just been installed.
    private(set) static var installedThisLaunch = false

    #if os(macOS)
    private static var radiosFile: URL { Paths.playlist }
    private static var podcastsFile: URL { PodcastStore.opml }
    #else
    private static var radiosFile: URL { StationStore.file }
    private static var podcastsFile: URL { PodcastStore.opml }
    #endif

    /// Call before reading the radio stations or podcasts. Only does something once,
    /// and only if the device has no radio stations and no podcasts yet: never on top of existing data.
    static func installIfNeeded() {
        let d = UserDefaults.standard
        guard !d.bool(forKey: doneKey) else { return }
        d.set(true, forKey: doneKey)
        #if os(macOS)
        // Mac already in use (welcome screens seen): even with empty lists, we add nothing.
        guard !d.bool(forKey: "onboarded") else { return }
        #endif
        let fm = FileManager.default
        let radios = radiosFile, podcasts = podcastsFile
        guard !fm.fileExists(atPath: radios.path), !fm.fileExists(atPath: podcasts.path),
              let r = Bundle.main.url(forResource: "radios", withExtension: "xspf"),
              let p = Bundle.main.url(forResource: "podcasts", withExtension: "opml") else { return }
        do {
            try fm.createDirectory(at: radios.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fm.createDirectory(at: podcasts.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fm.copyItem(at: r, to: radios)
            try fm.copyItem(at: p, to: podcasts)
        } catch {
            try? fm.removeItem(at: radios)
            try? fm.removeItem(at: podcasts)
            return
        }
        d.set(links(in: r, tag: #"<location>([^<]*)</location>"#), forKey: stationsKey)
        d.set(links(in: p, tag: #"xmlUrl="([^"]*)""#), forKey: podcastsKey)
        installedThisLaunch = true
    }

    /// The lists are still exactly the default selection (nothing added, removed or favorited).
    /// On the first sync, such a device counts as empty: it gets the lists from the other
    /// devices without mixing in the default selection.
    static func isUntouched(_ s: SyncSnapshot) -> Bool {
        let d = UserDefaults.standard
        guard let st = d.stringArray(forKey: stationsKey), let po = d.stringArray(forKey: podcastsKey) else { return false }
        return s.favorites.isEmpty
            && Set(s.stations.map(\.url)) == Set(st)
            && Set(s.podcasts.map(\.feedURL)) == Set(po)
    }

    private static func links(in file: URL, tag: String) -> [String] {
        guard let text = try? String(contentsOf: file, encoding: .utf8),
              let re = try? NSRegularExpression(pattern: tag) else { return [] }
        let ns = text as NSString
        return re.matches(in: text, range: NSRange(location: 0, length: ns.length)).map {
            ns.substring(with: $0.range(at: 1))
                .replacingOccurrences(of: "&quot;", with: "\"").replacingOccurrences(of: "&#39;", with: "'")
                .replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">")
                .replacingOccurrences(of: "&amp;", with: "&")
        }
    }
}

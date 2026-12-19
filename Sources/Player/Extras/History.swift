import AppKit
import SwiftUI
import UserNotifications

/// A song heard on the radio.
struct HeardTrack: Identifiable, Codable, Hashable {
    var id = UUID()
    var artist: String
    var title: String
    var station: String
    var stationURL: String
    var date: Date
    var coverURL: String?

    var info: TrackInfo { TrackInfo(artist: artist, title: title, coverURL: coverURL) }
}

struct JournalDay: Identifiable {
    var day: Date
    var tracks: [HeardTrack]
    var id: Date { day }
}

/// Log of songs heard on the radio, and followed artists:
/// Player lets you know when one of them is played on one of your favorite stations.
@MainActor
final class History: ObservableObject {
    static let shared = History()

    @Published private(set) var heard: [HeardTrack] = []
    @Published private(set) var followed: [String] = UserDefaults.standard.stringArray(forKey: "followed-artists") ?? []

    private static let limit = 2000
    nonisolated private static var file: URL {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("journal.json")
    }
    private var lastAlert: [String: Date] = [:]
    private var watchTask: Task<Void, Never>?
    private var saveTask: Task<Void, Never>?

    private init() {
        if let data = try? Data(contentsOf: Self.file),
           let list = try? JSONDecoder().decode([HeardTrack].self, from: data) { heard = list }
    }

    // MARK: Log

    /// Called by the player for each new song on a radio station.
    func record(_ t: TrackInfo, on s: Station) {
        if let i = heard.indices.first, heard[i].artist == t.artist, heard[i].title == t.title, heard[i].stationURL == s.url {
            if heard[i].coverURL == nil, let c = t.coverURL { heard[i].coverURL = c; scheduleSave() }
            return
        }
        heard.insert(HeardTrack(artist: t.artist, title: t.title, station: s.cleanTitle, stationURL: s.url,
                                date: Date(), coverURL: t.coverURL), at: 0)
        if heard.count > Self.limit { heard.removeLast(heard.count - Self.limit) }
        scheduleSave()
    }

    /// The artwork often arrives a few seconds after the title.
    func attachCover(_ src: String, to t: TrackInfo) {
        guard let i = heard.prefix(3).firstIndex(where: { $0.artist == t.artist && $0.title == t.title }),
              heard[i].coverURL == nil else { return }
        heard[i].coverURL = src
        scheduleSave()
    }

    func remove(_ ids: Set<UUID>) {
        heard.removeAll { ids.contains($0.id) }
        scheduleSave()
    }

    func clear() {
        heard = []
        scheduleSave()
    }

    /// The log grouped by day, from newest to oldest.
    func days(matching query: String) -> [JournalDay] {
        let q = Self.normalize(query)
        let list = q.isEmpty ? heard : heard.filter {
            Self.normalize($0.artist).contains(q) || Self.normalize($0.title).contains(q) || Self.normalize($0.station).contains(q)
        }
        let cal = Calendar.current
        var out: [JournalDay] = []
        for t in list {
            let d = cal.startOfDay(for: t.date)
            if out.last?.day == d { out[out.count - 1].tracks.append(t) } else { out.append(JournalDay(day: d, tracks: [t])) }
        }
        return out
    }

    private func scheduleSave() {
        saveTask?.cancel()
        let list = heard
        saveTask = Task {
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard !Task.isCancelled else { return }
            let data = try? JSONEncoder().encode(list)
            let file = Self.file
            await Task.detached(priority: .utility) { try? data?.write(to: file, options: .atomic) }.value
        }
    }

    // MARK: Followed artists

    func isFollowed(_ artist: String) -> Bool { followedKey(for: artist) != nil }

    func toggleFollow(_ artist: String) {
        if let k = followedKey(for: artist) { followed.removeAll { $0 == k } }
        else {
            followed.append(artist)
            followed.sort { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
        }
        UserDefaults.standard.set(followed, forKey: "followed-artists")
        startWatching()
    }

    func unfollow(at offsets: IndexSet) {
        followed.remove(atOffsets: offsets)
        UserDefaults.standard.set(followed, forKey: "followed-artists")
    }

    /// "Daft Punk" also follows "Daft Punk feat. Pharrell Williams".
    private func followedKey(for artist: String) -> String? {
        let a = Self.normalize(artist)
        return followed.first { f in
            let n = Self.normalize(f)
            return a == n || a.hasPrefix(n + " ") || a.contains(" " + n) || a.contains(n + ",")
        }
    }

    nonisolated static func normalize(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            .trimmingCharacters(in: .whitespaces)
    }

    // MARK: Alerts

    /// Watches the current song on your favorite Radio France stations (FIP and its webradios, Inter, Mouv'…),
    /// as long as Player is open or playing in the background.
    func startWatching() {
        watchTask?.cancel()
        guard !followed.isEmpty else { return }
        watchTask = Task {
            while !Task.isCancelled {
                let engine = Hub.engine
                let playing = engine?.isPlaying == true ? engine?.station?.url : nil
                let stations = Hub.store?.stations ?? []
                let favorites = AppSettings.shared.favorites.compactMap { url in stations.first { $0.url == url } }.filter { $0.url != playing }
                for s in favorites {
                    guard let id = RadioFrance.id(for: s.url) else { continue }
                    if let t = await RadioFrance.now(id: id).track { notifyIfFollowed(t, on: s) }
                }
                try? await Task.sleep(nanoseconds: 90_000_000_000)
            }
        }
    }

    func notifyIfFollowed(_ t: TrackInfo, on s: Station) {
        guard let k = followedKey(for: t.artist) else { return }
        let key = Self.normalize(k) + "|" + s.url
        if let last = lastAlert[key], Date().timeIntervalSince(last) < 20 * 60 { return }
        lastAlert[key] = Date()
        let content = UNMutableNotificationContent()
        content.title = String(localized: "\(t.artist) passe sur \(s.cleanTitle)")
        content.body = String(localized: "« \(t.title) ». Touche pour écouter.")
        content.sound = .default
        content.categoryIdentifier = NotificationRouter.artistCategory
        content.userInfo = ["station": s.url]
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }
}

/// Shows artist alerts even when Player is open, and starts the station when the alert is tapped.
final class NotificationRouter: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationRouter()
    static let artistCategory = "artiste-a-la-radio"
    static let episodeCategory = "nouvel-episode"

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound, .list])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let info = response.notification.request.content.userInfo
        let url = info["station"] as? String
        let episode = info["episode"] as? String, feed = info["podcast"] as? String
        let record = info["record"] as? String, minutes = info["minutes"] as? Int ?? 60
        Task { @MainActor in
            NSApp.activate(ignoringOtherApps: true)
            #if !APP_STORE
            if let record {
                Recorder.shared.startFromNotification(stationURL: record, minutes: minutes)
                completionHandler()
                return
            }
            #else
            _ = (record, minutes)
            #endif
            if let url, let s = Hub.store?.stations.first(where: { $0.url == url }) {
                Hub.engine?.play(station: s)
            } else if let episode, let feed, let store = Hub.podcasts,
                      let e = store.podcasts.first(where: { $0.feedURL == feed })?.episodes.first(where: { $0.id == episode }) {
                Hub.engine?.play(store.items([e]))
            }
            completionHandler()
        }
    }
}

/// Access to the app's objects from alerts and background tasks (they are created by PlayerApp).
@MainActor
enum Hub {
    static weak var engine: AudioEngine?
    static weak var store: StationStore?
    static weak var podcasts: PodcastStore?
    static weak var local: LocalLibrary?
}

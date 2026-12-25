import Combine
import Foundation
import WatchConnectivity

/// Keeps the Apple Watch app up to date: sends it the radio stations, the favorites and the podcasts when they change,
/// and answers when it asks for them. Receives how far the episodes were played on the watch.
@MainActor
final class WatchSync: NSObject {
    static let shared = WatchSync()
    private var changes: AnyCancellable?
    /// The feeds are not read yet when the watch wakes the iPhone app up: the last list sent is used.
    private static let showsFile = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("watch-shows.json")

    /// Called when the app starts, even in the background: the watch can wake the iPhone app up to get the list.
    func start() {
        guard changes == nil, WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
        let store = StationStore.shared
        let stations = Publishers.CombineLatest(store.$stations, store.$favorites)
            .dropFirst()
            .debounce(for: .seconds(1), scheduler: RunLoop.main)
            .map { _ in () }
        // The feeds arrive one by one, and the position is saved every 10 seconds while an episode plays: the wait is
        // longer than that, so that nothing is sent before the listening stops.
        let podcasts = Publishers.Merge(PodcastStore.shared.$podcasts.dropFirst().map { _ in () }, ProgressSignal.shared.objectWillChange)
            .debounce(for: .seconds(15), scheduler: RunLoop.main)
        changes = Publishers.Merge(stations, podcasts)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.send() } }
    }

    /// Nothing before the first real opening of the iPhone app: woken up by the watch, it would copy the default
    /// selection in the background, and the welcome screens would then be skipped.
    private var payload: [String: Any]? {
        guard FileManager.default.fileExists(atPath: StationStore.file.path) else { return nil }
        let store = StationStore.shared.loaded()
        guard var content = WatchPayload(favorites: store.favorites, stations: store.stations).dictionary else { return nil }
        // Both lists travel in the same message.
        let used = (content[WatchPayload.key] as? Data)?.count ?? 0
        content[WatchPodcasts.key] = podcasts.encoded(limit: WatchPayload.maxMessage - used)
        return content
    }

    private var podcasts: WatchPodcasts {
        let shows = self.shows
        return WatchPodcasts(shows: shows, marks: EpisodeProgress.marks(for: shows.flatMap { $0.episodes.map(\.id) }),
                             rate: UserDefaults.standard.object(forKey: "podcast-rate") as? Float ?? 1)
    }

    private var shows: [WatchShow] {
        let store = PodcastStore.shared
        let saved = (try? Data(contentsOf: Self.showsFile)).flatMap { try? JSONDecoder().decode([WatchShow].self, from: $0) } ?? []
        guard store.listLoaded || !store.podcasts.isEmpty else { return saved }
        let list = store.podcasts.map { p in
            // Feed not read yet, or out of reach: its last known episodes.
            guard p.loaded else {
                return saved.first { $0.id == p.feedURL } ?? WatchShow(id: p.feedURL, title: p.title, artwork: p.artwork, episodes: [])
            }
            let recent = p.episodes.sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }.prefix(20)
            return WatchShow(id: p.feedURL, title: p.title, artwork: p.artwork, episodes: recent.map {
                WatchEpisode(id: $0.id, title: $0.title, show: p.title, date: $0.date, duration: $0.duration, artwork: $0.artwork)
            })
        }
        if list != saved, let data = try? JSONEncoder().encode(list) { try? data.write(to: Self.showsFile, options: .atomic) }
        return list
    }

    /// Woken up by the watch, the iPhone app has not read the feeds: it does, and sends the list again if it changed.
    private func refreshPodcasts() {
        let store = PodcastStore.shared
        guard !store.listLoaded, !store.loading, FileManager.default.fileExists(atPath: PodcastStore.opml.path) else { return }
        Task { await store.load() }
    }

    /// Only the latest list matters: it replaces the one still waiting to be delivered.
    func send() {
        let session = WCSession.default
        guard session.activationState == .activated, session.isPaired, session.isWatchAppInstalled,
              let payload else { return }
        try? session.updateApplicationContext(payload)
    }
}

extension WatchSync: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        Task { @MainActor in
            self.send()
            WatchAlbums.shared.sessionChanged(session)
        }
    }

    /// The watch app has just been installed, or another watch is worn.
    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in
            self.send()
            WatchAlbums.shared.sessionChanged(session)
        }
    }

    /// The watch tells which albums it has.
    nonisolated func session(_ session: WCSession, didReceiveApplicationContext context: [String: Any]) {
        guard let present = WatchPodcasts.unpack([String: Set<Int>].self, from: context[WatchFile.presentKey]) else { return }
        let storage = WatchPodcasts.unpack(WatchStorage.self, from: context[WatchStorage.key])
        Task { @MainActor in WatchAlbums.shared.received(present: present, storage: storage) }
    }

    nonisolated func session(_ session: WCSession, didFinish transfer: WCSessionFileTransfer, error: Error?) {
        guard let file = WatchFile(metadata: transfer.file.metadata) else { return }
        let url = transfer.file.fileURL
        Task { @MainActor in WatchAlbums.shared.finished(file, url: url, isSent: error == nil) }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) { session.activate() }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any],
                             replyHandler: @escaping ([String: Any]) -> Void) {
        guard message[WatchPayload.request] != nil else { replyHandler([:]); return }
        Task { @MainActor in
            replyHandler(self.payload ?? [:])
            self.refreshPodcasts()
        }
    }

    /// Episodes played on the watch.
    nonisolated func session(_ session: WCSession, didReceiveUserInfo info: [String: Any]) {
        guard let marks = WatchPodcasts.unpack([String: EpisodeMark].self, from: info[WatchPodcasts.marksKey]) else { return }
        Task { @MainActor in AudioEngine.shared.episodesMoved(EpisodeProgress.merge(marks)) }
    }
}

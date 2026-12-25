import Foundation
import WatchConnectivity

/// The radio stations of the watch: those of the iPhone, kept for when it is away.
/// Before the first exchange with the iPhone, the default selection of Player.
@MainActor
final class WatchStations: NSObject, ObservableObject {
    static let shared = WatchStations()
    @Published private(set) var list = WatchPayload(favorites: [], stations: [])

    private static let file = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("stations.json")

    var favorites: [Station] { list.favorites.compactMap { url in list.stations.first { $0.url == url } } }

    /// Groups in playlist order.
    var groups: [String] {
        var seen = Set<String>()
        return list.stations.map(\.group).filter { seen.insert($0).inserted }
    }

    private override init() {
        super.init()
        if let data = try? Data(contentsOf: Self.file), let saved = try? JSONDecoder().decode(WatchPayload.self, from: data) {
            list = saved
        } else if let url = Bundle.main.url(forResource: "radios", withExtension: "xspf"), let data = try? Data(contentsOf: url) {
            list = WatchPayload(favorites: [], stations: XSPFParser.parse(data).stations)
        }
    }

    func start() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    /// Woken up in the background: stays awake until everything that is waiting has been received.
    nonisolated static func receivePending() async {
        let deadline = Date().addingTimeInterval(20)
        while Date() < deadline, !Task.isCancelled,
              WCSession.default.activationState != .activated || WCSession.default.hasContentPending {
            try? await Task.sleep(for: .seconds(0.5))
        }
        // The delegate hands the last file to the main thread.
        await MainActor.run {}
    }

    /// Asks the iPhone for its list. Without an answer (iPhone away), the last one received stays.
    func refresh() {
        let session = WCSession.default
        guard session.activationState == .activated, session.isReachable else { return }
        session.sendMessage([WatchPayload.request: true], replyHandler: { reply in
            Self.deliver(reply)
        }, errorHandler: nil)
    }

    /// Decoded off the main thread, then handed to the two lists.
    nonisolated private static func deliver(_ content: [String: Any]) {
        let stations = WatchPayload(dictionary: content), podcasts = WatchPodcasts(dictionary: content)
        Task { @MainActor in
            if let stations { shared.receive(stations) }
            if let podcasts { WatchEpisodes.shared.receive(podcasts) }
        }
    }

    private func receive(_ payload: WatchPayload) {
        guard payload != list else { return }
        list = payload
        WatchEngine.shared.stationsChanged(payload)
        try? FileManager.default.createDirectory(at: Self.file.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(payload) { try? data.write(to: Self.file, options: .atomic) }
    }
}

extension WatchStations: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        Self.deliver(session.receivedApplicationContext)
        Task { @MainActor in
            WatchEpisodes.shared.sendMarks()
            WatchAlbumStore.shared.report()
            self.refresh()
        }
    }

    nonisolated func session(_ session: WCSession, didReceive file: WCSessionFile) { WatchAlbumStore.receive(file) }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        Task { @MainActor in self.refresh() }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext context: [String: Any]) {
        Self.deliver(context)
    }
}

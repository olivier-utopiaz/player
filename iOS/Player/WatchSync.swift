import Combine
import Foundation
import WatchConnectivity

/// Keeps the Apple Watch app up to date: sends it the radio stations and the favorites when they change,
/// and answers when it asks for them.
@MainActor
final class WatchSync: NSObject {
    static let shared = WatchSync()
    private var changes: AnyCancellable?

    /// Called when the app starts, even in the background: the watch can wake the iPhone app up to get the list.
    func start() {
        guard changes == nil, WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
        let store = StationStore.shared
        changes = Publishers.CombineLatest(store.$stations, store.$favorites)
            .dropFirst()
            .debounce(for: .seconds(1), scheduler: RunLoop.main)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.send() } }
    }

    /// Nothing before the first real opening of the iPhone app: woken up by the watch, it would copy the default
    /// selection in the background, and the welcome screens would then be skipped.
    private var payload: [String: Any]? {
        guard FileManager.default.fileExists(atPath: StationStore.file.path) else { return nil }
        let store = StationStore.shared.loaded()
        return WatchPayload(favorites: store.favorites, stations: store.stations).dictionary
    }

    /// Only the latest list matters: it replaces the one still waiting to be delivered.
    private func send() {
        let session = WCSession.default
        guard session.activationState == .activated, session.isPaired, session.isWatchAppInstalled,
              let payload else { return }
        try? session.updateApplicationContext(payload)
    }
}

extension WatchSync: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        Task { @MainActor in self.send() }
    }

    /// The watch app has just been installed, or another watch is worn.
    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in self.send() }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) { session.activate() }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any],
                             replyHandler: @escaping ([String: Any]) -> Void) {
        guard message[WatchPayload.request] != nil else { replyHandler([:]); return }
        Task { @MainActor in replyHandler(self.payload ?? [:]) }
    }
}

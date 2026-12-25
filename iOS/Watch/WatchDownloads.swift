import Foundation

/// Episodes copied to the watch, to be played without a network. The system downloads them, even when Player is not on screen.
@MainActor
final class WatchDownloads: NSObject, ObservableObject {
    static let shared = WatchDownloads()
    static let sessionID = "net.utopiaz.player.watch.downloads"

    /// Kept with their titles: an episode stays playable after it has left the list of the iPhone.
    @Published private(set) var episodes: [WatchEpisode] = []
    /// Episodes on their way, and how much of each has arrived (0 to 1).
    @Published private(set) var progress: [String: Double] = [:]
    @Published private(set) var failed: Set<String> = []
    /// Given up by the person: the end of their download is ignored.
    private var cancelled: Set<String> = []
    private var tasks: [String: URLSessionTask] = [:]
    private var eventsDelivered = false

    nonisolated private static let folder: URL = {
        var url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Episodes", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        // They can be downloaded again.
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
        return url
    }()
    nonisolated private static let index = folder.appendingPathComponent("index.json")

    /// One session for the whole life of the app: the system reports to it the downloads finished in the meantime.
    private lazy var session: URLSession = {
        let config = URLSessionConfiguration.background(withIdentifier: Self.sessionID)
        config.sessionSendsLaunchEvents = true
        return URLSession(configuration: config, delegate: self, delegateQueue: nil)
    }()

    private override init() {
        super.init()
        if let data = try? Data(contentsOf: Self.index), let saved = try? JSONDecoder().decode([WatchEpisode].self, from: data) {
            episodes = saved.filter { FileManager.default.fileExists(atPath: Self.file(for: $0.id).path) }
        }
    }

    /// Finds the downloads still going on after the app was closed.
    func resume() {
        session.getAllTasks { tasks in
            Task { @MainActor in
                for task in tasks where task.state == .running {
                    guard let id = Self.episode(of: task)?.id, self.progress[id] == nil else { continue }
                    self.progress[id] = 0
                    self.tasks[id] = task
                }
            }
        }
    }

    /// The system opened the app in the background for finished downloads: leaves it time to put the files away.
    func receiveFinished() async {
        eventsDelivered = false
        resume()
        for _ in 0..<40 where !eventsDelivered { try? await Task.sleep(for: .seconds(0.25)) }
    }

    func localURL(for id: String) -> URL? { episodes.contains { $0.id == id } ? Self.file(for: id) : nil }

    func download(_ e: WatchEpisode) {
        guard localURL(for: e.id) == nil, progress[e.id] == nil, let url = URL(string: e.id), let data = try? JSONEncoder().encode(e) else { return }
        failed.remove(e.id)
        cancelled.remove(e.id)
        progress[e.id] = 0
        let task = session.downloadTask(with: url)
        // Kept by the system with the task: the app may be closed when it ends.
        task.taskDescription = String(decoding: data, as: UTF8.self)
        tasks[e.id] = task
        task.resume()
    }

    func cancel(_ id: String) {
        progress[id] = nil
        cancelled.insert(id)
        tasks.removeValue(forKey: id)?.cancel()
    }

    func remove(_ id: String) {
        episodes.removeAll { $0.id == id }
        try? FileManager.default.removeItem(at: Self.file(for: id))
        save()
    }

    private func arrived(_ e: WatchEpisode) {
        // Cancelled at the last moment.
        guard cancelled.remove(e.id) == nil else { try? FileManager.default.removeItem(at: Self.file(for: e.id)); return }
        progress[e.id] = nil
        tasks[e.id] = nil
        failed.remove(e.id)
        episodes.removeAll { $0.id == e.id }
        episodes.insert(e, at: 0)
        save()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(episodes) { try? data.write(to: Self.index, options: .atomic) }
        WatchAlbumStore.shared.report()
    }

    nonisolated private static func episode(of task: URLSessionTask) -> WatchEpisode? {
        task.taskDescription.flatMap { try? JSONDecoder().decode(WatchEpisode.self, from: Data($0.utf8)) }
    }

    /// AVFoundation needs to recognize the file from its extension.
    nonisolated private static func file(for id: String) -> URL {
        let ext = URL(string: id)?.pathExtension.lowercased() ?? ""
        let known = ["mp3", "m4a", "aac", "mp4", "wav", "flac"].contains(ext) ? ext : "mp3"
        return folder.appendingPathComponent(Naming.hash(id) + "-" + String(id.count) + "." + known)
    }
}

extension WatchDownloads: URLSessionDownloadDelegate {
    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        // An error page is not an episode: `didCompleteWithError` reports it.
        guard let e = Self.episode(of: downloadTask), Self.isAudio(downloadTask.response) else { return }
        let file = Self.file(for: e.id)
        // The system deletes its file as soon as this method returns.
        try? FileManager.default.removeItem(at: file)
        try? FileManager.default.moveItem(at: location, to: file)
    }

    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                                totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard let id = Self.episode(of: downloadTask)?.id, totalBytesExpectedToWrite > 0 else { return }
        let done = Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
        Task { @MainActor in
            // One redraw per percent is plenty.
            guard let shown = self.progress[id], done - shown >= 0.01 else { return }
            self.progress[id] = done
        }
    }

    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        // Given up by the person, who may have started it again since: nothing to report.
        guard let e = Self.episode(of: task), (error as? URLError)?.code != .cancelled else { return }
        let isThere = error == nil && FileManager.default.fileExists(atPath: Self.file(for: e.id).path) && Self.isAudio(task.response)
        Task { @MainActor in
            if isThere { self.arrived(e); return }
            guard self.cancelled.remove(e.id) == nil else { return }
            self.progress[e.id] = nil
            self.tasks[e.id] = nil
            self.failed.insert(e.id)
        }
    }

    nonisolated func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        Task { @MainActor in self.eventsDelivered = true }
    }

    nonisolated private static func isAudio(_ response: URLResponse?) -> Bool {
        let type = response?.mimeType?.lowercased() ?? ""
        return (response as? HTTPURLResponse)?.statusCode ?? 200 < 400 && !type.hasPrefix("text/")
    }
}

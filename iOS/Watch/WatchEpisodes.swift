import Foundation
import WatchConnectivity

/// The podcasts of the watch: those of the iPhone, kept for when it is away, and how far each episode has been played.
@MainActor
final class WatchEpisodes: ObservableObject {
    static let shared = WatchEpisodes()
    @Published private(set) var list = WatchPodcasts(shows: [], marks: [:], rate: 1)
    /// Marks made on the watch, not handed to the system yet. Kept in a file: watchOS may close Player while it plays.
    private var pending: [String: EpisodeMark] = [:]

    private static let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    private static let file = folder.appendingPathComponent("podcasts.json")
    private static let pendingFile = folder.appendingPathComponent("marks.json")

    private init() {
        if let data = try? Data(contentsOf: Self.file), let saved = try? JSONDecoder().decode(WatchPodcasts.self, from: data) { list = saved }
        if let data = try? Data(contentsOf: Self.pendingFile),
           let saved = try? JSONDecoder().decode([String: EpisodeMark].self, from: data) { pending = saved }
    }

    func episode(_ id: String) -> WatchEpisode? {
        for show in list.shows { if let e = show.episodes.first(where: { $0.id == id }) { return e } }
        return WatchDownloads.shared.episodes.first { $0.id == id }
    }

    /// The most recent mark of each episode wins: the watch may have played on while the iPhone was away.
    func receive(_ new: WatchPodcasts) {
        var merged = new
        for (id, mine) in list.marks where mine.date > merged.marks[id]?.date ?? .distantPast { merged.marks[id] = mine }
        // Episodes that left the list are forgotten, except those still on the watch.
        let known = Set(new.shows.flatMap { $0.episodes.map(\.id) }).union(WatchDownloads.shared.episodes.map(\.id))
        merged.marks = merged.marks.filter { known.contains($0.key) }
        guard merged != list else { return }
        list = merged
        save()
        WatchEngine.shared.marksChanged()
    }

    // MARK: Progress

    func isPlayed(_ id: String) -> Bool { list.marks[id]?.isPlayed == true }

    /// Where to start: 0 for an episode never started, or played to the end.
    func position(_ id: String) -> Double {
        guard let m = list.marks[id], !m.isPlayed else { return 0 }
        return m.position
    }

    func duration(_ e: WatchEpisode) -> Double {
        if let d = list.marks[e.id]?.duration, d > 0 { return d }
        return e.duration ?? 0
    }

    /// Almost finished counts as played, like on the iPhone.
    func mark(_ id: String, position: Double, duration: Double) {
        let isPlayed = duration > 0 && position / duration > 0.97
        list.marks[id] = EpisodeMark(position: isPlayed ? 0 : position, duration: duration, isPlayed: isPlayed, date: Date())
        pending[id] = list.marks[id]
        save()
    }

    func markPlayed(_ id: String) {
        list.marks[id] = EpisodeMark(position: 0, duration: 0, isPlayed: true, date: Date())
        pending[id] = list.marks[id]
        save()
    }

    /// Queued by the system: delivered even if the iPhone is away for now.
    func sendMarks() {
        guard !pending.isEmpty, WCSession.isSupported(), WCSession.default.activationState == .activated,
              let data = WatchPodcasts.pack(pending) else { return }
        WCSession.default.transferUserInfo([WatchPodcasts.marksKey: data])
        pending = [:]
        try? FileManager.default.removeItem(at: Self.pendingFile)
    }

    private func save() {
        try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(list) { try? data.write(to: Self.file, options: .atomic) }
        if !pending.isEmpty, let data = try? JSONEncoder().encode(pending) { try? data.write(to: Self.pendingFile, options: .atomic) }
    }
}

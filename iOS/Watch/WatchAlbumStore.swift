import Foundation
import WatchConnectivity

struct WatchAlbum: Codable, Hashable, Identifiable {
    var id: String
    var title: String
    var artist: String
    /// Number of tracks in the album: some may still be on their way.
    var count: Int
    var tracks: [WatchTrack]
}

/// The albums sent by the iPhone, kept on the watch.
@MainActor
final class WatchAlbumStore: ObservableObject {
    static let shared = WatchAlbumStore()
    @Published private(set) var albums: [WatchAlbum] = []
    @Published private(set) var storage: WatchStorage?

    nonisolated private static let folder: URL = {
        var url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Albums", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        // They can be sent again.
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
        return url
    }()
    nonisolated private static let index = folder.appendingPathComponent("index.json")

    private init() {
        if let data = try? Data(contentsOf: Self.index), let saved = try? JSONDecoder().decode([WatchAlbum].self, from: data) { albums = saved }
    }

    func album(_ id: String) -> WatchAlbum? { albums.first { $0.id == id } }

    func track(_ id: String) -> WatchTrack? { albums.lazy.flatMap(\.tracks).first { $0.id == id } }

    nonisolated static func url(of t: WatchTrack) -> URL { folder.appendingPathComponent(t.album).appendingPathComponent(t.file) }

    nonisolated static func cover(_ album: String) -> String { folder.appendingPathComponent(album).appendingPathComponent("cover.jpg").absoluteString }

    /// The system deletes the file it received as soon as its delegate method returns: moved at once.
    nonisolated static func receive(_ received: WCSessionFile) {
        guard let file = WatchFile(metadata: received.metadata) else { return }
        // The name comes from the iPhone: never a path.
        let place = folder.appendingPathComponent((file.album as NSString).lastPathComponent, isDirectory: true)
        let name = file.index.map { "\($0)." + received.fileURL.pathExtension } ?? "cover.jpg"
        try? FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        let destination = place.appendingPathComponent(name)
        try? FileManager.default.removeItem(at: destination)
        guard (try? FileManager.default.moveItem(at: received.fileURL, to: destination)) != nil, let index = file.index else { return }
        let track = WatchTrack(album: file.album, index: index, title: file.title, artist: file.artist, albumTitle: file.albumTitle, file: name)
        Task { @MainActor in shared.add(track, count: file.count) }
    }

    private func add(_ track: WatchTrack, count: Int) {
        let i = albums.firstIndex { $0.id == track.album } ?? {
            albums.insert(WatchAlbum(id: track.album, title: track.albumTitle, artist: track.artist, count: count, tracks: []), at: 0)
            return 0
        }()
        albums[i].count = count
        albums[i].tracks.removeAll { $0.index == track.index }
        albums[i].tracks.append(track)
        albums[i].tracks.sort { $0.index < $1.index }
        save()
    }

    func remove(_ id: String) {
        albums.removeAll { $0.id == id }
        try? FileManager.default.removeItem(at: Self.folder.appendingPathComponent(id))
        WatchEngine.shared.albumRemoved(id)
        save()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(albums) { try? data.write(to: Self.index, options: .atomic) }
        report()
    }

    private func measure() {
        let place = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        // `Int` stops at 2.1 GB on the watches up to the Series 8: everything is counted on 64 bits.
        let values = (try? place.resourceValues(forKeys: [.volumeAvailableCapacityKey]))?.allValues
        guard let free = (values?[.volumeAvailableCapacityKey] as? NSNumber)?.int64Value else { return }
        var used: Int64 = 0
        let files = FileManager.default.enumerator(at: place, includingPropertiesForKeys: [.fileSizeKey])
        while let file = files?.nextObject() as? URL { used += Int64((try? file.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0) }
        let new = WatchStorage(free: free, used: used)
        if new != storage { storage = new }
    }

    /// Tells the iPhone which tracks are here: it shows it on the album, and only sends the missing ones. The free space
    /// stays on the watch: the rules of Apple (85F4.1) want an explicit consent before showing it on another device.
    func report() {
        measure()
        guard WCSession.isSupported(), WCSession.default.activationState == .activated else { return }
        let present = Dictionary(uniqueKeysWithValues: albums.map { ($0.id, Set($0.tracks.map(\.index))) })
        guard let data = WatchPodcasts.pack(present) else { return }
        var content: [String: Any] = [WatchFile.presentKey: data]
        if let storage { content[WatchStorage.key] = storage.used }
        try? WCSession.default.updateApplicationContext(content)
    }
}

import AVFoundation
import SwiftUI
import WatchConnectivity

/// Copies albums to the Apple Watch, which plays them without the iPhone. Each track is fetched, made lighter if needed,
/// then handed to the system, which sends it even when Player is closed.
@MainActor
final class WatchAlbums: ObservableObject {
    static let shared = WatchAlbums()

    struct Job: Equatable {
        /// Tracks on the watch.
        var done: Int
        var total: Int
        /// Tracks still to be dealt with, whether they arrive or fail.
        var waiting: Set<Int>
        /// Tracks still being fetched and converted: this part needs Player, the sending does not.
        var isPreparing = false
        /// Part of the tracks on their way that has already reached the watch.
        var underway = 0.0
        /// Something has reached the watch since the button was touched.
        var hasStarted = false

        var progress: Double { min(Double(total), Double(done) + underway) }
    }

    /// A watch is paired and has Player.
    @Published private(set) var isAvailable = false
    /// A watch is paired, without Player on it.
    @Published private(set) var isMissing = false
    /// Tracks that the watch has, for each album. Told by the watch.
    @Published private(set) var present: [String: Set<Int>] = [:]
    /// Room on the watch, the last time it said so.
    @Published private(set) var storage: WatchStorage?
    @Published private(set) var jobs: [String: Job] = [:]
    /// Albums that could not be prepared to the end.
    @Published private(set) var failed: Set<String> = []
    private var tasks: [String: Task<Void, Never>] = [:]
    /// Files whose sending was cancelled: the system says so later, maybe after the album is being sent again.
    private var cancelled: Set<String> = []
    /// Tracks that reached the watch lately, and when the last one did.
    private var arrivals: [String: (tracks: Set<Int>, date: Date)] = [:]
    private var follower: Task<Void, Never>?

    private static let presentKey = "watch-albums"
    private static let storageKey = "watch-storage"
    /// The system reads the files when it sends them: they stay here until then.
    nonisolated private static let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Vers la montre", isDirectory: true)
    /// Above this, a file is converted: lossless albums would fill the watch and take hours to send.
    nonisolated private static let maxBitrate: Float = 330_000

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.presentKey),
           let saved = try? JSONDecoder().decode([String: Set<Int>].self, from: data) { present = saved }
        if let data = UserDefaults.standard.data(forKey: Self.storageKey) { storage = try? JSONDecoder().decode(WatchStorage.self, from: data) }
    }

    // MARK: State, told by WatchSync

    func sessionChanged(_ session: WCSession) {
        guard session.activationState == .activated else { return }
        isAvailable = session.isPaired && session.isWatchAppInstalled
        isMissing = session.isPaired && !session.isWatchAppInstalled
        // Files still on their way after a restart of Player.
        var left: [String: (tracks: Set<Int>, total: Int)] = [:]
        for transfer in session.outstandingFileTransfers {
            guard let f = WatchFile(metadata: transfer.file.metadata), let i = f.index else { continue }
            left[f.album] = ((left[f.album]?.tracks ?? []).union([i]), f.count)
        }
        for (album, l) in left where jobs[album] == nil { 
            // Player may have been closed before every track was ready: only those that are there or on their way count.
            jobs[album] = Job(done: min(present[album]?.count ?? 0, max(0, l.total - l.tracks.count)), total: l.total, waiting: l.tracks)
        }
        follow()
        // Files of a sending that was interrupted.
        guard tasks.isEmpty else { return }
        let kept = Set(session.outstandingFileTransfers.map { $0.file.fileURL.lastPathComponent })
        for name in (try? FileManager.default.contentsOfDirectory(atPath: Self.folder.path)) ?? [] where !kept.contains(name) {
            try? FileManager.default.removeItem(at: Self.folder.appendingPathComponent(name))
        }
    }

    func received(present tracks: [String: Set<Int>], storage room: WatchStorage?) {
        if let room {
            storage = room
            UserDefaults.standard.set(try? JSONEncoder().encode(room), forKey: Self.storageKey)
        }
        present = tracks
        // What the watch said before the last tracks arrived must not take them back.
        for (album, last) in arrivals where jobs[album] != nil || Date().timeIntervalSince(last.date) < 20 {
            present[album, default: []].formUnion(last.tracks)
        }
        UserDefaults.standard.set(try? JSONEncoder().encode(tracks), forKey: Self.presentKey)
    }

    func finished(_ file: WatchFile, url: URL, isSent: Bool) {
        try? FileManager.default.removeItem(at: url)
        guard cancelled.remove(url.lastPathComponent) == nil, let i = file.index else { return }
        if isSent {
            // Without waiting for the watch to say so: the button would come back for a moment.
            arrivals[file.album] = ((arrivals[file.album]?.tracks ?? []).union([i]), Date())
            present[file.album, default: []].insert(i)
        }
        advance(file.album, i, isSent: isSent)
    }

    /// The system tells how far each file is, but not when it changes.
    private func follow() {
        guard follower == nil, !jobs.isEmpty else { return }
        follower = Task {
            while !Task.isCancelled, !jobs.isEmpty {
                var underway: [String: Double] = [:]
                for transfer in WCSession.default.outstandingFileTransfers {
                    guard let f = WatchFile(metadata: transfer.file.metadata), f.index != nil else { continue }
                    underway[f.album, default: 0] += transfer.progress.fractionCompleted
                }
                for (album, var job) in jobs {
                    job.underway = underway[album] ?? 0
                    if job.underway > 0 { job.hasStarted = true }
                    if job != jobs[album] { jobs[album] = job }
                }
                try? await Task.sleep(for: .seconds(1))
            }
            follower = nil
        }
    }

    /// One more track dealt with, sent or not.
    private func advance(_ album: String, _ index: Int, isSent: Bool) {
        // A track that arrived while Player was closed may be announced late: it is not one of those that are awaited.
        guard var job = jobs[album], job.waiting.remove(index) != nil else { return }
        if isSent { job.done = min(job.total, job.done + 1) }
        job.hasStarted = true
        job.underway = 0
        if job.waiting.isEmpty, job.done < job.total { failed.insert(album) }
        jobs[album] = job.waiting.isEmpty ? nil : job
    }

    // MARK: Sending

    func send(title: String, artist: String, artwork: String?, items: [MediaItem]) {
        let album = WatchFile.album(title: title, artist: artist)
        let missing = items.indices.filter { present[album]?.contains($0) != true }
        guard jobs[album] == nil, !missing.isEmpty else { return }
        failed.remove(album)
        arrivals[album] = nil
        jobs[album] = Job(done: items.count - missing.count, total: items.count, waiting: Set(missing), isPreparing: true)
        follow()
        // Leaves time to prepare the files if Player is put aside.
        var background = UIBackgroundTaskIdentifier.invalid
        let endBackground: @MainActor @Sendable () -> Void = {
            UIApplication.shared.endBackgroundTask(background)
            background = .invalid
        }
        background = UIApplication.shared.beginBackgroundTask(withName: "watch-album", expirationHandler: endBackground)
        tasks[album] = Task {
            var file = WatchFile(album: album, albumTitle: title, artist: artist, count: items.count)
            // On its own: the music does not wait for it.
            let cover = file
            async let coverSent: Void = sendCover(artwork, cover)
            for i in missing {
                guard !Task.isCancelled else { break }
                file.index = i
                file.title = items[i].title
                if let url = await Self.prepare(items[i]) {
                    // Cancelled while the file was being prepared.
                    if Task.isCancelled { try? FileManager.default.removeItem(at: url) } else { hand(url, file) }
                } else if !Task.isCancelled {
                    advance(album, i, isSent: false)
                }
            }
            // After a cancellation, a new sending may already have taken the place.
            if !Task.isCancelled { jobs[album]?.isPreparing = false }
            await coverSent
            if !Task.isCancelled { tasks[album] = nil }
            endBackground()
        }
    }

    private func sendCover(_ artwork: String?, _ file: WatchFile) async {
        guard let artwork, let image = await Artwork.shared.remote(artwork), let data = Self.thumbnail(image), !Task.isCancelled else { return }
        let url = Self.newFile("jpg")
        if (try? data.write(to: url)) != nil { hand(url, file) }
    }

    func cancel(title: String, artist: String) {
        let album = WatchFile.album(title: title, artist: artist)
        tasks[album]?.cancel()
        tasks[album] = nil
        jobs[album] = nil
        for transfer in WCSession.default.outstandingFileTransfers where WatchFile(metadata: transfer.file.metadata)?.album == album {
            cancelled.insert(transfer.file.fileURL.lastPathComponent)
            transfer.cancel()
            try? FileManager.default.removeItem(at: transfer.file.fileURL)
        }
    }

    private func hand(_ url: URL, _ file: WatchFile) { WCSession.default.transferFile(url, metadata: file.metadata) }

    nonisolated private static func newFile(_ ext: String) -> URL {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var place = folder, values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? place.setResourceValues(values)
        return folder.appendingPathComponent(UUID().uuidString + "." + ext)
    }

    private static func thumbnail(_ image: UIImage) -> Data? {
        let side: CGFloat = 400
        let scale = side / max(image.size.width, image.size.height, 1)
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format)
            .jpegData(withCompressionQuality: 0.8) { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
    }

    /// A copy of the track, ready to be sent: the offline file, the one of the music folder, or the one of the server.
    private static func prepare(_ item: MediaItem) async -> URL? {
        let source: URL, isTemporary: Bool
        if let local = Downloads.shared.localURL(for: item.id) {
            (source, isTemporary) = (local, false)
        } else if let url = URL(string: item.streamURL), url.isFileURL {
            guard let ready = await Task.detached(operation: { FolderLibrary.materialize(url) }).value else { return nil }
            (source, isTemporary) = (ready, false)
        } else {
            guard let url = URL(string: item.streamURL), let file = await fetch(url) else { return nil }
            (source, isTemporary) = (file, true)
        }
        defer { if isTemporary { try? FileManager.default.removeItem(at: source) } }
        return await lighten(source)
    }

    nonisolated private static func fetch(_ url: URL) async -> URL? {
        var request = URLRequest(url: url)
        Nextcloud.headers(for: url)?.forEach { request.setValue($1, forHTTPHeaderField: $0) }
        guard let (temp, response) = try? await URLSession.shared.download(for: request),
              (response as? HTTPURLResponse)?.statusCode ?? 200 < 400 else { return nil }
        // AVFoundation recognizes a file from its extension, and the address of a server may have none, or another one.
        let mime = response.mimeType?.lowercased() ?? ""
        guard !mime.hasPrefix("text/"), !mime.hasSuffix("json"), !mime.hasSuffix("xml") else { return nil }
        var ext = url.pathExtension.lowercased()
        if !extensions.contains(ext) { ext = (response.suggestedFilename as NSString?)?.pathExtension.lowercased() ?? "" }
        if !extensions.contains(ext) {
            ext = mime.contains("flac") ? "flac" : mime.contains("mp4") || mime.contains("m4a") ? "m4a"
                : mime.contains("wav") ? "wav" : mime.contains("aac") ? "aac" : "mp3"
        }
        let file = newFile(ext)
        return (try? FileManager.default.moveItem(at: temp, to: file)) != nil ? file : nil
    }

    nonisolated private static let extensions: Set<String> = ["mp3", "m4a", "aac", "mp4", "flac", "wav", "aif", "aiff"]

    nonisolated private static func lighten(_ source: URL) async -> URL? {
        let asset = AVURLAsset(url: source)
        let track = try? await asset.loadTracks(withMediaType: .audio).first
        let rate = (try? await track?.load(.estimatedDataRate)) ?? 0
        let isLossless = ["flac", "wav", "aif", "aiff"].contains(source.pathExtension.lowercased())
        if isLossless || rate > maxBitrate, let export = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) {
            let file = newFile("m4a")
            export.outputURL = file
            export.outputFileType = .m4a
            await export.export()
            if export.status == .completed { return file }
            try? FileManager.default.removeItem(at: file)
            // Too heavy to be sent as it is.
            return nil
        }
        let file = newFile(source.pathExtension.isEmpty ? "mp3" : source.pathExtension)
        return (try? FileManager.default.copyItem(at: source, to: file)) != nil ? file : nil
    }
}

/// "Put on the watch", under the Play buttons of an album. Hidden without an Apple Watch.
struct WatchAlbumButton: View {
    let title: String
    let artist: String
    let artwork: String?
    let items: [MediaItem]
    @ObservedObject private var watch = WatchAlbums.shared

    var body: some View {
        let album = WatchFile.album(title: title, artist: artist)
        // The answer to the touch is felt at once, and again when the album is there.
        content(album).sensoryFeedback(trigger: watch.jobs[album] != nil) { _, isSending in
            isSending ? .impact : watch.present[album]?.count ?? 0 >= items.count ? .success : nil
        }
    }

    @ViewBuilder private func content(_ album: String) -> some View {
        if watch.isAvailable, !items.isEmpty {
            if let job = watch.jobs[album] {
                VStack(spacing: 4) {
                    HStack(spacing: 8) {
                        if job.hasStarted {
                            ProgressView(value: job.progress, total: Double(job.total)).frame(width: 90)
                                .animation(.easeOut, value: job.progress)
                            Text("Vers la montre : \(job.done) sur \(job.total)").monospacedDigit()
                        } else {
                            ProgressView().controlSize(.small)
                            Text(job.isPreparing ? "Préparation de l'album…" : "En route vers la montre…")
                        }
                        Button { watch.cancel(title: title, artist: artist) } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                                .frame(width: 44, height: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Annuler l'envoi vers la montre")
                    }
                    .font(.footnote)
                    Text(job.isPreparing ? "Garde Player ouvert encore un instant." : "Tu peux quitter Player, la copie continue.")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            } else if watch.present[album]?.count ?? 0 >= items.count {
                Label("Sur la montre", systemImage: "applewatch.radiowaves.left.and.right")
                    .font(.footnote).foregroundStyle(.secondary)
            } else {
                Button { watch.send(title: title, artist: artist, artwork: artwork, items: items) } label: {
                    Label(watch.failed.contains(album) || watch.present[album]?.isEmpty == false ? "Envoi incomplet : réessayer" : "Mettre sur la montre", systemImage: "applewatch")
                        .font(.footnote.weight(.medium))
                }
                .buttonStyle(.borderless)
                if let storage = watch.storage {
                    Text(storage.isLow ? "Presque plus de place sur la montre : \(storage.freeText)" : "\(storage.freeText) libres sur la montre")
                        .font(.caption2).foregroundStyle(storage.isLow ? Color.orange : .secondary)
                }
            }
        }
    }
}

/// In the Settings: the room on the watch, or how to get Player on a watch that does not have it. Nothing without a watch.
struct WatchSettingsSection: View {
    @ObservedObject private var watch = WatchAlbums.shared

    var body: some View {
        if watch.isAvailable, let storage = watch.storage {
            Section {
                LabeledContent("Place libre", value: storage.freeText)
                LabeledContent("Utilisée par Player", value: storage.usedText)
            } header: {
                Label("Apple Watch", systemImage: "applewatch")
            } footer: {
                Text("Pour faire de la place, ouvre Player sur la montre et glisse un album ou un épisode vers la gauche.")
            }
        } else if watch.isMissing {
            Section {
                Label("Player existe aussi sur ta montre", systemImage: "applewatch")
            } footer: {
                Text("Installe-le depuis l'app Watch de l'iPhone pour écouter tes radios, tes podcasts et tes albums sur la montre.")
            }
        }
    }
}

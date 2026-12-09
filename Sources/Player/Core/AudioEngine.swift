import AVFoundation
import AppKit
import MediaPlayer

/// What the app can play: a live radio station, an album track (Plex) or a podcast episode.
enum MediaKind: String, Codable, Equatable { case radio, track, episode }

struct MediaItem: Identifiable, Equatable, Codable {
    var id: String
    var kind: MediaKind
    var title: String
    var subtitle: String
    var streamURL: String
    var artworkURL: String?
    var station: Station?
    var duration: Double?
    /// Chapters of an episode, given by the feed or by a JSON file.
    var chapters: [Chapter]? = nil
    var chaptersURL: String? = nil

    static func radio(_ s: Station) -> MediaItem {
        MediaItem(id: s.url, kind: .radio, title: s.cleanTitle, subtitle: s.group, streamURL: s.url, station: s)
    }
}

@MainActor
final class PlaybackClock: ObservableObject {
    @Published var position: Double = 0
}

/// Where the play queue comes from: used by the full player (track list, suggestions).
enum PlayContext: Equatable {
    case localAlbum(String)
    case plexAlbum(PlexAlbum)
    case podcast(String)
}

/// Current title of a radio station, when the station sends it.
struct TrackInfo: Equatable {
    var artist: String
    var title: String
    var coverURL: String?

    var searchQuery: String { "\(artist) \(title)" }
    var spotifyURL: URL? { Links.spotify(searchQuery) }
    var appleMusicURL: URL? { Links.appleMusic(searchQuery) }
}

enum Links {
    /// Olivier's Ko-fi page, to support Player (Mac only: not on iPhone and iPad, see the App Store rules).
    static let kofi = URL(string: "https://ko-fi.com/utopiazlelab")!
    static func spotify(_ q: String) -> URL? {
        URL(string: "https://open.spotify.com/search/" + (q.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? ""))
    }
    static func appleMusic(_ q: String) -> URL? {
        URL(string: "https://music.apple.com/fr/search?term=" + (q.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""))
    }
}

/// Single playback engine for the three sections: AVPlayer, Control Center, media keys.
@MainActor
final class AudioEngine: ObservableObject {
    @Published private(set) var current: MediaItem?
    @Published private(set) var isPlaying = false
    @Published private(set) var isLoading = false
    /// The position changes twice per second: it has its own observed object,
    /// so that only the progress bars are redrawn.
    let clock = PlaybackClock()
    private(set) var position: Double {
        get { clock.position }
        set { if clock.position != newValue { clock.position = newValue } }
    }
    @Published private(set) var duration: Double = 0
    @Published private(set) var track: TrackInfo?
    @Published private(set) var program: String?
    @Published private(set) var cover: NSImage?
    @Published private(set) var errorMessage: String?
    @Published private(set) var queue: [MediaItem] = []
    @Published private(set) var queueIndex = 0
    @Published private(set) var context: PlayContext?
    @Published private(set) var repeatMode: RepeatMode = .off
    @Published private(set) var shuffled = false
    /// Sleep timer "at the end of the track".
    var stopAfterCurrent = false
    /// Chromecast selected: playback goes to it instead of the Mac's speakers.
    var cast: CastManager?
    /// True when the current item is playing on the Chromecast.
    private var castingCurrent = false
    @Published var volume: Float = 0.8 {
        didSet {
            player.volume = volume
            UserDefaults.standard.set(volume, forKey: "volume")
            if let cast, cast.isCasting { cast.setVolume(Double(volume)) }
        }
    }

    /// List of stations, to switch from one to the next.
    var stations: [Station] = []
    var isLive: Bool { current?.kind == .radio }
    var station: Station? { current?.station }

    /// Play queue: the next track of an album is loaded in advance, for gapless playback.
    let player = AVQueuePlayer()
    private var currentAVItem: AVPlayerItem?
    private var nextPrepared: (index: Int, item: AVPlayerItem, gain: Float)?
    /// Chapters of the current episode.
    @Published private(set) var chapters: [Chapter] = []
    /// Podcast playback speed.
    @Published private(set) var rate: Float = UserDefaults.standard.object(forKey: "podcast-rate") as? Float ?? 1
    @Published private(set) var silenceSaved: Double = UserDefaults.standard.double(forKey: "silence-saved")
    @Published private(set) var skipSilence = UserDefaults.standard.bool(forKey: "skip-silence")
    @Published private(set) var voiceBoost = UserDefaults.standard.bool(forKey: "voice-boost")
    private var silenceStart: Date?
    private let meta = MetadataBridge()
    private var observations: [NSKeyValueObservation] = []
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var liveTask: Task<Void, Never>?
    private var playToken = UUID()
    private var lastSave = Date.distantPast

    init() {
        if let v = UserDefaults.standard.object(forKey: "volume") as? Float { volume = v }
        player.volume = volume
        meta.onTitle = { [weak self] raw in Task { @MainActor in self?.received(icy: raw) } }
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.5, preferredTimescale: 600), queue: .main) { [weak self] t in
            Task { @MainActor in self?.tick(t.seconds) }
        }
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: nil, queue: .main) { [weak self] n in
            Task { @MainActor in
                guard let self, (n.object as? AVPlayerItem) === self.currentAVItem else { return }
                self.finished()
            }
        }
        setupRemoteCommands()
        Hub.engine = self
        AudioProcessor.shared.onSilence = { [weak self] silent in Task { @MainActor in self?.silenceChanged(silent) } }
        _ = Equalizer.shared // equalizer settings sent to the audio processing at launch
        // Listening time, for "Your listening".
        Task {
            while true {
                try? await Task.sleep(nanoseconds: 15_000_000_000)
                if self.isPlaying, !self.isLoading, self.errorMessage == nil, let c = self.current {
                    ListeningStats.shared.add(15, item: c, track: self.track)
                }
            }
        }
    }

    // MARK: Starting playback

    /// At launch: the episode or the album that was playing when Player was closed (paused, at its position),
    /// otherwise the last radio station.
    func restoreLastStation() {
        guard current == nil else { return }
        if restoreLastEpisode() || restoreLastAlbum() { return }
        guard let url = UserDefaults.standard.string(forKey: "last"),
              let s = stations.first(where: { $0.url == url }) else { return }
        current = .radio(s)
    }

    func play(station s: Station) {
        queue = []; queueIndex = 0; context = nil
        UserDefaults.standard.set(s.url, forKey: "last")
        start(.radio(s))
    }

    /// Plays a list (album, episodes) starting from item `index`.
    func play(_ items: [MediaItem], from index: Int = 0, context: PlayContext? = nil) {
        guard items.indices.contains(index) else { return }
        resumeAt = nil
        queue = items; queueIndex = index; self.context = context; shuffled = false
        start(items[index])
    }

    /// Pauses (or stops a live radio), without restarting anything.
    func pause() {
        if isPlaying { togglePlay() }
    }

    /// Jumps to a track in the queue.
    func jump(to index: Int) {
        guard queue.indices.contains(index) else { return }
        resumeAt = nil
        queueIndex = index
        start(queue[index])
    }

    /// Restarts what is playing, after an output change (Chromecast or Mac).
    func restartCurrent() {
        guard let c = current, isPlaying else { return }
        if c.kind != .radio { EpisodeProgress.save(position, duration: duration, for: c.id) }
        start(c)
    }

    private func start(_ item: MediaItem) {
        saveProgress(force: true)
        let resume = takeResume(item)
        let token = UUID()
        playToken = token
        current = item
        rememberLast(item)
        track = nil; program = nil; cover = nil; errorMessage = nil
        chapters = item.chapters ?? []
        silenceStart = nil
        position = 0; duration = item.duration ?? 0
        isLoading = true; isPlaying = true
        castingCurrent = false
        liveTask?.cancel()
        observations = []
        updateNowPlaying()
        loadItemArtwork(item, token: token)

        Task {
            let resolved = item.kind == .radio ? await StreamResolver.resolve(item.streamURL) : URL(string: item.streamURL)
            guard self.playToken == token else { return }
            guard let url = resolved else { self.fail(String(localized: "Lien invalide pour \(item.title).")); return }
            if let cast = self.cast, cast.isCasting, !url.isFileURL {
                self.player.removeAllItems()
                self.currentAVItem = nil; self.nextPrepared = nil
                self.castingCurrent = true
                let artist = item.kind == .radio ? item.subtitle : (item.subtitle.components(separatedBy: " · ").first ?? "")
                cast.load(url: url, live: item.kind == .radio, title: item.title, artist: artist, image: item.artworkURL ?? item.station?.image)
                self.isLoading = false
                if let s = item.station { self.startLiveInfo(for: s, token: token) }
                self.updateNowPlaying()
                return
            }
            let avItem = AVPlayerItem(url: url)
            // Voice quality preserved when playing faster.
            if item.kind == .episode { avItem.audioTimePitchAlgorithm = .spectral }
            if item.kind == .radio {
                let output = AVPlayerItemMetadataOutput(identifiers: nil)
                output.setDelegate(self.meta, queue: .main)
                avItem.add(output)
            }
            self.observations = [
                avItem.observe(\.status, options: [.new]) { [weak self] it, _ in
                    Task { @MainActor in
                        guard let self, self.playToken == token else { return }
                        if it.status == .failed {
                            // Many radio stations have moved to https: we try once more before giving up.
                            if item.streamURL.hasPrefix("http://") {
                                var secure = item
                                secure.streamURL = "https://" + item.streamURL.dropFirst(7)
                                self.start(secure)
                            } else {
                                self.fail(String(localized: "\(item.title) ne répond pas pour le moment."))
                            }
                        }
                        if it.status == .readyToPlay, item.kind != .radio {
                            let d = it.duration.seconds
                            if d.isFinite, d > 0 { self.duration = d }
                        }
                    }
                },
                self.player.observe(\.timeControlStatus, options: [.new]) { [weak self] p, _ in
                    Task { @MainActor in
                        guard let self, self.playToken == token else { return }
                        self.isLoading = p.timeControlStatus == .waitingToPlayAtSpecifiedRate
                    }
                }
            ]
            self.player.removeAllItems()
            self.nextPrepared = nil
            self.currentAVItem = avItem
            self.player.insert(avItem, after: nil)
            self.player.defaultRate = item.kind == .episode ? self.rate : 1
            if item.kind == .episode, let saved = EpisodeProgress.position(for: item.id), saved > 30 {
                _ = await self.player.seek(to: CMTime(seconds: saved, preferredTimescale: 600))
            } else if let resume {
                _ = await self.player.seek(to: CMTime(seconds: resume, preferredTimescale: 600))
                self.position = resume
            }
            self.configureProcessing(for: item, avItem: avItem)
            self.player.play()
            if let s = item.station { self.startLiveInfo(for: s, token: token) }
            if item.kind == .episode, self.chapters.isEmpty {
                Task {
                    let list = await Chapters.load(for: item, asset: avItem.asset)
                    if self.playToken == token { self.chapters = list }
                }
            }
            self.prepareNext(token: token)
        }
    }

    // MARK: Controls

    func togglePlay() {
        if let cast, castingCurrent, cast.isCasting, current != nil, cast.hasMedia {
            if isPlaying { cast.pause(); isPlaying = false } else { cast.resume(); isPlaying = true }
            updateNowPlaying()
            return
        }
        if isPlaying {
            if isLive { stop() } else { player.pause(); isPlaying = false; saveProgress(force: true); ListeningStats.shared.save(); updateNowPlaying() }
        } else if let c = current {
            if !isLive, player.currentItem != nil { player.play(); isPlaying = true; updateNowPlaying() }
            else if let s = c.station { play(station: s) } else { start(c) }
        } else if let first = stations.first {
            play(station: first)
        }
    }

    /// A live radio does not pause: we stop it, and resume at the live point.
    func stop() {
        if let cast, castingCurrent, cast.isCasting { cast.stopMedia() }
        saveProgress(force: true)
        playToken = UUID()
        liveTask?.cancel()
        player.removeAllItems()
        currentAVItem = nil; nextPrepared = nil
        isPlaying = false; isLoading = false
        ListeningStats.shared.save()
        updateNowPlaying()
    }

    func next() {
        resumeAt = nil
        if isLive || queue.isEmpty { stepStation(1) }
        else if queueIndex + 1 < queue.count { queueIndex += 1; start(queue[queueIndex]) }
        else if repeatMode == .all { queueIndex = 0; start(queue[0]) }
    }

    func previous() {
        if position <= 5 { resumeAt = nil }
        if isLive || queue.isEmpty { stepStation(-1); return }
        if position > 5 { seek(to: 0) }
        else if queueIndex > 0 { queueIndex -= 1; start(queue[queueIndex]) }
    }

    func seek(to seconds: Double) {
        guard !isLive else { return }
        if let cast, castingCurrent, cast.isCasting { cast.seek(max(0, seconds)) }
        player.seek(to: CMTime(seconds: max(0, seconds), preferredTimescale: 600))
        position = seconds
        // Episode or album track restored at launch and not started yet: the new position is kept for when it starts.
        if currentAVItem == nil, !castingCurrent {
            if let c = current, c.kind == .track, resumeAt != nil { resumeAt = (c.id, max(0, seconds)); saveAlbumPosition() }
            saveProgress(force: true)
        }
        updateNowPlaying()
    }

    func skip(_ delta: Double) { seek(to: position + delta) }

    private func stepStation(_ d: Int) {
        guard !stations.isEmpty else { return }
        let i = stations.firstIndex { $0.url == current?.station?.url } ?? -d
        play(station: stations[(i + d + stations.count) % stations.count])
    }

    private func finished() {
        if current?.kind == .episode, let id = current?.id { EpisodeProgress.markPlayed(id) }
        if stopAfterCurrent {
            stopAfterCurrent = false
            player.pause(); player.removeAllItems()
            currentAVItem = nil; nextPrepared = nil
            isPlaying = false; position = 0; updateNowPlaying()
            SleepTimer.shared.finishedByTrackEnd()
            return
        }
        if repeatMode == .one, let c = current { start(c); return }
        if let n = nextPrepared, n.index == queueIndex + 1, queue.indices.contains(n.index) { adopt(n); return }
        if queueIndex + 1 < queue.count { queueIndex += 1; start(queue[queueIndex]) }
        else if repeatMode == .all, !queue.isEmpty { queueIndex = 0; start(queue[0]) }
        else { isPlaying = false; position = 0; albumFinished(); updateNowPlaying() }
    }

    // MARK: Gapless playback, normalized volume, effects

    /// Equalizer for everything, normalized volume (ReplayGain) for tracks, voice boost and silence skipping for episodes.
    private func configureProcessing(for item: MediaItem, avItem: AVPlayerItem) {
        let p = AudioProcessor.shared
        p.reset()
        p.gain = 1
        p.playingItem = avItem
        p.voiceBoost = item.kind == .episode && voiceBoost
        p.detectSilence = item.kind == .episode && skipSilence
        switch item.kind {
        case .radio:
            if p.equalizerActive { Task { await p.attach(to: avItem) } }
        case .episode: Task { await p.attach(to: avItem) }
        case .track:
            let replayGain = UserDefaults.standard.object(forKey: "replaygain") as? Bool ?? true
            guard replayGain || p.equalizerActive else { return }
            Task {
                var g: Float?
                if replayGain { g = await AudioProcessor.replayGain(of: avItem.asset) }
                guard self.currentAVItem === avItem, g != nil || p.equalizerActive else { return }
                if let g { p.gain = g }
                await p.attach(to: avItem)
            }
        }
    }

    /// Prepares the next track of the album: it starts with no gap at the end of this one.
    private func prepareNext(token: UUID) {
        guard queueIndex + 1 < queue.count, !stopAfterCurrent, repeatMode != .one, !castingCurrent else { return }
        let index = queueIndex + 1
        let next = queue[index]
        guard next.kind == .track, let url = URL(string: next.streamURL) else { return }
        Task {
            let it = AVPlayerItem(url: url)
            var gain: Float = 1
            if UserDefaults.standard.object(forKey: "replaygain") as? Bool ?? true,
               let g = await AudioProcessor.replayGain(of: it.asset) {
                gain = g
                await AudioProcessor.shared.attach(to: it)
            } else if AudioProcessor.shared.equalizerActive {
                await AudioProcessor.shared.attach(to: it)
            }
            guard self.playToken == token, self.queueIndex + 1 == index, let current = self.currentAVItem,
                  !self.stopAfterCurrent, self.player.canInsert(it, after: current) else { return }
            self.player.insert(it, after: current)
            self.nextPrepared = (index, it, gain)
        }
    }

    /// The next track, already loaded, has just taken over.
    private func adopt(_ n: (index: Int, item: AVPlayerItem, gain: Float)) {
        let token = UUID()
        playToken = token
        queueIndex = n.index
        let item = queue[n.index]
        current = item
        rememberLast(item)
        track = nil; program = nil; errorMessage = nil
        position = 0; duration = item.duration ?? 0
        nextPrepared = nil
        currentAVItem = n.item
        AudioProcessor.shared.reset()
        AudioProcessor.shared.gain = n.gain
        AudioProcessor.shared.playingItem = n.item
        observations = [
            player.observe(\.timeControlStatus, options: [.new]) { [weak self] p, _ in
                Task { @MainActor in
                    guard let self, self.playToken == token else { return }
                    self.isLoading = p.timeControlStatus == .waitingToPlayAtSpecifiedRate
                }
            }
        ]
        loadItemArtwork(item, token: token)
        updateNowPlaying()
        prepareNext(token: token)
    }

    func setRate(_ r: Float) {
        rate = r
        UserDefaults.standard.set(r, forKey: "podcast-rate")
        guard current?.kind == .episode else { return }
        player.defaultRate = r
        if isPlaying { player.rate = r }
        updateNowPlaying()
    }

    func setSkipSilence(_ on: Bool) {
        skipSilence = on
        UserDefaults.standard.set(on, forKey: "skip-silence")
        AudioProcessor.shared.detectSilence = on && current?.kind == .episode
        if !on { silenceChanged(false) }
    }

    func setVoiceBoost(_ on: Bool) {
        voiceBoost = on
        UserDefaults.standard.set(on, forKey: "voice-boost")
        AudioProcessor.shared.voiceBoost = on && current?.kind == .episode
    }

    private var silenceRate: Float { min(3, max(2, rate * 2)) }

    /// During a silence, the episode runs at high speed; we count the time saved.
    private func silenceChanged(_ silent: Bool) {
        if silent {
            guard skipSilence, isPlaying, current?.kind == .episode, !castingCurrent else { return }
            silenceStart = Date()
            player.rate = silenceRate
        } else if let start = silenceStart {
            silenceStart = nil
            silenceSaved += Date().timeIntervalSince(start) * Double(silenceRate / rate - 1)
            UserDefaults.standard.set(silenceSaved, forKey: "silence-saved")
            if isPlaying { player.rate = rate }
        }
    }

    // MARK: Shuffle and repeat

    enum RepeatMode { case off, all, one }

    func cycleRepeat() {
        switch repeatMode {
        case .off: repeatMode = .all
        case .all: repeatMode = .one
        case .one: repeatMode = .off
        }
    }

    /// Shuffles the rest of the queue (the current track stays first).
    func toggleShuffle() {
        guard queue.count > 1 else { shuffled = false; return }
        shuffled.toggle()
        guard shuffled else { return }
        let head = Array(queue[...queueIndex])
        let rest = Array(queue[(queueIndex + 1)...]).shuffled()
        queue = head + rest
    }

    /// Progress reported by the Chromecast.
    func castProgress(_ seconds: Double, finished: Bool) {
        guard castingCurrent, let c = current, c.kind != .radio else { return }
        if seconds.isFinite, seconds > 0 { position = seconds }
        if finished, isPlaying { self.finished() }
    }

    private func fail(_ message: String) {
        errorMessage = message
        isPlaying = false; isLoading = false
        player.removeAllItems()
        currentAVItem = nil; nextPrepared = nil
        updateNowPlaying()
    }

    private func tick(_ seconds: Double) {
        guard !isLive, seconds.isFinite else { return }
        position = seconds
        saveProgress(force: false)
    }

    /// Saves the position of the episode right away (Player is quitting).
    func saveProgressNow() { saveProgress(force: true) }

    // MARK: Last episode

    /// The episode being listened to is kept, so that Player reopens on it after being quit.
    private static let lastEpisodeKey = "last-episode"
    private static let lastEpisodePodcastKey = "last-episode-podcast"

    private func rememberLastEpisode(_ item: MediaItem) {
        let d = UserDefaults.standard
        guard item.kind == .episode, let data = try? JSONEncoder().encode(item) else {
            d.removeObject(forKey: Self.lastEpisodeKey)
            d.removeObject(forKey: Self.lastEpisodePodcastKey)
            return
        }
        d.set(data, forKey: Self.lastEpisodeKey)
        if case .podcast(let p) = context { d.set(p, forKey: Self.lastEpisodePodcastKey) } else { d.removeObject(forKey: Self.lastEpisodePodcastKey) }
    }

    /// Puts back the episode that was playing, paused at its saved position, ready to resume.
    /// Nothing is restored if it was played to the end.
    private func restoreLastEpisode() -> Bool {
        let d = UserDefaults.standard
        guard let data = d.data(forKey: Self.lastEpisodeKey),
              let item = try? JSONDecoder().decode(MediaItem.self, from: data),
              !EpisodeProgress.isPlayed(item.id) else { return false }
        current = item
        queue = [item]; queueIndex = 0
        if let p = d.string(forKey: Self.lastEpisodePodcastKey) { context = .podcast(p) }
        chapters = item.chapters ?? []
        duration = item.duration ?? EpisodeProgress.duration(for: item.id) ?? 0
        position = EpisodeProgress.position(for: item.id) ?? 0
        loadItemArtwork(item, token: playToken)
        return true
    }

    private func saveProgress(force: Bool) {
        guard let c = current, c.kind != .radio, position > 0 else { return }
        // A restored album track that has not started yet keeps its saved position.
        if c.kind == .track, resumeAt != nil { return }
        guard force || Date().timeIntervalSince(lastSave) > 10 else { return }
        lastSave = Date()
        if c.kind == .track { saveAlbumPosition() } else { EpisodeProgress.save(position, duration: duration, for: c.id) }
    }

    // MARK: Last album

    /// The album (or track list) being listened to, with its current track and position, so that Player
    /// reopens on it, paused, ready to resume. Files and links without a query only: a Plex or Subsonic
    /// link carries its access token in the query, and is never written to the settings.
    private static let lastAlbumKey = "last-album"
    private static let lastAlbumPositionKey = "last-album-position"
    private struct SavedAlbum: Codable {
        var items: [MediaItem]
        var index: Int
        var album: String?
    }
    /// Track restored at launch and the position to start it from, once.
    private var resumeAt: (id: String, seconds: Double)?

    private var albumContext: String? {
        if case .localAlbum(let id) = context { return id }
        return nil
    }

    private static func storable(_ m: MediaItem) -> Bool {
        guard m.kind == .track, let u = URL(string: m.streamURL) else { return false }
        return u.isFileURL || u.query == nil
    }

    private func rememberLast(_ item: MediaItem, index forced: Int? = nil) {
        rememberLastEpisode(item)
        let d = UserDefaults.standard
        let list = queue.isEmpty ? [item] : queue
        let index = forced ?? (list.indices.contains(queueIndex) && list[queueIndex].id == item.id
            ? queueIndex : list.firstIndex { $0.id == item.id } ?? 0)
        // The saved position is kept while it is the same track, until playback has really started:
        // if the track can't be played now (offline), the position is still there next time.
        if forced != nil || d.dictionary(forKey: Self.lastAlbumPositionKey)?["id"] as? String != list[index].id {
            d.removeObject(forKey: Self.lastAlbumPositionKey)
        }
        guard item.kind == .track, list.allSatisfy(Self.storable),
              let data = try? JSONEncoder().encode(SavedAlbum(items: list, index: index, album: albumContext)) else {
            d.removeObject(forKey: Self.lastAlbumKey)
            return
        }
        d.set(data, forKey: Self.lastAlbumKey)
    }

    /// Album played to the end: next time, it starts again from its first track.
    private func albumFinished() {
        guard current?.kind == .track, let first = queue.first else { return }
        rememberLast(first, index: 0)
    }

    private func saveAlbumPosition() {
        guard let c = current, c.kind == .track, UserDefaults.standard.data(forKey: Self.lastAlbumKey) != nil else { return }
        var seconds = position
        if let r = resumeAt, r.id == c.id { seconds = r.seconds }
        UserDefaults.standard.set(["id": c.id, "seconds": seconds] as [String: Any], forKey: Self.lastAlbumPositionKey)
    }

    /// Puts back the album that was playing, paused on the same track and at the same moment.
    private func restoreLastAlbum() -> Bool {
        let d = UserDefaults.standard
        guard let data = d.data(forKey: Self.lastAlbumKey),
              let saved = try? JSONDecoder().decode(SavedAlbum.self, from: data),
              saved.items.allSatisfy(Self.storable), saved.items.indices.contains(saved.index) else { return false }
        let item = saved.items[saved.index]
        var at = 0.0
        if let p = d.dictionary(forKey: Self.lastAlbumPositionKey), p["id"] as? String == item.id,
           let s = p["seconds"] as? Double, s.isFinite, s >= 5 { at = s }
        queue = saved.items; queueIndex = saved.index
        if let a = saved.album { context = .localAlbum(a) }
        current = item
        duration = item.duration ?? 0
        position = at
        resumeAt = (item.id, at)
        loadItemArtwork(item, token: playToken)
        return true
    }

    /// Position at which to start this track: the one saved when Player was closed, once.
    private func takeResume(_ item: MediaItem) -> Double? {
        defer { resumeAt = nil }
        guard let r = resumeAt, r.id == item.id, r.seconds >= 5 else { return nil }
        return r.seconds
    }

    // MARK: Title and artwork

    private func loadItemArtwork(_ item: MediaItem, token: UUID) {
        Task {
            var img: NSImage?
            if let s = item.station { img = await Artwork.shared.image(for: s) }
            else if let src = item.artworkURL { img = await Artwork.shared.remote(src) }
            guard self.playToken == token, self.track == nil else { return }
            self.cover = img
            self.updateNowPlaying()
        }
    }

    private func received(icy raw: String) {
        guard let s = current?.station, RadioFrance.id(for: s.url) == nil else { return }
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        var artist = "", title = ""
        if let r = text.range(of: #"text="[^"]*""#, options: .regularExpression) {
            // iHeart format (Power 105.1, Hot 97…): "Artist - text="Title" song_spot="M" …"
            title = String(text[r].dropFirst(6).dropLast())
            artist = String(text[..<r.lowerBound]).trimmingCharacters(in: .whitespaces)
            if artist.hasSuffix("-") { artist = String(artist.dropLast()) }
            if artist.isEmpty, let a = text.range(of: #"artist="[^"]+""#, options: .regularExpression) {
                artist = String(text[a].dropFirst(8).dropLast())
            }
        } else {
            let parts = text.components(separatedBy: " - ")
            if parts.count >= 2 {
                artist = parts[0]
                title = parts.dropFirst().joined(separator: " - ")
            }
        }
        artist = artist.trimmingCharacters(in: .whitespaces)
        title = title.trimmingCharacters(in: .whitespaces)
        let name = s.cleanTitle.lowercased()
        // No usable title (jingle, station name, ad): we show the station.
        guard !artist.isEmpty, !title.isEmpty, artist.lowercased() != name, title.lowercased() != name,
              !title.contains("=\""), !artist.contains("=\"") else { setTrack(nil); return }
        setTrack(TrackInfo(artist: artist.capitalizedIfShouting, title: title.capitalizedIfShouting, coverURL: nil))
    }

    private func setTrack(_ t: TrackInfo?) {
        guard t != track else { return }
        track = t
        updateNowPlaying()
        if let t, let s = current?.station { History.shared.record(t, on: s) }
        if let t, AppSettings.shared.notifications {
            Notifier.post(title: t.title, body: "\(t.artist) · \(current?.title ?? "")")
        }
        let token = playToken
        Task {
            var img: NSImage?
            var src = t?.coverURL
            if src == nil, let t { src = await CoverFinder.cover(artist: t.artist, title: t.title) }
            if let src {
                img = await Artwork.shared.remote(src)
                if img != nil, let t { History.shared.attachCover(src, to: t) }
            }
            if img == nil, let s = self.current?.station { img = await Artwork.shared.image(for: s) }
            if self.track == t, self.playToken == token { self.cover = img; self.updateNowPlaying() }
        }
    }

    private func startLiveInfo(for station: Station, token: UUID) {
        guard let id = RadioFrance.id(for: station.url) else { return }
        liveTask = Task {
            while !Task.isCancelled, self.playToken == token {
                let info = await RadioFrance.now(id: id)
                guard self.playToken == token else { return }
                if let t = info.track { self.setTrack(t) } else { self.program = info.program; self.setTrack(nil) }
                try? await Task.sleep(nanoseconds: UInt64(info.refresh * 1_000_000_000))
            }
        }
    }

    // MARK: Control Center and media keys

    private func setupRemoteCommands() {
        let c = MPRemoteCommandCenter.shared()
        c.playCommand.addTarget { [weak self] _ in Task { @MainActor in if self?.isPlaying == false { self?.togglePlay() } }; return .success }
        c.pauseCommand.addTarget { [weak self] _ in Task { @MainActor in if self?.isPlaying == true { self?.togglePlay() } }; return .success }
        c.togglePlayPauseCommand.addTarget { [weak self] _ in Task { @MainActor in self?.togglePlay() }; return .success }
        c.nextTrackCommand.addTarget { [weak self] _ in Task { @MainActor in self?.next() }; return .success }
        c.previousTrackCommand.addTarget { [weak self] _ in Task { @MainActor in self?.previous() }; return .success }
        c.changePlaybackPositionCommand.addTarget { [weak self] e in
            if let e = e as? MPChangePlaybackPositionCommandEvent { Task { @MainActor in self?.seek(to: e.positionTime) } }
            return .success
        }
    }

    func updateNowPlaying() {
        let center = MPNowPlayingInfoCenter.default()
        guard let c = current else { center.nowPlayingInfo = nil; return }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track?.title ?? c.title,
            MPMediaItemPropertyArtist: track?.artist ?? (program ?? c.subtitle),
            MPNowPlayingInfoPropertyIsLiveStream: isLive
        ]
        if !isLive {
            info[MPMediaItemPropertyPlaybackDuration] = duration
            info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = position
            info[MPNowPlayingInfoPropertyPlaybackRate] = isPlaying ? Double(c.kind == .episode ? rate : 1) : 0.0
        }
        if let img = cover { info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: img.size) { _ in img } }
        center.nowPlayingInfo = info
        center.playbackState = isPlaying ? .playing : (isLive ? .stopped : .paused)
    }
}

/// Artwork of a song heard on the radio, through the Apple Music directory.
enum CoverFinder {
    static func cover(artist: String, title: String) async -> String? {
        var c = URLComponents(string: "https://itunes.apple.com/search")!
        c.queryItems = [URLQueryItem(name: "term", value: "\(artist) \(title)"), URLQueryItem(name: "entity", value: "song"),
                        URLQueryItem(name: "limit", value: "1")]
        guard let src = c.url?.absoluteString, let data = await Artwork.download(src),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let first = (json["results"] as? [[String: Any]])?.first,
              let art = first["artworkUrl100"] as? String else { return nil }
        return art.replacingOccurrences(of: "100x100", with: "600x600")
    }
}

/// Playback position of episodes, to resume where we left off.
enum EpisodeProgress {
    private static let key = "episodeProgress"
    private static var all: [String: [Double]] {
        get { UserDefaults.standard.dictionary(forKey: key) as? [String: [Double]] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }
    static func position(for id: String) -> Double? { all[id]?.first }
    static func fraction(for id: String) -> Double? {
        guard let v = all[id], v.count == 2, v[1] > 0 else { return nil }
        return min(1, v[0] / v[1])
    }
    static func save(_ pos: Double, duration: Double, for id: String) { all[id] = [pos, duration] }
    static func markPlayed(_ id: String) { all[id] = [0, -1] }
    static func isPlayed(_ id: String) -> Bool { all[id]?.last == -1 }
    static func duration(for id: String) -> Double? {
        guard let v = all[id], v.count == 2, v[1] > 0 else { return nil }
        return v[1]
    }
}

/// Receives the stream's ICY metadata ("Artist - Title").
final class MetadataBridge: NSObject, AVPlayerItemMetadataOutputPushDelegate {
    var onTitle: ((String) -> Void)?

    func metadataOutput(_ output: AVPlayerItemMetadataOutput,
                        didOutputTimedMetadataGroups groups: [AVTimedMetadataGroup],
                        from track: AVPlayerItemTrack?) {
        for group in groups {
            for item in group.items {
                let isTitle = item.commonKey == .commonKeyTitle
                    || (item.identifier?.rawValue.lowercased().contains("streamtitle") ?? false)
                guard isTitle else { continue }
                Task {
                    if let value = try? await item.load(.stringValue), !value.isEmpty {
                        await MainActor.run { self.onTitle?(value) }
                    }
                }
            }
        }
    }
}

/// Turns a .pls / .m3u link into a direct stream link.
enum StreamResolver {
    static func resolve(_ link: String) async -> URL? {
        guard let url = URL(string: link) else { return nil }
        let ext = url.pathExtension.lowercased()
        guard ext == "pls" || ext == "m3u" else { return url }
        guard let data = await Artwork.download(link),
              let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else { return url }
        for line in text.components(separatedBy: .newlines) {
            var l = line.trimmingCharacters(in: .whitespaces)
            if let eq = l.firstIndex(of: "="), l.lowercased().hasPrefix("file") { l = String(l[l.index(after: eq)...]) }
            if l.hasPrefix("http"), let u = URL(string: l) { return u }
        }
        return url
    }
}

/// Current title of Radio France stations (FIP and its webradios, Mouv', Inter…).
enum RadioFrance {
    private static let ids: [String: Int] = [
        "franceinter": 1, "franceinfo": 2, "francemusique": 4, "franceculture": 5, "mouv": 6, "fip": 7,
        "fiprock": 64, "fipjazz": 65, "fipgroove": 66, "fipworld": 69, "fipnouveautes": 70, "fipreggae": 71,
        "fipelectro": 74, "fipmetal": 77, "fippop": 78, "fiphiphop": 95, "fipsacrefrancais": 96
    ]

    static func id(for streamURL: String) -> Int? {
        guard let r = streamURL.range(of: #"icecast\.radiofrance\.fr/[a-z]+-"#, options: .regularExpression) else { return nil }
        let key = streamURL[r].replacingOccurrences(of: "icecast.radiofrance.fr/", with: "").dropLast()
        return ids[String(key)]
    }

    struct Now { var track: TrackInfo?; var program: String?; var refresh: Double }

    static func now(id: Int) async -> Now {
        let src = "https://api.radiofrance.fr/livemeta/live/\(id)/transistor_musical_player"
        guard let data = await Artwork.download(src),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let now = json["now"] as? [String: Any] else { return Now(track: nil, program: nil, refresh: 30) }
        let refresh = min(max(((json["delayToRefresh"] as? Double) ?? 30000) / 1000, 15), 120)
        let second = now["secondLine"] as? String ?? ""
        let parts = second.components(separatedBy: " • ")
        if parts.count >= 2 {
            let cover = (now["cover"] as? String).map { "https://www.radiofrance.fr/pikapi/images/\($0)/400x400" }
            return Now(track: TrackInfo(artist: parts[0].capitalizedIfShouting,
                                        title: parts.dropFirst().joined(separator: " • "), coverURL: cover),
                       program: nil, refresh: refresh)
        }
        return Now(track: nil, program: second.isEmpty ? now["firstLine"] as? String : second, refresh: refresh)
    }
}

extension String {
    /// "THE BEACH BOYS" becomes "The Beach Boys".
    var capitalizedIfShouting: String { self == uppercased() && count > 3 ? localizedCapitalized : self }
}

func formatTime(_ s: Double) -> String {
    guard s.isFinite, s >= 0 else { return "--:--" }
    let t = Int(s), h = t / 3600, m = (t % 3600) / 60, sec = t % 60
    return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
}

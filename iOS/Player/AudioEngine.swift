import AVFoundation
import MediaPlayer
import CoreImage
import SwiftUI
import UIKit

@MainActor
final class PlaybackClock: ObservableObject {
    @Published var position: Double = 0
}

/// Activates the audio session away from the main thread. `setActive(true)` can block for a while, and Apple
/// warns that calling it on the main thread can make the interface unresponsive. The asynchronous
/// `activate(options:)` only exists from iOS 27, and Player supports iOS 17.
enum AudioSessionActivator {
    private static let queue = DispatchQueue(label: "net.utopiaz.player.audio-session", qos: .userInitiated)

    /// The session plays next to other apps (`share`). Only used on `queue`.
    nonisolated(unsafe) private static var isShared = false

    /// Returns once the session is active (or activation failed: playback then tries anyway, as before).
    static func activate() async {
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            queue.async {
                let session = AVAudioSession.sharedInstance()
                do {
                    if isShared { try setPlaybackCategory() }
                    try session.setActive(true)
                    isShared = false
                } catch {
                    // In the background, iOS may refuse to stop another app's audio: the alarm then plays next to it.
                    if isShared { try? setSharedCategory(); try? session.setActive(true) }
                }
                done.resume()
            }
        }
    }

    /// Activates the session without stopping other apps' audio (silence of the alarm's direct start).
    static func share() async {
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            queue.async {
                try? setSharedCategory()
                isShared = true
                try? AVAudioSession.sharedInstance().setActive(true)
                done.resume()
            }
        }
    }

    static func setPlaybackCategory() throws {
        try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, policy: .longFormAudio)
    }

    private static func setSharedCategory() throws {
        try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: .mixWithOthers)
    }
}

/// Single playback engine: radio stations, Plex tracks and podcast episodes.
/// Background playback, lock screen, AirPlay, offline files.
@MainActor
final class AudioEngine: ObservableObject {
    static let shared = AudioEngine()

    @Published private(set) var current: MediaItem?
    @Published private(set) var isPlaying = false
    @Published private(set) var isLoading = false
    @Published private(set) var track: TrackInfo?
    @Published private(set) var program: String?
    @Published private(set) var cover: UIImage?
    @Published private(set) var errorMessage: String?
    @Published private(set) var queue: [MediaItem] = []
    @Published private(set) var queueIndex = 0
    @Published private(set) var duration: Double = 0
    /// Sleep timer: end time, or nil.
    @Published private(set) var sleepAt: Date?
    /// Timer "at the end of the episode or track".
    @Published private(set) var sleepAtEnd = false
    /// Podcast playback speed (1 = normal).
    @Published private(set) var rate: Float = UserDefaults.standard.object(forKey: "podcast-rate") as? Float ?? 1
    /// The album was picked in the record crate: the player shows the turntable, whatever the chosen theme.
    @Published private(set) var onTurntable = false
    /// The record is on its way from the crate to the turntable.
    @Published private(set) var recordLanding = false
    /// Counts what is asked to be played: the crate gives up a record still loading if something else was started.
    private(set) var playRequests = 0
    /// Two colors taken from the artwork, for the full player's background.
    @Published private(set) var tint: (top: Color, bottom: Color)?
    /// The position changes twice per second: it has its own observed object.
    let clock = PlaybackClock()
    private(set) var position: Double {
        get { clock.position }
        set { if clock.position != newValue { clock.position = newValue } }
    }

    /// List of stations, to switch from one to the next, in the order of the Radios screen.
    var stations: [Station] = [] {
        didSet { stations = StationStore.ownStationsFirst(stations) }
    }
    var isLive: Bool { current?.kind == .radio }
    var station: Station? { current?.station }

    /// Play queue: the next track of an album is loaded in advance, for gapless playback.
    let player = AVQueuePlayer()
    private var currentAVItem: AVPlayerItem?
    private var nextPrepared: (index: Int, item: AVPlayerItem, gain: Float)?
    /// Chapters of the current episode.
    @Published private(set) var chapters: [Chapter] = []
    /// Time saved by shortening silences, in seconds, all time.
    @Published private(set) var silenceSaved: Double = UserDefaults.standard.double(forKey: "silence-saved")
    @Published private(set) var skipSilence = UserDefaults.standard.bool(forKey: "skip-silence")
    @Published private(set) var voiceBoost = UserDefaults.standard.bool(forKey: "voice-boost")
    private var silenceStart: Date?
    private let meta = MetadataBridge()
    private var observations: [NSKeyValueObservation] = []
    private var liveTask: Task<Void, Never>?
    private var sleepTask: Task<Void, Never>?
    private var rampTask: Task<Void, Never>?
    private var playToken = UUID()
    private(set) var resumeAfterInterruption = false
    /// The last playback stopped without anyone asking: error, end of the stream, call, headphones unplugged.
    private(set) var stoppedOnItsOwn = false {
        didSet { if !stoppedOnItsOwn { headphonesUnplugged = false } }
    }
    /// That stop was due to headphones unplugged or out of battery.
    private(set) var headphonesUnplugged = false
    /// Sound is really coming out: not loading, not stalled, not failed.
    var isHeard: Bool { isPlaying && errorMessage == nil && player.timeControlStatus == .playing }
    /// Seconds during which a new interruption is taken as part of the previous one, and the alarm's silence
    /// leaves the audio session alone (`KeepAwake`). iOS gives about 30 seconds in the background.
    static let interruptionGrace: TimeInterval = 20
    /// When playback has really begun since the last `start`.
    @Published private var heardAt: Date?
    /// What has already been tried for the radio station being played.
    private var radioRetry = RadioRetry()
    /// Waits for the sound to come back when a radio station goes silent while listening.
    private var stallWatch: Task<Void, Never>?
    /// When the station went silent.
    private var stalledAt: Date?
    /// The station chosen by the person, while another one of the same style plays because it does not answer.
    @Published private(set) var replacedStation: Station?
    /// The radio station did not answer and is being started again.
    @Published private(set) var isRetryingRadio = false
    /// A radio station is still connecting: `watchRadioStart` starts it again if needed.
    var isStartingRadio: Bool { isPlaying && isLive && heardAt == nil }
    /// When the last interruption (call, voice message, Siri…) stopped playback.
    private(set) var interruptedAt = Date.distantPast
    private var lastSave = Date.distantPast
    private var timeObserver: Any?

    private init() {
        configureSession()
        meta.onTitle = { [weak self] raw in Task { @MainActor in self?.received(icy: raw) } }
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.5, preferredTimescale: 600), queue: .main) { [weak self] t in
            let seconds = t.seconds
            Task { @MainActor in self?.tick(seconds) }
        }
        setupRemoteCommands()
        startListeningClock()
        AudioProcessor.shared.onSilence = { [weak self] silent in Task { @MainActor in self?.silenceChanged(silent) } }
        _ = Equalizer.shared // equalizer settings sent to the audio processing at launch
        let nc = NotificationCenter.default
        nc.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: nil, queue: .main) { [weak self] n in
            let item = n.object as? AVPlayerItem
            Task { @MainActor in
                guard let self, item === self.currentAVItem else { return }
                self.finished()
            }
        }
        nc.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] n in
            let info = n.userInfo
            Task { @MainActor in self?.interruption(info) }
        }
        nc.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] n in
            let reason = (n.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt).flatMap { AVAudioSession.RouteChangeReason(rawValue: $0) }
            // Headphones unplugged: we stop, like Music.
            if reason == .oldDeviceUnavailable { Task { @MainActor in if self?.isPlaying == true { self?.pause(); self?.stoppedOnItsOwn = true; self?.headphonesUnplugged = true } } }
        }
    }

    /// Counts listening time for "Your year in music".
    private func startListeningClock() {
        Task {
            while true {
                try? await Task.sleep(nanoseconds: 15_000_000_000)
                if self.isPlaying, !self.isLoading, self.errorMessage == nil, let c = self.current {
                    ListeningStats.shared.add(15, item: c, track: self.track)
                }
            }
        }
    }

    private func configureSession() {
        try? AudioSessionActivator.setPlaybackCategory()
    }

    // MARK: Starting playback

    /// At launch: the episode that was playing when Player was closed (paused, at its position),
    /// otherwise the last radio station.
    func restoreLastStation() {
        guard current == nil else { return }
        if restoreLastEpisode() { return }
        guard let url = UserDefaults.standard.string(forKey: "last"),
              let s = stations.first(where: { $0.url == url }) else { return }
        current = .radio(s)
        loadArtwork(.radio(s), token: playToken)
    }

    func play(_ s: Station) {
        UserDefaults.standard.set(s.url, forKey: "last")
        queue = []; queueIndex = 0
        playRequests += 1
        leaveTurntable()
        start(.radio(s))
    }

    /// Plays a list (album, episodes) starting from item `index`.
    func play(_ items: [MediaItem], from index: Int = 0) {
        guard items.indices.contains(index) else { return }
        queue = items; queueIndex = index
        playRequests += 1
        leaveTurntable()
        start(items[index])
    }

    /// Plays an album picked in the record crate. `landing`: the record first has to come down on the turntable.
    func playOnTurntable(_ items: [MediaItem], landing: Bool) {
        guard !items.isEmpty else { return }
        play(items)
        onTurntable = true
        recordLanding = landing
    }

    func recordLanded() { if recordLanding { recordLanding = false } }

    /// Back to the chosen theme.
    func leaveTurntable() {
        recordLanded()
        if onTurntable { onTurntable = false }
    }

    func jump(to index: Int) {
        guard queue.indices.contains(index) else { return }
        queueIndex = index
        start(queue[index])
    }

    /// `retry`: for a radio station, what has already been tried (`retryRadio`).
    private func start(_ item: MediaItem, streamURL: String? = nil, retry: RadioRetry = RadioRetry()) {
        saveProgress(force: true)
        resumeAfterInterruption = false
        stoppedOnItsOwn = false
        let token = UUID()
        playToken = token
        current = item
        rememberLastEpisode(item)
        track = nil; program = nil; errorMessage = nil
        chapters = []
        silenceStart = nil
        if streamURL == nil { setCover(nil) }
        position = 0; duration = item.duration ?? 0
        isLoading = true; isPlaying = true
        heardAt = nil
        stalledAt = nil
        stallWatch?.cancel()
        radioRetry = retry
        replacedStation = retry.original
        isRetryingRadio = retry.attempt > 0
        liveTask?.cancel()
        observations = []
        updateNowPlaying()
        loadArtwork(item, token: token)
        let link = streamURL ?? item.streamURL

        Task {
            await AudioSessionActivator.activate()
            let url = await self.resolveURL(item, link: link)
            guard self.playToken == token else { return }
            guard let url else {
                if URL(string: link)?.isFileURL == true {
                    self.fail(String(localized: "\(item.title) n'a pas pu être récupéré depuis le nuage. Vérifie ta connexion."))
                } else {
                    self.fail(String(localized: "Lien invalide pour \(item.title)."))
                }
                return
            }
            let avItem = self.makeItem(url, kind: item.kind)
            if item.kind == .radio {
                let output = AVPlayerItemMetadataOutput(identifiers: nil)
                output.setDelegate(self.meta, queue: .main)
                avItem.add(output)
            }
            self.observe(avItem, item: item, token: token, link: link, retry: retry)
            self.player.removeAllItems()
            self.nextPrepared = nil
            self.currentAVItem = avItem
            self.player.insert(avItem, after: nil)
            self.player.defaultRate = item.kind == .episode ? self.rate : 1
            if item.kind == .episode, let saved = EpisodeProgress.position(for: item.id), saved > 30 {
                _ = await self.player.seek(to: CMTime(seconds: saved, preferredTimescale: 600))
                self.position = saved
            }
            self.configureProcessing(for: item, avItem: avItem)
            self.player.play()
            if item.kind == .radio { self.watchRadioStart(item, token: token, retry: retry) }
            if let s = item.station { self.startLiveInfo(for: s, token: token) }
            if item.kind == .episode {
                Task {
                    let list = await Chapters.load(for: item, asset: avItem.asset)
                    if self.playToken == token { self.chapters = list }
                }
            }
            self.prepareNext(token: token)
        }
    }

    /// URL to play: offline file, radio stream, cloud file (fetched first) or direct link.
    private func resolveURL(_ item: MediaItem, link: String) async -> URL? {
        if let local = Downloads.shared.localURL(for: item.id) { return local }
        if item.kind == .radio { return await StreamResolver.resolve(link) }
        if let file = URL(string: link), file.isFileURL {
            return await Task.detached { FolderLibrary.materialize(file) }.value
        }
        return URL(string: link)
    }

    private func makeItem(_ url: URL, kind: MediaKind) -> AVPlayerItem {
        let it: AVPlayerItem
        if let headers = Nextcloud.headers(for: url) {
            // Nextcloud: live playback, with the account's authentication.
            it = AVPlayerItem(asset: AVURLAsset(url: url, options: ["AVURLAssetHTTPHeaderFieldsKey": headers]))
        } else {
            it = AVPlayerItem(url: url)
        }
        // Voice quality preserved when playing faster.
        if kind == .episode { it.audioTimePitchAlgorithm = .spectral }
        return it
    }

    /// Seconds given to a radio station to be heard, at each attempt.
    private static let radioPatience: [Double] = [8, 8, 8]
    /// Seconds given to a station tried in its place, which only gets one attempt.
    private static let replacementPatience: Double = 12
    /// More seconds, once, for a station that has begun to answer: a slow connection is not a silent server.
    private static let slowStartPatience: Double = 6
    /// Stations tried in place of the one that does not answer.
    private static let maxReplacements = 3

    /// What has been tried since the person chose a radio station.
    private struct RadioRetry {
        var attempt = 0
        /// The station chosen, when another one is tried in its place.
        var original: Station?
        /// Addresses of the stations tried in its place.
        var replacements: [String] = []
    }

    /// Some stations send each listener to a server drawn at random, and part of them may not answer: AVPlayer
    /// then waits without any error. Without sound after a while, the station is started again.
    private func watchRadioStart(_ item: MediaItem, token: UUID, retry: RadioRetry) {
        let patience = retry.original == nil ? Self.radioPatience[min(retry.attempt, Self.radioPatience.count - 1)] : Self.replacementPatience
        func isSilent() -> Bool { playToken == token && isStartingRadio && player.timeControlStatus != .playing }
        Task {
            try? await Task.sleep(nanoseconds: UInt64(patience * 1_000_000_000))
            guard isSilent() else { return }
            if let avItem = self.currentAVItem, avItem.status == .readyToPlay || !avItem.loadedTimeRanges.isEmpty {
                try? await Task.sleep(nanoseconds: UInt64(Self.slowStartPatience * 1_000_000_000))
                guard isSilent() else { return }
            }
            self.retryRadio(item, retry)
        }
    }

    /// The server went silent while listening, without closing the connection: AVPlayer would wait for ever.
    private func watchStall(_ item: MediaItem, token: UUID) {
        stalledAt = Date()
        stallWatch = Task {
            try? await Task.sleep(nanoseconds: 12_000_000_000)
            guard !Task.isCancelled, self.playToken == token, self.heardAt != nil, self.player.timeControlStatus != .playing else { return }
            self.radioCut(item)
        }
    }

    /// The station refused the connection, or its server closed it or went silent while listening.
    private func radioCut(_ item: MediaItem) {
        guard isPlaying else { return }
        let token = playToken, retry = radioRetry
        // Cut soon after it started, it counts as a failed attempt: otherwise a broken station would start for ever.
        let wasListening = heardAt.map { (stalledAt ?? Date()).timeIntervalSince($0) > 60 } ?? false
        isLoading = true
        heardAt = nil
        Task {
            // It may be a short network cut: all the attempts must not be used at once.
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard self.playToken == token, self.isPlaying else { return }
            if wasListening {
                self.start((retry.original ?? item.station).map { .radio($0) } ?? item, retry: RadioRetry(attempt: 1))
            } else {
                self.retryRadio(item, retry)
            }
        }
    }

    /// Always from the station's own address: the https version tried after a failure may not exist.
    /// After the last attempt, a station of the same style takes over.
    private func retryRadio(_ item: MediaItem, _ retry: RadioRetry) {
        var next = retry
        // A replacement only gets one attempt.
        if retry.original == nil, retry.attempt + 1 < Self.radioPatience.count {
            next.attempt += 1
            start(item, streamURL: item.streamURL, retry: next)
            return
        }
        let original = retry.original ?? item.station
        if let original, retry.replacements.count < Self.maxReplacements,
           let station = StationStore.shared.loaded().replacement(for: original, excluding: retry.replacements) {
            next = RadioRetry(original: original, replacements: retry.replacements + [station.url])
            start(.radio(station), retry: next)
            return
        }
        // Nothing answers: back to the station chosen, so that the play button tries it again.
        if retry.original != nil, let original {
            current = .radio(original)
            replacedStation = nil
            setCover(nil)
            loadArtwork(.radio(original), token: playToken)
        }
        // Several stations in a row: the connection is more likely to be the cause.
        fail(retry.replacements.isEmpty
             ? String(localized: "\(item.title) ne répond pas pour le moment.")
             : String(localized: "Aucune radio ne répond. Vérifie ta connexion Internet."))
    }

    private func observe(_ avItem: AVPlayerItem, item: MediaItem, token: UUID, link: String, retry: RadioRetry = RadioRetry()) {
        observations = [
            avItem.observe(\.status, options: [.new]) { [weak self] it, _ in
                let status = it.status
                let d = it.duration.seconds
                Task { @MainActor in
                    guard let self, self.playToken == token else { return }
                    if status == .failed {
                        // Many radio stations have moved to https: we try once more before giving up.
                        if item.kind == .radio, link.hasPrefix("http://") {
                            self.start(item, streamURL: "https://" + link.dropFirst(7), retry: retry)
                        } else if item.kind == .radio {
                            self.radioCut(item)
                        } else {
                            self.fail(String(localized: "\(item.title) ne répond pas pour le moment."))
                        }
                    }
                    if status == .readyToPlay, item.kind != .radio, d.isFinite, d > 0 { self.duration = d; self.updateNowPlaying() }
                }
            },
            player.observe(\.timeControlStatus, options: [.new]) { [weak self] p, _ in
                let waiting = p.timeControlStatus == .waitingToPlayAtSpecifiedRate
                let playing = p.timeControlStatus == .playing
                Task { @MainActor in
                    guard let self, self.playToken == token else { return }
                    if playing, self.heardAt == nil { self.heardAt = Date() }
                    // After a failure, the emptied player says that it is waiting: nothing is loading any more.
                    self.isLoading = self.isPlaying && (waiting || self.isStartingRadio)
                    if !waiting {
                        self.stallWatch?.cancel()
                        self.stalledAt = nil
                    } else if item.kind == .radio, self.heardAt != nil, self.stalledAt == nil {
                        // Once only: AVPlayer reports that it is waiting several times during the same silence.
                        self.watchStall(item, token: token)
                    }
                }
            }
        ]
    }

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
    /// For a folder in the cloud, it is fetched while listening.
    private func prepareNext(token: UUID) {
        guard queueIndex + 1 < queue.count, !sleepAtEnd else { return }
        let index = queueIndex + 1
        let next = queue[index]
        guard next.kind == .track else { return }
        Task {
            guard let url = await self.resolveURL(next, link: next.streamURL),
                  self.playToken == token, self.queueIndex + 1 == index, let current = self.currentAVItem else { return }
            let it = self.makeItem(url, kind: next.kind)
            var gain: Float = 1
            if UserDefaults.standard.object(forKey: "replaygain") as? Bool ?? true,
               let g = await AudioProcessor.replayGain(of: it.asset) {
                gain = g
                await AudioProcessor.shared.attach(to: it)
            } else if AudioProcessor.shared.equalizerActive {
                await AudioProcessor.shared.attach(to: it)
            }
            guard self.playToken == token, self.currentAVItem === current, !self.sleepAtEnd,
                  self.player.canInsert(it, after: current) else { return }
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
        track = nil; program = nil; errorMessage = nil
        position = 0; duration = item.duration ?? 0
        nextPrepared = nil
        currentAVItem = n.item
        AudioProcessor.shared.reset()
        AudioProcessor.shared.gain = n.gain
        AudioProcessor.shared.playingItem = n.item
        observe(n.item, item: item, token: token, link: item.streamURL)
        let d = n.item.duration.seconds
        if d.isFinite, d > 0 { duration = d }
        loadArtwork(item, token: token)
        updateNowPlaying()
        prepareNext(token: token)
    }

    // MARK: Silences and voice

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
            guard skipSilence, isPlaying, current?.kind == .episode else { return }
            silenceStart = Date()
            player.rate = silenceRate
        } else if let start = silenceStart {
            silenceStart = nil
            let wall = Date().timeIntervalSince(start)
            silenceSaved += wall * Double(silenceRate / rate - 1)
            UserDefaults.standard.set(silenceSaved, forKey: "silence-saved")
            if isPlaying { player.rate = rate }
        }
    }

    // MARK: Controls

    func togglePlay() {
        // The user (or the end of an interruption) decides: nothing left to resume.
        resumeAfterInterruption = false
        stoppedOnItsOwn = false
        if isPlaying {
            if isLive { stop() } else { pause() }
        } else if let c = current {
            if !isLive, player.currentItem != nil {
                isPlaying = true; updateNowPlaying()
                Task {
                    await AudioSessionActivator.activate()
                    // Paused again while the session was being activated.
                    guard self.isPlaying else { return }
                    self.player.play()
                }
            } else if let s = replacedStation ?? c.station { play(s) } else { start(c) }
        } else if let first = stations.first {
            play(first)
        }
    }

    func pause() {
        resumeAfterInterruption = false
        stoppedOnItsOwn = false
        guard isPlaying else { return }
        if isLive { stop(); return }
        player.pause(); isPlaying = false
        saveProgress(force: true)
        ListeningStats.shared.save()
        updateNowPlaying()
    }

    /// A live radio does not pause: we stop it, and resume at the live point.
    func stop() {
        resumeAfterInterruption = false
        stoppedOnItsOwn = false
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
        if isLive || queue.isEmpty { stepStation(1) }
        else if queueIndex + 1 < queue.count { queueIndex += 1; start(queue[queueIndex]) }
    }

    func previous() {
        if isLive || queue.isEmpty { stepStation(-1); return }
        if position > 5 { seek(to: 0) }
        else if queueIndex > 0 { queueIndex -= 1; start(queue[queueIndex]) }
    }

    func seek(to seconds: Double) {
        guard !isLive else { return }
        let t = max(0, duration > 0 ? min(seconds, duration - 1) : seconds)
        player.seek(to: CMTime(seconds: t, preferredTimescale: 600))
        position = t
        saveProgress(force: true)
        updateNowPlaying()
    }

    func skip(_ delta: Double) { seek(to: position + delta) }

    private func stepStation(_ d: Int) {
        guard !stations.isEmpty else { return }
        let i = stations.firstIndex { $0.url == current?.station?.url } ?? -d
        play(stations[(i + d + stations.count) % stations.count])
    }

    private func finished() {
        if current?.kind == .episode, let id = current?.id { EpisodeProgress.markPlayed(id) }
        if sleepAtEnd {
            sleepAtEnd = false
            player.pause(); player.removeAllItems()
            currentAVItem = nil; nextPrepared = nil
            isPlaying = false; position = 0; updateNowPlaying()
            return
        }
        // A live stream has no end: its server closed the connection.
        if let c = current, c.kind == .radio { radioCut(c); return }
        if let n = nextPrepared, n.index == queueIndex + 1, queue.indices.contains(n.index) { adopt(n) }
        else if queueIndex + 1 < queue.count { queueIndex += 1; start(queue[queueIndex]) }
        else if current?.kind == .episode, PodcastStore.shared.autoplayNext, let id = current?.id,
                let next = PodcastStore.shared.nextEpisode(after: id) {
            // End of an episode: the next one follows, like in Podcasts.
            queue = [next.item]; queueIndex = 0
            start(next.item)
        }
        else { currentAVItem = nil; isPlaying = false; stoppedOnItsOwn = true; position = 0; updateNowPlaying() }
    }

    private func fail(_ message: String) {
        errorMessage = message
        isPlaying = false; isLoading = false
        stoppedOnItsOwn = true
        player.removeAllItems()
        currentAVItem = nil; nextPrepared = nil
        updateNowPlaying()
    }

    private func tick(_ seconds: Double) {
        guard !isLive, seconds.isFinite, player.currentItem != nil else { return }
        position = seconds
        saveProgress(force: false)
    }

    /// Saves the position of the episode right away (Player goes to the background).
    func saveProgressNow() { saveProgress(force: true) }

    // MARK: Last episode

    /// The episode being listened to is kept, so that Player reopens on it after being closed.
    private static let lastEpisodeKey = "last-episode"

    private func rememberLastEpisode(_ item: MediaItem) {
        guard item.kind == .episode, let data = try? JSONEncoder().encode(item) else {
            UserDefaults.standard.removeObject(forKey: Self.lastEpisodeKey)
            return
        }
        UserDefaults.standard.set(data, forKey: Self.lastEpisodeKey)
    }

    /// Puts back the episode that was playing, paused at its saved position, ready to resume.
    /// Nothing is restored if it was played to the end.
    private func restoreLastEpisode() -> Bool {
        guard let data = UserDefaults.standard.data(forKey: Self.lastEpisodeKey),
              let item = try? JSONDecoder().decode(MediaItem.self, from: data),
              !EpisodeProgress.isPlayed(item.id) else { return false }
        current = item
        queue = [item]; queueIndex = 0
        chapters = item.chapters ?? []
        duration = item.duration ?? EpisodeProgress.duration(for: item.id) ?? 0
        position = EpisodeProgress.position(for: item.id) ?? 0
        loadArtwork(item, token: playToken)
        return true
    }

    private func saveProgress(force: Bool) {
        guard let c = current, c.kind == .episode, position > 0 else { return }
        guard force || Date().timeIntervalSince(lastSave) > 10 else { return }
        lastSave = Date()
        EpisodeProgress.save(position, duration: duration, for: c.id)
    }

    private func interruption(_ info: [AnyHashable: Any]?) {
        guard let raw = info?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
        if type == .began {
            // Call, alarm, Siri, voice message: we stop and note that we may need to resume.
            let wasPlaying = isPlaying
            if wasPlaying { pause() }
            if wasPlaying {
                resumeAfterInterruption = true
                interruptedAt = Date()
                stoppedOnItsOwn = true
            } else if Date().timeIntervalSince(interruptedAt) > Self.interruptionGrace {
                // Another interruption, with nothing playing: its end must not start what stopped long ago.
                resumeAfterInterruption = false
            }
        } else {
            let opts = (info?[AVAudioSessionInterruptionOptionKey] as? UInt).map { AVAudioSession.InterruptionOptions(rawValue: $0) } ?? []
            // Without "should resume" (Messages often omits it), the flag is kept:
            // playback resumes when the user comes back to Player.
            if resumeAfterInterruption, opts.contains(.shouldResume) { togglePlay() }
        }
    }

    /// Player comes back to the foreground: resumes what an interruption stopped,
    /// if the user has not paused or played anything since (and not after hours).
    func resumeAfterInterruptionIfNeeded() {
        guard resumeAfterInterruption, !isPlaying else { resumeAfterInterruption = false; return }
        guard Date().timeIntervalSince(interruptedAt) < 3600 else { resumeAfterInterruption = false; return }
        // Still in a call, or the voice message is still playing: wait for the next return to Player.
        guard !AVAudioSession.sharedInstance().isOtherAudioPlaying else { return }
        togglePlay()
    }

    // MARK: Sleep timer

    /// Stops playback at the end of the current episode or track.
    func sleepAtEndOfItem() {
        sleepTask?.cancel()
        sleepAt = nil
        player.volume = 1
        sleepAtEnd = true
        // The next track must not start.
        if let n = nextPrepared { player.remove(n.item); nextPrepared = nil }
    }

    func sleep(after minutes: Int?) {
        // The cancelled task leaves the volume alone: it is reset here, and the alarm may already be raising it.
        sleepTask?.cancel()
        sleepAtEnd = false
        player.volume = 1
        guard let minutes else { sleepAt = nil; return }
        let end = Date().addingTimeInterval(Double(minutes) * 60)
        sleepAt = end
        sleepTask = Task {
            // Fade over the last 30 seconds.
            let fadeStart = end.addingTimeInterval(-30)
            try? await Task.sleep(nanoseconds: UInt64(max(0, fadeStart.timeIntervalSinceNow) * 1_000_000_000))
            for i in 0..<30 {
                guard !Task.isCancelled else { return }
                self.player.volume = Float(30 - i) / 30
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
            guard !Task.isCancelled else { return }
            self.pause()
            self.player.volume = 1
            self.sleepAt = nil
        }
    }

    // MARK: Speed and volume

    func setRate(_ r: Float) {
        rate = r
        UserDefaults.standard.set(r, forKey: "podcast-rate")
        guard current?.kind == .episode else { return }
        player.defaultRate = r
        if isPlaying { player.rate = r }
        updateNowPlaying()
    }

    /// Raises the volume gently (alarm).
    func rampVolume(over seconds: Double) {
        rampTask?.cancel()
        rampTask = Task {
            let steps = 45
            for i in 1...steps {
                self.player.volume = 0.05 + 0.95 * Float(i) / Float(steps)
                try? await Task.sleep(nanoseconds: UInt64(seconds / Double(steps) * 1_000_000_000))
                guard !Task.isCancelled else { return }
            }
            self.player.volume = 1
        }
    }

    // MARK: Title and artwork

    private func setCover(_ img: UIImage?) {
        cover = img
        tint = img.flatMap { Self.colors(of: $0) }
    }

    /// Average color of the top and bottom of the artwork, darkened to keep the text readable.
    private static let ciContext = CIContext(options: [.workingColorSpace: NSNull()])
    private static func colors(of img: UIImage) -> (top: Color, bottom: Color)? {
        guard let ci = CIImage(image: img) else { return nil }
        let e = ci.extent
        func average(_ rect: CGRect) -> Color? {
            guard let f = CIFilter(name: "CIAreaAverage", parameters: [kCIInputImageKey: ci, kCIInputExtentKey: CIVector(cgRect: rect)]),
                  let out = f.outputImage else { return nil }
            var px = [UInt8](repeating: 0, count: 4)
            ciContext.render(out, toBitmap: &px, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBA8, colorSpace: nil)
            var h: CGFloat = 0, sat: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            UIColor(red: CGFloat(px[0]) / 255, green: CGFloat(px[1]) / 255, blue: CGFloat(px[2]) / 255, alpha: 1)
                .getHue(&h, saturation: &sat, brightness: &b, alpha: &a)
            return Color(hue: h, saturation: min(1, sat * 1.1), brightness: min(b, 0.55))
        }
        // CoreImage counts y from the bottom.
        guard let top = average(CGRect(x: e.minX, y: e.midY, width: e.width, height: e.height / 2)),
              let bottom = average(CGRect(x: e.minX, y: e.minY, width: e.width, height: e.height / 2)) else { return nil }
        return (top, bottom)
    }

    private func loadArtwork(_ item: MediaItem, token: UUID) {
        Task {
            var img: UIImage?
            if let s = item.station { img = await Artwork.shared.image(for: s) }
            else if let src = item.artworkURL { img = await Artwork.shared.remote(src) }
            guard self.playToken == token, self.track == nil else { return }
            self.setCover(img)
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
        let token = playToken
        Task {
            var img: UIImage?
            var src = t?.coverURL
            if src == nil, let t { src = await CoverFinder.cover(artist: t.artist, title: t.title) }
            if let src {
                img = await Artwork.shared.remote(src)
                if img != nil, let t { History.shared.attachCover(src, to: t) }
            }
            if img == nil, let s = self.current?.station { img = await Artwork.shared.image(for: s) }
            if self.track == t, self.playToken == token { self.setCover(img); self.updateNowPlaying() }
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

    // MARK: Lock screen, Control Center, headphones

    private func setupRemoteCommands() {
        let c = MPRemoteCommandCenter.shared()
        c.playCommand.addTarget { [weak self] _ in Task { @MainActor in if self?.isPlaying == false { self?.togglePlay() } }; return .success }
        c.pauseCommand.addTarget { [weak self] _ in Task { @MainActor in self?.pause() }; return .success }
        c.stopCommand.addTarget { [weak self] _ in Task { @MainActor in self?.stop() }; return .success }
        c.togglePlayPauseCommand.addTarget { [weak self] _ in Task { @MainActor in self?.togglePlay() }; return .success }
        c.nextTrackCommand.addTarget { [weak self] _ in Task { @MainActor in self?.next() }; return .success }
        c.previousTrackCommand.addTarget { [weak self] _ in Task { @MainActor in self?.previous() }; return .success }
        c.changePlaybackPositionCommand.addTarget { [weak self] e in
            let t = (e as? MPChangePlaybackPositionCommandEvent)?.positionTime
            if let t { Task { @MainActor in self?.seek(to: t) } }
            return .success
        }
        c.skipForwardCommand.preferredIntervals = [30]
        c.skipBackwardCommand.preferredIntervals = [15]
        c.skipForwardCommand.addTarget { [weak self] _ in Task { @MainActor in self?.skip(30) }; return .success }
        c.skipBackwardCommand.addTarget { [weak self] _ in Task { @MainActor in self?.skip(-15) }; return .success }
    }

    func updateNowPlaying() {
        let c = MPRemoteCommandCenter.shared()
        let episode = current?.kind == .episode
        c.skipForwardCommand.isEnabled = episode
        c.skipBackwardCommand.isEnabled = episode
        c.nextTrackCommand.isEnabled = !episode
        c.previousTrackCommand.isEnabled = !episode
        c.changePlaybackPositionCommand.isEnabled = !isLive

        let center = MPNowPlayingInfoCenter.default()
        guard let cur = current else { center.nowPlayingInfo = nil; WidgetSync.shared.update(); return }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track?.title ?? cur.title,
            MPMediaItemPropertyArtist: track?.artist ?? (program ?? cur.subtitle),
            MPNowPlayingInfoPropertyIsLiveStream: isLive,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? Double(cur.kind == .episode ? rate : 1) : 0.0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: Double(cur.kind == .episode ? rate : 1)
        ]
        if isLive { info[MPMediaItemPropertyAlbumTitle] = cur.title }
        else {
            info[MPMediaItemPropertyPlaybackDuration] = duration
            info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = position
        }
        if let img = cover { info[MPMediaItemPropertyArtwork] = Self.artwork(img) }
        center.nowPlayingInfo = info
        WidgetSync.shared.update()
    }

    /// Off the main thread: iOS may ask for the image from another thread.
    nonisolated private static func artwork(_ img: UIImage) -> MPMediaItemArtwork {
        MPMediaItemArtwork(boundsSize: img.size) { _ in img }
    }
}

/// Artwork of a song heard on the radio, through the Apple Music directory.
enum CoverFinder {
    static func cover(artist: String, title: String) async -> String? {
        var c = URLComponents(string: "https://itunes.apple.com/search")!
        c.queryItems = [URLQueryItem(name: "term", value: "\(artist) \(title)"), URLQueryItem(name: "entity", value: "song"),
                        URLQueryItem(name: "limit", value: "1")]
        guard let src = c.url?.absoluteString, let data = await Net.download(src),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let first = (json["results"] as? [[String: Any]])?.first,
              let art = first["artworkUrl100"] as? String else { return nil }
        return art.replacingOccurrences(of: "100x100", with: "600x600")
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
        guard let data = await Net.download(link),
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
        guard let data = await Net.download(src),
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

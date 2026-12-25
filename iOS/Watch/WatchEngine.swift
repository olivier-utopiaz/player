import AVFoundation
import MediaPlayer
import SwiftUI

/// What the watch plays: a live station, or an episode or a track, which have a position.
enum WatchMedia: Equatable {
    case station(Station), episode(WatchEpisode), track(WatchTrack)

    var url: String {
        switch self { case .station(let s): return s.url; case .episode(let e): return e.id; case .track(let t): return t.id }
    }
    var title: String {
        switch self { case .station(let s): return s.cleanTitle; case .episode(let e): return e.title; case .track(let t): return t.title }
    }
    var subtitle: String {
        switch self { case .station(let s): return s.subtitle; case .episode(let e): return e.show; case .track(let t): return t.artist }
    }
    var image: String {
        switch self { case .station(let s): return s.image; case .episode(let e): return e.artwork ?? ""; case .track(let t): return WatchAlbumStore.cover(t.album) }
    }
    var station: Station? { if case .station(let s) = self { return s } else { return nil } }
    var episode: WatchEpisode? { if case .episode(let e) = self { return e } else { return nil } }
    var track: WatchTrack? { if case .track(let t) = self { return t } else { return nil } }
    var isLive: Bool { station != nil }
}

/// Position in the episode or the track, observed only by the views that show it: it changes every second.
@MainActor
final class WatchClock: ObservableObject {
    @Published fileprivate(set) var position: Double = 0
    @Published fileprivate(set) var duration: Double = 0
}

/// Plays the radio stations, the episodes and the albums on the watch itself, without the iPhone: headphones, or the speaker of the
/// watches that allow it.
@MainActor
final class WatchEngine: ObservableObject {
    static let shared = WatchEngine()

    enum State: Equatable { case stopped, connecting, playing, failed(String) }

    @Published private(set) var current: WatchMedia?
    let clock = WatchClock()
    @Published private(set) var state = State.stopped
    /// Why the station stopped when nobody touched the app: shown, so that it does not look like a failure of Player.
    @Published private(set) var stopReason: String?
    @Published private(set) var track: TrackInfo?
    @Published private(set) var logo: UIImage?
    /// System volume, from 0 to 1, and the number of its changes since the app started.
    @Published private(set) var volume: Float = 0
    @Published private(set) var volumeChange = 0

    /// Asked to play: connecting counts, so that the button stops it.
    var isOn: Bool { state == .playing || state == .connecting }

    var station: Station? { current?.station }
    var episode: WatchEpisode? { current?.episode }

    private let player = AVPlayer()
    private var timeObserver: Any?
    private var savedAt = Date.distantPast
    /// Receives the titles of the stream being played (AVFoundation does not keep it).
    private var meta: MetadataBridge?
    private var observations: [NSKeyValueObservation] = []
    private var volumeObservation: NSKeyValueObservation?
    private var liveTask: Task<Void, Never>?
    private var watchdog: Task<Void, Never>?
    private var playToken = UUID()
    /// How many times the station has been started again without being heard for long.
    private var attempt = 0
    private var heardAt: Date?
    /// The person has just asked for a station: the sound is moving to the headphones, and the system may announce
    /// a lost output, an interruption or a pause that nobody asked for.
    private var settlingUntil = Date.distantPast
    private var isSettling: Bool { isOn && Date() < settlingUntil }
    private var resumeAfterInterruption = false
    private var interruptedAt = Date.distantPast
    /// Previous and next go through the list the station was picked from: the favorites, or its category.
    private var amongFavorites = false
    private var neighbors: [Station] {
        let stations = WatchStations.shared
        return amongFavorites ? stations.favorites : stations.list.stations.filter { $0.group == station?.group }
    }

    private static let lastKey = "last"
    /// Seconds given to a station to be heard, at each attempt. Some stations send each listener to a server
    /// drawn at random, and part of them may not answer: AVPlayer then waits without any error.
    private static let patience: [Double] = [10, 10, 12]
    /// End of all the attempts: an http address tried again in https must not double the wait.
    private var giveUpAt = Date.distantFuture

    private init() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, policy: .longFormAudio)
        setupRemoteCommands()
        volume = AVAudioSession.sharedInstance().outputVolume
        volumeObservation = AVAudioSession.sharedInstance().observe(\.outputVolume, options: [.new]) { [weak self] _, change in
            guard let level = change.newValue else { return }
            Task { @MainActor in
                guard let self, level != self.volume else { return }
                self.volume = level
                self.volumeChange += 1
            }
        }
        let nc = NotificationCenter.default
        nc.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] n in
            let info = n.userInfo
            let began = (info?[AVAudioSessionInterruptionTypeKey] as? UInt) == AVAudioSession.InterruptionType.began.rawValue
            let options = AVAudioSession.InterruptionOptions(rawValue: info?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0)
            Task { @MainActor in self?.interrupted(began: began, shouldResume: options.contains(.shouldResume)) }
        }
        nc.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] n in
            let reason = n.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            guard reason == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue else { return }
            Task { @MainActor in self?.outputLost() }
        }
        // A live stream has no end: its server closed the connection, or the network went away.
        for name in [Notification.Name.AVPlayerItemDidPlayToEndTime, .AVPlayerItemFailedToPlayToEndTime] {
            nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] n in
                let item = n.object as? AVPlayerItem
                Task { @MainActor in
                    guard let self, let item, item === self.player.currentItem, let m = self.current else { return }
                    if !m.isLive, name == .AVPlayerItemDidPlayToEndTime, self.isAtEnd { self.finished(); return }
                    self.cut(m, token: self.playToken)
                }
            }
        }
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 1), queue: .main) { [weak self] time in
            MainActor.assumeIsolated { self?.tick(time.seconds) }
        }
    }

    // MARK: Controls

    /// At launch: the last station, ready to be played again.
    func restoreLast() {
        let list = WatchStations.shared.list
        guard current == nil, let url = UserDefaults.standard.string(forKey: Self.lastKey) else { return }
        if let s = list.stations.first(where: { $0.url == url }) {
            current = .station(s)
            amongFavorites = list.favorites.contains(url)
        } else if let e = WatchEpisodes.shared.episode(url), !WatchEpisodes.shared.isPlayed(url) {
            current = .episode(e)
            placeClock(e)
        } else if let t = WatchAlbumStore.shared.track(url) {
            current = .track(t)
        }
        if let current { loadLogo(current) }
    }

    /// The iPhone sent a new list: the station may have been renamed, or deleted.
    func stationsChanged(_ list: WatchPayload) {
        guard let playing = station else { return }
        if let s = list.stations.first(where: { $0.url == playing.url }) {
            guard s != playing else { return }
            current = .station(s)
            loadLogo(.station(s))
        } else if !isOn {
            resumeAfterInterruption = false
            state = .stopped
            current = nil
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        }
    }

    func play(_ s: Station, amongFavorites: Bool) {
        self.amongFavorites = amongFavorites
        if station?.url == s.url, isOn { return }
        play(.station(s))
    }

    func play(_ e: WatchEpisode) {
        if episode?.id == e.id, isOn { return }
        play(.episode(e))
    }

    func play(_ t: WatchTrack) {
        if current?.track?.id == t.id, isOn { return }
        play(.track(t))
    }

    /// The album was deleted from the watch.
    func albumRemoved(_ id: String) {
        guard current?.track?.album == id else { return }
        stop()
        current = nil
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    func toggle() {
        if isOn { stop() } else if let m = current { play(m) }
    }

    /// A live radio does not pause: we stop it, and resume at the live point. An episode starts again from its saved position.
    func stop() {
        resumeAfterInterruption = false
        halt(.stopped)
    }

    var canStep: Bool { current?.track != nil || neighbors.count > 1 }

    func step(_ d: Int) {
        if let t = current?.track {
            // Like everywhere: back to the start of the track first.
            if d < 0, clock.position > 5 { seek(to: 0) } else if let other = neighbor(of: t, d) { play(.track(other)) }
            return
        }
        let neighbors = neighbors
        guard neighbors.count > 1 else { return }
        let i = neighbors.firstIndex { $0.url == station?.url } ?? -d
        play(.station(neighbors[(i + d + neighbors.count) % neighbors.count]))
    }

    /// Previous or next track of the album, among those already on the watch.
    private func neighbor(of t: WatchTrack, _ d: Int) -> WatchTrack? {
        let tracks = WatchAlbumStore.shared.album(t.album)?.tracks ?? []
        return d > 0 ? tracks.first { $0.index > t.index } : tracks.last { $0.index < t.index }
    }

    // MARK: Position in an episode or a track

    func skip(_ seconds: Double) { seek(to: clock.position + seconds) }

    private func seek(to seconds: Double) {
        guard current?.isLive == false else { return }
        var target = max(0, seconds)
        if clock.duration > 0 { target = min(target, clock.duration - 1) }
        clock.position = target
        if let e = episode { WatchEpisodes.shared.mark(e.id, position: target, duration: clock.duration) }
        if isOn { player.seek(to: CMTime(seconds: target, preferredTimescale: 600)) }
        updateNowPlaying()
    }

    /// The iPhone played the episode further while it was paused here.
    func marksChanged() {
        guard let e = episode, !isOn else { return }
        placeClock(e)
        updateNowPlaying()
    }

    private func placeClock(_ e: WatchEpisode) {
        clock.position = WatchEpisodes.shared.position(e.id)
        clock.duration = WatchEpisodes.shared.duration(e)
    }

    private func tick(_ seconds: Double) {
        guard current?.isLive == false, state == .playing, heardAt != nil, seconds.isFinite else { return }
        clock.position = seconds
        if let d = player.currentItem?.duration.seconds, d.isFinite, d > 0, d != clock.duration {
            clock.duration = d
            updateNowPlaying()
        }
        if Date().timeIntervalSince(savedAt) > 10 { savePosition() }
    }

    private func savePosition() {
        guard let e = episode, clock.position > 0 else { return }
        savedAt = Date()
        WatchEpisodes.shared.mark(e.id, position: clock.position, duration: clock.duration)
    }

    /// A server that closes the connection early also announces the end.
    private var isAtEnd: Bool { clock.duration <= 0 || clock.position > clock.duration * 0.95 }

    private func finished() {
        if let t = current?.track {
            if let next = neighbor(of: t, 1) { play(.track(next), isChosen: false); return }
            // End of the album: ready to start again from its first track.
            halt(.stopped)
            if let first = WatchAlbumStore.shared.album(t.album)?.tracks.first {
                current = .track(first)
                UserDefaults.standard.set(first.id, forKey: Self.lastKey)
            }
            clock.position = 0
            clock.duration = 0
            updateNowPlaying()
            return
        }
        guard let e = episode else { return }
        halt(.stopped)
        WatchEpisodes.shared.markPlayed(e.id)
        WatchEpisodes.shared.sendMarks()
        // The watch has little room: an episode played to the end is not kept.
        WatchDownloads.shared.remove(e.id)
        clock.position = 0
        updateNowPlaying()
    }

    // MARK: Playback

    /// Not chosen: the next track of an album, which starts by itself.
    private func play(_ m: WatchMedia, isChosen: Bool = true) {
        // The episode left for another one keeps its position.
        if isOn { halt(.stopped) }
        UserDefaults.standard.set(m.url, forKey: Self.lastKey)
        resumeAfterInterruption = false
        if current?.url != m.url { logo = nil }
        if let e = m.episode { placeClock(e) } else if current?.url != m.url { clock.position = 0; clock.duration = 0 }
        current = m
        track = nil
        loadLogo(m)
        // The headphones are already in place for the next track: their pause button must work at once.
        settlingUntil = isChosen ? .distantFuture : .distantPast
        start(m, attempt: 0)
    }

    private func halt(_ end: State) {
        if heardAt != nil, episode != nil {
            savePosition()
            // Not for a new attempt: the iPhone only needs to know where the listening ended.
            if end != .connecting { WatchEpisodes.shared.sendMarks() }
        }
        playToken = UUID()
        liveTask?.cancel()
        watchdog?.cancel()
        observations = []
        player.replaceCurrentItem(with: nil)
        heardAt = nil
        track = nil
        stopReason = nil
        state = end
        updateNowPlaying()
    }

    private func start(_ m: WatchMedia, attempt: Int, link: String? = nil) {
        halt(.connecting)
        self.attempt = attempt
        let token = playToken
        let isFirstTry = attempt == 0 && link == nil
        let link = link ?? m.url
        Task {
            // watchOS asks for headphones when there are none, and answers false if the person declines.
            let activated: Bool
            do { activated = try await AVAudioSession.sharedInstance().activate(options: []) } catch {
                guard self.playToken == token else { return }
                self.halt(.failed(String(localized: "La montre n'a pas pu lancer le son (erreur \((error as NSError).code)).")))
                return
            }
            guard self.playToken == token else { return }
            guard activated else {
                self.halt(.failed("Choisis des écouteurs pour écouter sur la montre.".loc))
                return
            }
            // Counted from here: choosing headphones may take a while.
            if self.settlingUntil == .distantFuture { self.settlingUntil = Date().addingTimeInterval(3) }
            if isFirstTry { self.giveUpAt = Date().addingTimeInterval(Self.patience.reduce(0, +)) }
            let resolved: URL?
            switch m {
            case .station: resolved = await StreamResolver.resolve(link)
            case .episode(let e): resolved = WatchDownloads.shared.localURL(for: e.id) ?? URL(string: link)
            case .track(let t): resolved = WatchAlbumStore.url(of: t)
            }
            guard let url = resolved else {
                if self.playToken == token { self.halt(.failed(String(localized: "Lien invalide pour \(m.title)."))) }
                return
            }
            guard self.playToken == token else { return }
            let item = AVPlayerItem(url: url)
            if m.station != nil {
                let output = AVPlayerItemMetadataOutput(identifiers: nil)
                // One per stream: a title that arrives late must not land on the next station.
                let meta = MetadataBridge()
                meta.onTitle = { [weak self] raw in Task { @MainActor in self?.received(icy: raw, token: token) } }
                self.meta = meta
                output.setDelegate(meta, queue: .main)
                item.add(output)
            } else {
                // Voices keep their quality when played faster.
                item.audioTimePitchAlgorithm = .timeDomain
            }
            self.observe(item, media: m, link: link, token: token)
            self.player.replaceCurrentItem(with: item)
            self.player.defaultRate = m.episode == nil ? 1 : WatchEpisodes.shared.list.rate
            self.expectSound(m, token: token)
            if !m.isLive, self.clock.position > 5 {
                await self.player.seek(to: CMTime(seconds: self.clock.position, preferredTimescale: 600))
                guard self.playToken == token else { return }
            }
            self.player.play()
            if let s = m.station { self.startLiveInfo(for: s, token: token) }
        }
    }

    private func observe(_ item: AVPlayerItem, media m: WatchMedia, link: String, token: UUID) {
        observations = [
            item.observe(\.status, options: [.new]) { [weak self] it, _ in
                guard it.status == .failed else { return }
                Task { @MainActor in
                    guard let self, self.playToken == token else { return }
                    // Many radio stations have moved to https: we try once more before giving up.
                    if self.heardAt == nil, link.hasPrefix("http://") { self.start(m, attempt: self.attempt, link: "https://" + link.dropFirst(7)) }
                    else { self.cut(m, token: token) }
                }
            },
            player.observe(\.timeControlStatus, options: [.new]) { [weak self] p, _ in
                let status = p.timeControlStatus
                Task { @MainActor in
                    guard let self, self.playToken == token else { return }
                    if status == .playing {
                        self.watchdog?.cancel()
                        self.giveUpAt = .distantFuture
                        self.state = .playing
                        if self.heardAt == nil { self.heardAt = Date() }
                        self.resumeAfterInterruption = false
                        self.updateNowPlaying()
                    } else if status == .waitingToPlayAtSpecifiedRate, self.state == .playing {
                        // The stream went silent while listening: it gets the same patience as at the start.
                        self.state = .connecting
                        self.expectSound(m, token: token)
                    } else if status == .paused, self.state == .playing {
                        // Nobody asked for it: `stop` changes the token first. At its end, an episode or a track pauses by itself.
                        if !m.isLive, self.clock.duration > 0, self.isAtEnd { return }
                        self.cut(m, token: token)
                    }
                }
            }
        ]
    }

    /// Without sound after a while, the station is started again.
    private func expectSound(_ m: WatchMedia, token: UUID, within seconds: Double? = nil) {
        watchdog?.cancel()
        let attempt = attempt
        let wait = min(seconds ?? Self.patience[attempt], max(0, giveUpAt.timeIntervalSinceNow))
        watchdog = Task {
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled, self.playToken == token, self.state == .connecting else { return }
            self.retry(m, after: attempt)
        }
    }

    /// The stream broke. It may be a short network cut (from Wi-Fi to cellular): all the attempts must not be used at once.
    private func cut(_ m: WatchMedia, token: UUID) {
        guard playToken == token, isOn else { return }
        state = .connecting
        expectSound(m, token: token, within: 5)
    }

    private func retry(_ m: WatchMedia, after attempt: Int) {
        // Heard for a while: it was a network cut, all the attempts are available again. Cut soon after it started,
        // it counts as a failed attempt: otherwise a broken station would start for ever.
        if let heardAt, Date().timeIntervalSince(heardAt) > 60 { start(m, attempt: 0); return }
        if attempt + 1 < Self.patience.count, Date() < giveUpAt { start(m, attempt: attempt + 1) }
        else { halt(.failed(m.episode == nil ? String(localized: "\(m.title) ne répond pas pour le moment.") : "Cet épisode ne répond pas pour le moment.".loc)) }
    }

    /// Headphones taken off or out of battery: we stop, like Music. While the sound settles on the headphones, a lost output
    /// may only be the previous one: we look again afterwards.
    private func outputLost() {
        guard isSettling else {
            if isOn, !hasHeadphones {
                stop()
                explainStop("Arrêtée : écouteurs déconnectés.")
            }
            return
        }
        let token = playToken
        Task {
            while self.isSettling { try? await Task.sleep(for: .seconds(0.5)) }
            // Same station, still without headphones: this time the person is told.
            guard self.playToken == token, self.isOn, !self.hasHeadphones else { return }
            self.halt(.failed("Choisis des écouteurs pour écouter sur la montre.".loc))
        }
    }

    private var hasHeadphones: Bool {
        AVAudioSession.sharedInstance().currentRoute.outputs.contains { $0.portType != .builtInSpeaker }
    }

    private func interrupted(began: Bool, shouldResume: Bool) {
        if began {
            guard isOn else { return }
            // Taking the headphones from the iPhone may interrupt us: the attempts go on. After a real interruption,
            // a phone call for example, the station is started again if they all failed.
            guard !isSettling else { resumeAfterInterruption = true; interruptedAt = Date(); return }
            halt(.stopped)
            explainStop("Interrompue par un autre son.")
            resumeAfterInterruption = true
            interruptedAt = Date()
        } else if resumeAfterInterruption, shouldResume {
            // Messages often omits "should resume": the flag is then kept for the next return to Player.
            if !isOn { toggle() }
        }
    }

    /// Player comes back on screen: resumes what an interruption stopped (not after hours, nor over other audio).
    func resumeAfterInterruptionIfNeeded() {
        // Still trying to start: the flag is kept, in case the attempts fail.
        guard resumeAfterInterruption, !isOn else { return }
        guard Date().timeIntervalSince(interruptedAt) < 3600 else { resumeAfterInterruption = false; return }
        guard !AVAudioSession.sharedInstance().isOtherAudioPlaying else { return }
        toggle()
    }

    // MARK: Title and logo

    private func received(icy raw: String, token: UUID) {
        guard playToken == token, isOn, let s = station, RadioFrance.id(for: s.url) == nil else { return }
        setTrack(TrackInfo(icy: raw, station: s))
    }

    private func setTrack(_ t: TrackInfo?) {
        guard t != track else { return }
        track = t
        updateNowPlaying()
    }

    /// Radio France gives its titles on the side, not in the stream.
    private func startLiveInfo(for s: Station, token: UUID) {
        guard let id = RadioFrance.id(for: s.url) else { return }
        liveTask = Task {
            while !Task.isCancelled, self.playToken == token {
                let info = await RadioFrance.now(id: id)
                guard self.playToken == token else { return }
                self.setTrack(info.track)
                // Not more than twice a minute, for the battery.
                try? await Task.sleep(for: .seconds(max(30, info.refresh)))
            }
        }
    }

    private func loadLogo(_ m: WatchMedia) {
        Task {
            let image = await WatchArtwork.shared.image(m.image)
            guard self.current?.url == m.url else { return }
            self.logo = image
            self.updateNowPlaying()
        }
    }

    // MARK: Now Playing, headphone buttons

    private func setupRemoteCommands() {
        let c = MPRemoteCommandCenter.shared()
        c.playCommand.addTarget { [weak self] _ in Task { @MainActor in if self?.isOn == false { self?.toggle() } }; return .success }
        c.pauseCommand.addTarget { [weak self] _ in Task { @MainActor in self?.stopFromOutside() }; return .success }
        c.stopCommand.addTarget { [weak self] _ in Task { @MainActor in self?.stopFromOutside() }; return .success }
        c.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in if self?.isOn == true { self?.stopFromOutside() } else { self?.toggle() } }
            return .success
        }
        c.nextTrackCommand.addTarget { [weak self] _ in Task { @MainActor in self?.step(1) }; return .success }
        c.previousTrackCommand.addTarget { [weak self] _ in Task { @MainActor in self?.step(-1) }; return .success }
        c.skipForwardCommand.preferredIntervals = [30]
        c.skipBackwardCommand.preferredIntervals = [15]
        c.skipForwardCommand.addTarget { [weak self] _ in Task { @MainActor in self?.skip(30) }; return .success }
        c.skipBackwardCommand.addTarget { [weak self] _ in Task { @MainActor in self?.skip(-15) }; return .success }
    }

    /// Stop asked by the headphones or the system. It may come from the headphones moving from the iPhone to the watch:
    /// for a moment, only the button of the app stops a station that has just been chosen.
    private func stopFromOutside() {
        guard !isSettling else { return }
        // Already stopped: the reason shown stays the first one.
        guard isOn else { resumeAfterInterruption = false; return }
        stop()
        explainStop("Arrêtée depuis les écouteurs.")
    }

    /// Only for a station: an episode is simply paused, at its position.
    private func explainStop(_ reason: String) {
        if station != nil { stopReason = reason.loc }
    }

    private func updateNowPlaying() {
        guard let m = current else { return }
        let isEpisode = m.episode != nil
        let commands = MPRemoteCommandCenter.shared()
        commands.skipForwardCommand.isEnabled = isEpisode
        commands.skipBackwardCommand.isEnabled = isEpisode
        commands.nextTrackCommand.isEnabled = !isEpisode
        commands.previousTrackCommand.isEnabled = !isEpisode
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track?.title ?? m.title,
            MPMediaItemPropertyArtist: track?.artist ?? m.subtitle,
            MPMediaItemPropertyAlbumTitle: m.track?.albumTitle ?? (isEpisode ? m.subtitle : m.title),
            MPNowPlayingInfoPropertyIsLiveStream: m.isLive,
            MPNowPlayingInfoPropertyPlaybackRate: isOn ? Double(isEpisode ? WatchEpisodes.shared.list.rate : 1) : 0.0
        ]
        if !m.isLive {
            info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = clock.position
            if clock.duration > 0 { info[MPMediaItemPropertyPlaybackDuration] = clock.duration }
        }
        if let logo { info[MPMediaItemPropertyArtwork] = Self.artwork(logo) }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    /// Off the main thread: watchOS may ask for the image from another thread.
    nonisolated private static func artwork(_ img: UIImage) -> MPMediaItemArtwork {
        MPMediaItemArtwork(boundsSize: img.size) { _ in img }
    }
}

import AVFoundation
import MediaPlayer
import SwiftUI

/// Plays the radio stations on the watch itself, without the iPhone: headphones, or the speaker of the watches that allow it.
@MainActor
final class WatchEngine: ObservableObject {
    static let shared = WatchEngine()

    enum State: Equatable { case stopped, connecting, playing, failed(String) }

    @Published private(set) var station: Station?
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

    private let player = AVPlayer()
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
                    guard let self, let item, item === self.player.currentItem, let s = self.station else { return }
                    self.cut(s, token: self.playToken)
                }
            }
        }
    }

    // MARK: Controls

    /// At launch: the last station, ready to be played again.
    func restoreLast() {
        let list = WatchStations.shared.list
        guard station == nil, let url = UserDefaults.standard.string(forKey: Self.lastKey),
              let s = list.stations.first(where: { $0.url == url }) else { return }
        station = s
        amongFavorites = list.favorites.contains(url)
        loadLogo(s)
    }

    /// The iPhone sent a new list: the station may have been renamed, or deleted.
    func stationsChanged(_ list: WatchPayload) {
        guard let current = station else { return }
        if let s = list.stations.first(where: { $0.url == current.url }) {
            guard s != current else { return }
            station = s
            loadLogo(s)
        } else if !isOn {
            resumeAfterInterruption = false
            state = .stopped
            station = nil
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        }
    }

    func play(_ s: Station, amongFavorites: Bool) {
        self.amongFavorites = amongFavorites
        if station?.url == s.url, isOn { return }
        play(s)
    }

    func toggle() {
        if isOn { stop() } else if let s = station { play(s) }
    }

    /// A live radio does not pause: we stop it, and resume at the live point.
    func stop() {
        resumeAfterInterruption = false
        halt(.stopped)
    }

    var canStep: Bool { neighbors.count > 1 }

    func step(_ d: Int) {
        let neighbors = neighbors
        guard neighbors.count > 1 else { return }
        let i = neighbors.firstIndex { $0.url == station?.url } ?? -d
        play(neighbors[(i + d + neighbors.count) % neighbors.count])
    }

    // MARK: Playback

    private func play(_ s: Station) {
        UserDefaults.standard.set(s.url, forKey: Self.lastKey)
        resumeAfterInterruption = false
        if station?.url != s.url { logo = nil }
        station = s
        track = nil
        loadLogo(s)
        settlingUntil = .distantFuture
        start(s, attempt: 0)
    }

    private func halt(_ end: State) {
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

    private func start(_ s: Station, attempt: Int, link: String? = nil) {
        halt(.connecting)
        self.attempt = attempt
        let token = playToken
        let isFirstTry = attempt == 0 && link == nil
        let link = link ?? s.url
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
                self.halt(.failed("Choisis des écouteurs pour écouter la radio sur la montre.".loc))
                return
            }
            // Counted from here: choosing headphones may take a while.
            if self.settlingUntil == .distantFuture { self.settlingUntil = Date().addingTimeInterval(3) }
            if isFirstTry { self.giveUpAt = Date().addingTimeInterval(Self.patience.reduce(0, +)) }
            guard let url = await StreamResolver.resolve(link) else {
                if self.playToken == token { self.halt(.failed(String(localized: "Lien invalide pour \(s.cleanTitle)."))) }
                return
            }
            guard self.playToken == token else { return }
            let item = AVPlayerItem(url: url)
            let output = AVPlayerItemMetadataOutput(identifiers: nil)
            // One per stream: a title that arrives late must not land on the next station.
            let meta = MetadataBridge()
            meta.onTitle = { [weak self] raw in Task { @MainActor in self?.received(icy: raw, token: token) } }
            self.meta = meta
            output.setDelegate(meta, queue: .main)
            item.add(output)
            self.observe(item, station: s, link: link, token: token)
            self.player.replaceCurrentItem(with: item)
            self.player.play()
            self.expectSound(s, token: token)
            self.startLiveInfo(for: s, token: token)
        }
    }

    private func observe(_ item: AVPlayerItem, station s: Station, link: String, token: UUID) {
        observations = [
            item.observe(\.status, options: [.new]) { [weak self] it, _ in
                guard it.status == .failed else { return }
                Task { @MainActor in
                    guard let self, self.playToken == token else { return }
                    // Many radio stations have moved to https: we try once more before giving up.
                    if self.heardAt == nil, link.hasPrefix("http://") { self.start(s, attempt: self.attempt, link: "https://" + link.dropFirst(7)) }
                    else { self.cut(s, token: token) }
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
                        self.expectSound(s, token: token)
                    } else if status == .paused, self.state == .playing {
                        // Nobody asked for it: `stop` changes the token first.
                        self.cut(s, token: token)
                    }
                }
            }
        ]
    }

    /// Without sound after a while, the station is started again.
    private func expectSound(_ s: Station, token: UUID, within seconds: Double? = nil) {
        watchdog?.cancel()
        let attempt = attempt
        let wait = min(seconds ?? Self.patience[attempt], max(0, giveUpAt.timeIntervalSinceNow))
        watchdog = Task {
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled, self.playToken == token, self.state == .connecting else { return }
            self.retry(s, after: attempt)
        }
    }

    /// The stream broke. It may be a short network cut (from Wi-Fi to cellular): all the attempts must not be used at once.
    private func cut(_ s: Station, token: UUID) {
        guard playToken == token, isOn else { return }
        state = .connecting
        expectSound(s, token: token, within: 5)
    }

    private func retry(_ s: Station, after attempt: Int) {
        // Heard for a while: it was a network cut, all the attempts are available again. Cut soon after it started,
        // it counts as a failed attempt: otherwise a broken station would start for ever.
        if let heardAt, Date().timeIntervalSince(heardAt) > 60 { start(s, attempt: 0); return }
        if attempt + 1 < Self.patience.count, Date() < giveUpAt { start(s, attempt: attempt + 1) }
        else { halt(.failed(String(localized: "\(s.cleanTitle) ne répond pas pour le moment."))) }
    }

    /// Headphones taken off or out of battery: we stop, like Music. While the sound settles on the headphones, a lost output
    /// may only be the previous one: we look again afterwards.
    private func outputLost() {
        guard isSettling else {
            if isOn, !hasHeadphones {
                stop()
                stopReason = "Arrêtée : écouteurs déconnectés.".loc
            }
            return
        }
        let token = playToken
        Task {
            while self.isSettling { try? await Task.sleep(for: .seconds(0.5)) }
            // Same station, still without headphones: this time the person is told.
            guard self.playToken == token, self.isOn, !self.hasHeadphones else { return }
            self.halt(.failed("Choisis des écouteurs pour écouter la radio sur la montre.".loc))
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
            stopReason = "Interrompue par un autre son.".loc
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

    private func loadLogo(_ s: Station) {
        Task {
            let image = await WatchArtwork.shared.image(s.image)
            guard self.station?.url == s.url else { return }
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
    }

    /// Stop asked by the headphones or the system. It may come from the headphones moving from the iPhone to the watch:
    /// for a moment, only the button of the app stops a station that has just been chosen.
    private func stopFromOutside() {
        guard !isSettling else { return }
        // Already stopped: the reason shown stays the first one.
        guard isOn else { resumeAfterInterruption = false; return }
        stop()
        stopReason = "Arrêtée depuis les écouteurs.".loc
    }

    private func updateNowPlaying() {
        guard let s = station else { return }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track?.title ?? s.cleanTitle,
            MPMediaItemPropertyArtist: track?.artist ?? s.subtitle,
            MPMediaItemPropertyAlbumTitle: s.cleanTitle,
            MPNowPlayingInfoPropertyIsLiveStream: true,
            MPNowPlayingInfoPropertyPlaybackRate: isOn ? 1.0 : 0.0
        ]
        if let logo { info[MPMediaItemPropertyArtwork] = Self.artwork(logo) }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    /// Off the main thread: watchOS may ask for the image from another thread.
    nonisolated private static func artwork(_ img: UIImage) -> MPMediaItemArtwork {
        MPMediaItemArtwork(boundsSize: img.size) { _ in img }
    }
}

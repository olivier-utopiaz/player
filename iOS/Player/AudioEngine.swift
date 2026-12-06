import AVFoundation
import MediaPlayer
import CoreImage
import SwiftUI
import UIKit

@MainActor
final class PlaybackClock: ObservableObject {
    @Published var position: Double = 0
}

/// Moteur de lecture unique : radios, morceaux Plex et épisodes de podcasts.
/// Lecture en arrière-plan, écran verrouillé, AirPlay, fichiers hors ligne.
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
    /// Arrêt programmé : heure de fin, ou nil.
    @Published private(set) var sleepAt: Date?
    /// Minuteur « à la fin de l'épisode ou du morceau ».
    @Published private(set) var sleepAtEnd = false
    /// Vitesse de lecture des podcasts (1 = normale).
    @Published private(set) var rate: Float = UserDefaults.standard.object(forKey: "podcast-rate") as? Float ?? 1
    /// Deux couleurs tirées de la pochette, pour le fond du grand lecteur.
    @Published private(set) var tint: (top: Color, bottom: Color)?
    /// La position change deux fois par seconde : elle a son propre objet observé.
    let clock = PlaybackClock()
    private(set) var position: Double {
        get { clock.position }
        set { if clock.position != newValue { clock.position = newValue } }
    }

    /// Liste des stations, pour passer de l'une à l'autre.
    var stations: [Station] = []
    var isLive: Bool { current?.kind == .radio }
    var station: Station? { current?.station }

    /// File de lecture : le morceau suivant d'un album est chargé à l'avance, pour un enchaînement sans blanc.
    let player = AVQueuePlayer()
    private var currentAVItem: AVPlayerItem?
    private var nextPrepared: (index: Int, item: AVPlayerItem, gain: Float)?
    /// Chapitres de l'épisode en cours.
    @Published private(set) var chapters: [Chapter] = []
    /// Temps gagné en raccourcissant les silences, en secondes, depuis toujours.
    @Published private(set) var silenceSaved: Double = UserDefaults.standard.double(forKey: "silence-saved")
    @Published private(set) var skipSilence = UserDefaults.standard.bool(forKey: "skip-silence")
    @Published private(set) var voiceBoost = UserDefaults.standard.bool(forKey: "voice-boost")
    private var silenceStart: Date?
    private let meta = MetadataBridge()
    private var observations: [NSKeyValueObservation] = []
    private var liveTask: Task<Void, Never>?
    private var sleepTask: Task<Void, Never>?
    private var playToken = UUID()
    private var resumeAfterInterruption = false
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
        _ = Equalizer.shared // réglages de l'égaliseur envoyés au traitement du son dès le lancement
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
            // Casque débranché : on coupe, comme Musique.
            if reason == .oldDeviceUnavailable { Task { @MainActor in if self?.isPlaying == true { self?.pause() } } }
        }
    }

    /// Compte le temps d'écoute pour « Ton année en musique ».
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
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, policy: .longFormAudio)
    }

    // MARK: Lancer une lecture

    func restoreLastStation() {
        guard current == nil, let url = UserDefaults.standard.string(forKey: "last"),
              let s = stations.first(where: { $0.url == url }) else { return }
        current = .radio(s)
        loadArtwork(.radio(s), token: playToken)
    }

    func play(_ s: Station) {
        UserDefaults.standard.set(s.url, forKey: "last")
        queue = []; queueIndex = 0
        start(.radio(s))
    }

    /// Lit une liste (album, épisodes) à partir de l'élément `index`.
    func play(_ items: [MediaItem], from index: Int = 0) {
        guard items.indices.contains(index) else { return }
        queue = items; queueIndex = index
        start(items[index])
    }

    func jump(to index: Int) {
        guard queue.indices.contains(index) else { return }
        queueIndex = index
        start(queue[index])
    }

    private func start(_ item: MediaItem, streamURL: String? = nil) {
        saveProgress(force: true)
        let token = UUID()
        playToken = token
        current = item
        track = nil; program = nil; errorMessage = nil
        chapters = []
        silenceStart = nil
        if streamURL == nil { setCover(nil) }
        position = 0; duration = item.duration ?? 0
        isLoading = true; isPlaying = true
        liveTask?.cancel()
        observations = []
        try? AVAudioSession.sharedInstance().setActive(true)
        updateNowPlaying()
        loadArtwork(item, token: token)
        let link = streamURL ?? item.streamURL

        Task {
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
            self.observe(avItem, item: item, token: token, link: link)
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

    /// Adresse à lire : fichier hors ligne, flux de radio, fichier du nuage (récupéré d'abord) ou lien direct.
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
            // Nextcloud : lecture en direct, avec l'authentification du compte.
            it = AVPlayerItem(asset: AVURLAsset(url: url, options: ["AVURLAssetHTTPHeaderFieldsKey": headers]))
        } else {
            it = AVPlayerItem(url: url)
        }
        // Qualité de voix préservée en lecture accélérée.
        if kind == .episode { it.audioTimePitchAlgorithm = .spectral }
        return it
    }

    private func observe(_ avItem: AVPlayerItem, item: MediaItem, token: UUID, link: String) {
        observations = [
            avItem.observe(\.status, options: [.new]) { [weak self] it, _ in
                let status = it.status
                let d = it.duration.seconds
                Task { @MainActor in
                    guard let self, self.playToken == token else { return }
                    if status == .failed {
                        // Beaucoup de radios sont passées en https : on retente une fois avant d'abandonner.
                        if item.kind == .radio, link.hasPrefix("http://") {
                            self.start(item, streamURL: "https://" + link.dropFirst(7))
                        } else {
                            self.fail(String(localized: "\(item.title) ne répond pas pour le moment."))
                        }
                    }
                    if status == .readyToPlay, item.kind != .radio, d.isFinite, d > 0 { self.duration = d; self.updateNowPlaying() }
                }
            },
            player.observe(\.timeControlStatus, options: [.new]) { [weak self] p, _ in
                let waiting = p.timeControlStatus == .waitingToPlayAtSpecifiedRate
                Task { @MainActor in
                    guard let self, self.playToken == token else { return }
                    self.isLoading = waiting
                }
            }
        ]
    }

    /// Égaliseur pour tout, volume harmonisé (ReplayGain) pour les morceaux, voix renforcée et silences pour les épisodes.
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

    /// Prépare le morceau suivant de l'album : il démarre sans blanc à la fin de celui-ci.
    /// Pour un dossier dans le nuage, il est récupéré pendant l'écoute.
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

    /// Le morceau suivant, déjà chargé, vient de prendre le relais.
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

    // MARK: Silences et voix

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

    /// Pendant un silence, l'épisode file à grande vitesse ; on compte le temps gagné.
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

    // MARK: Commandes

    func togglePlay() {
        if isPlaying {
            if isLive { stop() } else { pause() }
        } else if let c = current {
            if !isLive, player.currentItem != nil {
                try? AVAudioSession.sharedInstance().setActive(true)
                player.play(); isPlaying = true; updateNowPlaying()
            } else if let s = c.station { play(s) } else { start(c) }
        } else if let first = stations.first {
            play(first)
        }
    }

    func pause() {
        guard isPlaying else { return }
        if isLive { stop(); return }
        player.pause(); isPlaying = false
        saveProgress(force: true)
        ListeningStats.shared.save()
        updateNowPlaying()
    }

    /// Une radio en direct ne se met pas en pause : on coupe, et on reprend au direct.
    func stop() {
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
        if let n = nextPrepared, n.index == queueIndex + 1, queue.indices.contains(n.index) { adopt(n) }
        else if queueIndex + 1 < queue.count { queueIndex += 1; start(queue[queueIndex]) }
        else { currentAVItem = nil; isPlaying = false; position = 0; updateNowPlaying() }
    }

    private func fail(_ message: String) {
        errorMessage = message
        isPlaying = false; isLoading = false
        player.removeAllItems()
        currentAVItem = nil; nextPrepared = nil
        updateNowPlaying()
    }

    private func tick(_ seconds: Double) {
        guard !isLive, seconds.isFinite, player.currentItem != nil else { return }
        position = seconds
        saveProgress(force: false)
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
            // Appel, alarme, Siri : on s'arrête et on note qu'il faudra peut-être reprendre.
            resumeAfterInterruption = isPlaying
            if isPlaying { pause() }
        } else {
            let opts = (info?[AVAudioSessionInterruptionOptionKey] as? UInt).map { AVAudioSession.InterruptionOptions(rawValue: $0) } ?? []
            if resumeAfterInterruption, opts.contains(.shouldResume) { togglePlay() }
            resumeAfterInterruption = false
        }
    }

    // MARK: Arrêt programmé

    /// Arrête la lecture à la fin de l'épisode ou du morceau en cours.
    func sleepAtEndOfItem() {
        sleepTask?.cancel()
        sleepAt = nil
        player.volume = 1
        sleepAtEnd = true
        // Le morceau suivant ne doit pas démarrer.
        if let n = nextPrepared { player.remove(n.item); nextPrepared = nil }
    }

    func sleep(after minutes: Int?) {
        sleepTask?.cancel()
        sleepAtEnd = false
        player.volume = 1
        guard let minutes else { sleepAt = nil; return }
        let end = Date().addingTimeInterval(Double(minutes) * 60)
        sleepAt = end
        sleepTask = Task {
            // Fondu sur les 30 dernières secondes.
            let fadeStart = end.addingTimeInterval(-30)
            try? await Task.sleep(nanoseconds: UInt64(max(0, fadeStart.timeIntervalSinceNow) * 1_000_000_000))
            for i in 0..<30 {
                guard !Task.isCancelled else { self.player.volume = 1; return }
                self.player.volume = Float(30 - i) / 30
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
            guard !Task.isCancelled else { self.player.volume = 1; return }
            self.pause()
            self.player.volume = 1
            self.sleepAt = nil
        }
    }

    // MARK: Vitesse et volume

    func setRate(_ r: Float) {
        rate = r
        UserDefaults.standard.set(r, forKey: "podcast-rate")
        guard current?.kind == .episode else { return }
        player.defaultRate = r
        if isPlaying { player.rate = r }
        updateNowPlaying()
    }

    /// Monte le volume doucement (réveil).
    func rampVolume(over seconds: Double) {
        Task {
            let steps = 45
            for i in 1...steps {
                self.player.volume = 0.05 + 0.95 * Float(i) / Float(steps)
                try? await Task.sleep(nanoseconds: UInt64(seconds / Double(steps) * 1_000_000_000))
            }
            self.player.volume = 1
        }
    }

    // MARK: Titre et pochette

    private func setCover(_ img: UIImage?) {
        cover = img
        tint = img.flatMap { Self.colors(of: $0) }
    }

    /// Couleur moyenne du haut et du bas de la pochette, assombrie pour garder le texte lisible.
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
        // CoreImage compte les y depuis le bas.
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
            // Format iHeart (Power 105.1, Hot 97…) : « Artiste - text="Titre" song_spot="M" … »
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
        // Pas de titre exploitable (jingle, nom de la station, pub) : on affiche la station.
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

    // MARK: Écran verrouillé, Centre de contrôle, écouteurs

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

    /// Hors du fil principal : iOS peut demander l'image depuis un autre fil.
    nonisolated private static func artwork(_ img: UIImage) -> MPMediaItemArtwork {
        MPMediaItemArtwork(boundsSize: img.size) { _ in img }
    }
}

/// Pochette d'un titre entendu à la radio, via l'annuaire d'Apple Music.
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

/// Reçoit les métadonnées ICY (« Artiste - Titre ») du flux.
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

/// Transforme un lien .pls / .m3u en lien de flux direct.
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

/// Titre en cours des stations Radio France (FIP et ses webradios, Mouv', Inter…).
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

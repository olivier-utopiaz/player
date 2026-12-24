import SwiftUI

/// Full player, in the spirit of Music and Podcasts: background in the artwork's colors,
/// progress bar with elapsed and remaining time, speed, timer, alarm, AirPlay, queue.
struct NowPlayingView: View {
    @EnvironmentObject private var engine: AudioEngine
    @EnvironmentObject private var store: StationStore
    @Environment(\.openURL) private var openURL
    @State private var showQueue = false
    @State private var showNotes = false
    @State private var showAlarm = false
    @State private var morning: MorningSource?
    @State private var showChapters = false
    @AppStorage("show-lyrics") private var showLyrics = false
    @AppStorage("skin") private var chosenSkin = PlayerSkin.standard
    #if !APP_STORE
    @ObservedObject private var recorder = Recorder.shared
    #endif

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// An album picked in the record crate is always on the turntable.
    private var skin: PlayerSkin { engine.onTurntable ? .vinyl : chosenSkin }

    var body: some View {
        GeometryReader { geo in
            // iPad in landscape (or large window): artwork on the left, controls on the right.
            let wide = geo.size.width > 700 && geo.size.width > geo.size.height * 1.1
            // Fixed usable width: nothing can overflow the screen anymore.
            let width = max(0, geo.size.width - 64)
            // Pocket theme: room for the title, the bars and the bottom buttons on small screens.
            let panelRoom: CGFloat = engine.current?.kind == .episode && !engine.chapters.isEmpty ? 335 : 300
            Group {
                if let c = engine.current {
                    if let palette = skin.deck {
                        // iPad: the playlist or the artwork beside the controls, on a panel that is not taller than it needs.
                        let roomy = geo.size.width > 700
                        deck(c, palette: palette, wide: roomy, width: min(width + 32, roomy ? 980 : 560))
                    } else if wide {
                        VStack(spacing: 0) {
                            closeBar
                            HStack(spacing: 56) {
                                artwork(width: min(geo.size.height - 140, geo.size.width * 0.46), item: c,
                                        pocketHeight: min(geo.size.height - 140, geo.size.width * 0.46 / PocketDial.aspect, 760))
                                panel(c).frame(width: min(440, geo.size.width * 0.4))
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                        .foregroundStyle(.white)
                    } else {
                        VStack(spacing: 0) {
                            if UIDevice.current.userInterfaceIdiom == .pad { closeBar }
                            else { Capsule().fill(.white.opacity(0.3)).frame(width: 36, height: 5).padding(.top, 8) }
                            Spacer(minLength: 16)
                            // Pocket theme: taller, since its keys take the place of the controls below.
                            artwork(width: min(width, geo.size.height * 0.5), item: c,
                                    pocketHeight: min(width / PocketDial.aspect, geo.size.height * 0.56, geo.size.height - panelRoom, 760))
                            Spacer(minLength: 16)
                            panel(c)
                        }
                        .frame(width: min(width, 560))
                        .frame(maxWidth: .infinity)
                        .foregroundStyle(.white)
                    }
                } else {
                    Text("Choisis une radio, un album ou un podcast pour commencer.")
                        .foregroundStyle(.white).multilineTextAlignment(.center).padding()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        // The background is placed behind, without affecting the screen's size.
        .background { background }
        .preferredColorScheme(.dark)
        .task {
            // The record comes down once the player is open, then the arm sets down on it.
            guard engine.recordLanding else { return }
            try? await Task.sleep(for: .milliseconds(450))
            withAnimation(.easeIn(duration: 0.45)) { engine.recordLanded() }
        }
        .onDisappear { engine.recordLanded() }
        .sheet(isPresented: $showQueue) { QueueSheet() }
        .sheet(isPresented: $showNotes) { EpisodeNotes() }
        .sheet(isPresented: $showAlarm) { AlarmView() }
        .sheet(isPresented: $showChapters) { ChaptersSheet(clock: engine.clock) }
        .sheet(item: $morning) { m in MorningAlbumView(artist: m.artist, album: m.album, song: m.song) }
    }

    /// Retro 2000 and Hi-fi 80: the front panel holds everything, except the volume and the bottom bar.
    private func deck(_ c: MediaItem, palette: DeckPalette, wide: Bool, width: CGFloat) -> some View {
        VStack(spacing: 0) {
            if UIDevice.current.userInterfaceIdiom == .pad { closeBar }
            else { Capsule().fill(.white.opacity(0.3)).frame(width: 36, height: 5).padding(.top, 8) }
            VStack(spacing: 0) {
                SkinDeck(skin: skin, palette: palette, wide: wide, showLyrics: showLyrics) {
                    favoriteButton(c)
                    moreMenu(c)
                }
                .padding(.top, 14)
                .frame(maxHeight: wide ? 500 : .infinity)
                if let error = engine.errorMessage ?? replacementNote {
                    Text(error).font(.footnote).foregroundStyle(.white.opacity(0.75))
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8)
                }
                #if !APP_STORE
                if c.kind == .radio, recorder.isRecording { RecordingBadge().padding(.top, 10) }
                #endif
                if c.kind == .episode, !engine.chapters.isEmpty {
                    ChapterLine(clock: engine.clock) { showChapters = true }.padding(.top, 14)
                }
                VStack(spacing: 12) {
                    volume
                    bottomBar(c)
                }
                .padding(.top, 18).padding(.bottom, 8)
                .frame(maxWidth: 560)
            }
            .frame(width: width)
            .frame(maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity)
        .foregroundStyle(.white)
    }

    /// The station chosen does not answer: what Player is doing about it. Another one is only named once it is heard.
    private var replacementNote: String? {
        guard engine.isPlaying, let station = engine.current?.station else { return nil }
        guard let original = engine.replacedStation else {
            guard engine.isRetryingRadio, engine.isStartingRadio else { return nil }
            return String(localized: "\(station.cleanTitle) ne répond pas, nouvel essai…")
        }
        if engine.isStartingRadio { return String(localized: "\(original.cleanTitle) ne répond pas, recherche d'une autre radio…") }
        return String(localized: "\(original.cleanTitle) ne répond pas pour le moment. En attendant, voici \(station.cleanTitle).")
    }

    /// Title, progress bar, controls, volume and bottom bar.
    @ViewBuilder private func panel(_ c: MediaItem) -> some View {
        VStack(spacing: 0) {
            titles(c)
            if let error = engine.errorMessage ?? replacementNote {
                Text(error).font(.footnote).foregroundStyle(.white.opacity(0.75))
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 4)
            }
            if c.kind == .episode, !engine.chapters.isEmpty {
                ChapterLine(clock: engine.clock) { showChapters = true }.padding(.top, 14)
            }
            Group {
                if c.kind == .radio { LiveBar(program: engine.program) } else { ScrubBar(clock: engine.clock) }
            }
            .padding(.top, c.kind == .episode && !engine.chapters.isEmpty ? 10 : 22)
            // Pocket theme: the player already has these keys (unless the lyrics hide it).
            if skin != .pocket || (showLyrics && c.kind == .track) { controls(c).padding(.top, 18) }
            volume.padding(.top, 26)
            bottomBar(c).padding(.top, 22).padding(.bottom, 8)
        }
    }

    /// On iPad, the player takes up the whole screen: a button to close it.
    private var closeBar: some View {
        HStack {
            Button { dismiss() } label: {
                Image(systemName: "chevron.down").scaledFont(size: 20, weight: .semibold, maxScale: 1.3)
                    .frame(width: 44, height: 44)
                    .background(.white.opacity(0.12), in: Circle())
            }
            .accessibilityLabel("Fermer le lecteur")
            Spacer()
        }
        .padding(.horizontal, 24).padding(.top, 12)
    }

    // MARK: Background

    private var background: some View {
        ZStack {
            Color(white: 0.14)
            if engine.onTurntable {
                TurntableDesk()
            } else if skin != .standard {
                LinearGradient(colors: skin.background, startPoint: .top, endPoint: .bottom)
            } else if let t = engine.tint {
                LinearGradient(colors: [t.top, t.bottom], startPoint: .top, endPoint: .bottom)
            } else if let s = engine.station {
                LinearGradient(colors: [StationLogo.tint(for: s.title).opacity(0.6), Color(white: 0.12)], startPoint: .top, endPoint: .bottom)
            }
            // A dark veil at the bottom, as in Music, so the controls stay readable.
            LinearGradient(colors: [.clear, .black.opacity(0.28)], startPoint: .center, endPoint: .bottom)
        }
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.6), value: engine.cover)
    }

    // MARK: Artwork

    /// Large when playing, smaller when paused, as in Music.
    /// When shown, the lyrics take the place of the artwork.
    @ViewBuilder private func artwork(width: CGFloat, item: MediaItem, pocketHeight: CGFloat) -> some View {
        if showLyrics && item.kind == .track {
            LyricsView(clock: engine.clock, fontSize: 26)
                .frame(width: width, height: width)
                .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.1),
                                             .init(color: .black, location: 0.9), .init(color: .clear, location: 1)],
                                     startPoint: .top, endPoint: .bottom))
                .transition(.opacity)
        } else if skin != .standard {
            // The themes dress the artwork (cassette, turntable, front panels, neon, pocket player).
            SkinArtwork(skin: skin, width: width, pocketHeight: pocketHeight)
                .frame(width: width, height: skin == .pocket ? pocketHeight : width)
                .transition(.opacity)
        } else {
            let side = engine.isPlaying ? width : width * 0.78
            NowPlayingArt(size: side, corner: 12)
                .shadow(color: .black.opacity(engine.isPlaying ? 0.4 : 0.2), radius: engine.isPlaying ? 28 : 12, y: engine.isPlaying ? 14 : 6)
                .frame(width: width, height: width)
                // With Reduce Motion, the artwork changes size with a short ease instead of a bounce.
                .animation(reduceMotion ? .easeOut(duration: 0.2) : .spring(response: 0.5, dampingFraction: 0.75), value: engine.isPlaying)
                .transition(.opacity)
        }
    }

    // MARK: Title, favorite and ••• menu

    private func titles(_ c: MediaItem) -> some View {
        HStack(alignment: .center, spacing: 18) {
            VStack(alignment: .leading, spacing: 2) {
                Text(engine.track?.title ?? c.title)
                    .font(.title2.bold()).lineLimit(1)
                Text(engine.track?.artist ?? c.subtitle)
                    .font(.title2).foregroundStyle(.white.opacity(0.75)).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            favoriteButton(c)
            moreMenu(c)
        }
    }

    @ViewBuilder private func favoriteButton(_ c: MediaItem) -> some View {
        if let s = c.station, store.contains(s.url) {
            Button { store.toggleFavorite(s) } label: {
                Image(systemName: store.isFavorite(s) ? "star.fill" : "star").scaledFont(size: 24, maxScale: 1.3)
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel(store.isFavorite(s) ? "Retirer des favoris" : "Ajouter aux favoris")
            .sensoryFeedback(.selection, trigger: store.isFavorite(s))
        }
    }

    private func moreMenu(_ c: MediaItem) -> some View {
        Menu {
            if let s = c.station, !store.contains(s.url) {
                Button { store.add(s) } label: { Label("Ajouter à mes radios", systemImage: "plus") }
            }
            if let t = engine.track {
                if let u = t.spotifyURL { Button { openURL(u) } label: { Label("Ouvrir dans Spotify", systemImage: "music.note") } }
                if let u = t.appleMusicURL { Button { openURL(u) } label: { Label("Ouvrir dans Apple Music", systemImage: "music.note.list") } }
                ShareLink(item: shareText(t, c)) { Label("Partager le morceau", systemImage: "square.and.arrow.up") }
            }
            if c.kind == .episode {
                if let notes = c.notes, !notes.isEmpty {
                    Button { showNotes = true } label: { Label("Notes de l'épisode", systemImage: "text.alignleft") }
                }
                Button { EpisodeProgress.markPlayed(c.id) } label: { Label("Marquer comme écouté", systemImage: "checkmark.circle") }
            }
            if let m = MorningSource.current(engine) {
                Button { morning = m } label: { Label("Album du matin", systemImage: "sun.horizon") }
            }
            #if !APP_STORE
            if let s = c.station {
                if Recorder.shared.isRecording(s) {
                    Button(role: .destructive) { Recorder.shared.stop() } label: { Label("Arrêter l'enregistrement", systemImage: "stop.circle") }
                } else if !Recorder.shared.isRecording {
                    Menu {
                        Button("Jusqu'à ce que je l'arrête") { Task { await Recorder.shared.start(s) } }
                        ForEach([30, 60, 120], id: \.self) { m in
                            Button(m < 60 ? "\(m) minutes" : "\(m / 60) heure\(m > 60 ? "s" : "")") { Task { await Recorder.shared.start(s, minutes: m) } }
                        }
                    } label: { Label("Enregistrer", systemImage: "record.circle") }
                }
            }
            #endif
            if let t = engine.track, c.kind == .radio {
                Button { History.shared.toggleFollow(t.artist) } label: {
                    FollowLabel(artist: t.artist, followed: History.shared.isFollowed(t.artist))
                }
            }
            if engine.queue.count > 1 {
                Button { showQueue = true } label: { Label("À suivre", systemImage: "list.bullet") }
            }
            Button { showAlarm = true } label: { Label("Réveil", systemImage: "alarm") }
            Picker(selection: Binding(get: { skin }, set: { engine.leaveTurntable(); chosenSkin = $0 })) {
                ForEach(PlayerSkin.allCases) { s in Text(s.name).tag(s) }
            } label: { Label("Thème du lecteur", systemImage: "paintpalette") }
            .pickerStyle(.menu)
        } label: {
            Image(systemName: "ellipsis").scaledFont(size: 22, weight: .bold, maxScale: 1.3).frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .accessibilityLabel("Plus d'options")
    }

    // MARK: Controls

    private func controls(_ c: MediaItem) -> some View {
        let episode = c.kind == .episode
        let playIcon = engine.isPlaying ? (c.kind == .radio ? "stop.fill" : "pause.fill") : "play.fill"
        return HStack(spacing: 0) {
            Button { episode ? engine.skip(-15) : engine.previous() } label: {
                Image(systemName: episode ? "gobackward.15" : "backward.fill")
                    .scaledFont(size: episode ? 30 : 32, weight: .regular, maxScale: 1.3)
                    .frame(maxWidth: .infinity, minHeight: 60)
            }
            .accessibilityLabel(episode ? "Reculer de 15 secondes" : "Précédent")
            Button { engine.togglePlay() } label: {
                ZStack {
                    if engine.isLoading { ProgressView().controlSize(.large).tint(.white) }
                    else { Image(systemName: playIcon).scaledFont(size: 44, maxScale: 1.3).contentTransition(.symbolEffect(.replace)) }
                }
                .frame(maxWidth: .infinity, minHeight: 60)
            }
            .accessibilityLabel(engine.isPlaying ? "Pause" : "Écouter")
            Button { episode ? engine.skip(30) : engine.next() } label: {
                Image(systemName: episode ? "goforward.30" : "forward.fill")
                    .scaledFont(size: episode ? 30 : 32, weight: .regular, maxScale: 1.3)
                    .frame(maxWidth: .infinity, minHeight: 60)
            }
            .accessibilityLabel(episode ? "Avancer de 30 secondes" : "Suivant")
        }
        .padding(.horizontal, 20)
        .buttonStyle(.plain)
    }

    private var volume: some View {
        HStack(spacing: 12) {
            Image(systemName: "speaker.fill").scaledFont(size: 13, maxScale: 1.3).foregroundStyle(.white.opacity(0.6))
            VolumeSlider().frame(height: 24)
            Image(systemName: "speaker.wave.3.fill").scaledFont(size: 13, maxScale: 1.3).foregroundStyle(.white.opacity(0.6))
        }
    }

    // MARK: Bottom bar, as in Music: three or four evenly spaced icons

    private func bottomBar(_ c: MediaItem) -> some View {
        HStack(spacing: 0) {
            if c.kind == .episode { speedMenu.frame(maxWidth: .infinity) }
            sleepMenu(c).frame(maxWidth: .infinity)
            if c.kind == .radio {
                Button { showAlarm = true } label: { Image(systemName: "alarm").scaledFont(size: 21, maxScale: 1.3).frame(width: 44, height: 44) }
                    .accessibilityLabel("Réveil")
                    .frame(maxWidth: .infinity)
            }
            if c.kind == .track {
                Button { withAnimation(.easeInOut(duration: reduceMotion ? 0.15 : 0.3)) { showLyrics.toggle() } } label: {
                    Image(systemName: showLyrics ? "quote.bubble.fill" : "quote.bubble").scaledFont(size: 21, maxScale: 1.3).frame(width: 44, height: 44)
                }
                .accessibilityLabel(showLyrics ? "Masquer les paroles" : "Afficher les paroles")
                .frame(maxWidth: .infinity)
            }
            AirPlayButton(tint: UIColor.white.withAlphaComponent(0.8)).frame(width: 44, height: 44).frame(maxWidth: .infinity)
            if c.kind == .episode, !engine.chapters.isEmpty {
                Button { showChapters = true } label: {
                    Image(systemName: "list.bullet.rectangle.portrait").scaledFont(size: 21, maxScale: 1.3).frame(width: 44, height: 44)
                }
                .accessibilityLabel("Chapitres")
                .frame(maxWidth: .infinity)
            }
            if c.kind != .radio {
                Button { showQueue = true } label: { Image(systemName: "list.bullet").scaledFont(size: 21, maxScale: 1.3).frame(width: 44, height: 44) }
                    .disabled(engine.queue.count < 2)
                    .opacity(engine.queue.count < 2 ? 0.35 : 1)
                    .accessibilityLabel("À suivre")
                    .frame(maxWidth: .infinity)
            }
        }
        .foregroundStyle(.white.opacity(0.8))
    }

    private var speedMenu: some View {
        Menu {
            Section("Vitesse") {
                ForEach([0.75, 1, 1.25, 1.5, 1.75, 2] as [Float], id: \.self) { r in
                    Button { engine.setRate(r) } label: {
                        if r == engine.rate { Label(Self.speed(r), systemImage: "checkmark") } else { Text(Self.speed(r)) }
                    }
                }
            }
            Section(engine.silenceSaved >= 60 ? "\(ListeningStats.hours(engine.silenceSaved)) gagnées sur les silences" : "Effets") {
                Toggle(isOn: Binding(get: { engine.skipSilence }, set: { engine.setSkipSilence($0) })) {
                    Label("Raccourcir les silences", systemImage: "waveform.path.badge.minus")
                }
                Toggle(isOn: Binding(get: { engine.voiceBoost }, set: { engine.setVoiceBoost($0) })) {
                    Label("Voix renforcée", systemImage: "person.wave.2")
                }
            }
        } label: {
            Text(Self.speed(engine.rate))
                .scaledFont(size: 15, weight: .bold, design: .rounded, maxScale: 1.3)
                .padding(.horizontal, 10).frame(minWidth: 44, minHeight: 30)
                .background(.white.opacity(engine.rate == 1 && !engine.skipSilence && !engine.voiceBoost ? 0.0 : 0.18), in: Capsule())
                .overlay(Capsule().strokeBorder(.white.opacity(0.5), lineWidth: 1.2))
        }
        .accessibilityLabel("Vitesse de lecture")
    }

    static func speed(_ r: Float) -> String {
        let f = NumberFormatter()
        f.locale = Locale.app
        f.minimumFractionDigits = 0
        f.maximumFractionDigits = 2
        return (f.string(from: NSNumber(value: r)) ?? "1") + "×"
    }

    private func sleepMenu(_ c: MediaItem) -> some View {
        Menu {
            if engine.sleepAt != nil || engine.sleepAtEnd {
                Button(role: .destructive) { engine.sleep(after: nil) } label: { Label("Désactiver le minuteur", systemImage: "xmark") }
            }
            if c.kind != .radio {
                Button { engine.sleepAtEndOfItem() } label: {
                    Label(c.kind == .episode ? "À la fin de l'épisode" : "À la fin du morceau", systemImage: "stop.circle")
                }
            }
            ForEach([5, 15, 30, 45, 60, 90], id: \.self) { m in
                Button("Dans \(m) minutes") { engine.sleep(after: m) }
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: engine.sleepAt == nil && !engine.sleepAtEnd ? "moon.zzz" : "moon.zzz.fill")
                if let end = engine.sleepAt {
                    Text(end, style: .timer).font(.caption.monospacedDigit())
                } else if engine.sleepAtEnd {
                    Text("Fin").font(.caption)
                }
            }
            .scaledFont(size: 21, maxScale: 1.3)
            .frame(minWidth: 44, minHeight: 44)
        }
        .accessibilityLabel("Minuteur")
        // A tick when a timer is set, not when it runs out or is turned off.
        .sensoryFeedback(.selection, trigger: engine.sleepAt) { _, new in new != nil }
        .sensoryFeedback(.selection, trigger: engine.sleepAtEnd) { _, new in new }
    }

    private func shareText(_ t: TrackInfo, _ c: MediaItem) -> String {
        var text = String(localized: "🎶 \(t.title) de \(t.artist), entendu sur \(c.title)")
        if let u = t.spotifyURL { text += "\nSpotify : \(u.absoluteString)" }
        if let u = t.appleMusicURL { text += "\nApple Music : \(u.absoluteString)" }
        return text
    }
}

/// Music-style progress bar: thin, it thickens while being dragged.
/// Elapsed time on the left, remaining time on the right.
struct ScrubBar: View {
    @ObservedObject var clock: PlaybackClock
    /// Colors of the front panel the bar is on (Retro 2000, Hi-fi 80).
    var deck: DeckPalette?
    @EnvironmentObject private var engine: AudioEngine
    @State private var dragging: Double?
    /// Position under the finger when the drag began: the bar moves relative to it, so grabbing
    /// the bar never makes the position jump (as in Music).
    @State private var dragStart: Double?
    /// Bumped on each seek, for the haptic tick.
    @State private var seeks = 0
    /// True while a finger is on the bar. Unlike `onEnded`, it also resets when the system cancels
    /// the gesture (sheet dismissal, call, Control Center), which clears the drag state below.
    @GestureState private var touching = false

    var body: some View {
        let total = max(engine.duration, 1)
        let pos = dragging ?? min(clock.position, total)
        let active = dragging != nil
        VStack(spacing: 6) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(deck.map { $0.display.opacity(0.85) } ?? .white.opacity(0.22))
                    Capsule().fill(deck?.lcd ?? .white.opacity(active ? 1 : 0.75))
                        .frame(width: max(0, geo.size.width * pos / total))
                }
                .frame(height: active ? 12 : 7)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .updating($touching) { _, state, _ in state = true }
                    .onChanged { v in
                        // The bar thickens as soon as the finger lands, then follows it 1:1.
                        let start = dragStart ?? min(clock.position, total)
                        if dragStart == nil { dragStart = start }
                        let delta = geo.size.width > 0 ? v.translation.width / geo.size.width * total : 0
                        dragging = min(max(0, start + delta), total)
                    }
                    .onEnded { v in
                        // A plain tap only shows the bar: it does not move the position.
                        if let d = dragging, abs(v.translation.width) > 2 {
                            engine.seek(to: d)
                            seeks += 1
                        }
                        dragging = nil
                        dragStart = nil
                    })
                .animation(.spring(response: 0.3), value: active)
                .onChange(of: touching) { _, now in
                    if !now { dragging = nil; dragStart = nil }
                }
            }
            .frame(height: 20)
            .sensoryFeedback(.impact(flexibility: .soft), trigger: seeks)
            HStack {
                Text(formatTime(pos))
                Spacer()
                if engine.current?.kind == .episode, engine.rate != 1 {
                    Text(NowPlayingView.speed(engine.rate)).fontWeight(.semibold)
                    Spacer()
                }
                Text(engine.duration > 0 ? "-" + formatTime(max(0, engine.duration - pos)) : "--:--")
            }
            .font(.caption.monospacedDigit().weight(active ? .semibold : .regular))
            .foregroundStyle(deck?.ink ?? .white.opacity(active ? 0.95 : 0.6))
        }
        .accessibilityElement()
        .accessibilityLabel("Avancement")
        .accessibilityValue("\(formatTime(pos)) sur \(formatTime(engine.duration))")
        .accessibilityAdjustableAction { dir in
            engine.skip(dir == .increment ? 15 : -15)
        }
    }
}

/// For a radio station: a full bar and the LIVE label, as in Music.
struct LiveBar: View {
    var program: String?

    var body: some View {
        VStack(spacing: 6) {
            Capsule().fill(.white.opacity(0.22)).frame(height: 7).frame(height: 20)
            HStack(spacing: 6) {
                #if !APP_STORE
                RecordingBadge()
                #endif
                Text("EN DIRECT")
                    .font(.caption2.weight(.heavy))
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(.white.opacity(0.9), in: RoundedRectangle(cornerRadius: 4))
                    .foregroundStyle(.black)
                if let program { Text(program).font(.caption).lineLimit(1).foregroundStyle(.white.opacity(0.65)) }
            }
            .frame(maxWidth: .infinity)
        }
    }
}

/// Queue: the current album or list, with the playing track highlighted.
struct QueueSheet: View {
    @EnvironmentObject private var engine: AudioEngine
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(Array(engine.queue.enumerated()), id: \.element.id) { i, item in
                    let current = i == engine.queueIndex
                    HStack(spacing: 12) {
                        CoverImage(url: item.artworkURL, size: 44, corner: 6)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.title).font(.body.weight(current ? .semibold : .regular)).lineLimit(1)
                            Text(item.subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                        if current {
                            Image(systemName: "waveform").foregroundStyle(.tint).symbolEffect(.variableColor.iterative, isActive: engine.isPlaying)
                        } else if let d = item.duration {
                            Text(formatTime(d)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        }
                    }
                    .opacity(i < engine.queueIndex ? 0.5 : 1)
                    .tappableRow { engine.jump(to: i) }
                }
            }
            .listStyle(.plain)
            .navigationTitle("À suivre")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("OK") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}

/// Notes of the current episode.
struct EpisodeNotes: View {
    @EnvironmentObject private var engine: AudioEngine
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(engine.current?.title ?? "").font(.title3.weight(.bold))
                    Text(engine.current?.subtitle ?? "").font(.subheadline).foregroundStyle(.secondary)
                    Text(engine.current?.notes ?? "").font(.body)
                }
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .navigationTitle("Notes de l'épisode")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("OK") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}

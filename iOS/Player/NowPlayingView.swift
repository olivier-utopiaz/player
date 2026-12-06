import SwiftUI

/// Grand lecteur, dans l'esprit de Musique et de Podcasts : fond aux couleurs de la pochette,
/// barre d'avancement avec temps écoulé et restant, vitesse, minuteur, réveil, AirPlay, file d'attente.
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
    @ObservedObject private var recorder = Recorder.shared

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        GeometryReader { geo in
            // iPad à l'horizontale (ou grande fenêtre) : pochette à gauche, commandes à droite.
            let wide = geo.size.width > 700 && geo.size.width > geo.size.height * 1.1
            // Largeur utile fixe : rien ne peut plus déborder de l'écran.
            let width = max(0, geo.size.width - 64)
            Group {
                if let c = engine.current {
                    if wide {
                        VStack(spacing: 0) {
                            closeBar
                            HStack(spacing: 56) {
                                artwork(width: min(geo.size.height - 140, geo.size.width * 0.46), item: c)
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
                            artwork(width: min(width, geo.size.height * 0.5), item: c)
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
        // Le fond est posé derrière, sans influencer la taille de l'écran.
        .background { background }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showQueue) { QueueSheet() }
        .sheet(isPresented: $showNotes) { EpisodeNotes() }
        .sheet(isPresented: $showAlarm) { AlarmView() }
        .sheet(isPresented: $showChapters) { ChaptersSheet(clock: engine.clock) }
        .sheet(item: $morning) { m in MorningAlbumView(artist: m.artist, album: m.album, song: m.song) }
    }

    /// Titre, barre d'avancement, commandes, volume et barre du bas.
    @ViewBuilder private func panel(_ c: MediaItem) -> some View {
        VStack(spacing: 0) {
            titles(c)
            if let error = engine.errorMessage {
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
            controls(c).padding(.top, 18)
            volume.padding(.top, 26)
            bottomBar(c).padding(.top, 22).padding(.bottom, 8)
        }
    }

    /// Sur iPad, le lecteur occupe tout l'écran : un bouton pour le refermer.
    private var closeBar: some View {
        HStack {
            Button { dismiss() } label: {
                Image(systemName: "chevron.down").font(.system(size: 20, weight: .semibold))
                    .frame(width: 44, height: 44)
                    .background(.white.opacity(0.12), in: Circle())
            }
            .accessibilityLabel("Fermer le lecteur")
            Spacer()
        }
        .padding(.horizontal, 24).padding(.top, 12)
    }

    // MARK: Fond

    private var background: some View {
        ZStack {
            Color(white: 0.14)
            if let t = engine.tint {
                LinearGradient(colors: [t.top, t.bottom], startPoint: .top, endPoint: .bottom)
            } else if let s = engine.station {
                LinearGradient(colors: [StationLogo.tint(for: s.title).opacity(0.6), Color(white: 0.12)], startPoint: .top, endPoint: .bottom)
            }
            // Un voile sombre en bas, comme dans Musique, pour la lisibilité des commandes.
            LinearGradient(colors: [.clear, .black.opacity(0.28)], startPoint: .center, endPoint: .bottom)
        }
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.6), value: engine.cover)
    }

    // MARK: Pochette

    /// Grande quand ça joue, plus petite en pause, comme dans Musique.
    /// Avec les paroles affichées, elles prennent la place de la pochette.
    @ViewBuilder private func artwork(width: CGFloat, item: MediaItem) -> some View {
        if showLyrics && item.kind == .track {
            LyricsView(clock: engine.clock, fontSize: 26)
                .frame(width: width, height: width)
                .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.1),
                                             .init(color: .black, location: 0.9), .init(color: .clear, location: 1)],
                                     startPoint: .top, endPoint: .bottom))
                .transition(.opacity)
        } else {
            let side = engine.isPlaying ? width : width * 0.78
            NowPlayingArt(size: side, corner: 12)
                .shadow(color: .black.opacity(engine.isPlaying ? 0.4 : 0.2), radius: engine.isPlaying ? 28 : 12, y: engine.isPlaying ? 14 : 6)
                .frame(width: width, height: width)
                .animation(.spring(response: 0.5, dampingFraction: 0.75), value: engine.isPlaying)
                .transition(.opacity)
        }
    }

    // MARK: Titre, favori et menu •••

    private func titles(_ c: MediaItem) -> some View {
        HStack(alignment: .center, spacing: 18) {
            VStack(alignment: .leading, spacing: 2) {
                Text(engine.track?.title ?? c.title)
                    .font(.system(size: 22, weight: .bold)).lineLimit(1)
                Text(engine.track?.artist ?? c.subtitle)
                    .font(.system(size: 22)).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let s = c.station, store.contains(s.url) {
                Button { store.toggleFavorite(s) } label: {
                    Image(systemName: store.isFavorite(s) ? "star.fill" : "star").font(.system(size: 24))
                }
                .accessibilityLabel(store.isFavorite(s) ? "Retirer des favoris" : "Ajouter aux favoris")
            }
            moreMenu(c)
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
            if let t = engine.track, c.kind == .radio {
                Button { History.shared.toggleFollow(t.artist) } label: {
                    History.shared.isFollowed(t.artist)
                        ? Label("Ne plus suivre \(t.artist)", systemImage: "bell.slash")
                        : Label("Suivre \(t.artist)", systemImage: "bell")
                }
            }
            if engine.queue.count > 1 {
                Button { showQueue = true } label: { Label("À suivre", systemImage: "list.bullet") }
            }
            Button { showAlarm = true } label: { Label("Réveil", systemImage: "alarm") }
        } label: {
            Image(systemName: "ellipsis").font(.system(size: 22, weight: .bold)).frame(width: 30, height: 30)
        }
        .accessibilityLabel("Plus d'options")
    }

    // MARK: Commandes

    private func controls(_ c: MediaItem) -> some View {
        let episode = c.kind == .episode
        let playIcon = engine.isPlaying ? (c.kind == .radio ? "stop.fill" : "pause.fill") : "play.fill"
        return HStack(spacing: 0) {
            Button { episode ? engine.skip(-15) : engine.previous() } label: {
                Image(systemName: episode ? "gobackward.15" : "backward.fill")
                    .font(.system(size: episode ? 30 : 32, weight: .regular))
                    .frame(maxWidth: .infinity, minHeight: 60)
            }
            .accessibilityLabel(episode ? "Reculer de 15 secondes" : "Précédent")
            Button { engine.togglePlay() } label: {
                ZStack {
                    if engine.isLoading { ProgressView().controlSize(.large).tint(.white) }
                    else { Image(systemName: playIcon).font(.system(size: 44)).contentTransition(.symbolEffect(.replace)) }
                }
                .frame(maxWidth: .infinity, minHeight: 60)
            }
            .accessibilityLabel(engine.isPlaying ? "Pause" : "Écouter")
            Button { episode ? engine.skip(30) : engine.next() } label: {
                Image(systemName: episode ? "goforward.30" : "forward.fill")
                    .font(.system(size: episode ? 30 : 32, weight: .regular))
                    .frame(maxWidth: .infinity, minHeight: 60)
            }
            .accessibilityLabel(episode ? "Avancer de 30 secondes" : "Suivant")
        }
        .padding(.horizontal, 20)
        .buttonStyle(.plain)
    }

    private var volume: some View {
        HStack(spacing: 12) {
            Image(systemName: "speaker.fill").font(.system(size: 13)).foregroundStyle(.white.opacity(0.6))
            VolumeSlider().frame(height: 24)
            Image(systemName: "speaker.wave.3.fill").font(.system(size: 13)).foregroundStyle(.white.opacity(0.6))
        }
    }

    // MARK: Barre du bas, comme dans Musique : trois ou quatre icônes réparties

    private func bottomBar(_ c: MediaItem) -> some View {
        HStack(spacing: 0) {
            if c.kind == .episode { speedMenu.frame(maxWidth: .infinity) }
            sleepMenu(c).frame(maxWidth: .infinity)
            if c.kind == .radio {
                Button { showAlarm = true } label: { Image(systemName: "alarm").font(.system(size: 21)).frame(width: 44, height: 44) }
                    .accessibilityLabel("Réveil")
                    .frame(maxWidth: .infinity)
            }
            if c.kind == .track {
                Button { withAnimation(.easeInOut(duration: 0.3)) { showLyrics.toggle() } } label: {
                    Image(systemName: showLyrics ? "quote.bubble.fill" : "quote.bubble").font(.system(size: 21)).frame(width: 44, height: 44)
                }
                .accessibilityLabel(showLyrics ? "Masquer les paroles" : "Afficher les paroles")
                .frame(maxWidth: .infinity)
            }
            AirPlayButton(tint: UIColor.white.withAlphaComponent(0.8)).frame(width: 44, height: 44).frame(maxWidth: .infinity)
            if c.kind == .episode, !engine.chapters.isEmpty {
                Button { showChapters = true } label: {
                    Image(systemName: "list.bullet.rectangle.portrait").font(.system(size: 21)).frame(width: 44, height: 44)
                }
                .accessibilityLabel("Chapitres")
                .frame(maxWidth: .infinity)
            }
            if c.kind != .radio {
                Button { showQueue = true } label: { Image(systemName: "list.bullet").font(.system(size: 21)).frame(width: 44, height: 44) }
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
                .font(.system(size: 15, weight: .bold, design: .rounded))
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
            .font(.system(size: 21))
            .frame(minWidth: 44, minHeight: 44)
        }
        .accessibilityLabel("Minuteur")
    }

    private func shareText(_ t: TrackInfo, _ c: MediaItem) -> String {
        var text = String(localized: "🎶 \(t.title) de \(t.artist), entendu sur \(c.title)")
        if let u = t.spotifyURL { text += "\nSpotify : \(u.absoluteString)" }
        if let u = t.appleMusicURL { text += "\nApple Music : \(u.absoluteString)" }
        return text
    }
}

/// Barre d'avancement façon Musique : fine, elle s'épaissit quand on la fait glisser.
/// Temps écoulé à gauche, temps restant à droite.
struct ScrubBar: View {
    @ObservedObject var clock: PlaybackClock
    @EnvironmentObject private var engine: AudioEngine
    @State private var dragging: Double?

    var body: some View {
        let total = max(engine.duration, 1)
        let pos = dragging ?? min(clock.position, total)
        let active = dragging != nil
        VStack(spacing: 6) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.22))
                    Capsule().fill(.white.opacity(active ? 1 : 0.75))
                        .frame(width: max(0, geo.size.width * pos / total))
                }
                .frame(height: active ? 12 : 7)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { v in dragging = min(max(0, v.location.x / geo.size.width), 1) * total }
                    .onEnded { _ in
                        if let d = dragging { engine.seek(to: d) }
                        dragging = nil
                    })
                .animation(.spring(response: 0.3), value: active)
            }
            .frame(height: 20)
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
            .foregroundStyle(.white.opacity(active ? 0.95 : 0.6))
        }
        .accessibilityElement()
        .accessibilityLabel("Avancement")
        .accessibilityValue("\(formatTime(pos)) sur \(formatTime(engine.duration))")
        .accessibilityAdjustableAction { dir in
            engine.skip(dir == .increment ? 15 : -15)
        }
    }
}

/// Pour une radio : une barre pleine et la mention EN DIRECT, comme dans Musique.
struct LiveBar: View {
    var program: String?

    var body: some View {
        VStack(spacing: 6) {
            Capsule().fill(.white.opacity(0.22)).frame(height: 7).frame(height: 20)
            HStack(spacing: 6) {
                RecordingBadge()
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

/// File d'attente : l'album ou la liste en cours, le morceau joué mis en avant.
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
                    .contentShape(Rectangle())
                    .onTapGesture { engine.jump(to: i) }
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

/// Notes de l'épisode en cours.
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

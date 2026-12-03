import SwiftUI

/// Grand lecteur : pochette, titre en cours, commandes, avancement, volume, AirPlay,
/// liens Spotify et Apple Music, arrêt programmé.
struct NowPlayingView: View {
    @EnvironmentObject private var engine: AudioEngine
    @EnvironmentObject private var store: StationStore
    @Environment(\.openURL) private var openURL

    var body: some View {
        ZStack {
            background
            if let c = engine.current {
                VStack(spacing: 20) {
                    Capsule().fill(.white.opacity(0.4)).frame(width: 40, height: 5).padding(.top, 8)
                    Spacer(minLength: 0)
                    artwork
                    titles(c)
                    if let error = engine.errorMessage {
                        Text(error).font(.footnote).foregroundStyle(.white.opacity(0.8)).multilineTextAlignment(.center)
                    }
                    if c.kind != .radio { ProgressBar(clock: engine.clock) }
                    controls(c)
                    HStack(spacing: 10) {
                        Image(systemName: "speaker.fill").font(.caption).foregroundStyle(.white.opacity(0.7))
                        VolumeSlider().frame(height: 34)
                        Image(systemName: "speaker.wave.3.fill").font(.caption).foregroundStyle(.white.opacity(0.7))
                    }
                    bottomBar(c)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 28)
                .padding(.bottom, 12)
            } else {
                Text("Choisis une radio, un album ou un podcast pour commencer.")
                    .foregroundStyle(.white).multilineTextAlignment(.center).padding()
            }
        }
        .preferredColorScheme(.dark)
    }

    private var background: some View {
        ZStack {
            Color.black
            if let cover = engine.cover {
                Image(uiImage: cover).resizable().scaledToFill()
                    .blur(radius: 60).opacity(0.7)
            } else if let s = engine.station {
                StationLogo.tint(for: s.title).opacity(0.5)
            }
            LinearGradient(colors: [.black.opacity(0.1), .black.opacity(0.6)], startPoint: .top, endPoint: .bottom)
        }
        .ignoresSafeArea()
    }

    private var artwork: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            NowPlayingArt(size: side, corner: 18)
                .shadow(color: .black.opacity(0.4), radius: 24, y: 12)
                .scaleEffect(engine.isPlaying ? 1 : 0.86)
                .animation(.spring(response: 0.45, dampingFraction: 0.7), value: engine.isPlaying)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .aspectRatio(1, contentMode: .fit)
    }

    private func titles(_ c: MediaItem) -> some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 4) {
                Text(engine.track?.title ?? c.title)
                    .font(.title3.weight(.bold)).lineLimit(2)
                Text(engine.track?.artist ?? (engine.program ?? c.subtitle))
                    .font(.body).foregroundStyle(.white.opacity(0.75)).lineLimit(1)
                if engine.track != nil {
                    Text(c.title).font(.footnote).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
                }
            }
            Spacer()
            if let s = c.station {
                if store.contains(s.url) {
                    Button { store.toggleFavorite(s) } label: {
                        Image(systemName: store.isFavorite(s) ? "star.fill" : "star")
                            .font(.title2)
                            .foregroundStyle(store.isFavorite(s) ? Color.yellow : Color.white.opacity(0.8))
                    }
                    .accessibilityLabel(store.isFavorite(s) ? "Retirer des favoris" : "Ajouter aux favoris")
                } else {
                    Button { store.add(s) } label: {
                        Image(systemName: "plus.circle").font(.title2).foregroundStyle(.white.opacity(0.85))
                    }
                    .accessibilityLabel("Ajouter à mes radios")
                }
            }
        }
        .foregroundStyle(.white)
    }

    private func controls(_ c: MediaItem) -> some View {
        let episode = c.kind == .episode
        let playIcon = engine.isPlaying ? (c.kind == .radio ? "stop.fill" : "pause.fill") : "play.fill"
        return HStack(spacing: 48) {
            Button { episode ? engine.skip(-15) : engine.previous() } label: {
                Image(systemName: episode ? "gobackward.15" : "backward.fill").font(.system(size: 30))
            }
            .accessibilityLabel(episode ? "Reculer de 15 secondes" : "Précédent")
            Button { engine.togglePlay() } label: {
                ZStack {
                    if engine.isLoading { ProgressView().controlSize(.large).tint(.white) }
                    else { Image(systemName: playIcon).font(.system(size: 44)) }
                }
                .frame(width: 70, height: 70)
            }
            .accessibilityLabel(engine.isPlaying ? "Pause" : "Écouter")
            Button { episode ? engine.skip(30) : engine.next() } label: {
                Image(systemName: episode ? "goforward.30" : "forward.fill").font(.system(size: 30))
            }
            .accessibilityLabel(episode ? "Avancer de 30 secondes" : "Suivant")
        }
        .foregroundStyle(.white)
        .buttonStyle(.plain)
    }

    private func bottomBar(_ c: MediaItem) -> some View {
        HStack {
            sleepMenu
            Spacer()
            if let t = engine.track {
                Menu {
                    if let u = t.spotifyURL { Button { openURL(u) } label: { Label("Ouvrir dans Spotify", systemImage: "music.note") } }
                    if let u = t.appleMusicURL { Button { openURL(u) } label: { Label("Ouvrir dans Apple Music", systemImage: "music.note.list") } }
                } label: {
                    Image(systemName: "music.note").font(.title3).frame(width: 44, height: 44)
                }
                .accessibilityLabel("Ouvrir le morceau dans Spotify ou Apple Music")
                Spacer()
                ShareLink(item: shareText(t, c)) {
                    Image(systemName: "square.and.arrow.up").font(.title3).frame(width: 44, height: 44)
                }
                Spacer()
            }
            AirPlayButton(tint: .white).frame(width: 44, height: 44)
        }
        .foregroundStyle(.white.opacity(0.9))
    }

    private var sleepMenu: some View {
        Menu {
            if engine.sleepAt != nil {
                Button(role: .destructive) { engine.sleep(after: nil) } label: { Label("Annuler l'arrêt programmé", systemImage: "xmark") }
            }
            ForEach([15, 30, 45, 60, 90], id: \.self) { m in
                Button("Dans \(m) minutes") { engine.sleep(after: m) }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: engine.sleepAt == nil ? "moon.zzz" : "moon.zzz.fill")
                if let end = engine.sleepAt { Text(end, style: .timer).font(.caption.monospacedDigit()) }
            }
            .font(.title3).frame(minWidth: 44, minHeight: 44)
        }
        .accessibilityLabel("Arrêt programmé")
    }

    private func shareText(_ t: TrackInfo, _ c: MediaItem) -> String {
        var text = "🎶 \(t.title) de \(t.artist), entendu sur \(c.title)"
        if let u = t.spotifyURL { text += "\nSpotify : \(u.absoluteString)" }
        if let u = t.appleMusicURL { text += "\nApple Music : \(u.absoluteString)" }
        return text
    }
}

/// Avancement d'un morceau ou d'un épisode, avec une barre qu'on peut faire glisser.
struct ProgressBar: View {
    @ObservedObject var clock: PlaybackClock
    @EnvironmentObject private var engine: AudioEngine
    @State private var dragging: Double?

    var body: some View {
        let total = max(engine.duration, 1)
        VStack(spacing: 4) {
            Slider(value: Binding(get: { dragging ?? min(clock.position, total) },
                                  set: { dragging = $0 }),
                   in: 0...total) { editing in
                if !editing, let d = dragging { engine.seek(to: d); dragging = nil }
            }
            .tint(.white)
            HStack {
                Text(formatTime(dragging ?? clock.position))
                Spacer()
                Text(engine.duration > 0 ? "-" + formatTime(max(0, engine.duration - (dragging ?? clock.position))) : "--:--")
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(.white.opacity(0.7))
        }
    }
}

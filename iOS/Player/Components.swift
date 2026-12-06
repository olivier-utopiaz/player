import AVKit
import MediaPlayer
import SwiftUI
import UserNotifications

/// Logo d'une station, ou ses initiales sur un dégradé quand il n'y en a pas.
struct StationLogo: View {
    let station: Station
    var size: CGFloat = 48
    var corner: CGFloat { size * 0.2 }
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                LinearGradient(colors: [Self.tint(for: station.title), Self.tint(for: station.title).opacity(0.6)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                Text(station.initials)
                    .font(.system(size: size * 0.34, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
            }
        }
        .frame(width: size, height: size)
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: corner, style: .continuous).strokeBorder(.primary.opacity(0.08)))
        .task(id: station.image) { image = await Artwork.shared.image(for: station) }
    }

    /// Couleur stable tirée du nom.
    static func tint(for name: String) -> Color {
        let palette: [Color] = [.pink, .orange, .purple, .indigo, .teal, .red, .blue, .mint]
        let n = name.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF }
        return palette[n % palette.count]
    }
}

/// Bouton AirPlay du système (enceintes, Apple TV, HomePod).
struct AirPlayButton: UIViewRepresentable {
    var tint: UIColor = .label

    func makeUIView(context: Context) -> AVRoutePickerView {
        let v = AVRoutePickerView()
        v.prioritizesVideoDevices = false
        v.tintColor = tint
        v.activeTintColor = .systemPink
        return v
    }

    func updateUIView(_ v: AVRoutePickerView, context: Context) { v.tintColor = tint }
}

/// Volume du système, dessiné comme dans Musique : une barre fine, sans gros curseur.
struct VolumeSlider: UIViewRepresentable {
    func makeUIView(context: Context) -> MPVolumeView {
        let v = MPVolumeView(frame: .zero)
        v.setMinimumVolumeSliderImage(Self.track(alpha: 0.75), for: .normal)
        v.setMaximumVolumeSliderImage(Self.track(alpha: 0.22), for: .normal)
        // Curseur invisible mais assez grand pour être attrapé du doigt.
        v.setVolumeThumbImage(Self.clearThumb, for: .normal)
        v.setVolumeThumbImage(Self.clearThumb, for: .highlighted)
        return v
    }

    func updateUIView(_ v: MPVolumeView, context: Context) {}

    private static func track(alpha: CGFloat) -> UIImage {
        let size = CGSize(width: 14, height: 7)
        let img = UIGraphicsImageRenderer(size: size).image { _ in
            UIColor.white.withAlphaComponent(alpha).setFill()
            UIBezierPath(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 3.5).fill()
        }
        return img.resizableImage(withCapInsets: UIEdgeInsets(top: 0, left: 4, bottom: 0, right: 4), resizingMode: .stretch)
    }

    private static let clearThumb: UIImage = {
        let format = UIGraphicsImageRendererFormat()
        format.opaque = false
        return UIGraphicsImageRenderer(size: CGSize(width: 24, height: 24), format: format).image { _ in }
    }()
}

/// Pochette de ce qui joue : titre en cours, sinon logo de la radio ou pochette de l'album.
struct NowPlayingArt: View {
    @EnvironmentObject private var engine: AudioEngine
    var size: CGFloat
    var corner: CGFloat

    var body: some View {
        if let cover = engine.cover {
            Image(uiImage: cover).resizable().scaledToFill()
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        } else if let s = engine.station {
            StationLogo(station: s, size: size)
        } else {
            CoverImage(url: engine.current?.artworkURL, size: size, corner: corner)
        }
    }
}

/// Barre de lecture en bas de l'écran.
struct MiniPlayer: View {
    @EnvironmentObject private var engine: AudioEngine
    @Binding var showPlayer: Bool

    private var playIcon: String {
        if engine.isPlaying { return engine.isLive ? "stop.fill" : "pause.fill" }
        return "play.fill"
    }

    var body: some View {
        if let c = engine.current {
            HStack(spacing: 12) {
                NowPlayingArt(size: 44, corner: 8)
                VStack(alignment: .leading, spacing: 2) {
                    Text(engine.track?.title ?? c.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                    Text(engine.track.map { "\($0.artist) · \(c.title)" } ?? (engine.program ?? c.subtitle))
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                Button { engine.togglePlay() } label: {
                    Group {
                        if engine.isLoading { ProgressView() }
                        else { Image(systemName: playIcon).font(.title2) }
                    }
                    .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(engine.isPlaying ? "Pause" : "Écouter")
                Button { c.kind == .episode ? engine.skip(30) : engine.next() } label: {
                    Image(systemName: c.kind == .episode ? "goforward.30" : "forward.fill").font(.title3).frame(width: 36, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(c.kind == .episode ? "Avancer de 30 secondes" : "Suivant")
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .overlay(alignment: .bottom) {
                if c.kind != .radio { MiniProgress(clock: engine.clock).padding(.horizontal, 16).padding(.bottom, 3) }
            }
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
            .padding(.horizontal, 10).padding(.bottom, 6)
            .contentShape(Rectangle())
            .onTapGesture { showPlayer = true }
        }
    }
}

/// Fine barre d'avancement sous le mini lecteur.
struct MiniProgress: View {
    @ObservedObject var clock: PlaybackClock
    @EnvironmentObject private var engine: AudioEngine

    var body: some View {
        GeometryReader { geo in
            Capsule().fill(Color.primary.opacity(0.12))
                .overlay(alignment: .leading) {
                    Capsule().fill(Color.accentColor)
                        .frame(width: engine.duration > 0 ? geo.size.width * min(1, clock.position / engine.duration) : 0)
                }
        }
        .frame(height: 3)
    }
}

/// Roue dentée des Réglages, en haut à gauche de chaque onglet : on y importe, connecte Plex et gère le hors ligne.
struct SettingsButton: View {
    @State private var showSettings = false

    var body: some View {
        Button { showSettings = true } label: { Image(systemName: "gearshape") }
            .accessibilityLabel("Réglages")
            .sheet(isPresented: $showSettings, onDismiss: AppRouter.shared.settingsClosed) { SettingsView() }
    }
}

// MARK: - Notifications

/// Libellé « Suivre l'artiste » des menus. Tant que les notifications n'ont pas été demandées,
/// un sous-titre dit pourquoi Player va les demander.
struct FollowLabel: View {
    let artist: String
    let followed: Bool
    @ObservedObject private var permission = NotificationPermission.shared

    var body: some View {
        if followed {
            Label("Ne plus suivre \(artist)", systemImage: "bell.slash")
        } else if permission.needsAsking {
            Text("Suivre \(artist)")
            Text("Une notification quand il passe sur tes radios. Player te demandera ton accord.")
            Image(systemName: "bell")
        } else {
            Label("Suivre \(artist)", systemImage: "bell")
        }
    }
}

/// État de l'autorisation des notifications, pour expliquer avant de demander, et après un refus.
@MainActor final class NotificationPermission: ObservableObject {
    static let shared = NotificationPermission()
    @Published private(set) var status: UNAuthorizationStatus = .notDetermined

    private init() { Task { await refresh() } }

    var needsAsking: Bool { status == .notDetermined }

    func refresh() async {
        status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    /// Demande l'autorisation au moment où une fonction en a besoin (réveil, alertes d'un podcast,
    /// artiste suivi, enregistrement programmé), puis met l'état à jour.
    nonisolated static func request(_ options: UNAuthorizationOptions = [.alert, .sound]) {
        UNUserNotificationCenter.current().requestAuthorization(options: options) { _, _ in
            Task { @MainActor in await NotificationPermission.shared.refresh() }
        }
    }
}

/// Une phrase qui dit pourquoi Player va demander les notifications, juste avant que la fonction les demande ;
/// si elles ont été refusées, comment les activer dans Réglages.
struct NotificationHint: View {
    /// Pourquoi Player en a besoin ici. Sans phrase, le rappel n'apparaît qu'après un refus.
    var reason: String?
    /// Bouton facultatif qui lance la fonction (et donc la demande), par exemple « Autoriser ».
    var askTitle: String?
    var ask: (() -> Void)?

    @ObservedObject private var permission = NotificationPermission.shared
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL

    var body: some View {
        Group {
            switch permission.status {
            case .notDetermined:
                if let reason {
                    VStack(alignment: .leading, spacing: 8) {
                        Label(reason.loc, systemImage: "bell.badge")
                        if let askTitle, let ask {
                            Button(askTitle.loc, action: ask).frame(minHeight: 44)
                        }
                    }
                }
            case .denied:
                VStack(alignment: .leading, spacing: 8) {
                    Label("Les notifications de Player sont désactivées. Pour les activer : Réglages › Notifications › Player.",
                          systemImage: "bell.slash")
                    Button("Ouvrir les réglages") {
                        if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                    }
                    .frame(minHeight: 44)
                }
            default:
                EmptyView()
            }
        }
        .task { await permission.refresh() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await permission.refresh() } }
        }
    }
}

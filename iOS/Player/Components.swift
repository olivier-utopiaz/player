import AVKit
import MediaPlayer
import SwiftUI
import UserNotifications

/// A station's logo, or its initials on a gradient when there is none.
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

    /// Stable color derived from the name.
    static func tint(for name: String) -> Color {
        let palette: [Color] = [.pink, .orange, .purple, .indigo, .teal, .red, .blue, .mint]
        let n = name.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF }
        return palette[n % palette.count]
    }
}

/// System AirPlay button (speakers, Apple TV, HomePod).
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

/// System volume, drawn as in Music: a thin bar, with no big knob.
struct VolumeSlider: UIViewRepresentable {
    func makeUIView(context: Context) -> MPVolumeView {
        let v = MPVolumeView(frame: .zero)
        v.setMinimumVolumeSliderImage(Self.track(alpha: 0.75), for: .normal)
        v.setMaximumVolumeSliderImage(Self.track(alpha: 0.22), for: .normal)
        // Invisible slider but large enough to be grabbed with a finger.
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

/// Artwork of what is playing: current song, otherwise the station's logo or the album cover.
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

/// Playback bar at the bottom of the screen.
struct MiniPlayer: View {
    @EnvironmentObject private var engine: AudioEngine
    @Binding var showPlayer: Bool
    @AppStorage("skin") private var skin = PlayerSkin.standard

    @Environment(\.colorScheme) private var colorScheme

    private var playIcon: String {
        if engine.isPlaying { return engine.isLive ? "stop.fill" : "pause.fill" }
        return "play.fill"
    }

    var body: some View {
        if let c = engine.current {
            HStack(spacing: 12) {
                // The chosen theme shows its object here too (cassette, turntable, pocket player…).
                MiniSkinEmblem(skin: skin)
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
            .background {
                let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
                if skin == .standard {
                    shape.fill(.regularMaterial)
                } else {
                    // The theme's colors, darkened so the texts stay readable.
                    shape.fill(LinearGradient(colors: skin.background, startPoint: .top, endPoint: .bottom))
                        .overlay(shape.fill(.black.opacity(0.3)))
                }
            }
            .environment(\.colorScheme, skin == .standard ? colorScheme : .dark)
            .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
            .padding(.horizontal, 10).padding(.bottom, 6)
            .contentShape(Rectangle())
            .onTapGesture { showPlayer = true }
        }
    }
}

/// Thin progress bar below the mini player.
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

/// Settings gear, at the top left of each tab: this is where you import, connect Plex and manage offline files.
struct SettingsButton: View {
    @State private var showSettings = false

    var body: some View {
        Button { showSettings = true } label: { Image(systemName: "gearshape") }
            .accessibilityLabel("Réglages")
            .sheet(isPresented: $showSettings, onDismiss: AppRouter.shared.settingsClosed) { SettingsView() }
    }
}

// MARK: - Notifications

/// "Follow the artist" label in the menus. As long as notifications have not been requested,
/// a subtitle says why Player is going to ask for them.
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

/// State of the notification permission, to explain before asking, and after a refusal.
@MainActor final class NotificationPermission: ObservableObject {
    static let shared = NotificationPermission()
    @Published private(set) var status: UNAuthorizationStatus = .notDetermined

    private init() { Task { await refresh() } }

    var needsAsking: Bool { status == .notDetermined }

    func refresh() async {
        status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    /// Asks for permission at the moment a feature needs it (alarm, podcast alerts,
    /// followed artist, scheduled recording), then updates the state.
    nonisolated static func request(_ options: UNAuthorizationOptions = [.alert, .sound]) {
        UNUserNotificationCenter.current().requestAuthorization(options: options) { _, _ in
            Task { @MainActor in await NotificationPermission.shared.refresh() }
        }
    }
}

/// A sentence that says why Player is going to ask for notifications, just before the feature asks for them;
/// if they were refused, how to turn them on in Settings.
struct NotificationHint: View {
    /// Why Player needs them here. Without a sentence, the reminder only appears after a refusal.
    var reason: String?
    /// Optional button that starts the feature (and therefore the request), for example "Autoriser".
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

// MARK: Touch feedback and Dynamic Type helpers

extension View {
    /// Turns a whole row or tile into a real button: it dims the moment the finger lands
    /// (instead of waiting for the finger to lift, as `onTapGesture` does) and VoiceOver
    /// announces it as a button. Use it only on content without buttons of its own.
    func tappableRow(_ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            // Plain text stays in the primary color rather than the accent tint of buttons.
            self.foregroundStyle(.primary).contentShape(Rectangle())
        }
        .buttonStyle(RowPressStyle())
    }

    /// A system font that grows with the user's text size, like the text styles do,
    /// up to `maxScale` times its base size so that dense layouts (full player, cards) still fit.
    func scaledFont(size: CGFloat, weight: Font.Weight = .regular, design: Font.Design = .default,
                    maxScale: CGFloat = 1.5) -> some View {
        modifier(ScaledFont(size: size, weight: weight, design: design, maxScale: maxScale))
    }
}

struct ScaledFont: ViewModifier {
    @ScaledMetric private var scaled: CGFloat
    let size: CGFloat
    let weight: Font.Weight
    let design: Font.Design
    let maxScale: CGFloat

    init(size: CGFloat, weight: Font.Weight, design: Font.Design, maxScale: CGFloat) {
        // Scale along the text style closest to the base size, as Apple's type ramp does.
        let style: Font.TextStyle = size <= 13 ? .caption : size <= 17 ? .body : size <= 24 ? .title3 : .largeTitle
        _scaled = ScaledMetric(wrappedValue: size, relativeTo: style)
        self.size = size
        self.weight = weight
        self.design = design
        self.maxScale = maxScale
    }

    func body(content: Content) -> some View {
        content.font(.system(size: min(scaled, size * maxScale), weight: weight, design: design))
    }
}

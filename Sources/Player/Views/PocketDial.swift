import SwiftUI
import AppKit

// The Pocket theme of App Store builds, as on iPhone and iPad: a slate blue player with a copper dial
// and separate keys. The silver one (PocketDeck) stays in build.sh builds: its scroll wheel and "MENU"
// recall an Apple product too closely for App Review (guideline 5.2.5).

/// Geometry of the pocket-dial pictures, as fractions of the player's width (x, radius) and height (y).
enum PocketDial {
    static let aspect: CGFloat = 980 / 1400
    static let screen = CGRect(x: 0.067, y: 0.047, width: 0.866, height: 0.411)
    static let center = CGPoint(x: 0.65, y: 0.73)
    static let radius: CGFloat = 0.25
    /// The keys, on the left of the dial: previous, play/pause, next.
    static let keys = [CGPoint(x: 0.179, y: 0.585), CGPoint(x: 0.179, y: 0.73), CGPoint(x: 0.179, y: 0.875)]
    static let key = CGSize(width: 0.214, height: 0.115)
    /// One notch every 15 degrees.
    static let notch = Double.pi / 12

    /// Follows a finger around the dial and counts the notches it passes.
    struct Turn {
        private(set) var angle = 0.0
        private var last: Double?
        private var rest = 0.0

        /// Notches passed since the last call (clockwise is positive), for a finger at `p`,
        /// given relative to the dial's center in dial radii.
        mutating func move(to p: CGPoint) -> Int {
            // Too close to the center, a tiny move would be a large turn.
            guard hypot(p.x, p.y) > 0.25 else { last = nil; return 0 }
            let a = atan2(Double(p.y), Double(p.x))
            defer { last = a }
            guard let last else { return 0 }
            var d = a - last
            if d > .pi { d -= 2 * .pi }
            if d < -.pi { d += 2 * .pi }
            angle += d
            rest += d
            let notches = (rest / PocketDial.notch).rounded(.towardZero)
            rest -= notches * PocketDial.notch
            return Int(notches)
        }

        /// The finger is lifted: the next touch starts from where it lands.
        mutating func end() { last = nil; rest = 0 }
    }
}

/// The player without its screen contents: slate blue shell and copper dial turned by `angle`.
struct PocketDialPicture: View {
    let height: CGFloat
    var angle = 0.0

    var body: some View {
        let w = height * PocketDial.aspect
        let r = w * PocketDial.radius
        let knob = SkinPicture.image("pocket-dial-knob").resizable().frame(width: r * 2, height: r * 2)
        // The finger rest starts at the top left.
        let a = CGFloat(angle - 0.71 * .pi)
        ZStack {
            SkinPicture.image("pocket-dial").resizable()
            ZStack {
                // Only the notched rim and the finger rest turn: the light on the metal stays in place.
                knob.rotationEffect(.radians(angle))
                knob.clipShape(Circle().inset(by: r * 0.08))
                SkinPicture.image("pocket-dial-dimple").resizable()
                    .frame(width: r * 0.4, height: r * 0.4)
                    .offset(x: r * 0.645 * cos(a), y: r * 0.645 * sin(a))
            }
            .position(x: PocketDial.center.x * w, y: PocketDial.center.y * height)
        }
        .frame(width: w, height: height)
        .accessibilityHidden(true)
    }
}

/// The Pocket theme: a slate blue pocket player. Its screen shows what is playing, its keys are beside
/// the copper dial, and turning the dial changes the volume.
struct PocketDialDeck: View {
    @EnvironmentObject private var engine: AudioEngine
    let height: CGFloat

    @State private var turn = PocketDial.Turn()
    @State private var showVolume = false
    @State private var hideVolume: Task<Void, Never>?

    var body: some View {
        let size = CGSize(width: height * PocketDial.aspect, height: height)
        let radius = size.width * PocketDial.radius
        ZStack {
            PocketDialPicture(height: height, angle: turn.angle)
                .shadow(color: .black.opacity(0.5), radius: 18, y: 12)
            PocketDialScreen(engine: engine, clock: engine.clock, showVolume: showVolume)
                .clipShape(RoundedRectangle(cornerRadius: size.width * 0.02))
                .placed(PocketDial.screen, in: size)
            key(0, episode ? "gobackward.15" : "backward.fill", episode ? "Reculer de 15 secondes" : "Précédent", in: size) {
                episode ? engine.skip(-15) : engine.previous()
            }
            key(1, "playpause.fill", engine.isPlaying ? "Pause" : "Lecture", in: size) { engine.togglePlay() }
            key(2, episode ? "goforward.30" : "forward.fill", episode ? "Avancer de 30 secondes" : "Suivant", in: size) {
                episode ? engine.skip(30) : engine.next()
            }
            dial(radius: radius)
                .position(x: PocketDial.center.x * size.width, y: PocketDial.center.y * height)
        }
        .frame(width: size.width, height: height)
    }

    private var episode: Bool { engine.current?.kind == .episode }

    private func key(_ i: Int, _ symbol: String, _ label: LocalizedStringKey, in size: CGSize, action: @escaping () -> Void) -> some View {
        let w = size.width * PocketDial.key.width, h = size.height * PocketDial.key.height
        return Button {
            action()
            NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
        } label: {
            Image(systemName: symbol).font(.system(size: h * 0.42, weight: .semibold))
                .foregroundStyle(i == 1 ? Color(red: 0.16, green: 0.08, blue: 0.04) : Color(red: 0.91, green: 0.93, blue: 0.95))
                .frame(width: w, height: h)
        }
        .buttonStyle(PocketKeyStyle(corner: h * 0.24, margin: size.height * 0.015))
        .accessibilityLabel(Text(label))
        .help(Text(label))
        .position(x: PocketDial.keys[i].x * size.width, y: PocketDial.keys[i].y * size.height)
    }

    private func dial(radius: CGFloat) -> some View {
        Color.clear
            .frame(width: radius * 2, height: radius * 2)
            .contentShape(Circle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { v in
                        let p = CGPoint(x: (v.location.x - radius) / radius, y: (v.location.y - radius) / radius)
                        // A simple tap does not turn the dial. A new touch starts again here, also when the
                        // system cancelled the last one without calling onEnded.
                        guard hypot(v.translation.width, v.translation.height) > 6 else {
                            turn.end()
                            _ = turn.move(to: p)
                            return
                        }
                        let notches = turn.move(to: p)
                        if notches != 0 { move(by: notches) }
                    }
                    .onEnded { _ in turn.end() }
            )
            .accessibilityElement()
            .help(Text("Molette : tourner pour le volume"))
            .accessibilityLabel(Text("Molette : tourner pour le volume"))
            .accessibilityValue(Text("\(Int((engine.volume * 100).rounded())) %"))
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: move(by: 1)
                case .decrement: move(by: -1)
                @unknown default: break
                }
            }
    }

    /// A full turn is 100 % of the volume.
    private func move(by notches: Int) {
        let change = Double(notches) * PocketDial.notch / (2 * .pi)
        engine.volume = Float(min(1, max(0, Double(engine.volume) + change)))
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        showVolume = true
        hideVolume?.cancel()
        hideVolume = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            if !Task.isCancelled { showVolume = false }
        }
    }
}

/// Darkens a key while it is pressed. The key can be touched a little outside its picture.
private struct PocketKeyStyle: ButtonStyle {
    let corner: CGFloat
    let margin: CGFloat

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(.black.opacity(configuration.isPressed ? 0.28 : 0), in: RoundedRectangle(cornerRadius: corner))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .contentShape(Rectangle().inset(by: -margin))
    }
}

/// The dark color screen of the Pocket theme.
private struct PocketDialScreen: View {
    @ObservedObject var engine: AudioEngine
    @ObservedObject var clock: PlaybackClock
    let showVolume: Bool

    private let ink = Color(red: 0.95, green: 0.93, blue: 0.89)
    private let dim = Color(red: 0.75, green: 0.79, blue: 0.83)

    var body: some View {
        GeometryReader { geo in
            let f = geo.size.width / 100
            VStack(spacing: 0) {
                HStack {
                    Image(systemName: engine.isPlaying ? "play.fill" : "pause.fill").foregroundStyle(CopperBar.copper)
                    Spacer()
                    Text("Lecture en cours").fontWeight(.semibold)
                    Spacer()
                    Image(systemName: "battery.100")
                }
                .font(.system(size: f * 4))
                .accessibilityHidden(true)
                Spacer(minLength: 0)
                HStack(spacing: f * 4) {
                    NowArtwork().frame(width: f * 31, height: f * 31).clipShape(RoundedRectangle(cornerRadius: f))
                    VStack(alignment: .leading, spacing: f * 1.5) {
                        Text(NowLines.primary(engine))
                            .font(.system(size: f * 5.8, weight: .bold)).foregroundStyle(ink).lineLimit(2)
                        Text(NowLines.secondary(engine))
                            .font(.system(size: f * 4.6)).lineLimit(2)
                    }
                    Spacer(minLength: 0)
                }
                Spacer(minLength: 0)
                Group {
                    if showVolume {
                        HStack(spacing: f * 2) {
                            Image(systemName: "speaker.fill")
                            CopperBar(value: Double(engine.volume)).frame(height: f * 1.8)
                            Image(systemName: "speaker.wave.3.fill")
                        }
                    } else if engine.isLive || engine.duration <= 0 {
                        HStack(spacing: f * 2) {
                            CopperBar(value: 1).frame(height: f * 1.8)
                            Text("EN DIRECT")
                        }
                    } else {
                        VStack(spacing: f * 1.2) {
                            CopperBar(value: clock.position / engine.duration).frame(height: f * 1.8)
                            HStack {
                                Text(formatTime(clock.position))
                                Spacer()
                                Text("-" + formatTime(max(0, engine.duration - clock.position)))
                            }
                        }
                    }
                }
                .font(.system(size: f * 3.8, weight: .medium).monospacedDigit())
                .accessibilityHidden(true)
            }
            .foregroundStyle(dim)
            .padding(f * 4)
            .background(LinearGradient(colors: [Color(red: 0.09, green: 0.125, blue: 0.17), Color(red: 0.045, green: 0.065, blue: 0.095)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing))
            // Light on the glass.
            .overlay {
                LinearGradient(stops: [.init(color: .clear, location: 0.6), .init(color: .white.opacity(0.07), location: 0.602),
                                       .init(color: .white.opacity(0.02), location: 0.8), .init(color: .clear, location: 0.802)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                    .allowsHitTesting(false)
            }
        }
    }
}

/// A thin copper bar, for the progress and the volume.
private struct CopperBar: View {
    static let copper = Color(red: 0.91, green: 0.60, blue: 0.41)
    let value: Double

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.15))
                Capsule().fill(Self.copper)
                    .frame(width: geo.size.width * CGFloat(min(1, max(0, value.isFinite ? value : 0))))
            }
        }
    }
}

/// Small Pocket picture for the mini player, with the artwork on its screen.
struct PocketDialThumbnail: View {
    let height: CGFloat

    var body: some View {
        let size = CGSize(width: height * PocketDial.aspect, height: height)
        ZStack {
            PocketDialPicture(height: height)
            NowArtwork()
                .clipShape(RoundedRectangle(cornerRadius: 2))
                .placed(PocketDial.screen, in: size)
        }
        .frame(width: size.width, height: height)
    }
}

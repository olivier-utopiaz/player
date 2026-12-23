import SwiftUI
import UIKit

// Player themes on iPhone and iPad, as on Mac and Android/Windows/Linux: each theme dresses the
// artwork of the full player, except Retro 2000 and Hi-fi 80, which are whole players (SkinDecks.swift).
// The pictures (Resources/Skins, shared with the other versions) give the materials; the moving parts
// are drawn over them: cassette hubs, record, tonearm, and the Pocket theme's screen and dial.

private func rgb(_ v: UInt32) -> Color {
    Color(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
}

/// The themes offered in Settings and in the player's ••• menu. Stored under the "skin" key.
enum PlayerSkin: String, CaseIterable, Identifiable {
    case standard, retro, hifi, cassette, vinyl, neon, pocket

    var id: String { rawValue }

    var name: LocalizedStringKey {
        switch self {
        case .standard: return "Player"
        case .retro: return "Rétro 2000"
        case .hifi: return "Hi‑fi 80"
        case .cassette: return "Cassette"
        case .vinyl: return "Vinyle"
        case .neon: return "Néon"
        case .pocket: return "Baladeur"
        }
    }

    var tagline: LocalizedStringKey {
        switch self {
        case .standard: return "Le style d'origine, aux couleurs de la pochette"
        case .retro: return "Afficheur vert, spectre et liste de lecture, comme les lecteurs MP3 des années 2000"
        case .hifi: return "Façade alu, vumètres à aiguille et afficheur bleu"
        case .cassette: return "Une cassette des années 80 dont les bobines tournent pendant l'écoute"
        case .vinyl: return "Une platine DJ en métal : le disque tourne et le bras se pose dessus"
        case .neon: return "Sombre, rose et bleu électrique"
        case .pocket: return "Bleu ardoise, écran couleur et molette en cuivre qui tourne"
        }
    }

    var symbol: String {
        switch self {
        case .standard: return "music.note"
        case .retro: return "waveform"
        case .hifi: return "gauge.with.needle"
        case .cassette: return "recordingtape"
        case .vinyl: return "opticaldisc"
        case .neon: return "sparkles"
        case .pocket: return "dial.medium"
        }
    }

    /// Background of the full player (top, bottom). The Player theme uses the artwork's colors instead.
    var background: [Color] {
        switch self {
        case .standard: return [Color(white: 0.14), Color(white: 0.12)]
        case .retro: return [rgb(0x2A2C36), rgb(0x101116)]
        case .hifi: return [rgb(0x1E1E21), rgb(0x070708)]
        case .cassette: return [rgb(0xF6B35E), rgb(0xD9573B)]
        case .vinyl: return [rgb(0x5E3D24), rgb(0x24150B)]
        case .neon: return [rgb(0x1E0838), rgb(0x05010D)]
        case .pocket: return [rgb(0x3A3F4A), rgb(0x121418)]
        }
    }

    /// Picture that stands for the theme in the gallery (nil: drawn).
    var picture: String? {
        switch self {
        case .cassette: return "cassette"
        case .vinyl: return "turntable"
        case .standard, .retro, .hifi, .neon, .pocket: return nil
        }
    }
}

/// Pictures of the themes, read once from the app bundle.
@MainActor
enum SkinPicture {
    private static var cache: [String: UIImage] = [:]

    static func image(_ name: String) -> Image {
        if let cached = cache[name] { return Image(uiImage: cached) }
        guard let url = Bundle.main.url(forResource: name, withExtension: "webp"),
              let picture = UIImage(contentsOfFile: url.path) else {
            return Image(systemName: "photo")
        }
        cache[name] = picture
        return Image(uiImage: picture)
    }
}

/// Places a view by a rectangle given in fractions of its container (0...1).
private extension View {
    func placed(_ r: CGRect, in size: CGSize) -> some View {
        frame(width: r.width * size.width, height: r.height * size.height)
            .position(x: r.midX * size.width, y: r.midY * size.height)
    }
}

/// The artwork as the chosen theme dresses it, `width` wide at most.
struct SkinArtwork: View {
    @EnvironmentObject private var engine: AudioEngine
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let skin: PlayerSkin
    let width: CGFloat
    /// Height of the Pocket player, which is taller than it is wide (the width, if nil).
    var pocketHeight: CGFloat?
    /// Mini player: no title on the cassette label, too small to read, and no record landing on the turntable.
    var compact = false

    private var spinning: Bool { engine.isPlaying && !engine.isLoading && !reduceMotion }

    var body: some View {
        switch skin {
        // Retro 2000 and Hi-fi 80 are whole players of their own (SkinDeck).
        case .standard, .retro, .hifi: NowPlayingArt(size: width, corner: 12)
        case .cassette: cassette
        case .vinyl: turntable
        case .neon: NeonFrame(size: width * 0.86, lit: engine.isPlaying)
        case .pocket: PocketDeck(height: pocketHeight ?? width)
        }
    }

    // MARK: Cassette

    private var cassette: some View {
        let size = CGSize(width: width, height: width / (1200 / 743))
        let hubs = [CGPoint(x: 0.2924, y: 0.4601), CGPoint(x: 0.7067, y: 0.4601)]
        let hub = width * 0.0573
        return ZStack {
            SkinPicture.image("cassette").resizable()
                .shadow(color: .black.opacity(0.45), radius: 14, y: 8)
            TimelineView(.animation(minimumInterval: 1 / 30, paused: !spinning)) { ctx in
                let angle = spinning ? ctx.date.timeIntervalSinceReferenceDate * 200 : 0
                ZStack {
                    ForEach(0..<2, id: \.self) { i in
                        SkinPicture.image(i == 0 ? "cassette-hub-l" : "cassette-hub-r").resizable()
                            .frame(width: hub * 2, height: hub * 2)
                            .rotationEffect(.degrees(angle))
                            .drawingGroup() // Stays in its hole while the mini player shrinks (see turntable).
                            .position(x: hubs[i].x * size.width, y: hubs[i].y * size.height)
                    }
                }
            }
            HStack(spacing: width * 0.03) {
                NowPlayingArt(size: size.height * 0.2, corner: 2)
                if !compact {
                    Text(engine.track?.title ?? engine.current?.title ?? "")
                        .font(.system(size: width * 0.045, weight: .semibold, design: .rounded).italic())
                        .foregroundStyle(rgb(0x1D3F8F))
                        .lineLimit(2)
                }
                Spacer(minLength: 0)
            }
            .placed(CGRect(x: 0.1, y: 0.105, width: 0.8, height: 0.2), in: size)
        }
        .frame(width: size.width, height: size.height)
        .accessibilityHidden(true)
    }

    // MARK: Turntable

    private var turntable: some View {
        let size = CGSize(width: width, height: width / (1200 / 930))
        let r = width * 0.305
        let ah = width * 0.597
        let aw = ah * (260 / 960)
        let armPivot = UnitPoint(x: 0.442, y: 0.197)
        let arm = SkinPicture.image("tonearm").resizable().frame(width: aw, height: ah)
        let landing = engine.recordLanding && !compact
        let armDown = engine.isPlaying && !landing
        return ZStack {
            SkinPicture.image("turntable").resizable()
                .shadow(color: .black.opacity(0.5), radius: 16, y: 10)
            TimelineView(.animation(minimumInterval: 1 / 30, paused: !spinning)) { ctx in
                // Flattened into one picture: during the tab bar's animation, the parts of a rotating
                // view would otherwise slide off the turntable.
                RecordDisc(size: r * 2, angle: .degrees(spinning && !landing ? ctx.date.timeIntervalSinceReferenceDate * 200 : 0)) {
                    NowPlayingArt(size: r * 0.68, corner: r * 0.34)
                }
                .drawingGroup()
            }
            // Coming from the record crate, it arrives from above.
            .scaleEffect(landing ? 1.2 : 1)
            .shadow(color: .black.opacity(0.45), radius: landing ? width * 0.05 : r * 0.04, y: landing ? width * 0.06 : r * 0.02)
            .offset(y: landing ? -width * 1.3 : 0)
            .position(x: 0.389 * size.width, y: 0.499 * size.height)
            ZStack {
                arm.colorMultiply(.black).opacity(0.45).blur(radius: width * 0.006).offset(x: width * 0.012, y: width * 0.016)
                arm
            }
            .rotationEffect(.degrees(armDown ? 27 : -4), anchor: armPivot)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.9), value: armDown)
            .position(x: 0.831 * size.width - (armPivot.x - 0.5) * aw, y: 0.258 * size.height - (armPivot.y - 0.5) * ah)
        }
        .frame(width: size.width, height: size.height)
        .accessibilityHidden(true)
    }
}

/// A backlit VU meter dial with its needle.
struct VUDial: View {
    let level: Double

    var body: some View {
        Canvas { g, s in
            let rect = CGRect(origin: .zero, size: s)
            g.fill(Path(roundedRect: rect, cornerRadius: s.height * 0.06),
                   with: .radialGradient(Gradient(colors: [rgb(0xFFF4D6), rgb(0xF0DDB0), rgb(0xC9AE78)]),
                                         center: CGPoint(x: s.width / 2, y: s.height * 0.7), startRadius: 0, endRadius: s.width * 0.6))
            let pivot = CGPoint(x: s.width / 2, y: s.height * 1.08)
            // The scale never touches the sides of a narrow dial.
            let radius = min(s.height * 0.86, s.width * 0.58)
            let from = -Double.pi / 2 - 0.75, to = -Double.pi / 2 + 0.75
            var arc = Path()
            arc.addArc(center: pivot, radius: radius, startAngle: .radians(from), endAngle: .radians(to), clockwise: false)
            g.stroke(arc, with: .color(rgb(0x2B2420)), lineWidth: s.height * 0.025)
            var red = Path()
            red.addArc(center: pivot, radius: radius, startAngle: .radians(from + (to - from) * 0.72), endAngle: .radians(to), clockwise: false)
            g.stroke(red, with: .color(rgb(0xC8362A)), lineWidth: s.height * 0.06)
            for i in 0...10 {
                let a = from + (to - from) * Double(i) / 10
                let len = i % 5 == 0 ? 0.14 : 0.08
                var tick = Path()
                tick.move(to: CGPoint(x: pivot.x + cos(a) * radius, y: pivot.y + sin(a) * radius))
                tick.addLine(to: CGPoint(x: pivot.x + cos(a) * radius * (1 + len), y: pivot.y + sin(a) * radius * (1 + len)))
                g.stroke(tick, with: .color(rgb(0x2B2420)), lineWidth: s.height * 0.025)
            }
            let a = from + (to - from) * min(1, max(0, level))
            var needle = Path()
            needle.move(to: pivot)
            needle.addLine(to: CGPoint(x: pivot.x + cos(a) * radius * 1.12, y: pivot.y + sin(a) * radius * 1.12))
            g.stroke(needle, with: .color(rgb(0x151210)), style: StrokeStyle(lineWidth: s.height * 0.03, lineCap: .round))
            g.fill(Path(roundedRect: rect, cornerRadius: s.height * 0.06),
                   with: .linearGradient(Gradient(colors: [.white.opacity(0.25), .clear]), startPoint: .zero, endPoint: CGPoint(x: 0, y: s.height)))
        }
    }
}

/// Neon: the artwork framed by two glowing tubes, pink and electric blue, mirrored on a glossy floor.
private struct NeonFrame: View {
    let size: CGFloat
    let lit: Bool

    var body: some View {
        VStack(spacing: size * 0.04) {
            framed
            framed
                .scaleEffect(x: 1, y: -1)
                .frame(height: size * 0.12, alignment: .top)
                .clipped()
                .mask(LinearGradient(colors: [.black.opacity(0.4), .clear], startPoint: .top, endPoint: .bottom))
        }
        .accessibilityHidden(true)
    }

    private var framed: some View {
        let pink = rgb(0xFF3CAC), blue = rgb(0x2DE2FF)
        let outer = RoundedRectangle(cornerRadius: size * 0.08, style: .continuous)
        let inner = RoundedRectangle(cornerRadius: size * 0.05, style: .continuous)
        return NowPlayingArt(size: size * 0.9, corner: size * 0.05)
            .overlay(inner.strokeBorder(rgb(0x9CF0FF), lineWidth: 2))
            .shadow(color: blue.opacity(lit ? 0.9 : 0.35), radius: 8)
            .padding(size * 0.05)
            .background(outer.fill(rgb(0x0B0412)))
            .overlay(outer.strokeBorder(rgb(0xFF9AD5), lineWidth: 3))
            .shadow(color: pink.opacity(lit ? 0.95 : 0.4), radius: 10)
            .shadow(color: pink.opacity(lit ? 0.6 : 0.2), radius: 34)
            .animation(.easeInOut(duration: 0.6), value: lit)
    }
}

// MARK: - Pocket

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
/// the copper dial, and turning the dial moves in the track (iOS lets only the side buttons change the volume).
struct PocketDeck: View {
    @EnvironmentObject private var engine: AudioEngine
    let height: CGFloat

    @State private var turn = PocketDial.Turn()
    @State private var lastSeek = (target: 0.0, date: Date.distantPast)
    @State private var clicks = 0
    @State private var taps = 0

    var body: some View {
        let size = CGSize(width: height * PocketDial.aspect, height: height)
        let radius = size.width * PocketDial.radius
        ZStack {
            PocketDialPicture(height: height, angle: turn.angle)
                .shadow(color: .black.opacity(0.5), radius: 18, y: 12)
            PocketScreen(engine: engine, clock: engine.clock)
                .clipShape(RoundedRectangle(cornerRadius: size.width * 0.02))
                .placed(PocketDial.screen, in: size)
                // The title and the progress bar are just below, outside the picture.
                .accessibilityHidden(true)
            key(0, episode ? "gobackward.15" : "backward.fill", episode ? "Reculer de 15 secondes" : "Précédent", in: size) {
                episode ? engine.skip(-15) : engine.previous()
            }
            key(1, "playpause.fill", engine.isPlaying ? "Pause" : "Écouter", in: size) { engine.togglePlay() }
            key(2, episode ? "goforward.30" : "forward.fill", episode ? "Avancer de 30 secondes" : "Suivant", in: size) {
                episode ? engine.skip(30) : engine.next()
            }
            dial(radius: radius)
                .position(x: PocketDial.center.x * size.width, y: PocketDial.center.y * height)
        }
        .frame(width: size.width, height: height)
        .sensoryFeedback(.selection, trigger: clicks)
        .sensoryFeedback(.impact(weight: .light), trigger: taps)
    }

    private var episode: Bool { engine.current?.kind == .episode }

    private func key(_ i: Int, _ symbol: String, _ label: LocalizedStringKey, in size: CGSize, action: @escaping () -> Void) -> some View {
        let w = size.width * PocketDial.key.width, h = size.height * PocketDial.key.height
        return Button {
            action()
            taps += 1
        } label: {
            Image(systemName: symbol).font(.system(size: h * 0.42, weight: .semibold))
                .foregroundStyle(i == 1 ? Color(red: 0.16, green: 0.08, blue: 0.04) : Color(red: 0.91, green: 0.93, blue: 0.95))
                .frame(width: w, height: h)
        }
        .buttonStyle(PocketKeyStyle(corner: h * 0.24, margin: size.height * 0.015))
        .accessibilityLabel(Text(label))
        .position(x: PocketDial.keys[i].x * size.width, y: PocketDial.keys[i].y * size.height)
    }

    private func dial(radius: CGFloat) -> some View {
        Color.clear
            .frame(width: radius * 2, height: radius * 2)
            .contentShape(Circle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { v in
                        guard !engine.isLive else { return }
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
            .accessibilityLabel(Text("Molette"))
            .accessibilityHint(Text("Tourner pour avancer ou reculer dans le morceau"))
            .accessibilityAdjustableAction { direction in
                guard !engine.isLive else { return }
                switch direction {
                case .increment: move(by: 1)
                case .decrement: move(by: -1)
                @unknown default: break
                }
            }
    }

    /// One notch moves 5 seconds in the track (nothing on a live radio).
    private func move(by notches: Int) {
        // On a quick turn, the player still reports the time from before the last seek: start from its target.
        let from = Date.now.timeIntervalSince(lastSeek.date) < 0.5 ? lastSeek.target : engine.position
        let end = engine.duration > 0 ? engine.duration - 1 : .infinity
        lastSeek = (min(max(0, from + Double(notches) * 5), end), .now)
        engine.seek(to: lastSeek.target)
        clicks += 1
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
private struct PocketScreen: View {
    @ObservedObject var engine: AudioEngine
    @ObservedObject var clock: PlaybackClock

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
                    NowPlayingArt(size: f * 31, corner: f)
                    VStack(alignment: .leading, spacing: f * 1.5) {
                        Text(engine.track?.title ?? engine.current?.title ?? "")
                            .font(.system(size: f * 5.8, weight: .bold)).foregroundStyle(ink).lineLimit(2)
                        Text(engine.track?.artist ?? engine.current?.subtitle ?? "")
                            .font(.system(size: f * 4.6)).lineLimit(2)
                    }
                    Spacer(minLength: 0)
                }
                Spacer(minLength: 0)
                Group {
                    if engine.isLive || engine.duration <= 0 {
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

/// A thin copper bar, for the progress.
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

// MARK: - Mini player

/// The theme's object, small, in the mini player at the bottom of the screen.
struct MiniSkinEmblem: View {
    @EnvironmentObject private var engine: AudioEngine
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let skin: PlayerSkin
    /// Smaller in the iOS 26 accessory above the tab bar, which is lower than the old bar.
    var scale: CGFloat = 1

    var body: some View {
        Group {
            switch skin {
            case .standard:
                NowPlayingArt(size: 44 * scale, corner: 8 * scale)
            case .cassette:
                SkinArtwork(skin: skin, width: 62 * scale, compact: true)
            case .vinyl:
                // Always laid out at the same size, then scaled as a whole: resized with the tab bar's
                // animation, the record would reach its final place before the picture.
                SkinArtwork(skin: skin, width: 62, compact: true)
                    .scaleEffect(scale)
                    .frame(width: 62 * scale, height: 62 * scale / (1200 / 930))
            case .retro, .hifi:
                if let palette = skin.deck {
                    DeckEmblem(skin: skin, palette: palette, active: engine.isPlaying && !engine.isLoading, moving: !reduceMotion)
                        .frame(width: 54 * scale, height: 40 * scale)
                }
            case .pocket:
                // Laid out at a fixed size, then scaled, like the turntable above.
                PocketThumbnail(height: 48)
                    .scaleEffect(scale)
                    .frame(width: 48 * PocketDial.aspect * scale, height: 48 * scale)
            case .neon:
                NowPlayingArt(size: 40 * scale, corner: 6 * scale)
                    .overlay(RoundedRectangle(cornerRadius: 6 * scale).strokeBorder(rgb(0xFF9AD5), lineWidth: 2))
                    .shadow(color: rgb(0xFF3CAC).opacity(engine.isPlaying ? 0.9 : 0.4), radius: 6 * scale)
            }
        }
        .frame(minWidth: 44 * scale, minHeight: 44 * scale)
        .accessibilityHidden(true)
    }
}

/// Small Pocket picture for the mini player, with the artwork on its screen.
private struct PocketThumbnail: View {
    let height: CGFloat

    var body: some View {
        let size = CGSize(width: height * PocketDial.aspect, height: height)
        ZStack {
            PocketDialPicture(height: height)
                .drawingGroup() // The dial stays in its place while the mini player shrinks (see turntable).
            NowPlayingArt(size: size.width * PocketDial.screen.width, corner: 0)
                .frame(width: size.width * PocketDial.screen.width, height: size.height * PocketDial.screen.height)
                .clipped()
                .placed(PocketDial.screen, in: size)
        }
        .frame(width: size.width, height: height)
    }
}

// MARK: - Choice in Settings

/// Grid of the themes, with a picture of each.
struct SkinGallery: View {
    @AppStorage("skin") private var skin = PlayerSkin.standard

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 12)], spacing: 14) {
            ForEach(PlayerSkin.allCases) { s in
                Button {
                    skin = s
                    AudioEngine.shared.leaveTurntable()
                } label: { card(s) }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(skin == s ? .isSelected : [])
            }
        }
        .padding(.vertical, 6)
    }

    private func card(_ s: PlayerSkin) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack {
                LinearGradient(colors: s.background, startPoint: .top, endPoint: .bottom)
                if let picture = s.picture {
                    SkinPicture.image(picture).resizable().scaledToFit().padding(8)
                } else if s == .pocket {
                    PocketDialPicture(height: 72)
                } else if let palette = s.deck {
                    SkinPicture.image(palette.texture).resizable()
                    DeckEmblem(skin: s, palette: palette, active: true, moving: false).frame(width: 92, height: 56)
                } else {
                    Image(systemName: s.symbol).font(.system(size: 30, weight: .semibold))
                        .foregroundStyle(s == .neon ? rgb(0xFF3CAC) : .white)
                }
            }
            .frame(height: 84)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(skin == s ? Color.accentColor : Color.primary.opacity(0.12), lineWidth: skin == s ? 2.5 : 1))
            Text(s.name).font(.subheadline.weight(.semibold))
            Text(s.tagline).font(.caption).foregroundStyle(.secondary).lineLimit(3, reservesSpace: true)
        }
        .contentShape(Rectangle())
    }
}

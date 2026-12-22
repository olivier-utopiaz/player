import SwiftUI
import UIKit

// Player themes on iPhone and iPad, as on Mac and Android/Windows/Linux: each theme dresses the
// artwork of the full player. The pictures (Resources/Skins, shared with the other versions) give
// the materials; the moving parts are drawn over them: cassette hubs, record, tonearm, VU meters,
// and the Pocket theme's screen and scroll wheel.

private func rgb(_ v: UInt32) -> Color {
    Color(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
}

/// The themes offered in Settings and in the player's ••• menu. Stored under the "skin" key.
enum PlayerSkin: String, CaseIterable, Identifiable {
    case standard, retro, hifi, cassette, vinyl, neon, pocket

    #if APP_STORE
    /// App Store builds leave out Pocket: its scroll wheel and "MENU" recall an Apple product
    /// too closely for App Review (guideline 5.2.5). It stays on GitHub builds and other platforms.
    static var allCases: [PlayerSkin] { [.standard, .retro, .hifi, .cassette, .vinyl, .neon] }
    #endif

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
        case .retro: return "Afficheur vert, comme les lecteurs MP3 des années 2000"
        case .hifi: return "Façade alu et afficheur bleu"
        case .cassette: return "Une cassette des années 80 dont les bobines tournent pendant l'écoute"
        case .vinyl: return "Une platine DJ en métal : le disque tourne et le bras se pose dessus"
        case .neon: return "Sombre, rose et bleu électrique"
        case .pocket: return "Un baladeur en métal argenté : écran couleur et molette qui fonctionne vraiment"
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
        case .pocket: return "ipod"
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
        case .retro: return "retro"
        case .hifi: return "hifi"
        case .cassette: return "cassette"
        case .vinyl: return "turntable"
        case .pocket: return "pocket"
        case .standard, .neon: return nil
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
    /// Mini player: no title on the cassette label, too small to read.
    var compact = false

    private var spinning: Bool { engine.isPlaying && !engine.isLoading && !reduceMotion }

    var body: some View {
        switch skin {
        case .standard: NowPlayingArt(size: width, corner: 12)
        case .cassette: cassette
        case .vinyl: turntable
        case .retro: faceplate("retro", aspect: 900 / 898, screen: CGRect(x: 0.262, y: 0.142, width: 0.474, height: 0.474), meters: false)
        case .hifi: faceplate("hifi", aspect: 900 / 902, screen: CGRect(x: 0.275, y: 0.135, width: 0.45, height: 0.45), meters: true)
        case .neon: NeonFrame(size: width * 0.86, lit: engine.isPlaying)
        case .pocket: PocketDeck(height: width)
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
        return ZStack {
            SkinPicture.image("turntable").resizable()
                .shadow(color: .black.opacity(0.5), radius: 16, y: 10)
            ZStack {
                VinylDisc(size: r * 2)
                TimelineView(.animation(minimumInterval: 1 / 30, paused: !spinning)) { ctx in
                    VinylLabel(size: r * 2)
                        .rotationEffect(.degrees(spinning ? ctx.date.timeIntervalSinceReferenceDate * 200 : 0))
                        // Flattened into one picture: during the tab bar's animation, the parts of a
                        // rotating view would otherwise slide off the turntable.
                        .drawingGroup()
                }
            }
            .position(x: 0.389 * size.width, y: 0.499 * size.height)
            ZStack {
                arm.colorMultiply(.black).opacity(0.45).blur(radius: width * 0.006).offset(x: width * 0.012, y: width * 0.016)
                arm
            }
            .rotationEffect(.degrees(engine.isPlaying ? 27 : -4), anchor: armPivot)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.9), value: engine.isPlaying)
            .position(x: 0.831 * size.width - (armPivot.x - 0.5) * aw, y: 0.258 * size.height - (armPivot.y - 0.5) * ah)
        }
        .frame(width: size.width, height: size.height)
        .accessibilityHidden(true)
    }

    // MARK: Retro 2000 and Hi-fi 80

    private func faceplate(_ name: String, aspect: CGFloat, screen: CGRect, meters: Bool) -> some View {
        let size = CGSize(width: width, height: width / aspect)
        return ZStack {
            SkinPicture.image(name).resizable()
                .shadow(color: .black.opacity(0.5), radius: 16, y: 10)
            ZStack {
                NowPlayingArt(size: screen.width * size.width, corner: 0)
                // Glass glare across the screen.
                LinearGradient(stops: [.init(color: .white.opacity(0.2), location: 0), .init(color: .white.opacity(0.03), location: 0.35),
                                       .init(color: .clear, location: 0.36)], startPoint: .topLeading, endPoint: .bottomTrailing)
                Rectangle().strokeBorder(.black.opacity(0.5), lineWidth: width * 0.004)
            }
            .placed(screen, in: size)
            if meters {
                TimelineView(.animation(minimumInterval: 1 / 30, paused: !spinning)) { ctx in
                    let t = ctx.date.timeIntervalSinceReferenceDate
                    // The ZStack keeps both dials in place (a bare ForEach is laid out as a stack).
                    ZStack {
                        ForEach(0..<2, id: \.self) { i in
                            VUDial(level: spinning ? Self.level(t, channel: i) : 0)
                                .placed(CGRect(x: i == 0 ? 0.266 : 0.523, y: 0.668, width: 0.211, height: 0.108), in: size)
                        }
                    }
                }
            }
        }
        .frame(width: size.width, height: size.height)
        .accessibilityHidden(true)
    }

    /// A lively level between 0 and 1, different for each channel (iOS gives no real level to read).
    static func level(_ t: Double, channel: Int) -> Double {
        let c = Double(channel)
        return min(1, max(0, 0.55 + 0.18 * sin(t * 6.1 + c * 1.7) + 0.12 * sin(t * 13.7 + c) + 0.08 * sin(t * 2.3 + c * 2.3)))
    }
}

/// A black record with fine grooves. It looks the same at any angle, so it is drawn once and never
/// turns: only what lies on it does (see VinylLabel).
private struct VinylDisc: View {
    let size: CGFloat

    var body: some View {
        ZStack {
            Circle().fill(rgb(0x0C0C0D)).shadow(color: .black.opacity(0.45), radius: size * 0.02, y: size * 0.01)
            Canvas { g, s in
                let c = CGPoint(x: s.width / 2, y: s.height / 2)
                var r = s.width * 0.18
                var i = 0
                while r < s.width * 0.478 {
                    let gap = [0.25, 0.31, 0.37, 0.43].contains { abs(r / s.width - $0) < 0.004 }
                    let a = gap ? 0 : 0.025 + Double((i * 7919) % 13) / 13 * 0.035
                    g.stroke(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)), with: .color(.white.opacity(a)), lineWidth: 0.6)
                    r += max(1.2, s.width * 0.004)
                    i += 1
                }
            }
        }
        .frame(width: size, height: size)
    }
}

/// The turning part of the record: light on the grooves, the artwork as the label, the spindle.
private struct VinylLabel: View {
    let size: CGFloat

    var body: some View {
        ZStack {
            Circle().fill(AngularGradient(colors: [.clear, .white.opacity(0.14), .clear, .clear, .white.opacity(0.1), .clear], center: .center))
            NowPlayingArt(size: size * 0.34, corner: size * 0.17)
                .clipShape(Circle())
            Circle().fill(RadialGradient(colors: [Color(white: 0.95), Color(white: 0.5)], center: .center, startRadius: 0, endRadius: size * 0.012))
                .frame(width: size * 0.024, height: size * 0.024)
        }
        .frame(width: size, height: size)
    }
}

/// A backlit VU meter dial with its needle.
private struct VUDial: View {
    let level: Double

    var body: some View {
        Canvas { g, s in
            let rect = CGRect(origin: .zero, size: s)
            g.fill(Path(roundedRect: rect, cornerRadius: s.height * 0.06),
                   with: .radialGradient(Gradient(colors: [rgb(0xFFF4D6), rgb(0xF0DDB0), rgb(0xC9AE78)]),
                                         center: CGPoint(x: s.width / 2, y: s.height * 0.7), startRadius: 0, endRadius: s.width * 0.6))
            let pivot = CGPoint(x: s.width / 2, y: s.height * 1.08)
            let radius = s.height * 0.86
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

/// Geometry of pocket.webp and the logic of its wheel.
enum PocketWheel {
    static let aspect: CGFloat = 800 / 1362
    static let screen = CGRect(x: 0.082, y: 0.050, width: 0.836, height: 0.381)
    static let center = CGPoint(x: 0.5, y: 0.712)
    static let radius: CGFloat = 0.307  // of the width
    static let button: CGFloat = 0.112  // of the width

    enum Zone { case none, center, top, right, bottom, left }

    /// The part of the wheel under a point, given relative to the wheel center in wheel radii.
    static func zone(at p: CGPoint) -> Zone {
        let d = (p.x * p.x + p.y * p.y).squareRoot()
        if d <= button / radius { return .center }
        if d > 1 { return .none }
        let a = atan2(p.y, p.x)  // 0 = right, pi/2 = bottom
        if abs(a) <= .pi / 4 { return .right }
        if abs(a) >= .pi * 3 / 4 { return .left }
        return a > 0 ? .bottom : .top
    }
}

/// The Pocket theme: a silver pocket player. Its screen shows what is playing; its wheel works:
/// turn it to move in the track (iOS lets only the side buttons change the volume), press MENU to
/// close the player, the sides for previous and next, the bottom or the center for play/pause.
struct PocketDeck: View {
    @EnvironmentObject private var engine: AudioEngine
    @Environment(\.dismiss) private var dismiss
    let height: CGFloat

    @State private var pressed = PocketWheel.Zone.none
    @State private var lastAngle: Double?
    @State private var turned = 0.0
    @State private var clicks = 0
    @State private var taps = 0

    var body: some View {
        let w = height * PocketWheel.aspect
        let size = CGSize(width: w, height: height)
        let wheel = w * PocketWheel.radius
        ZStack {
            SkinPicture.image("pocket").resizable()
                .shadow(color: .black.opacity(0.5), radius: 18, y: 12)
                .accessibilityHidden(true)
            PocketScreen(engine: engine, clock: engine.clock)
                .clipShape(RoundedRectangle(cornerRadius: w * 0.012))
                .placed(PocketWheel.screen, in: size)
            wheelControls(radius: wheel)
                .frame(width: wheel * 2, height: wheel * 2)
                .position(x: PocketWheel.center.x * w, y: PocketWheel.center.y * height)
        }
        .frame(width: size.width, height: size.height)
        .sensoryFeedback(.selection, trigger: clicks)
        .sensoryFeedback(.impact(weight: .light), trigger: taps)
    }

    private var episode: Bool { engine.current?.kind == .episode }

    private func wheelControls(radius: CGFloat) -> some View {
        let ink = Color(white: 0.5)
        return ZStack {
            WheelPressShape(zone: pressed).fill(.black.opacity(0.1))
            Text("MENU").font(.system(size: radius * 0.13, weight: .bold)).tracking(1)
                .foregroundStyle(ink).offset(y: -radius * 0.78)
            Image(systemName: episode ? "gobackward.15" : "backward.fill").font(.system(size: radius * 0.14))
                .foregroundStyle(ink).offset(x: -radius * 0.78)
            Image(systemName: episode ? "goforward.30" : "forward.fill").font(.system(size: radius * 0.14))
                .foregroundStyle(ink).offset(x: radius * 0.78)
            Image(systemName: "playpause.fill").font(.system(size: radius * 0.13))
                .foregroundStyle(ink).offset(y: radius * 0.78)
        }
        .contentShape(Circle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { v in
                    let p = relative(v.location, radius: radius)
                    if v.translation == .zero {
                        pressed = PocketWheel.zone(at: p)
                        lastAngle = nil
                        turned = 0
                    } else if hypot(v.translation.width, v.translation.height) > 8 {
                        pressed = .none
                        turn(to: p)
                    }
                }
                .onEnded { v in
                    if hypot(v.translation.width, v.translation.height) <= 8 {
                        press(PocketWheel.zone(at: relative(v.location, radius: radius)))
                    }
                    pressed = .none
                    lastAngle = nil
                }
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Molette"))
        .accessibilityHint(Text("Tourner pour avancer ou reculer dans le morceau"))
        .accessibilityAction(named: Text(engine.isPlaying ? "Pause" : "Écouter")) { press(.center) }
        .accessibilityAction(named: Text(episode ? "Reculer de 15 secondes" : "Précédent")) { press(.left) }
        .accessibilityAction(named: Text(episode ? "Avancer de 30 secondes" : "Suivant")) { press(.right) }
        .accessibilityAction(named: Text("Fermer le lecteur")) { press(.top) }
    }

    private func relative(_ location: CGPoint, radius: CGFloat) -> CGPoint {
        CGPoint(x: (location.x - radius) / radius, y: (location.y - radius) / radius)
    }

    private func press(_ zone: PocketWheel.Zone) {
        switch zone {
        case .center, .bottom: engine.togglePlay()
        case .top: dismiss()
        case .left: episode ? engine.skip(-15) : engine.previous()
        case .right: episode ? engine.skip(30) : engine.next()
        case .none: return
        }
        taps += 1
    }

    /// One notch every 15 degrees moves 5 seconds in the track (nothing on a live radio).
    private func turn(to p: CGPoint) {
        let a = atan2(Double(p.y), Double(p.x))
        defer { lastAngle = a }
        guard let last = lastAngle, !engine.isLive else { return }
        var d = a - last
        if d > .pi { d -= 2 * .pi }
        if d < -.pi { d += 2 * .pi }
        turned += d
        let notch = Double.pi / 12
        while abs(turned) >= notch {
            let step = turned > 0 ? notch : -notch
            turned -= step
            engine.skip(step > 0 ? 5 : -5)
            clicks += 1
        }
    }
}

/// Darkens the part of the wheel being pressed.
private struct WheelPressShape: Shape {
    let zone: PocketWheel.Zone

    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let r = rect.width / 2
        let inner = r * PocketWheel.button / PocketWheel.radius
        var p = Path()
        switch zone {
        case .none: return p
        case .center: p.addEllipse(in: CGRect(x: c.x - inner, y: c.y - inner, width: inner * 2, height: inner * 2)); return p
        default: break
        }
        let start: Double = switch zone {
        case .right: -45
        case .bottom: 45
        case .left: 135
        default: -135
        }
        p.addArc(center: c, radius: r * 0.99, startAngle: .degrees(start), endAngle: .degrees(start + 90), clockwise: false)
        p.addArc(center: c, radius: inner * 1.08, startAngle: .degrees(start + 90), endAngle: .degrees(start), clockwise: true)
        p.closeSubpath()
        return p
    }
}

/// The color screen of the Pocket theme.
private struct PocketScreen: View {
    @ObservedObject var engine: AudioEngine
    @ObservedObject var clock: PlaybackClock

    private let ink = Color(white: 0.07)
    private let blue = Color(red: 0.18, green: 0.44, blue: 0.84)

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height, f = w / 100
            VStack(spacing: 0) {
                HStack {
                    Image(systemName: engine.isPlaying ? "play.fill" : "pause.fill").foregroundStyle(blue)
                    Spacer()
                    Text("Lecture en cours").font(.system(size: h * 0.06, weight: .bold)).foregroundStyle(ink)
                    Spacer()
                    Image(systemName: "battery.100").foregroundStyle(.green)
                }
                .font(.system(size: h * 0.055))
                .padding(.horizontal, f * 2.5)
                .frame(height: h * 0.11)
                .background(LinearGradient(colors: [Color(white: 0.97), Color(white: 0.8)], startPoint: .top, endPoint: .bottom))
                .overlay(alignment: .bottom) { Rectangle().fill(Color(white: 0.58)).frame(height: 0.6) }
                .accessibilityHidden(true)
                HStack(alignment: .top, spacing: f * 4) {
                    NowPlayingArt(size: w * 0.42, corner: 0)
                    VStack(alignment: .leading, spacing: f * 1.5) {
                        Text(engine.track?.title ?? engine.current?.title ?? "")
                            .font(.system(size: f * 5.2, weight: .bold)).foregroundStyle(ink).lineLimit(2)
                        Text(engine.track?.artist ?? engine.current?.subtitle ?? "")
                            .font(.system(size: f * 4.4)).foregroundStyle(Color(white: 0.3)).lineLimit(2)
                    }
                    .padding(.top, f * 3)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, f * 4).padding(.top, f * 3.5)
                Spacer(minLength: 0)
                Group {
                    if engine.isLive || engine.duration <= 0 {
                        HStack(spacing: f * 2) {
                            GlossBar(value: 1).frame(height: f * 3)
                            Text("EN DIRECT")
                        }
                    } else {
                        VStack(spacing: f) {
                            GlossBar(value: clock.position / engine.duration).frame(height: f * 3)
                            HStack {
                                Text(formatTime(clock.position))
                                Spacer()
                                Text("-" + formatTime(max(0, engine.duration - clock.position)))
                            }
                        }
                    }
                }
                .font(.system(size: f * 3.6, weight: .semibold).monospacedDigit())
                .foregroundStyle(Color(white: 0.2))
                .padding(.horizontal, f * 4).padding(.bottom, f * 3.5)
                .accessibilityHidden(true)
            }
            .background(.white)
        }
    }
}

/// A glossy blue bar, as on the screens of pocket players of the 2000s.
private struct GlossBar: View {
    let value: Double

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Rectangle().fill(Color(white: 0.92))
                Rectangle()
                    .fill(LinearGradient(colors: [Color(red: 0.61, green: 0.78, blue: 1), Color(red: 0.24, green: 0.51, blue: 0.9),
                                                  Color(red: 0.12, green: 0.37, blue: 0.76)], startPoint: .top, endPoint: .bottom))
                    .frame(width: geo.size.width * CGFloat(min(1, max(0, value.isFinite ? value : 0))))
            }
            .overlay(Rectangle().strokeBorder(Color(white: 0.5), lineWidth: 0.6))
        }
    }
}

// MARK: - Mini player

/// The theme's object, small, in the mini player at the bottom of the screen.
struct MiniSkinEmblem: View {
    @EnvironmentObject private var engine: AudioEngine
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
                SkinArtwork(skin: skin, width: 44 * scale, compact: true)
            case .pocket:
                PocketThumbnail(height: 48 * scale)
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

/// Small Pocket picture, with the artwork on its screen.
private struct PocketThumbnail: View {
    let height: CGFloat

    var body: some View {
        let w = height * PocketWheel.aspect
        ZStack {
            SkinPicture.image("pocket").resizable()
            NowPlayingArt(size: PocketWheel.screen.width * w, corner: 0)
                .frame(width: PocketWheel.screen.width * w, height: PocketWheel.screen.height * height)
                .clipped()
                .placed(PocketWheel.screen, in: CGSize(width: w, height: height))
        }
        .frame(width: w, height: height)
    }
}

// MARK: - Choice in Settings

/// Grid of the themes, with a picture of each.
struct SkinGallery: View {
    @AppStorage("skin") private var skin = PlayerSkin.standard

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 12)], spacing: 14) {
            ForEach(PlayerSkin.allCases) { s in
                Button { skin = s } label: { card(s) }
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

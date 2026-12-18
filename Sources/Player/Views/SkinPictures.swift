import SwiftUI
import AppKit

// Photo-realistic parts of the player themes. The pictures (Resources/Skins, shared with the
// iPhone and Flutter versions) give the materials; the moving parts are drawn over them:
// cassette hubs, record, tonearm, the Pocket screen and its scroll wheel.

/// Pictures of the themes, read once from the app bundle.
@MainActor
enum SkinPicture {
    private static var cache: [String: NSImage] = [:]

    static func image(_ name: String) -> Image {
        if let cached = cache[name] { return Image(nsImage: cached) }
        guard let url = Bundle.main.url(forResource: name, withExtension: "webp"),
              let picture = NSImage(contentsOf: url) else {
            return Image(systemName: "photo")
        }
        cache[name] = picture
        return Image(nsImage: picture)
    }
}

/// Places a view by a rectangle given in fractions of its container (0...1).
private extension View {
    func placed(_ r: CGRect, in size: CGSize) -> some View {
        frame(width: r.width * size.width, height: r.height * size.height)
            .position(x: r.midX * size.width, y: r.midY * size.height)
    }
}

private let labelInk = Color(red: 0x1D / 255, green: 0x3F / 255, blue: 0x8F / 255)

// MARK: - Cassette

/// A 1980s cassette: the shell is a picture, the hubs turn over it, the title is written on the label.
struct PhotoCassette: View {
    @ObservedObject var engine: AudioEngine
    let width: CGFloat
    /// Mini player: no title on the label, too small to read.
    var compact = false

    // Geometry of cassette.webp, as fractions of its width and height.
    static let aspect: CGFloat = 1200 / 743
    private static let hubs = [CGPoint(x: 0.2924, y: 0.4601), CGPoint(x: 0.7067, y: 0.4601)]
    private static let hubRadius: CGFloat = 0.0573

    var body: some View {
        let size = CGSize(width: width, height: width / Self.aspect)
        let spinning = engine.isPlaying && !engine.isLoading
        let hub = width * Self.hubRadius
        ZStack {
            SkinPicture.image("cassette").resizable()
                .shadow(color: .black.opacity(0.45), radius: 14, y: 8)
            TimelineView(.animation(minimumInterval: 1 / 30, paused: !spinning)) { ctx in
                let angle = ctx.date.timeIntervalSinceReferenceDate * 200
                ZStack {
                    ForEach(0..<2, id: \.self) { i in
                        SkinPicture.image(i == 0 ? "cassette-hub-l" : "cassette-hub-r").resizable()
                            .frame(width: hub * 2, height: hub * 2)
                            .rotationEffect(.degrees(angle))
                            .position(x: Self.hubs[i].x * size.width, y: Self.hubs[i].y * size.height)
                    }
                }
            }
            HStack(spacing: width * 0.03) {
                NowArtwork()
                    .aspectRatio(1, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 2))
                    .shadow(color: .black.opacity(0.25), radius: 1, y: 1)
                if !compact {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(NowLines.primary(engine))
                            .font(.system(size: width * 0.042, weight: .semibold, design: .rounded).italic())
                        Text(NowLines.secondary(engine))
                            .font(.system(size: width * 0.03, design: .rounded).italic())
                            .opacity(0.8)
                    }
                    .lineLimit(1)
                    .foregroundStyle(labelInk)
                }
                Spacer(minLength: 0)
            }
            .placed(CGRect(x: 0.1, y: 0.105, width: 0.8, height: 0.2), in: size)
        }
        .frame(width: size.width, height: size.height)
    }
}

// MARK: - Turntable

/// A metal DJ turntable: deck and tonearm are pictures, the record turns and the arm swings onto it.
struct PhotoTurntable: View {
    @ObservedObject var engine: AudioEngine
    let width: CGFloat

    // Geometry of turntable.webp and tonearm.webp, as fractions.
    static let aspect: CGFloat = 1200 / 930
    private static let platter = CGPoint(x: 0.389, y: 0.499)
    private static let recordRadius: CGFloat = 0.305  // of the deck width
    private static let pivot = CGPoint(x: 0.831, y: 0.258)
    private static let armAspect: CGFloat = 260 / 960
    private static let armPivot = UnitPoint(x: 0.442, y: 0.197)
    private static let armHeight: CGFloat = 0.597  // of the deck width

    var body: some View {
        let size = CGSize(width: width, height: width / Self.aspect)
        let spinning = engine.isPlaying && !engine.isLoading
        let r = width * Self.recordRadius
        let ah = width * Self.armHeight
        let aw = ah * Self.armAspect
        let arm = SkinPicture.image("tonearm").resizable().frame(width: aw, height: ah)
        ZStack {
            SkinPicture.image("turntable").resizable()
                .shadow(color: .black.opacity(0.5), radius: 16, y: 10)
            TimelineView(.animation(minimumInterval: 1 / 30, paused: !spinning)) { ctx in
                Record(size: r * 2)
                    .rotationEffect(.degrees(ctx.date.timeIntervalSinceReferenceDate * 200))
            }
            .position(x: Self.platter.x * size.width, y: Self.platter.y * size.height)
            ZStack {
                arm.colorMultiply(.black).opacity(0.45).blur(radius: width * 0.006).offset(x: width * 0.012, y: width * 0.016)
                arm
            }
            .rotationEffect(.degrees(spinning ? 27 : -4), anchor: Self.armPivot)
            .animation(.easeInOut(duration: 0.9), value: spinning)
            .position(x: Self.pivot.x * size.width - (Self.armPivot.x - 0.5) * aw,
                      y: Self.pivot.y * size.height - (Self.armPivot.y - 0.5) * ah)
        }
        .frame(width: size.width, height: size.height)
    }
}

// MARK: - Pocket

/// Geometry of pocket.webp and the logic of its wheel (shared with the tests).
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

    /// Volume change for a turn of [radians] (clockwise is positive): a full turn = 100 %.
    static func volumeDelta(_ radians: Double) -> Double { radians / (2 * .pi) }
}

/// The Pocket theme: a silver pocket player whose screen shows what is playing and whose wheel works.
struct PocketDeck: View {
    @EnvironmentObject private var engine: AudioEngine
    @Environment(\.dismissWindow) private var dismissWindow
    let height: CGFloat
    var interactive = true

    @State private var pressed = PocketWheel.Zone.none
    @State private var lastAngle: Double?
    @State private var turned = 0.0
    @State private var showVolume = false
    @State private var hideVolume: Task<Void, Never>?

    var body: some View {
        let w = height * PocketWheel.aspect
        let size = CGSize(width: w, height: height)
        let wheel = w * PocketWheel.radius
        ZStack {
            SkinPicture.image("pocket").resizable()
                .shadow(color: .black.opacity(0.5), radius: 18, y: 12)
            PocketScreen(engine: engine, clock: engine.clock, showVolume: showVolume)
                .clipShape(RoundedRectangle(cornerRadius: w * 0.012))
                .placed(PocketWheel.screen, in: size)
            if interactive {
                wheelControls(radius: wheel)
                    .frame(width: wheel * 2, height: wheel * 2)
                    .position(x: PocketWheel.center.x * w, y: PocketWheel.center.y * height)
            }
        }
        .frame(width: size.width, height: size.height)
    }

    private var episode: Bool { engine.current?.kind == .episode }

    private func wheelControls(radius: CGFloat) -> some View {
        let ink = Color(white: 0.5)
        return ZStack {
            WheelPressShape(zone: pressed).fill(.black.opacity(0.1))
            Text("MENU").font(.system(size: radius * 0.13, weight: .bold)).tracking(1)
                .foregroundStyle(ink).offset(y: -radius * 0.78)
                .help("Fermer le grand lecteur")
            Image(systemName: episode ? "gobackward.15" : "backward.fill").font(.system(size: radius * 0.14))
                .foregroundStyle(ink).offset(x: -radius * 0.78)
                .help(episode ? "Reculer de 15 secondes" : "Précédent")
            Image(systemName: episode ? "goforward.30" : "forward.fill").font(.system(size: radius * 0.14))
                .foregroundStyle(ink).offset(x: radius * 0.78)
                .help(episode ? "Avancer de 30 secondes" : "Suivant")
            Image(systemName: "playpause.fill").font(.system(size: radius * 0.13))
                .foregroundStyle(ink).offset(y: radius * 0.78)
                .help(engine.isPlaying ? "Pause" : "Lecture")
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
                    } else if hypot(v.translation.width, v.translation.height) > 6 {
                        pressed = .none
                        turn(to: p)
                    }
                }
                .onEnded { v in
                    if hypot(v.translation.width, v.translation.height) <= 6 {
                        press(PocketWheel.zone(at: relative(v.location, radius: radius)))
                    }
                    pressed = .none
                    lastAngle = nil
                }
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Molette : tourner pour le volume"))
        .accessibilityValue(Text("\(Int((engine.volume * 100).rounded())) %"))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: engine.volume = min(1, engine.volume + 0.05)
            case .decrement: engine.volume = max(0, engine.volume - 0.05)
            @unknown default: break
            }
        }
        .accessibilityAction(named: Text(engine.isPlaying ? "Pause" : "Lecture")) { engine.togglePlay() }
        .accessibilityAction(named: Text("Précédent")) { press(.left) }
        .accessibilityAction(named: Text("Suivant")) { press(.right) }
        .accessibilityAction(named: Text("Fermer le grand lecteur")) { press(.top) }
    }

    private func relative(_ location: CGPoint, radius: CGFloat) -> CGPoint {
        CGPoint(x: (location.x - radius) / radius, y: (location.y - radius) / radius)
    }

    private func press(_ zone: PocketWheel.Zone) {
        switch zone {
        case .center, .bottom: engine.togglePlay()
        case .top: dismissWindow(id: "player")
        case .left: episode ? engine.skip(-15) : engine.previous()
        case .right: episode ? engine.skip(30) : engine.next()
        case .none: return
        }
        NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
    }

    private func turn(to p: CGPoint) {
        let a = atan2(Double(p.y), Double(p.x))
        defer { lastAngle = a }
        guard let last = lastAngle else { return }
        var d = a - last
        if d > .pi { d -= 2 * .pi }
        if d < -.pi { d += 2 * .pi }
        turned += d
        // One notch every 15 degrees.
        let notch = Double.pi / 12
        while abs(turned) >= notch {
            let step = turned > 0 ? notch : -notch
            turned -= step
            engine.volume = Float(min(1, max(0, Double(engine.volume) + PocketWheel.volumeDelta(step))))
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
        showVolume = true
        hideVolume?.cancel()
        hideVolume = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            if !Task.isCancelled { showVolume = false }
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
    let showVolume: Bool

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
                HStack(alignment: .top, spacing: f * 4) {
                    VStack(spacing: 0) {
                        NowArtwork().frame(width: w * 0.42, height: w * 0.42)
                        // Reflection on the glossy floor of the screen.
                        NowArtwork().frame(width: w * 0.42, height: w * 0.42)
                            .scaleEffect(x: 1, y: -1)
                            .frame(height: w * 0.08, alignment: .top)
                            .clipped()
                            .mask(LinearGradient(colors: [.black.opacity(0.35), .clear], startPoint: .top, endPoint: .bottom))
                    }
                    VStack(alignment: .leading, spacing: f * 1.5) {
                        Text(NowLines.primary(engine)).font(.system(size: f * 5.2, weight: .bold)).foregroundStyle(ink).lineLimit(2)
                        Text(NowLines.secondary(engine)).font(.system(size: f * 4.4)).foregroundStyle(Color(white: 0.3)).lineLimit(2)
                    }
                    .padding(.top, f * 3)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, f * 4).padding(.top, f * 3.5)
                Spacer(minLength: 0)
                Group {
                    if showVolume {
                        HStack(spacing: f * 1.5) {
                            Image(systemName: "speaker.fill")
                            GlossBar(value: Double(engine.volume)).frame(height: f * 3)
                            Image(systemName: "speaker.wave.3.fill")
                        }
                    } else if engine.isLive || engine.duration <= 0 {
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

/// Small Pocket picture for the mini player and the theme gallery, with the artwork on its screen.
struct PocketThumbnail: View {
    let height: CGFloat

    var body: some View {
        let w = height * PocketWheel.aspect
        ZStack {
            SkinPicture.image("pocket").resizable()
            NowArtwork().placed(PocketWheel.screen, in: CGSize(width: w, height: height))
        }
        .frame(width: w, height: height)
    }
}

// MARK: - Textures of the front panels

/// Brushed aluminium (Hi-fi 80) or graphite plastic (Retro 2000) under a front panel.
struct PanelTexture: View {
    let skin: PlayerSkin

    var body: some View {
        switch skin {
        case .hifi: SkinPicture.image("brushed-aluminium").resizable()
        case .retro: SkinPicture.image("graphite").resizable()
        default: EmptyView()
        }
    }
}

/// Four screws in the corners of a metal panel.
struct PanelScrews: View {
    var inset: CGFloat = 9

    var body: some View {
        GeometryReader { geo in
            ForEach(0..<4, id: \.self) { i in
                Circle()
                    .fill(RadialGradient(colors: [Color(white: 0.92), Color(white: 0.45)], center: .topLeading, startRadius: 0, endRadius: 7))
                    .overlay(Rectangle().fill(Color(white: 0.3)).frame(width: 6, height: 1.2).rotationEffect(.degrees(Double(i) * 35 + 20)))
                    .overlay(Circle().strokeBorder(.black.opacity(0.35), lineWidth: 0.6))
                    .frame(width: 8, height: 8)
                    .position(x: i % 2 == 0 ? inset : geo.size.width - inset, y: i < 2 ? inset : geo.size.height - inset)
            }
        }
        .allowsHitTesting(false)
    }
}

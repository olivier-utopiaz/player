import SwiftUI
import AVFoundation

// Thèmes du lecteur : chaque thème habille le grand lecteur et le mini lecteur à sa façon,
// pour retrouver le plaisir des lecteurs « à skins » d'autrefois.

fileprivate func rgb(_ v: UInt32) -> Color {
    Color(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
}

/// Les thèmes proposés dans Réglages et dans le menu du lecteur.
enum PlayerSkin: String, CaseIterable, Identifiable {
    case standard, retro, hifi, cassette, vinyl, neon

    var id: String { rawValue }

    var name: String {
        switch self {
        case .standard: return "Player".loc
        case .retro: return "Rétro 2000".loc
        case .hifi: return "Hi‑fi 80".loc
        case .cassette: return "Cassette".loc
        case .vinyl: return "Vinyle".loc
        case .neon: return "Néon".loc
        }
    }

    var tagline: String {
        switch self {
        case .standard: return "Le style d'origine, aux couleurs de la pochette".loc
        case .retro: return "Afficheur vert, spectre et liste de lecture, comme les lecteurs MP3 des années 2000".loc
        case .hifi: return "Façade alu, vumètres à aiguille et afficheur bleu".loc
        case .cassette: return "Une cassette dont les bobines tournent pendant l'écoute".loc
        case .vinyl: return "Une platine, un disque qui tourne et son bras de lecture".loc
        case .neon: return "Sombre, rose et bleu électrique".loc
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
        }
    }

    var palette: SkinPalette {
        switch self {
        case .standard:
            return SkinPalette(background: [Theme.accent.opacity(0.8), rgb(0x2A1240)], panel: rgb(0x1C1C22),
                               edgeLight: rgb(0x55555F), edgeDark: rgb(0x0A0A0C), display: rgb(0x111114), lcd: .white,
                               accent: Theme.accent, text: .white, secondary: rgb(0xB8B8C0), ink: .white,
                               buttonTop: rgb(0x3A3A42), buttonBottom: rgb(0x22222A), symbol: .white, design: .default)
        case .retro:
            return SkinPalette(background: [rgb(0x2A2C36), rgb(0x101116)], panel: rgb(0x3A3D4A),
                               edgeLight: rgb(0x7A7F90), edgeDark: rgb(0x101116), display: rgb(0x040705), lcd: rgb(0x34FF5A),
                               accent: rgb(0xF0A020), text: .white, secondary: rgb(0x9AA0B0), ink: rgb(0xD8DCE6),
                               buttonTop: rgb(0x60647A), buttonBottom: rgb(0x2C2F3A), symbol: rgb(0xE6E9F0), design: .monospaced)
        case .hifi:
            return SkinPalette(background: [rgb(0x1E1E21), rgb(0x070708)], panel: rgb(0xC4C8CE),
                               edgeLight: .white, edgeDark: rgb(0x6D7178), display: rgb(0x031118), lcd: rgb(0x4FE3FF),
                               accent: rgb(0xFF8A2A), text: .white, secondary: rgb(0xA9ADB4), ink: rgb(0x23262B),
                               buttonTop: rgb(0xF0F2F5), buttonBottom: rgb(0x9A9EA6), symbol: rgb(0x2A2D33), design: .default)
        case .cassette:
            return SkinPalette(background: [rgb(0xF6B35E), rgb(0xD9573B)], panel: rgb(0x2D2A2E),
                               edgeLight: rgb(0x5E5A60), edgeDark: rgb(0x141215), display: rgb(0xF4ECD8), lcd: rgb(0x1D3F8F),
                               accent: rgb(0xFFD23F), text: rgb(0x2B160C), secondary: rgb(0x5C2E1C), ink: rgb(0x2B160C),
                               buttonTop: rgb(0xFAF6EE), buttonBottom: rgb(0xCFC6B4), symbol: rgb(0x2B2B2B), design: .rounded)
        case .vinyl:
            return SkinPalette(background: [rgb(0x5E3D24), rgb(0x24150B)], panel: rgb(0x1B1411),
                               edgeLight: rgb(0x8A6A4A), edgeDark: rgb(0x120C08), display: rgb(0x111111), lcd: rgb(0xF3D9A4),
                               accent: rgb(0xD8A657), text: rgb(0xF6EAD7), secondary: rgb(0xC9B393), ink: rgb(0xF6EAD7),
                               buttonTop: rgb(0xE8C882), buttonBottom: rgb(0x9B7A3C), symbol: rgb(0x2A1A0C), design: .serif)
        case .neon:
            return SkinPalette(background: [rgb(0x1E0838), rgb(0x05010D)], panel: rgb(0x14081F),
                               edgeLight: rgb(0xFF3CAC), edgeDark: rgb(0x2B0B3F), display: rgb(0x07020C), lcd: rgb(0x2DE2FF),
                               accent: rgb(0xFF3CAC), text: .white, secondary: rgb(0xC6A8FF), ink: .white,
                               buttonTop: rgb(0x2A1244), buttonBottom: rgb(0x12071D), symbol: rgb(0x2DE2FF), design: .rounded)
        }
    }

    /// Les thèmes dont les infos s'affichent dans un afficheur, plutôt qu'en titres.
    var hasDisplay: Bool { self == .retro || self == .hifi }
}

struct SkinPalette {
    var background: [Color]
    var panel: Color
    var edgeLight: Color
    var edgeDark: Color
    /// Fond de l'afficheur, et sa couleur d'écriture.
    var display: Color
    var lcd: Color
    var accent: Color
    /// Textes sur le fond de la fenêtre.
    var text: Color
    var secondary: Color
    /// Textes sur la façade (panneau) du lecteur.
    var ink: Color
    var buttonTop: Color
    var buttonBottom: Color
    var symbol: Color
    var design: Font.Design
}

// MARK: - Qualité du son en cours, pour les afficheurs

@MainActor
final class NowTech: ObservableObject {
    static let shared = NowTech()
    @Published private(set) var tech: TrackTech?
    private var currentID: String?

    func refresh(_ engine: AudioEngine) async {
        guard let c = engine.current else { tech = nil; currentID = nil; return }
        if currentID == c.id, tech != nil { return }
        currentID = c.id
        tech = nil
        if c.kind == .track {
            TrackInspector.shared.inspect([c])
            for _ in 0..<20 {
                if let t = TrackInspector.shared.info[c.id] {
                    if currentID == c.id { tech = t }
                    return
                }
                try? await Task.sleep(nanoseconds: 500_000_000)
                if engine.current?.id != c.id { return }
            }
            return
        }
        for _ in 0..<6 {
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard engine.current?.id == c.id, currentID == c.id, let item = engine.player.currentItem,
                  let t = TrackTech.stream(of: item) else { continue }
            tech = t
            if t.bitrate > 0 { return }
        }
    }

    /// Débit en kbit/s, calculé pour les fichiers sans perte.
    var kbps: String {
        guard let t = tech else { return "---" }
        if t.bitrate > 0 { return String(Int((t.bitrate / 1000).rounded())) }
        if t.sampleRate > 0, t.bits > 0 { return String(Int(t.sampleRate * Double(t.bits) * 2 / 1000)) }
        return "---"
    }

    var khz: String {
        guard let t = tech, t.sampleRate > 0 else { return "--" }
        return String(Int((t.sampleRate / 1000).rounded()))
    }
}

// MARK: - Briques communes

fileprivate func lcdFont(_ size: CGFloat, weight: Font.Weight = .semibold) -> Font {
    .system(size: size, weight: weight, design: .monospaced)
}

/// Fond de la fenêtre, propre à chaque thème.
struct SkinBackground: View {
    let skin: PlayerSkin

    var body: some View {
        let p = skin.palette
        ZStack {
            LinearGradient(colors: p.background, startPoint: .top, endPoint: .bottom)
            switch skin {
            case .hifi:
                // Reflets brossés.
                Canvas { g, size in
                    var y: CGFloat = 0
                    while y < size.height {
                        g.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 1)), with: .color(.white.opacity(0.018)))
                        y += 3
                    }
                }
            case .neon:
                NeonGrid()
            case .vinyl:
                // Veines du bois.
                Canvas { g, size in
                    for i in 0..<28 {
                        let y = size.height * CGFloat(i) / 28
                        var path = Path()
                        path.move(to: CGPoint(x: 0, y: y))
                        path.addCurve(to: CGPoint(x: size.width, y: y + 12),
                                      control1: CGPoint(x: size.width * 0.3, y: y - 18),
                                      control2: CGPoint(x: size.width * 0.7, y: y + 30))
                        g.stroke(path, with: .color(.black.opacity(0.12)), lineWidth: 1.2)
                    }
                }
            case .cassette:
                // Bandes années 70.
                VStack(spacing: 0) {
                    Spacer()
                    ForEach(0..<3, id: \.self) { i in
                        Rectangle().fill([rgb(0xFFD23F), rgb(0xF08A3C), rgb(0xC2412D)][i].opacity(0.55)).frame(height: 6)
                    }
                }
            default:
                EmptyView()
            }
        }
    }
}

/// Grille de perspective façon années 80, pour le thème Néon.
struct NeonGrid: View {
    var body: some View {
        Canvas { g, size in
            let horizon = size.height * 0.58
            let pink = rgb(0xFF3CAC)
            for i in 0..<14 {
                let f = CGFloat(i) / 13
                let y = horizon + (size.height - horizon) * f * f
                g.stroke(Path { p in p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: size.width, y: y)) },
                         with: .color(pink.opacity(0.10 + 0.25 * f)), lineWidth: 1)
            }
            for i in -12...12 {
                let x = size.width / 2 + CGFloat(i) * size.width / 10
                g.stroke(Path { p in
                    p.move(to: CGPoint(x: size.width / 2 + CGFloat(i) * 18, y: horizon))
                    p.addLine(to: CGPoint(x: x, y: size.height))
                }, with: .color(pink.opacity(0.18)), lineWidth: 1)
            }
        }
    }
}

/// Façade en relief.
struct SkinPanel: View {
    let skin: PlayerSkin
    var corner: CGFloat = 8

    var body: some View {
        let p = skin.palette
        let shape = RoundedRectangle(cornerRadius: corner, style: .continuous)
        ZStack {
            shape.fill(LinearGradient(colors: [p.panel.opacity(1), p.panel.opacity(0.82)], startPoint: .top, endPoint: .bottom))
            if skin == .hifi {
                Canvas { g, size in
                    var y: CGFloat = 0
                    while y < size.height {
                        g.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 0.7)), with: .color(.white.opacity(0.22)))
                        y += 2.2
                    }
                }
                .clipShape(shape)
            }
            shape.strokeBorder(LinearGradient(colors: [p.edgeLight, p.edgeDark], startPoint: .topLeading, endPoint: .bottomTrailing),
                               lineWidth: 1.5)
        }
        .shadow(color: skin == .neon ? p.accent.opacity(0.5) : .black.opacity(0.45), radius: skin == .neon ? 16 : 10, y: 6)
    }
}

/// Afficheur à cristaux liquides (ou fluorescent).
struct LCDBox<Content: View>: View {
    let skin: PlayerSkin
    @ViewBuilder var content: Content

    var body: some View {
        let p = skin.palette
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: 3).fill(p.display)
                    .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(
                        LinearGradient(colors: [p.edgeDark, p.edgeLight.opacity(0.6)], startPoint: .top, endPoint: .bottom), lineWidth: 1))
            }
            .shadow(color: p.lcd.opacity(skin == .hifi || skin == .neon ? 0.25 : 0), radius: 6)
    }
}

/// Texte qui défile quand il est trop long, comme sur les afficheurs d'autrefois.
struct Marquee: View {
    let text: String
    var size: CGFloat = 13
    var color: Color = .white
    var weight: Font.Weight = .semibold

    var body: some View {
        GeometryReader { geo in
            let font = NSFont.monospacedSystemFont(ofSize: size, weight: weight == .bold ? .bold : .semibold)
            let width = ceil((text as NSString).size(withAttributes: [.font: font]).width)
            let gap: CGFloat = 40
            Group {
                if width <= geo.size.width {
                    Text(text)
                } else {
                    TimelineView(.animation(minimumInterval: 1 / 30)) { ctx in
                        let cycle = Double(width + gap)
                        let shift = CGFloat(ctx.date.timeIntervalSinceReferenceDate * 32).truncatingRemainder(dividingBy: CGFloat(cycle))
                        HStack(spacing: gap) {
                            Text(text)
                            Text(text)
                        }
                        .fixedSize()
                        .offset(x: -shift)
                    }
                }
            }
            .font(lcdFont(size, weight: weight))
            .foregroundStyle(color)
            .lineLimit(1)
            .frame(width: geo.size.width, height: geo.size.height, alignment: .leading)
            .clipped()
        }
        .frame(height: size * 1.45)
    }
}

/// Heure de lecture en gros chiffres, avec les segments éteints en fond.
struct LCDClock: View {
    @ObservedObject var engine: AudioEngine
    @ObservedObject var clock: PlaybackClock
    let skin: PlayerSkin
    var size: CGFloat = 30

    var body: some View {
        let p = skin.palette
        let value = engine.current == nil ? "00:00" : padded(formatTime(clock.position))
        ZStack(alignment: .trailing) {
            Text(String(value.map { $0.isNumber ? "8" : $0 })).foregroundStyle(p.lcd.opacity(0.09))
            Text(value).foregroundStyle(p.lcd)
                .shadow(color: p.lcd.opacity(0.6), radius: 4)
                .opacity(paused ? 0.45 : 1)
        }
        .font(.system(size: size, weight: .bold, design: .monospaced))
        .monospacedDigit()
    }

    /// En pause, les chiffres pâlissent.
    private var paused: Bool { engine.current != nil && !engine.isPlaying }

    private func padded(_ s: String) -> String { s.count == 4 ? "0" + s : s }
}

/// Spectre en barres, vert vers rouge, avec des crêtes qui retombent.
struct SkinSpectrum: View {
    var active: Bool
    var bars = 20
    var colors: [Color]
    var glow = false

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !active)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            Canvas { g, size in
                let w = size.width / CGFloat(bars)
                let segment: CGFloat = 3
                for i in 0..<bars {
                    let x = Double(i)
                    let a = sin(t * 2.7 + x * 0.61), b = sin(t * 4.3 + x * 1.37), c = sin(t * 1.3 + x * 0.23)
                    let level = active ? min(1, 0.1 + abs(a * 0.5 + b * 0.35 + c * 0.3) * 0.95) : 0.04
                    let h = max(2, CGFloat(level) * size.height)
                    var y = size.height - segment
                    while y > size.height - h {
                        let f = Double(1 - y / size.height)
                        let color = colors[min(colors.count - 1, Int(f * Double(colors.count)))]
                        g.fill(Path(CGRect(x: CGFloat(i) * w + 1, y: y, width: w - 2, height: segment - 1)), with: .color(color))
                        y -= segment
                    }
                    // Crête.
                    let peak = max(h, CGFloat(abs(sin(t * 0.9 + x * 0.4))) * size.height * 0.9)
                    if active {
                        g.fill(Path(CGRect(x: CGFloat(i) * w + 1, y: size.height - peak, width: w - 2, height: 1.5)),
                               with: .color(colors.last!.opacity(0.9)))
                    }
                }
            }
            .shadow(color: glow ? colors[0].opacity(0.8) : .clear, radius: 6)
        }
    }
}

/// Vumètre à aiguille.
struct VUMeter: View {
    var active: Bool
    var phase: Double = 0
    let skin: PlayerSkin
    var label = "VU"

    var body: some View {
        let p = skin.palette
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !active)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            let level = active ? min(1, 0.5 + 0.22 * sin(t * 6.1 + phase) + 0.18 * sin(t * 13.7 + phase * 2) + 0.1 * sin(t * 2.3)) : 0
            Canvas { g, size in
                let center = CGPoint(x: size.width / 2, y: size.height * 0.95)
                let radius = min(size.width * 0.48, size.height * 0.85)
                let start = Angle.degrees(-140), end = Angle.degrees(-40)
                // Graduations.
                for i in 0...10 {
                    let f = Double(i) / 10
                    let a = CGFloat(start.radians + (end.radians - start.radians) * f)
                    let inner = radius * (i % 5 == 0 ? 0.78 : 0.84)
                    var tick = Path()
                    tick.move(to: CGPoint(x: center.x + cos(a) * inner, y: center.y + sin(a) * inner))
                    tick.addLine(to: CGPoint(x: center.x + cos(a) * radius * 0.92, y: center.y + sin(a) * radius * 0.92))
                    g.stroke(tick, with: .color(f > 0.75 ? .red : p.ink.opacity(0.8)), lineWidth: i % 5 == 0 ? 2 : 1)
                }
                var arc = Path()
                arc.addArc(center: center, radius: radius * 0.92, startAngle: start, endAngle: end, clockwise: false)
                g.stroke(arc, with: .color(p.ink.opacity(0.5)), lineWidth: 1)
                var red = Path()
                red.addArc(center: center, radius: radius * 0.92, startAngle: .degrees(-65), endAngle: end, clockwise: false)
                g.stroke(red, with: .color(.red), lineWidth: 3)
                // Aiguille.
                let a = CGFloat(start.radians + (end.radians - start.radians) * level)
                var needle = Path()
                needle.move(to: center)
                needle.addLine(to: CGPoint(x: center.x + cos(a) * radius * 0.96, y: center.y + sin(a) * radius * 0.96))
                g.stroke(needle, with: .color(.black.opacity(0.85)), lineWidth: 1.6)
                g.fill(Path(ellipseIn: CGRect(x: center.x - 5, y: center.y - 5, width: 10, height: 10)), with: .color(.black))
            }
            .overlay(alignment: .center) {
                Text(label).font(.system(size: 11, weight: .heavy, design: .serif)).foregroundStyle(p.ink.opacity(0.7)).offset(y: 6)
            }
        }
        .padding(6)
        .background {
            RoundedRectangle(cornerRadius: 6)
                .fill(LinearGradient(colors: [rgb(0xFFF3C8), rgb(0xF2D98A)], startPoint: .top, endPoint: .bottom))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.black.opacity(0.4), lineWidth: 1))
                .shadow(color: rgb(0xFFB347).opacity(active ? 0.45 : 0), radius: 10)
        }
    }
}

/// Bobine de cassette.
struct Reel: View {
    var angle: Double
    var tape: CGFloat  // de 0 à 1 : quantité de bande enroulée
    let color: Color

    var body: some View {
        GeometryReader { geo in
            let d = min(geo.size.width, geo.size.height)
            ZStack {
                Circle().fill(rgb(0x3B2A20)).frame(width: d * (0.42 + 0.58 * tape), height: d * (0.42 + 0.58 * tape))
                Circle().fill(color).frame(width: d * 0.42, height: d * 0.42)
                ForEach(0..<6, id: \.self) { i in
                    Capsule().fill(rgb(0x2D2A2E)).frame(width: d * 0.05, height: d * 0.13)
                        .offset(y: -d * 0.14)
                        .rotationEffect(.degrees(Double(i) * 60))
                }
                Circle().strokeBorder(rgb(0x2D2A2E), lineWidth: d * 0.025).frame(width: d * 0.42, height: d * 0.42)
            }
            .rotationEffect(.degrees(angle))
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }
}

/// Une cassette dont l'étiquette porte la pochette et le titre.
struct CassetteView: View {
    @EnvironmentObject private var engine: AudioEngine
    let width: CGFloat

    var body: some View {
        CassetteBody(engine: engine, clock: engine.clock, width: width)
    }
}

struct CassetteBody: View {
    @ObservedObject var engine: AudioEngine
    @ObservedObject var clock: PlaybackClock
    let width: CGFloat

    var body: some View {
        let p = PlayerSkin.cassette.palette
        let h = width * 0.63
        let progress: CGFloat = engine.duration > 0 ? CGFloat(min(1, clock.position / engine.duration)) : 0.5
        let spinning = engine.isPlaying && !engine.isLoading
        ZStack {
            SkinPanel(skin: .cassette, corner: width * 0.04)
            // Vis.
            ForEach(0..<4, id: \.self) { i in
                Circle().fill(rgb(0x8C8890)).frame(width: width * 0.025, height: width * 0.025)
                    .offset(x: CGFloat(i % 2 == 0 ? -1 : 1) * width * 0.46, y: CGFloat(i < 2 ? -1 : 1) * h * 0.43)
            }
            VStack(spacing: 0) {
                // Étiquette.
                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: 6).fill(p.display)
                    VStack(spacing: 0) {
                        Spacer()
                        Rectangle().fill(rgb(0xF08A3C)).frame(height: h * 0.035)
                        Rectangle().fill(rgb(0xC2412D)).frame(height: h * 0.035)
                            .padding(.bottom, h * 0.05)
                    }
                    HStack(alignment: .top, spacing: 10) {
                        NowArtwork()
                            .frame(width: h * 0.2, height: h * 0.2)
                            .clipShape(RoundedRectangle(cornerRadius: 3))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(NowLines.primary(engine))
                                .font(.system(size: width * 0.04, weight: .semibold, design: .rounded).italic())
                                .lineLimit(1)
                            Text(NowLines.secondary(engine))
                                .font(.system(size: width * 0.03, design: .rounded).italic())
                                .lineLimit(1)
                                .opacity(0.8)
                        }
                        .foregroundStyle(p.lcd)
                        Spacer(minLength: 0)
                        Text(engine.current?.kind == .radio ? "FM" : "A")
                            .font(.system(size: width * 0.06, weight: .heavy, design: .rounded))
                            .foregroundStyle(rgb(0xC2412D))
                    }
                    .padding(10)
                }
                .frame(height: h * 0.44)
                .overlay(alignment: .bottom) {
                    // Fenêtre et bobines.
                    ZStack {
                        Capsule().fill(rgb(0x18161A))
                        Capsule().fill(.white.opacity(0.06)).padding(3)
                        TimelineView(.animation(minimumInterval: 1 / 30, paused: !spinning)) { ctx in
                            let a = ctx.date.timeIntervalSinceReferenceDate * 140
                            HStack(spacing: width * 0.17) {
                                Reel(angle: a, tape: 1 - progress, color: rgb(0xEDE6D6))
                                Reel(angle: a + 20, tape: progress, color: rgb(0xEDE6D6))
                            }
                            .padding(.vertical, 3)
                        }
                    }
                    .frame(width: width * 0.62, height: h * 0.3)
                    .offset(y: h * 0.17)
                }
                .padding(.horizontal, width * 0.06)
                .padding(.top, h * 0.09)
                Spacer(minLength: 0)
                // Le bas trapézoïdal de la cassette.
                TrapezoidShape()
                    .fill(rgb(0x232025))
                    .overlay(TrapezoidShape().stroke(rgb(0x5E5A60), lineWidth: 1))
                    .frame(width: width * 0.66, height: h * 0.17)
                    .overlay {
                        HStack(spacing: width * 0.12) {
                            ForEach(0..<4, id: \.self) { _ in Circle().fill(rgb(0x0D0C0E)).frame(width: h * 0.05, height: h * 0.05) }
                        }
                    }
            }
        }
        .frame(width: width, height: h)
    }
}

struct TrapezoidShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX + r.width * 0.08, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - r.width * 0.08, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        p.closeSubpath()
        return p
    }
}

/// Une platine : le disque tourne à 33 tours, le bras se pose pendant l'écoute.
struct TurntableView: View {
    @EnvironmentObject private var engine: AudioEngine
    let size: CGFloat
    var compact = false

    var body: some View {
        let spinning = engine.isPlaying && !engine.isLoading
        ZStack(alignment: .topTrailing) {
            if !compact {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(LinearGradient(colors: [rgb(0x2A211C), rgb(0x16110E)], startPoint: .top, endPoint: .bottom))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(rgb(0x8A6A4A).opacity(0.6), lineWidth: 1))
                    .shadow(color: .black.opacity(0.5), radius: 16, y: 10)
            }
            HStack {
                TimelineView(.animation(minimumInterval: 1 / 30, paused: !spinning)) { ctx in
                    Record(size: compact ? size : size * 0.86)
                        .rotationEffect(.degrees(ctx.date.timeIntervalSinceReferenceDate * 200))
                }
                .padding(compact ? 0 : size * 0.07)
                if !compact { Spacer(minLength: 0) }
            }
            if !compact {
                Tonearm(length: size * 0.78)
                    .rotationEffect(.degrees(spinning ? 24 : 2), anchor: .top)
                    .animation(.easeInOut(duration: 0.9), value: spinning)
                    .padding(.top, size * 0.08)
                    .padding(.trailing, size * 0.12)
            }
        }
        .frame(width: compact ? size : size * 1.32, height: compact ? size : size)
    }
}

struct Record: View {
    let size: CGFloat

    var body: some View {
        ZStack {
            Circle().fill(rgb(0x0B0B0C))
            Canvas { g, s in
                let c = CGPoint(x: s.width / 2, y: s.height / 2)
                var r = s.width * 0.2
                while r < s.width * 0.48 {
                    g.stroke(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)),
                             with: .color(.white.opacity(0.05)), lineWidth: 0.6)
                    r += max(1.5, s.width * 0.008)
                }
            }
            // Reflet.
            Circle().fill(AngularGradient(colors: [.clear, .white.opacity(0.12), .clear, .clear, .white.opacity(0.08), .clear],
                                          center: .center))
            NowArtwork()
                .frame(width: size * 0.36, height: size * 0.36)
                .clipShape(Circle())
            Circle().fill(rgb(0xD8D8D8)).frame(width: size * 0.03, height: size * 0.03)
        }
        .frame(width: size, height: size)
    }
}

struct Tonearm: View {
    let length: CGFloat

    var body: some View {
        VStack(spacing: 0) {
            Circle()
                .fill(LinearGradient(colors: [rgb(0xE8E8E8), rgb(0x8A8A8A)], startPoint: .top, endPoint: .bottom))
                .frame(width: length * 0.16, height: length * 0.16)
            Capsule()
                .fill(LinearGradient(colors: [rgb(0xF2F2F2), rgb(0x9A9A9A)], startPoint: .leading, endPoint: .trailing))
                .frame(width: length * 0.035, height: length * 0.8)
            RoundedRectangle(cornerRadius: 2).fill(rgb(0x2A2A2A))
                .frame(width: length * 0.08, height: length * 0.12)
        }
        .shadow(color: .black.opacity(0.5), radius: 4, x: 3, y: 4)
    }
}

/// Pochette entourée de néons.
struct NeonArtwork: View {
    @EnvironmentObject private var engine: AudioEngine
    let size: CGFloat

    var body: some View {
        let p = PlayerSkin.neon.palette
        NowArtwork()
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: size * 0.06, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: size * 0.06, style: .continuous).strokeBorder(p.accent, lineWidth: 2.5))
            .shadow(color: p.accent.opacity(engine.isPlaying ? 0.9 : 0.4), radius: 18)
            .shadow(color: p.lcd.opacity(engine.isPlaying ? 0.6 : 0.2), radius: 40)
            .animation(.easeInOut(duration: 0.6), value: engine.isPlaying)
    }
}

// MARK: - Boutons et curseurs

struct SkinButtonStyle: ButtonStyle {
    let skin: PlayerSkin
    var size: CGFloat
    var highlighted = false

    func makeBody(configuration: Configuration) -> some View {
        let p = skin.palette
        configuration.label
            .font(.system(size: size * 0.4, weight: .bold, design: p.design))
            .foregroundStyle(highlighted ? highlightColor : p.symbol)
            .frame(minWidth: width, minHeight: size)
            .padding(.horizontal, skin == .retro || skin == .cassette ? 4 : 0)
            .background { shape(pressed: configuration.isPressed) }
            .offset(y: skin == .cassette && configuration.isPressed ? 2 : 0)
            .scaleEffect(configuration.isPressed && skin != .cassette ? 0.94 : 1)
            .contentShape(Rectangle())
    }

    /// Couleur de la touche lecture.
    private var highlightColor: Color {
        let p = skin.palette
        switch skin {
        case .retro, .hifi: return p.accent
        case .cassette: return rgb(0xC2412D)
        case .neon: return p.accent
        default: return p.symbol
        }
    }

    private var width: CGFloat {
        switch skin {
        case .retro: return size * 1.15
        case .cassette: return size * 1.3
        default: return size
        }
    }

    @ViewBuilder private func shape(pressed: Bool) -> some View {
        let p = skin.palette
        let fill = LinearGradient(colors: pressed ? [p.buttonBottom, p.buttonTop] : [p.buttonTop, p.buttonBottom],
                                  startPoint: .top, endPoint: .bottom)
        let edge = LinearGradient(colors: pressed ? [p.edgeDark, p.edgeLight] : [p.edgeLight, p.edgeDark],
                                  startPoint: .topLeading, endPoint: .bottomTrailing)
        switch skin {
        case .retro:
            RoundedRectangle(cornerRadius: 2).fill(fill).overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(edge, lineWidth: 1.2))
        case .cassette:
            RoundedRectangle(cornerRadius: 4).fill(fill)
                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(.black.opacity(0.35), lineWidth: 1))
                .shadow(color: .black.opacity(pressed ? 0.1 : 0.35), radius: 0, y: pressed ? 1 : 3)
        case .neon:
            Circle().fill(p.buttonBottom)
                .overlay(Circle().strokeBorder(highlighted ? p.accent : p.lcd, lineWidth: 2))
                .shadow(color: (highlighted ? p.accent : p.lcd).opacity(pressed ? 1 : 0.7), radius: pressed ? 12 : 7)
        default:
            Circle().fill(fill)
                .overlay(Circle().strokeBorder(edge, lineWidth: 1.2))
                .shadow(color: .black.opacity(0.4), radius: 3, y: 2)
        }
    }
}

/// Précédent, lecture, pause, arrêt, suivant, à la façon du thème.
struct SkinTransport: View {
    @EnvironmentObject private var engine: AudioEngine
    let skin: PlayerSkin
    var size: CGFloat = 34
    var compact = false

    var body: some View {
        let episode = engine.current?.kind == .episode
        let spacing: CGFloat = skin == .retro || skin == .cassette ? 3 : size * 0.3
        HStack(spacing: spacing) {
            if episode && !compact {
                Button { engine.skip(-15) } label: { Image(systemName: "gobackward.15") }
                    .buttonStyle(SkinButtonStyle(skin: skin, size: size * 0.8)).help("Reculer de 15 secondes")
            }
            Button { engine.previous() } label: { Image(systemName: "backward.end.fill") }
                .buttonStyle(SkinButtonStyle(skin: skin, size: size * (big ? 0.8 : 1))).help("Précédent")
            Button { engine.togglePlay() } label: {
                if engine.isLoading && engine.isPlaying {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: engine.isPlaying ? (engine.isLive ? "stop.fill" : "pause.fill") : "play.fill")
                }
            }
            .buttonStyle(SkinButtonStyle(skin: skin, size: big ? size * 1.3 : size, highlighted: true))
            .help(engine.isPlaying ? "Pause" : "Lecture")
            if !compact && !engine.isLive && (skin == .retro || skin == .cassette || skin == .hifi) {
                Button { engine.stop() } label: { Image(systemName: "stop.fill") }
                    .buttonStyle(SkinButtonStyle(skin: skin, size: size)).help("Arrêt")
            }
            Button { engine.next() } label: { Image(systemName: "forward.end.fill") }
                .buttonStyle(SkinButtonStyle(skin: skin, size: size * (big ? 0.8 : 1))).help("Suivant")
            if episode && !compact {
                Button { engine.skip(30) } label: { Image(systemName: "goforward.30") }
                    .buttonStyle(SkinButtonStyle(skin: skin, size: size * 0.8)).help("Avancer de 30 secondes")
            }
        }
    }

    /// Les thèmes aux boutons ronds mettent la lecture en valeur.
    private var big: Bool { skin == .vinyl || skin == .neon || skin == .hifi }
}

/// Curseur en relief : une glissière et un bouton.
struct SkinSlider: View {
    let skin: PlayerSkin
    var value: Double
    var range: ClosedRange<Double> = 0...1
    var onPanel = false
    var onChange: (Double) -> Void
    var onCommit: (Double) -> Void = { _ in }

    var body: some View {
        let p = skin.palette
        GeometryReader { geo in
            let span = max(0.0001, range.upperBound - range.lowerBound)
            let f = CGFloat(min(1, max(0, (value - range.lowerBound) / span)))
            let thumbW: CGFloat = skin == .retro ? 22 : 12
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 2).fill(Color.black.opacity(0.55))
                    .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(p.edgeDark, lineWidth: 1))
                    .frame(height: 5)
                RoundedRectangle(cornerRadius: 2).fill(fillColor)
                    .frame(width: max(0, (geo.size.width - thumbW) * f + thumbW / 2), height: 5)
                    .shadow(color: skin == .neon ? fillColor.opacity(0.9) : .clear, radius: 5)
                thumb(width: thumbW)
                    .offset(x: (geo.size.width - thumbW) * f)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { v in onChange(position(v.location.x, width: geo.size.width, span: span)) }
                .onEnded { v in onCommit(position(v.location.x, width: geo.size.width, span: span)) })
        }
        .frame(height: 16)
    }

    private var fillColor: Color {
        let p = skin.palette
        switch skin {
        case .retro, .hifi, .neon: return p.lcd
        default: return p.accent
        }
    }

    private func position(_ x: CGFloat, width: CGFloat, span: Double) -> Double {
        range.lowerBound + Double(min(1, max(0, x / max(1, width)))) * span
    }

    @ViewBuilder private func thumb(width: CGFloat) -> some View {
        let p = skin.palette
        if skin == .retro {
            RoundedRectangle(cornerRadius: 2)
                .fill(LinearGradient(colors: [p.buttonTop, p.buttonBottom], startPoint: .top, endPoint: .bottom))
                .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(p.edgeLight, lineWidth: 1))
                .frame(width: width, height: 11)
        } else {
            Circle()
                .fill(LinearGradient(colors: [p.buttonTop, p.buttonBottom], startPoint: .top, endPoint: .bottom))
                .overlay(Circle().strokeBorder(skin == .neon ? p.accent : p.edgeDark, lineWidth: 1))
                .shadow(color: skin == .neon ? p.accent : .black.opacity(0.4), radius: skin == .neon ? 6 : 2)
                .frame(width: width + 2, height: width + 2)
        }
    }
}

/// Barre de progression du thème, avec le temps écoulé et la durée.
struct SkinSeek: View {
    @EnvironmentObject private var engine: AudioEngine
    let skin: PlayerSkin
    var onPanel = false
    var showTimes = true

    var body: some View { SkinSeekBar(engine: engine, clock: engine.clock, skin: skin, onPanel: onPanel, showTimes: showTimes) }
}

struct SkinSeekBar: View {
    @ObservedObject var engine: AudioEngine
    @ObservedObject var clock: PlaybackClock
    let skin: PlayerSkin
    var onPanel: Bool
    var showTimes: Bool
    @ViewState var drag: Double? = nil

    var body: some View {
        let p = skin.palette
        let color = onPanel ? p.ink : p.secondary
        HStack(spacing: 8) {
            if engine.isLive || engine.duration <= 0 {
                SkinSlider(skin: skin, value: 1, onPanel: onPanel, onChange: { _ in })
                    .allowsHitTesting(false)
                    .opacity(0.35)
                    .overlay {
                        if engine.isLive && engine.current != nil {
                            Text("EN DIRECT").font(.system(size: 9, weight: .heavy, design: p.design)).tracking(1)
                                .padding(.horizontal, 6).padding(.vertical, 1)
                                .background(Capsule().fill(p.accent))
                                .foregroundStyle(skin == .cassette || skin == .vinyl ? p.symbol : .black)
                        }
                    }
            } else {
                if showTimes {
                    Text(formatTime(drag ?? clock.position)).frame(width: 46, alignment: .trailing)
                }
                SkinSlider(skin: skin, value: drag ?? clock.position, range: 0...max(1, engine.duration), onPanel: onPanel,
                           onChange: { drag = $0 }, onCommit: { engine.seek(to: $0); drag = nil })
                if showTimes {
                    Text(formatTime(engine.duration)).frame(width: 46, alignment: .leading)
                }
            }
        }
        .font(.system(size: 10, weight: .semibold, design: skin == .standard ? .default : .monospaced).monospacedDigit())
        .foregroundStyle(color)
    }
}

struct SkinVolume: View {
    @EnvironmentObject private var engine: AudioEngine
    let skin: PlayerSkin
    var onPanel = false
    var width: CGFloat = 150

    var body: some View {
        let p = skin.palette
        HStack(spacing: 6) {
            Button {
                engine.volume = engine.volume > 0 ? 0 : 0.6
            } label: {
                Image(systemName: engine.volume == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(onPanel ? p.ink : p.secondary)
                    .frame(width: 18)
            }
            .buttonStyle(.plain)
            .help(engine.volume == 0 ? "Remettre le son" : "Couper le son")
            SkinSlider(skin: skin, value: Double(engine.volume), onPanel: onPanel,
                       onChange: { engine.volume = Float($0) })
                .frame(width: width)
        }
    }
}

/// Petit interrupteur texte (aléatoire, répétition), façon touches d'afficheur.
struct SkinToggle: View {
    let skin: PlayerSkin
    let title: String
    let on: Bool
    let action: () -> Void

    var body: some View {
        let p = skin.palette
        Button(action: action) {
            HStack(spacing: 4) {
                Circle().fill(on ? p.lcd : p.lcd.opacity(0.15)).frame(width: 5, height: 5)
                    .shadow(color: on ? p.lcd : .clear, radius: 3)
                Text(title.loc).font(.system(size: 9, weight: .heavy, design: .monospaced))
            }
        }
        .buttonStyle(SkinButtonStyle(skin: skin, size: 18))
    }
}

/// Titres sous le décor, pour les thèmes sans afficheur.
struct SkinTitles: View {
    @EnvironmentObject private var engine: AudioEngine
    let skin: PlayerSkin

    var body: some View {
        let p = skin.palette
        VStack(spacing: 5) {
            HStack(spacing: 6) {
                if engine.isLive && engine.isPlaying && !engine.isLoading { LiveBadge() }
                Text(NowLines.primary(engine))
                    .font(.system(size: 22, weight: .bold, design: p.design))
                    .foregroundStyle(p.text)
                    .shadow(color: skin == .neon ? p.accent : .clear, radius: 8)
                    .lineLimit(2)
            }
            Text(NowLines.secondary(engine))
                .font(.system(size: 14, design: p.design))
                .foregroundStyle(engine.errorMessage == nil ? p.secondary : Color.orange)
                .shadow(color: skin == .neon ? p.lcd.opacity(0.7) : .clear, radius: 6)
                .lineLimit(2)
            ChapterLabel(clock: engine.clock)
            NowInfoRow().padding(.top, 3)
        }
        .multilineTextAlignment(.center)
    }
}

/// Actions secondaires, communes à tous les thèmes.
struct SkinExtras: View {
    var body: some View {
        HStack(spacing: 4) {
            PodcastControls(size: 14).padding(.horizontal, 4)
            FavoriteButton(size: 15)
            ShareButton(size: 15)
            MusicLinkButtons(size: 15)
            OutputButtons()
            MoreActionsMenu(size: 15).padding(.horizontal, 4)
        }
    }
}

/// Liste de lecture façon afficheur : un double‑clic lance le morceau.
struct SkinPlaylist: View {
    @EnvironmentObject private var engine: AudioEngine
    let skin: PlayerSkin

    var body: some View {
        let p = skin.palette
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("LISTE DE LECTURE").font(.system(size: 10, weight: .heavy, design: .monospaced)).tracking(1.5)
                Spacer()
                Text("\(engine.queue.count) titres").font(.system(size: 10, weight: .semibold, design: .monospaced))
            }
            .foregroundStyle(skin.hasDisplay ? p.ink : p.text)
            LCDBox(skin: skin) {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(engine.queue.enumerated()), id: \.offset) { i, item in
                                PlaylistLine(skin: skin, index: i, item: item, current: i == engine.queueIndex)
                                    .id(i)
                            }
                        }
                        .padding(4)
                    }
                    .onAppear { proxy.scrollTo(engine.queueIndex, anchor: .center) }
                    .onChange(of: engine.queueIndex) { _, i in withAnimation { proxy.scrollTo(i, anchor: .center) } }
                }
            }
        }
        .padding(10)
        .background { if skin.hasDisplay { SkinPanel(skin: skin) } }
    }
}

struct PlaylistLine: View {
    @EnvironmentObject private var engine: AudioEngine
    let skin: PlayerSkin
    let index: Int
    let item: MediaItem
    let current: Bool

    var body: some View {
        let p = skin.palette
        HStack(spacing: 6) {
            Text("\(index + 1). \(item.title)").lineLimit(1)
            Spacer(minLength: 4)
            Text(item.duration.map(formatTime) ?? "")
        }
        .font(.system(size: 12, weight: current ? .bold : .regular, design: .monospaced))
        .foregroundStyle(current ? Color.white : p.lcd)
        .padding(.horizontal, 4).padding(.vertical, 2)
        .background(current ? p.lcd.opacity(0.22) : .clear)
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { engine.jump(to: index) }
        .help("Double‑clic pour écouter")
    }
}

/// Choix du thème, depuis le lecteur.
struct SkinMenu: View {
    @EnvironmentObject private var settings: AppSettings
    var size: CGFloat = 13

    var body: some View {
        Menu {
            Picker("Thème du lecteur", selection: $settings.skin) {
                ForEach(PlayerSkin.allCases) { s in Label(s.name, systemImage: s.symbol).tag(s) }
            }
            .pickerStyle(.inline)
        } label: {
            Image(systemName: "paintpalette").font(.system(size: size, weight: .medium))
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .help("Thème du lecteur")
    }
}

// MARK: - Grand lecteur habillé

struct SkinnedPlayerView: View {
    let skin: PlayerSkin
    @EnvironmentObject private var engine: AudioEngine
    @Environment(\.openWindow) private var openWindow
    @ObservedObject private var tech = NowTech.shared

    private var showsQueue: Bool { engine.context != nil || engine.queue.count > 1 }
    /// Rétro 2000 empile sa liste sous l'afficheur ; les autres thèmes la mettent à droite.
    private var sidePlaylist: Bool { showsQueue && skin != .retro }

    /// Taille de la fenêtre pour chaque thème : juste ce qu'il faut, sans vide autour.
    static func size(_ skin: PlayerSkin, queue: Bool) -> CGSize {
        let side: CGFloat = queue && skin != .retro ? 400 : 0
        switch skin {
        case .retro: return CGSize(width: 640, height: queue ? 550 : 350)
        case .hifi: return CGSize(width: 640 + side, height: 570)
        case .cassette: return CGSize(width: 640 + side, height: 600)
        case .vinyl: return CGSize(width: 640 + side, height: 620)
        case .neon: return CGSize(width: 640 + side, height: 650)
        case .standard: return CGSize(width: 1100, height: 880)
        }
    }

    var body: some View {
        let size = Self.size(skin, queue: showsQueue)
        VStack(spacing: 0) {
            ZStack {
                CastBanner()
                HStack(spacing: 2) {
                    Spacer()
                    SkinMenu()
                    IconButton(symbol: "party.popper", size: 13, help: "Mode soirée") { openWindow(id: "party") }
                    WindowButtons(id: "player")
                }
            }
            .frame(height: 30)
            .padding(.horizontal, 16).padding(.top, 4)

            Spacer(minLength: 0)
            HStack(alignment: .center, spacing: 30) {
                deck.frame(width: 540)
                if sidePlaylist {
                    SkinPlaylist(skin: skin).frame(width: 370, height: size.height - 110)
                }
            }
            Spacer(minLength: 0)
        }
        .frame(width: size.width, height: size.height)
        .background {
            ZStack {
                SkinBackground(skin: skin)
                WindowDragBackground()
            }
            .ignoresSafeArea()
        }
        .task(id: engine.current?.id) { await tech.refresh(engine) }
    }

    @ViewBuilder private var deck: some View {
        switch skin {
        case .retro:
            VStack(spacing: 10) {
                RetroMainPanel(skin: skin)
                if showsQueue { SkinPlaylist(skin: skin).frame(height: 190) }
                NowInfoRow()
                SkinExtras()
            }
        case .hifi:
            VStack(spacing: 14) {
                HifiFaceplate(meters: 140)
                NowInfoRow()
                SkinExtras()
            }
        case .cassette:
            VStack(spacing: 12) {
                CassetteView(width: 440)
                SkinTitles(skin: skin)
                controls
            }
        case .vinyl:
            VStack(spacing: 12) {
                TurntableView(size: 290)
                SkinTitles(skin: skin)
                controls
            }
        case .neon:
            VStack(spacing: 12) {
                NeonArtwork(size: 260)
                SkinTitles(skin: skin)
                SkinSpectrum(active: engine.isPlaying && !engine.isLoading, bars: 32,
                             colors: [skin.palette.lcd, rgb(0x8A5CFF), skin.palette.accent], glow: true)
                    .frame(width: 340, height: 30)
                controls
            }
        case .standard:
            EmptyView()
        }
    }

    private var controls: some View {
        VStack(spacing: 10) {
            SkinSeek(skin: skin).frame(width: 400)
            SkinTransport(skin: skin, size: 36)
            SkinVolume(skin: skin)
            SkinExtras()
        }
    }
}

/// Fenêtre principale du thème Rétro 2000 : afficheur, spectre, débit, curseurs et touches.
struct RetroMainPanel: View {
    @EnvironmentObject private var engine: AudioEngine
    @ObservedObject private var tech = NowTech.shared
    let skin: PlayerSkin

    var body: some View {
        let p = skin.palette
        VStack(spacing: 8) {
            TitleStrip(skin: skin, title: "PLAYER")
            HStack(alignment: .top, spacing: 8) {
                LCDBox(skin: skin) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) {
                            Image(systemName: statusSymbol).font(.system(size: 10, weight: .bold)).foregroundStyle(p.lcd)
                            Spacer(minLength: 0)
                            LCDClock(engine: engine, clock: engine.clock, skin: skin, size: 30)
                        }
                        SkinSpectrum(active: engine.isPlaying && !engine.isLoading, bars: 19,
                                     colors: [rgb(0x1FBF3F), rgb(0x8FE33A), rgb(0xE8D43A), rgb(0xF08A2A), rgb(0xE8382A)])
                            .frame(height: 30)
                    }
                    .padding(8)
                }
                .frame(width: 180, height: 84)
                VStack(alignment: .leading, spacing: 7) {
                    LCDBox(skin: skin) {
                        Marquee(text: marqueeText, size: 13, color: p.lcd).padding(.horizontal, 6)
                    }
                    .frame(height: 24)
                    HStack(spacing: 6) {
                        LCDField(skin: skin, value: tech.kbps, unit: "kbps")
                        LCDField(skin: skin, value: tech.khz, unit: "kHz")
                        Spacer(minLength: 0)
                        Text(tech.tech == nil ? "" : "STÉRÉO")
                            .font(.system(size: 9, weight: .heavy, design: .monospaced))
                            .foregroundStyle(p.lcd)
                    }
                    SkinVolume(skin: skin, onPanel: true, width: 170)
                }
            }
            SkinSeek(skin: skin, onPanel: true)
            HStack(spacing: 8) {
                SkinTransport(skin: skin, size: 26)
                Spacer(minLength: 0)
                SkinToggle(skin: skin, title: "ALÉA", on: engine.shuffled) { engine.toggleShuffle() }
                    .disabled(engine.isLive || engine.queue.count < 2)
                SkinToggle(skin: skin, title: engine.repeatMode == .one ? "RÉP 1" : "RÉP", on: engine.repeatMode != .off) {
                    engine.cycleRepeat()
                }
                .disabled(engine.isLive)
            }
        }
        .padding(10)
        .background(SkinPanel(skin: skin))
    }

    private var statusSymbol: String {
        guard engine.current != nil else { return "stop.fill" }
        return engine.isPlaying ? "play.fill" : "pause.fill"
    }

    private var marqueeText: String {
        guard engine.current != nil else { return "*** PLAYER *** Choisis une radio, un album ou un podcast ***".loc }
        let number = engine.queue.count > 1 ? "\(engine.queueIndex + 1). " : ""
        return number + NowLines.primary(engine) + " — " + NowLines.secondary(engine)
    }
}

/// Barre de titre striée, façon fenêtre d'autrefois.
struct TitleStrip: View {
    let skin: PlayerSkin
    let title: String

    var body: some View {
        let p = skin.palette
        HStack(spacing: 8) {
            stripes
            Text(title).font(.system(size: 10, weight: .heavy, design: .monospaced)).tracking(3).foregroundStyle(p.ink)
            stripes
        }
        .frame(height: 12)
    }

    private var stripes: some View {
        let p = skin.palette
        return VStack(spacing: 2) {
            ForEach(0..<3, id: \.self) { _ in Rectangle().fill(p.edgeLight.opacity(0.6)).frame(height: 1) }
        }
    }
}

struct LCDField: View {
    let skin: PlayerSkin
    let value: String
    let unit: String

    var body: some View {
        let p = skin.palette
        HStack(spacing: 4) {
            LCDBox(skin: skin) {
                Text(value).font(lcdFont(11)).foregroundStyle(p.lcd).frame(maxWidth: .infinity, alignment: .trailing).padding(.horizontal, 4)
            }
            .frame(width: 40, height: 18)
            Text(unit).font(.system(size: 9, weight: .bold, design: .monospaced)).foregroundStyle(p.ink)
        }
    }
}

/// Façade du thème Hi‑fi 80 : deux vumètres, l'afficheur bleu et les touches alu.
struct HifiFaceplate: View {
    @EnvironmentObject private var engine: AudioEngine
    @ObservedObject private var tech = NowTech.shared
    let meters: CGFloat

    var body: some View {
        let skin = PlayerSkin.hifi
        let p = skin.palette
        let active = engine.isPlaying && !engine.isLoading
        VStack(spacing: 12) {
            HStack(spacing: 14) {
                VUMeter(active: active, phase: 0, skin: skin, label: "L")
                VUMeter(active: active, phase: 1.7, skin: skin, label: "R")
            }
            .frame(height: meters)
            LCDBox(skin: skin) {
                VStack(alignment: .leading, spacing: 4) {
                    Marquee(text: NowLines.primary(engine), size: 16, color: p.lcd, weight: .bold)
                    HStack {
                        Text(NowLines.secondary(engine)).lineLimit(1)
                        Spacer(minLength: 8)
                        LCDClock(engine: engine, clock: engine.clock, skin: skin, size: 18)
                    }
                    .font(lcdFont(11))
                    .foregroundStyle(p.lcd.opacity(0.85))
                    HStack(spacing: 10) {
                        Text(tech.tech?.quality ?? "")
                        if engine.isLive && engine.current != nil { Text("● DIRECT").foregroundStyle(p.accent) }
                        if engine.shuffled { Text("ALÉA") }
                        if engine.repeatMode != .off { Text("RÉP") }
                        Spacer(minLength: 0)
                    }
                    .font(lcdFont(10))
                    .foregroundStyle(p.lcd.opacity(0.75))
                }
                .padding(10)
            }
            .frame(height: 92)
            SkinSeek(skin: skin, onPanel: true)
            HStack {
                SkinTransport(skin: skin, size: 34)
                Spacer(minLength: 0)
                SkinVolume(skin: skin, onPanel: true, width: 120)
            }
            HStack {
                Text("PLAYER").font(.system(size: 12, weight: .heavy, design: .serif)).tracking(4)
                Text("STEREO HIGH FIDELITY").font(.system(size: 8, weight: .bold)).tracking(1.5)
                Spacer()
                Circle().fill(engine.isPlaying ? Color.red : Color.red.opacity(0.25)).frame(width: 6, height: 6)
                    .shadow(color: engine.isPlaying ? .red : .clear, radius: 4)
                Text("POWER").font(.system(size: 8, weight: .bold)).tracking(1)
            }
            .foregroundStyle(p.ink.opacity(0.75))
        }
        .padding(18)
        .background(SkinPanel(skin: skin, corner: 6))
    }
}

// MARK: - Mini lecteur habillé

struct SkinnedMiniView: View {
    let skin: PlayerSkin
    @EnvironmentObject private var engine: AudioEngine
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow
    @ObservedObject private var tech = NowTech.shared

    var body: some View {
        let p = skin.palette
        HStack(spacing: 10) {
            emblem
                .frame(width: 84, height: 84)
                .onTapGesture(count: 2) { openWindow(id: "player") }
            VStack(alignment: .leading, spacing: 6) {
                if skin.hasDisplay {
                    LCDBox(skin: skin) {
                        Marquee(text: NowLines.primary(engine) + " — " + NowLines.secondary(engine), size: 11, color: p.lcd)
                            .padding(.horizontal, 5)
                    }
                    .frame(height: 20)
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(NowLines.primary(engine)).font(.system(size: 13, weight: .bold, design: p.design)).lineLimit(1)
                            .foregroundStyle(p.text)
                            .shadow(color: skin == .neon ? p.accent : .clear, radius: 5)
                        Text(NowLines.secondary(engine)).font(.system(size: 11, design: p.design)).lineLimit(1)
                            .foregroundStyle(p.secondary)
                    }
                }
                SkinSeek(skin: skin, onPanel: skin.hasDisplay, showTimes: false)
                HStack(spacing: 4) {
                    SkinTransport(skin: skin, size: 20, compact: true)
                    Spacer(minLength: 0)
                    menu
                }
            }
        }
        .padding(.horizontal, 12).padding(.top, 14).padding(.bottom, 10)
        .frame(width: 330, height: 128)
        .background {
            ZStack {
                if skin.hasDisplay { SkinPanel(skin: skin, corner: 0) } else { SkinBackground(skin: skin) }
                WindowDragBackground()
            }
        }
        .task(id: engine.current?.id) { await tech.refresh(engine) }
    }

    @ViewBuilder private var emblem: some View {
        let p = skin.palette
        switch skin {
        case .retro:
            LCDBox(skin: skin) {
                VStack(spacing: 4) {
                    LCDClock(engine: engine, clock: engine.clock, skin: skin, size: 18)
                    SkinSpectrum(active: engine.isPlaying && !engine.isLoading, bars: 10,
                                 colors: [rgb(0x1FBF3F), rgb(0xE8D43A), rgb(0xE8382A)])
                        .frame(height: 36)
                }
                .padding(6)
            }
        case .hifi:
            VUMeter(active: engine.isPlaying && !engine.isLoading, skin: skin, label: "VU")
        case .cassette:
            ZStack {
                RoundedRectangle(cornerRadius: 8).fill(p.panel)
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(p.edgeLight, lineWidth: 1))
                NowArtwork().frame(width: 30, height: 30).clipShape(RoundedRectangle(cornerRadius: 3)).offset(y: -20)
                TimelineView(.animation(minimumInterval: 1 / 30, paused: !(engine.isPlaying && !engine.isLoading))) { ctx in
                    let a = ctx.date.timeIntervalSinceReferenceDate * 140
                    HStack(spacing: 8) {
                        Reel(angle: a, tape: 0.6, color: rgb(0xEDE6D6))
                        Reel(angle: a + 20, tape: 0.4, color: rgb(0xEDE6D6))
                    }
                    .frame(height: 32)
                    .padding(.horizontal, 6)
                }
                .offset(y: 18)
            }
        case .vinyl:
            TurntableView(size: 84, compact: true)
        case .neon:
            NeonArtwork(size: 74)
        case .standard:
            NowArtwork()
        }
    }

    private var menu: some View {
        Menu {
            Button("Grand lecteur") { openWindow(id: "player") }
            Button("Fenêtre principale") { openWindow(id: "main") }
            Divider()
            Picker("Thème", selection: $settings.skin) {
                ForEach(PlayerSkin.allCases) { s in Text(s.name).tag(s) }
            }
            Toggle("Toujours au premier plan", isOn: $settings.miniOnTop)
            Menu("Arrêt programmé") { SleepTimerMenuItems() }
            Divider()
            Button("Fermer le mini lecteur") { dismissWindow(id: "mini") }
        } label: {
            Image(systemName: "ellipsis")
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .foregroundStyle(skin.hasDisplay ? skin.palette.ink : skin.palette.text)
        .frame(width: 22)
    }
}

// MARK: - Choix dans les Réglages

struct SkinGallery: View {
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 12)], spacing: 12) {
            ForEach(PlayerSkin.allCases) { s in
                Button { settings.skin = s } label: { SkinCard(skin: s, selected: settings.skin == s) }
                    .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 4)
    }
}

struct SkinCard: View {
    let skin: PlayerSkin
    let selected: Bool

    var body: some View {
        let p = skin.palette
        VStack(alignment: .leading, spacing: 6) {
            ZStack {
                LinearGradient(colors: p.background, startPoint: .top, endPoint: .bottom)
                if skin.hasDisplay {
                    RoundedRectangle(cornerRadius: 3).fill(p.display)
                        .overlay {
                            HStack {
                                Text("01:42").font(.system(size: 15, weight: .bold, design: .monospaced))
                                Image(systemName: skin.symbol).font(.system(size: 14, weight: .bold))
                            }
                            .foregroundStyle(p.lcd)
                        }
                        .frame(width: 110, height: 34)
                } else {
                    Image(systemName: skin.symbol).font(.system(size: 30, weight: .semibold))
                        .foregroundStyle(skin == .cassette ? p.panel : p.accent)
                        .shadow(color: skin == .neon ? p.accent : .clear, radius: 8)
                }
            }
            .frame(height: 64)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(selected ? Theme.accent : Color.primary.opacity(0.12), lineWidth: selected ? 2.5 : 1))
            HStack(spacing: 4) {
                Text(skin.name).font(.system(size: 12, weight: .semibold))
                if selected { Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.accent).font(.system(size: 11)) }
            }
            Text(skin.tagline).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(2, reservesSpace: true)
        }
        .contentShape(Rectangle())
    }
}

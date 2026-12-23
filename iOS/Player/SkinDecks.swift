import SwiftUI
import AVFoundation

// The Retro 2000 and Hi-fi 80 themes on iPhone and iPad. Unlike the other themes, which dress the
// artwork, these two are whole players, as on Mac: displays, meters, seek bar, keys and playlist
// are all part of the front panel.

private func rgb(_ v: UInt32) -> Color {
    Color(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
}

extension PlayerSkin {
    /// Colors of the themes that have their own front panel (nil: the theme only dresses the artwork).
    /// Same values as on Mac.
    var deck: DeckPalette? {
        switch self {
        case .retro:
            return DeckPalette(texture: "graphite", edgeLight: rgb(0x7A7F90), edgeDark: rgb(0x101116),
                               display: rgb(0x040705), lcd: rgb(0x34FF5A), accent: rgb(0xF0A020), ink: rgb(0xD8DCE6),
                               buttonTop: rgb(0x60647A), buttonBottom: rgb(0x2C2F3A), symbol: rgb(0xE6E9F0))
        case .hifi:
            return DeckPalette(texture: "brushed-aluminium", edgeLight: .white, edgeDark: rgb(0x6D7178),
                               display: rgb(0x031118), lcd: rgb(0x4FE3FF), accent: rgb(0xFF8A2A), ink: rgb(0x23262B),
                               buttonTop: rgb(0xF0F2F5), buttonBottom: rgb(0x9A9EA6), symbol: rgb(0x2A2D33))
        default:
            return nil
        }
    }
}

struct DeckPalette {
    /// Picture of the panel's material (Resources/Skins).
    let texture: String
    let edgeLight: Color
    let edgeDark: Color
    /// Display background, and its text color.
    let display: Color
    let lcd: Color
    let accent: Color
    /// Texts on the front panel.
    let ink: Color
    let buttonTop: Color
    let buttonBottom: Color
    let symbol: Color
}

// MARK: - Full player

/// The front panel of a theme. It takes all the height it is given: the playlist (Retro 2000)
/// or the artwork (Hi-fi 80) grows with the screen, below the controls or, when `wide`, beside them.
struct SkinDeck<Accessories: View>: View {
    @EnvironmentObject private var engine: AudioEngine
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let skin: PlayerSkin
    let palette: DeckPalette
    /// iPad: the playlist or the artwork is beside the controls.
    let wide: Bool
    /// The lyrics take the place of the playlist or of the artwork.
    let showLyrics: Bool
    /// Favorite and ••• buttons, placed at the end of the keys.
    @ViewBuilder let accessories: Accessories

    @ObservedObject private var inspector = TrackInspector.shared
    /// What a stream (radio, episode) delivers, with the id of the media it was read from.
    @State private var stream: (id: String, tech: TrackTech)?

    private var playing: Bool { engine.isPlaying && !engine.isLoading }
    private var lyrics: Bool { showLyrics && engine.current?.kind == .track }

    var body: some View {
        Group {
            if skin == .hifi { hifi } else { retro }
        }
        .background { DeckPanel(palette: palette, screws: skin == .hifi) }
        .task(id: "\(engine.current?.id ?? "")|\(playing)") { await readTech() }
    }

    // MARK: Retro 2000

    private var retro: some View {
        VStack(spacing: 10) {
            TitleStrip(palette: palette)
            if wide {
                HStack(spacing: 12) {
                    VStack(spacing: 10) { retroControls }
                    retroList
                }
            } else {
                retroControls
                retroList
            }
        }
        .padding(12)
    }

    @ViewBuilder private var retroControls: some View {
        HStack(spacing: 8) {
            LCDBox(palette: palette) {
                GeometryReader { geo in NowPlayingArt(size: max(0, geo.size.width), corner: 0) }.padding(4)
            }
            .aspectRatio(1, contentMode: .fit)
            .accessibilityHidden(true)
            LCDBox(palette: palette) {
                VStack(spacing: 6) {
                    HStack(spacing: 6) {
                        Image(systemName: engine.isPlaying ? "play.fill" : "pause.fill")
                            .font(.system(size: 13, weight: .bold)).foregroundStyle(palette.lcd)
                        Spacer(minLength: 0)
                        LCDClock(clock: engine.clock, palette: palette, size: wide ? 48 : 34)
                    }
                    SkinSpectrum(active: playing, moving: !reduceMotion)
                }
                .padding(8)
            }
            .accessibilityHidden(true)
        }
        // Beside the playlist, the artwork and the spectrum fill the height left.
        .frame(minHeight: 112, maxHeight: wide ? .infinity : 112)
        LCDBox(palette: palette) {
            Marquee(text: [position + primary, secondary].filter { !$0.isEmpty }.joined(separator: " — "), size: 16, color: palette.lcd)
                .padding(.horizontal, 8).padding(.vertical, 5)
        }
        .fixedSize(horizontal: false, vertical: true)
        HStack(spacing: 6) {
            LCDField(palette: palette, value: kbps, unit: "kbps")
            LCDField(palette: palette, value: khz, unit: "kHz")
            Spacer(minLength: 0)
            Text(verbatim: tech?.codec ?? "").font(.system(size: 12, weight: .heavy, design: .monospaced)).foregroundStyle(palette.lcd)
        }
        seekBar
        DeckKeys(palette: palette, round: false) { accessories }
    }

    private var retroList: some View {
        LCDBox(palette: palette) {
            if lyrics { lyricsView } else { DeckPlaylist(palette: palette) }
        }
        .frame(minHeight: 80, maxHeight: .infinity)
    }

    /// The times below the bar stop growing before they outgrow the displays.
    @ViewBuilder private var seekBar: some View {
        if !engine.isLive { ScrubBar(clock: engine.clock, deck: palette).dynamicTypeSize(...DynamicTypeSize.xxLarge) }
    }

    // MARK: Hi-fi 80

    private var hifi: some View {
        Group {
            if wide {
                HStack(spacing: 18) {
                    VStack(spacing: 12) { hifiControls }
                    hifiWindow
                }
            } else {
                VStack(spacing: 12) {
                    hifiWindow
                    hifiControls
                }
            }
        }
        .padding(.horizontal, 18).padding(.vertical, 20)
    }

    /// The artwork in its square window, or the lyrics.
    private var hifiWindow: some View {
        Group {
            if lyrics {
                LCDBox(palette: palette) { lyricsView }
            } else {
                GeometryReader { geo in
                    let side = min(geo.size.width, geo.size.height)
                    LCDBox(palette: palette) { NowPlayingArt(size: max(0, side - 10), corner: 0).padding(5) }
                        .frame(width: side, height: side)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .accessibilityHidden(true)
            }
        }
        .frame(minHeight: 80, maxHeight: .infinity)
    }

    @ViewBuilder private var hifiControls: some View {
        HStack(spacing: 12) {
            VUMeter(active: playing, moving: !reduceMotion, channel: 0)
            VUMeter(active: playing, moving: !reduceMotion, channel: 1)
        }
        .frame(height: wide ? 150 : 92)
        .accessibilityHidden(true)
        LCDBox(palette: palette) {
            VStack(alignment: .leading, spacing: 3) {
                Marquee(text: primary, size: 18, color: palette.lcd)
                HStack(spacing: 8) {
                    Text(secondary).lineLimit(1)
                    Spacer(minLength: 0)
                    if engine.isLive { LiveLight(palette: palette) } else { LCDClock(clock: engine.clock, palette: palette, size: 18) }
                }
                .scaledFont(size: 13, weight: .semibold, design: .monospaced, maxScale: 1.3)
                .foregroundStyle(palette.lcd.opacity(0.85))
                Text(tech?.quality ?? " ")
                    .scaledFont(size: 11, weight: .semibold, design: .monospaced, maxScale: 1.3)
                    .foregroundStyle(palette.lcd.opacity(0.75)).lineLimit(1)
            }
            .padding(.horizontal, 10).padding(.vertical, 8)
        }
        .shadow(color: palette.lcd.opacity(0.25), radius: 6)
        .fixedSize(horizontal: false, vertical: true)
        seekBar
        DeckKeys(palette: palette, round: true) { accessories }
        HStack(spacing: 6) {
            Text(verbatim: "PLAYER").font(.system(size: 12, weight: .heavy, design: .serif)).tracking(4)
            Text(verbatim: "STEREO HIGH FIDELITY").font(.system(size: 8, weight: .bold)).tracking(1.2)
            Spacer(minLength: 0)
            Circle().fill(.red.opacity(engine.isPlaying ? 1 : 0.25)).frame(width: 6, height: 6)
                .shadow(color: engine.isPlaying ? .red : .clear, radius: 4)
            Text(verbatim: "POWER").font(.system(size: 8, weight: .bold)).tracking(1)
        }
        .lineLimit(1)
        .foregroundStyle(palette.ink.opacity(0.75))
        .accessibilityHidden(true)
    }

    private var lyricsView: some View {
        LyricsView(clock: engine.clock, fontSize: 22, color: palette.lcd).padding(.horizontal, 10)
    }

    // MARK: What the displays say

    private var primary: String { engine.track?.title ?? engine.current?.title ?? "" }

    private var secondary: String {
        guard let c = engine.current else { return "" }
        return engine.track.map { engine.isLive ? "\(c.title) · \($0.artist)" : $0.artist } ?? (engine.program ?? c.subtitle)
    }

    /// "3. " in a list of several titles.
    private var position: String { !engine.isLive && engine.queue.count > 1 ? "\(engine.queueIndex + 1). " : "" }

    /// Bitrate in kbit/s, computed for lossless files.
    private var kbps: String {
        guard let t = tech else { return "---" }
        if t.bitrate > 0 { return String(Int((t.bitrate / 1000).rounded())) }
        if t.sampleRate > 0, t.bits > 0 { return String(Int(t.sampleRate * Double(t.bits) * 2 / 1000)) }
        return "---"
    }

    private var khz: String {
        guard let t = tech, t.sampleRate > 0 else { return "--" }
        return String(Int((t.sampleRate / 1000).rounded()))
    }

    /// Bitrate and format of what is playing.
    private var tech: TrackTech? {
        guard let c = engine.current else { return nil }
        if c.kind == .track { return inspector.info[c.id] }
        return stream?.id == c.id ? stream?.tech : nil
    }

    /// A stream takes a few seconds to deliver its format. While the engine is loading,
    /// its player still holds the previous stream: `playing` waits for the new one.
    private func readTech() async {
        guard let c = engine.current else { return }
        if c.kind == .track { inspector.inspect([c]); return }
        guard playing else { return }
        for _ in 0..<12 {
            if let item = engine.player.currentItem, let t = await TrackTech.stream(of: item) {
                if Task.isCancelled { return }
                stream = (c.id, t)
                if t.bitrate > 0 { return }
            }
            do { try await Task.sleep(for: .seconds(1)) } catch { return }
        }
    }
}

extension TrackTech {
    /// Format and bitrate of a stream being played (radio, episode), as on Mac.
    @MainActor static func stream(of item: AVPlayerItem) async -> TrackTech? {
        var t = TrackTech(duration: 0, codec: "", sampleRate: 0, bits: 0, bitrate: 0)
        let track = item.tracks.compactMap { $0.assetTrack }.first
        if let f = (try? await track?.load(.formatDescriptions))?.first {
            t.codec = codec(forSubtype: CMFormatDescriptionGetMediaSubType(f)) ?? ""
            if let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(f)?.pointee { t.sampleRate = asbd.mSampleRate }
        }
        // Not observedBitrate: it is the speed of the network, not the bitrate of the stream.
        if let b = item.accessLog()?.events.last?.indicatedBitrate, b > 0 { t.bitrate = b }
        if t.bitrate == 0, let r = try? await track?.load(.estimatedDataRate), r > 0 { t.bitrate = Double(r) }
        guard !t.codec.isEmpty || t.bitrate > 0 else { return nil }
        return t
    }
}

// MARK: - Panel

/// Raised front panel: photo texture lit from above, with a beveled edge.
private struct DeckPanel: View {
    let palette: DeckPalette
    let screws: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        SkinPicture.image(palette.texture).resizable()
            .overlay(LinearGradient(colors: [.white.opacity(0.18), .clear, .black.opacity(0.18)], startPoint: .top, endPoint: .bottom))
            .clipShape(shape)
            .overlay(shape.strokeBorder(LinearGradient(colors: [palette.edgeLight, palette.edgeDark],
                                                       startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1.5))
            .overlay { if screws { PanelScrews() } }
            .shadow(color: .black.opacity(0.45), radius: 10, y: 6)
            .accessibilityHidden(true)
    }
}

/// Four screws in the corners of a metal panel.
private struct PanelScrews: View {
    private let inset: CGFloat = 11

    var body: some View {
        GeometryReader { geo in
            ForEach(0..<4, id: \.self) { i in
                Circle()
                    .fill(RadialGradient(colors: [Color(white: 0.92), Color(white: 0.45)], center: .topLeading, startRadius: 0, endRadius: 8))
                    .overlay(Rectangle().fill(Color(white: 0.3)).frame(width: 7, height: 1.2).rotationEffect(.degrees(Double(i) * 35 + 20)))
                    .overlay(Circle().strokeBorder(.black.opacity(0.35), lineWidth: 0.6))
                    .frame(width: 10, height: 10)
                    .position(x: i % 2 == 0 ? inset : geo.size.width - inset, y: i < 2 ? inset : geo.size.height - inset)
            }
        }
    }
}

/// Striped title bar, in the style of old windows.
private struct TitleStrip: View {
    let palette: DeckPalette

    var body: some View {
        HStack(spacing: 8) {
            stripes
            Text(verbatim: "PLAYER").font(.system(size: 11, weight: .heavy, design: .monospaced)).tracking(3)
                .foregroundStyle(palette.ink).fixedSize()
            stripes
        }
        .frame(height: 12)
        .accessibilityHidden(true)
    }

    private var stripes: some View {
        VStack(spacing: 2) {
            ForEach(0..<3, id: \.self) { _ in Rectangle().fill(palette.edgeLight.opacity(0.6)).frame(height: 1) }
        }
    }
}

// MARK: - Displays

/// Liquid crystal (or fluorescent) display, sunk into the panel.
private struct LCDBox<Content: View>: View {
    let palette: DeckPalette
    @ViewBuilder let content: Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 4)
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(shape.fill(palette.display))
            .clipShape(shape)
            .overlay(shape.strokeBorder(LinearGradient(colors: [palette.edgeDark, palette.edgeLight.opacity(0.6)],
                                                       startPoint: .top, endPoint: .bottom), lineWidth: 1).allowsHitTesting(false))
    }
}

/// Text that scrolls when it is too long, like on the displays of the past.
/// With Reduce Motion it stays still, cut at the end.
private struct Marquee: View {
    let text: String
    let color: Color
    private let maxSize: CGFloat
    @ScaledMetric private var scaled: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(text: String, size: CGFloat, color: Color) {
        self.text = text
        self.color = color
        maxSize = size * 1.3
        _scaled = ScaledMetric(wrappedValue: size, relativeTo: .body)
    }

    var body: some View {
        let size = min(scaled, maxSize)
        GeometryReader { geo in
            let font = UIFont.monospacedSystemFont(ofSize: size, weight: .semibold)
            let width = ceil((text as NSString).size(withAttributes: [.font: font]).width)
            let gap: CGFloat = 40
            Group {
                if width <= geo.size.width || reduceMotion {
                    Text(text)
                } else {
                    TimelineView(.animation(minimumInterval: 1 / 30)) { ctx in
                        let shift = CGFloat((ctx.date.timeIntervalSinceReferenceDate * 32).truncatingRemainder(dividingBy: Double(width + gap)))
                        HStack(spacing: gap) {
                            Text(text)
                            Text(text)
                        }
                        .fixedSize()
                        .offset(x: -shift)
                    }
                }
            }
            .font(Font(font))
            .foregroundStyle(color)
            .lineLimit(1)
            .frame(width: geo.size.width, height: geo.size.height, alignment: .leading)
            .clipped()
        }
        .frame(height: size * 1.4)
        .accessibilityElement()
        .accessibilityLabel(text)
    }
}

/// Playback time in large digits, with the unlit segments in the background.
/// A live radio has no time to show: the display says so instead.
private struct LCDClock: View {
    @EnvironmentObject private var engine: AudioEngine
    @ObservedObject var clock: PlaybackClock
    let palette: DeckPalette
    let size: CGFloat

    var body: some View {
        let value = engine.isLive ? String(localized: "DIRECT") : padded(formatTime(clock.position))
        ZStack(alignment: .trailing) {
            if !engine.isLive {
                Text(String(value.map { $0.isNumber ? "8" : $0 })).foregroundStyle(palette.lcd.opacity(0.09))
            }
            Text(value).foregroundStyle(palette.lcd)
                .shadow(color: palette.lcd.opacity(0.6), radius: 4)
                .opacity(engine.isPlaying ? 1 : 0.45) // When paused, the digits fade.
        }
        .font(.system(size: size, weight: .bold, design: .monospaced))
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .accessibilityHidden(true)
    }

    private func padded(_ s: String) -> String { s.count == 4 ? "0" + s : s }
}

/// A small display with its unit engraved next to it.
private struct LCDField: View {
    let palette: DeckPalette
    let value: String
    let unit: String

    var body: some View {
        HStack(spacing: 4) {
            LCDBox(palette: palette) {
                Text(value).font(.system(size: 13, weight: .semibold, design: .monospaced)).foregroundStyle(palette.lcd)
                    .lineLimit(1).minimumScaleFactor(0.6)
                    .frame(maxWidth: .infinity, alignment: .trailing).padding(.horizontal, 4)
            }
            .frame(width: 44, height: 22)
            Text(verbatim: unit).font(.system(size: 11, weight: .bold, design: .monospaced)).foregroundStyle(palette.ink)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct LiveLight: View {
    let palette: DeckPalette

    var body: some View {
        Text("EN DIRECT")
            .font(.system(size: 11, weight: .heavy, design: .monospaced))
            .padding(.horizontal, 6).padding(.vertical, 3)
            .background(RoundedRectangle(cornerRadius: 3).fill(palette.accent))
            .foregroundStyle(.black)
            .fixedSize()
    }
}

/// Bar spectrum, green to red, with peaks that fall back down (iOS gives no real spectrum to read).
struct SkinSpectrum: View {
    let active: Bool
    /// False with Reduce Motion: the bars keep still.
    let moving: Bool
    var bars = 19
    var segment: CGFloat = 4
    var interval = 1.0 / 30

    private static let colors = [rgb(0x1FBF3F), rgb(0x8FE33A), rgb(0xE8D43A), rgb(0xF08A2A), rgb(0xE8382A)]

    var body: some View {
        TimelineView(.animation(minimumInterval: interval, paused: !active || !moving)) { ctx in
            let t = moving ? ctx.date.timeIntervalSinceReferenceDate : 0
            Canvas { g, size in
                let colors = Self.colors
                let w = size.width / CGFloat(bars)
                for i in 0..<bars {
                    let x = Double(i)
                    let a = sin(t * 2.7 + x * 0.61), b = sin(t * 4.3 + x * 1.37), c = sin(t * 1.3 + x * 0.23)
                    let level = active ? min(1, 0.1 + abs(a * 0.5 + b * 0.35 + c * 0.3) * 0.95) : 0.04
                    let h = max(segment, CGFloat(level) * size.height)
                    var y = size.height - segment
                    while y >= size.height - h {
                        let f = Double(1 - y / size.height)
                        let color = colors[min(colors.count - 1, Int(f * Double(colors.count)))]
                        g.fill(Path(CGRect(x: CGFloat(i) * w + 0.5, y: y, width: w - 1, height: segment - 1)), with: .color(color))
                        y -= segment
                    }
                    guard active else { continue }
                    let peak = max(h, CGFloat(abs(sin(t * 0.9 + x * 0.4))) * size.height * 0.9)
                    g.fill(Path(CGRect(x: CGFloat(i) * w + 0.5, y: size.height - peak, width: w - 1, height: 1.5)),
                           with: .color(Color(white: 0.75)))
                }
            }
        }
    }
}

/// A needle meter behind its glass, warmly lit while playing.
struct VUMeter: View {
    let active: Bool
    /// False with Reduce Motion: the needle keeps still.
    let moving: Bool
    let channel: Int
    var corner: CGFloat = 5
    var interval = 1.0 / 30

    var body: some View {
        TimelineView(.animation(minimumInterval: interval, paused: !active || !moving)) { ctx in
            VUDial(level: active ? (moving ? Self.level(ctx.date.timeIntervalSinceReferenceDate, channel: channel) : 0.55) : 0)
        }
        .clipShape(RoundedRectangle(cornerRadius: corner))
        .overlay(RoundedRectangle(cornerRadius: corner).strokeBorder(.black.opacity(0.55), lineWidth: 1.5))
        .shadow(color: rgb(0xFFB347).opacity(active ? 0.55 : 0), radius: 8)
    }

    /// A lively level between 0 and 1, different for each channel (iOS gives no real level to read).
    private static func level(_ t: Double, channel: Int) -> Double {
        let c = Double(channel)
        return min(1, max(0, 0.55 + 0.18 * sin(t * 6.1 + c * 1.7) + 0.12 * sin(t * 13.7 + c) + 0.08 * sin(t * 2.3 + c * 2.3)))
    }
}

// MARK: - Keys

/// Previous, play and next as real keys: beveled for Retro 2000, round and metallic for Hi-fi 80.
private struct DeckKeys<Accessories: View>: View {
    @EnvironmentObject private var engine: AudioEngine
    let palette: DeckPalette
    let round: Bool
    @ViewBuilder let accessories: Accessories

    var body: some View {
        let episode = engine.current?.kind == .episode
        HStack(spacing: round ? 10 : 4) {
            Button { episode ? engine.skip(-15) : engine.previous() } label: {
                Image(systemName: episode ? "gobackward.15" : "backward.end.fill")
            }
            .buttonStyle(style(size: 48))
            .accessibilityLabel(episode ? "Reculer de 15 secondes" : "Précédent")
            Button { engine.togglePlay() } label: {
                if engine.isLoading { ProgressView().tint(palette.symbol) }
                else { Image(systemName: engine.isPlaying ? (engine.isLive ? "stop.fill" : "pause.fill") : "play.fill") }
            }
            .buttonStyle(style(size: round ? 60 : 48, highlighted: true))
            .accessibilityLabel(engine.isPlaying ? "Pause" : "Écouter")
            Button { episode ? engine.skip(30) : engine.next() } label: {
                Image(systemName: episode ? "goforward.30" : "forward.end.fill")
            }
            .buttonStyle(style(size: 48))
            .accessibilityLabel(episode ? "Avancer de 30 secondes" : "Suivant")
            if round { Spacer(minLength: 0) }
            HStack(spacing: 0) { accessories }.foregroundStyle(palette.ink)
        }
    }

    private func style(size: CGFloat, highlighted: Bool = false) -> DeckKeyStyle {
        DeckKeyStyle(palette: palette, round: round, size: size, highlighted: highlighted)
    }
}

private struct DeckKeyStyle: ButtonStyle {
    let palette: DeckPalette
    let round: Bool
    let size: CGFloat
    let highlighted: Bool

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        let fill = LinearGradient(colors: pressed ? [palette.buttonBottom, palette.buttonTop] : [palette.buttonTop, palette.buttonBottom],
                                  startPoint: .top, endPoint: .bottom)
        let edge = LinearGradient(colors: pressed ? [palette.edgeDark, palette.edgeLight] : [palette.edgeLight, palette.edgeDark],
                                  startPoint: .topLeading, endPoint: .bottomTrailing)
        configuration.label
            .font(.system(size: size * 0.38, weight: .bold))
            .foregroundStyle(highlighted ? palette.accent : palette.symbol)
            .frame(maxWidth: round ? size : .infinity)
            .frame(height: size)
            .background {
                if round {
                    Circle().fill(fill).overlay(Circle().strokeBorder(edge, lineWidth: 1.5))
                        .shadow(color: .black.opacity(pressed ? 0.15 : 0.4), radius: pressed ? 1 : 3, y: pressed ? 1 : 3)
                } else {
                    RoundedRectangle(cornerRadius: 3).fill(fill)
                        .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(edge, lineWidth: 1.5))
                }
            }
            .contentShape(Rectangle())
    }
}

// MARK: - Playlist

/// The green list of Retro 2000: the current album or queue, or your stations when listening to the radio.
/// A tap plays the line.
private struct DeckPlaylist: View {
    @EnvironmentObject private var engine: AudioEngine
    let palette: DeckPalette

    private var current: Int? {
        engine.isLive ? engine.stations.firstIndex { $0.url == engine.station?.url } : engine.queueIndex
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    if engine.isLive {
                        ForEach(Array(engine.stations.enumerated()), id: \.offset) { i, s in
                            line(i, title: s.cleanTitle, detail: "") { engine.play(s) }
                        }
                    } else {
                        ForEach(Array(engine.queue.enumerated()), id: \.offset) { i, item in
                            line(i, title: item.title, detail: item.duration.map(formatTime) ?? "") { engine.jump(to: i) }
                        }
                    }
                }
                .padding(4)
            }
            .onAppear { if let current { proxy.scrollTo(current, anchor: .center) } }
            .onChange(of: current) { _, i in
                if let i { withAnimation { proxy.scrollTo(i, anchor: .center) } }
            }
        }
    }

    private func line(_ i: Int, title: String, detail: String, action: @escaping () -> Void) -> some View {
        let isCurrent = i == current
        return HStack(spacing: 6) {
            Text(verbatim: "\(i + 1). \(title)").lineLimit(1)
            Spacer(minLength: 4)
            Text(verbatim: detail)
        }
        .scaledFont(size: 14, weight: isCurrent ? .bold : .regular, design: .monospaced, maxScale: 1.4)
        .foregroundStyle(isCurrent ? .white : palette.lcd)
        .padding(.horizontal, 8)
        .frame(minHeight: 38)
        .background(isCurrent ? palette.lcd.opacity(0.22) : .clear)
        // Tapping the line being played must not start it over.
        .tappableRow { if !isCurrent { action() } }
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
        .id(i)
    }
}

// MARK: - Small versions

/// The theme's display or meter, for the mini player and the gallery in Settings.
struct DeckEmblem: View {
    let skin: PlayerSkin
    let palette: DeckPalette
    let active: Bool
    let moving: Bool

    var body: some View {
        // Fewer frames than in the full player: the mini player is almost always on screen.
        if skin == .hifi {
            VUMeter(active: active, moving: moving, channel: 0, corner: 3, interval: 1 / 15)
        } else {
            LCDBox(palette: palette) {
                SkinSpectrum(active: active, moving: moving, bars: 8, segment: 3, interval: 1 / 15).padding(4)
            }
        }
    }
}

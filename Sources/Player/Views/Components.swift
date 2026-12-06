import SwiftUI

// MARK: - Fenêtre translucide

struct VisualEffect: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .underWindowBackground
    var blending: NSVisualEffectView.BlendingMode = .behindWindow

    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.state = .active
        v.material = material
        v.blendingMode = blending
        return v
    }

    func updateNSView(_ v: NSVisualEffectView, context: Context) {
        v.material = material
        v.blendingMode = blending
    }
}

/// Donne accès à la NSWindow qui contient la vue.
struct WindowConfigurator: NSViewRepresentable {
    var configure: (NSWindow) -> Void

    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        DispatchQueue.main.async { if let w = v.window { configure(w) } }
        return v
    }

    func updateNSView(_ v: NSView, context: Context) {
        DispatchQueue.main.async { if let w = v.window { configure(w) } }
    }
}

/// Fond flouté dont l'opacité se règle dans les Réglages.
struct TranslucentBackground: View {
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        ZStack {
            VisualEffect(material: .underWindowBackground)
            Color(nsColor: .windowBackgroundColor).opacity(settings.opacity)
        }
        .ignoresSafeArea()
        .background(WindowConfigurator { w in
            w.isOpaque = false
            w.backgroundColor = .clear
        })
    }
}

// MARK: - Boutons

/// Bouton icône discret, qui s'éclaire au survol.
struct IconButton: View {
    let symbol: String
    var size: CGFloat = 14
    var help: String = ""
    var active = false
    var tint: Color? = nil
    let action: () -> Void
    @ViewState var hover = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .medium))
                .foregroundStyle(style)
                .frame(width: size * 2.1, height: size * 2.1)
                .background(Circle().fill(Color.primary.opacity(hover ? 0.09 : 0)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hover = h } }
        .help(help.loc)
    }

    private var style: AnyShapeStyle {
        if active { return AnyShapeStyle(tint ?? Theme.accent) }
        if let tint { return AnyShapeStyle(tint.opacity(hover ? 1 : 0.85)) }
        return hover ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary)
    }
}

/// Gros bouton rond lecture / pause.
struct PlayButton: View {
    @EnvironmentObject private var engine: AudioEngine
    var size: CGFloat = 38
    @ViewState var hover = false

    var body: some View {
        Button { engine.togglePlay() } label: {
            ZStack {
                Circle().fill(Theme.accent.gradient)
                    .shadow(color: Theme.accent.opacity(hover ? 0.55 : 0.3), radius: hover ? 10 : 5, y: 2)
                if engine.isLoading && engine.isPlaying {
                    ProgressView().controlSize(.small).environment(\.colorScheme, .dark)
                } else {
                    Image(systemName: symbol)
                        .font(.system(size: size * 0.36, weight: .bold))
                        .foregroundStyle(.white)
                        .offset(x: symbol == "play.fill" ? size * 0.03 : 0)
                }
            }
            .frame(width: size, height: size)
            .scaleEffect(hover ? 1.06 : 1)
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(.spring(duration: 0.25)) { hover = h } }
        .help(engine.isPlaying ? (engine.isLive ? "Arrêter" : "Pause") : "Lecture")
    }

    private var symbol: String {
        engine.isPlaying ? (engine.isLive ? "stop.fill" : "pause.fill") : "play.fill"
    }
}

/// Précédent, lecture, suivant (et sauts de 15 / 30 s pour les podcasts).
struct TransportControls: View {
    @EnvironmentObject private var engine: AudioEngine
    var large = false

    var body: some View {
        let s: CGFloat = large ? 20 : 14
        HStack(spacing: large ? 22 : 10) {
            if engine.current?.kind == .episode {
                IconButton(symbol: "gobackward.15", size: s * 0.9, help: "Reculer de 15 secondes") { engine.skip(-15) }
            }
            IconButton(symbol: "backward.fill", size: s, help: engine.isLive ? "Radio précédente" : "Précédent") { engine.previous() }
            PlayButton(size: large ? 64 : 38)
            IconButton(symbol: "forward.fill", size: s, help: engine.isLive ? "Radio suivante" : "Suivant") { engine.next() }
            if engine.current?.kind == .episode {
                IconButton(symbol: "goforward.30", size: s * 0.9, help: "Avancer de 30 secondes") { engine.skip(30) }
            }
        }
    }
}

/// Barre fine (volume, progression) qui s'épaissit au survol.
struct ThinSlider: View {
    var value: Double
    var range: ClosedRange<Double> = 0...1
    var onChange: (Double) -> Void
    var onCommit: (Double) -> Void = { _ in }
    @ViewState var hover = false
    @ViewState var dragging = false

    var body: some View {
        GeometryReader { geo in
            let span = max(0.0001, range.upperBound - range.lowerBound)
            let f = CGFloat(min(1, max(0, (value - range.lowerBound) / span)))
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.14))
                Capsule().fill(hover || dragging ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Color.primary.opacity(0.55)))
                    .frame(width: max(0, geo.size.width * f))
                if hover || dragging {
                    Circle().fill(.white).shadow(radius: 1.5).frame(width: 11, height: 11)
                        .offset(x: max(0, geo.size.width * f - 5.5))
                }
            }
            .frame(height: hover || dragging ? 5 : 3.5)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { v in
                    dragging = true
                    onChange(range.lowerBound + Double(min(1, max(0, v.location.x / max(1, geo.size.width)))) * span)
                }
                .onEnded { v in
                    dragging = false
                    onCommit(range.lowerBound + Double(min(1, max(0, v.location.x / max(1, geo.size.width)))) * span)
                })
        }
        .frame(height: 14)
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hover = h } }
    }
}

struct VolumeControl: View {
    @EnvironmentObject private var engine: AudioEngine
    var width: CGFloat = 90
    @ViewState var before: Float = 0.8

    var body: some View {
        HStack(spacing: 4) {
            IconButton(symbol: icon, size: 12, help: engine.volume == 0 ? "Remettre le son" : "Couper le son") {
                if engine.volume > 0 { before = engine.volume; engine.volume = 0 } else { engine.volume = max(0.2, before) }
            }
            ThinSlider(value: Double(engine.volume)) { engine.volume = Float($0) }
                .frame(width: width)
        }
    }

    private var icon: String {
        switch engine.volume {
        case 0: return "speaker.slash.fill"
        case ..<0.35: return "speaker.wave.1.fill"
        case ..<0.7: return "speaker.wave.2.fill"
        default: return "speaker.wave.3.fill"
        }
    }
}

/// Progression des albums et podcasts.
struct Scrubber: View {
    @EnvironmentObject private var engine: AudioEngine
    var body: some View { ScrubberBar(engine: engine, clock: engine.clock) }
}

struct ScrubberBar: View {
    @ObservedObject var engine: AudioEngine
    @ObservedObject var clock: PlaybackClock
    @ViewState var drag: Double? = nil

    var body: some View {
        HStack(spacing: 8) {
            Text(formatTime(drag ?? clock.position))
                .font(.system(size: 10, weight: .medium).monospacedDigit()).foregroundStyle(.secondary)
                .frame(width: 44, alignment: .trailing)
            ThinSlider(value: drag ?? clock.position, range: 0...max(1, engine.duration),
                       onChange: { drag = $0 }, onCommit: { engine.seek(to: $0); drag = nil })
            Text(formatTime(engine.duration))
                .font(.system(size: 10, weight: .medium).monospacedDigit()).foregroundStyle(.secondary)
                .frame(width: 44, alignment: .leading)
        }
    }
}

struct LiveBadge: View {
    var body: some View {
        Text("DIRECT")
            .font(.system(size: 8.5, weight: .heavy)).tracking(0.6)
            .padding(.horizontal, 5).padding(.vertical, 2)
            .background(Capsule().fill(Theme.accent))
            .foregroundStyle(.white)
    }
}

/// Spectre animé, au rythme de la lecture.
struct Visualizer: View {
    var active: Bool
    var bars = 32
    var color: Color = Theme.accent

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !active)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            Canvas { g, size in
                let w = size.width / CGFloat(bars)
                for i in 0..<bars {
                    let x = Double(i)
                    let a = sin(t * 2.3 + x * 0.55), b = sin(t * 3.9 + x * 1.27), c = sin(t * 1.1 + x * 0.21)
                    let level = active ? min(1, 0.12 + abs(a * 0.5 + b * 0.32 + c * 0.28) * 0.95) : 0.05
                    let h = max(3, CGFloat(level) * size.height)
                    let rect = CGRect(x: CGFloat(i) * w + w * 0.18, y: size.height - h, width: w * 0.64, height: h)
                    g.fill(Path(roundedRect: rect, cornerRadius: w * 0.32), with: .color(color.opacity(0.45 + 0.55 * level)))
                }
            }
        }
    }
}

// MARK: - Vignettes

/// Vignette commune aux stations, albums et podcasts.
struct Tile<Art: View, Accessory: View>: View {
    var title: String
    var subtitle: String
    var highlighted: Bool
    var playing: Bool
    var loading: Bool
    var hover: Bool
    var art: Art
    var accessory: Accessory

    init(title: String, subtitle: String, highlighted: Bool = false, playing: Bool = false, loading: Bool = false,
         hover: Bool = false, @ViewBuilder art: () -> Art, @ViewBuilder accessory: () -> Accessory) {
        self.title = title; self.subtitle = subtitle; self.highlighted = highlighted
        self.playing = playing; self.loading = loading; self.hover = hover
        self.art = art(); self.accessory = accessory()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            art
                .aspectRatio(1, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
                }
                .overlay {
                    if hover || playing {
                        ZStack {
                            Color.black.opacity(hover ? 0.28 : 0)
                            Image(systemName: playing ? (loading ? "ellipsis" : "waveform") : "play.fill")
                                .symbolEffect(.variableColor.iterative, isActive: playing && !loading)
                                .font(.system(size: 17, weight: .bold)).foregroundStyle(.white)
                                .frame(width: 42, height: 42)
                                .background(Circle().fill(Theme.accent.opacity(playing ? 1 : 0.92)))
                                .shadow(color: .black.opacity(0.3), radius: 6, y: 2)
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                }
                .overlay(alignment: .topTrailing) { accessory.padding(7) }
                .overlay {
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .strokeBorder(highlighted ? Theme.accent : .clear, lineWidth: 2.5).padding(-4)
                }
                .shadow(color: .black.opacity(hover ? 0.28 : 0.14), radius: hover ? 14 : 7, y: hover ? 7 : 3)
                .scaleEffect(hover ? 1.025 : 1)
            Text(title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
            Text(subtitle).font(.system(size: 11.5)).foregroundStyle(.secondary).lineLimit(1)
        }
    }
}

extension Tile where Accessory == EmptyView {
    init(title: String, subtitle: String, highlighted: Bool = false, playing: Bool = false, loading: Bool = false,
         hover: Bool = false, @ViewBuilder art: () -> Art) {
        self.init(title: title, subtitle: subtitle, highlighted: highlighted, playing: playing, loading: loading,
                  hover: hover, art: art, accessory: { EmptyView() })
    }
}

/// Petite étoile ronde posée sur une vignette.
struct StarBadge: View {
    var on: Bool
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: on ? "star.fill" : "star")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(on ? Color.yellow : .white)
                .frame(width: 24, height: 24)
                .background(Circle().fill(.black.opacity(0.45)))
        }
        .buttonStyle(.plain)
        .help(on ? "Retirer des favoris" : "Ajouter aux favoris")
    }
}

/// Logo de radio : posé sur la couleur de son propre fond, et jamais agrandi au point d'être pixelisé.
struct LogoImage: View {
    let image: NSImage

    var body: some View {
        GeometryReader { g in
            let side = max(image.size.width, image.size.height, 1)
            let box = min(g.size.width, g.size.height)
            let fit = min(box * 0.92, side * 2)
            ZStack {
                Color(nsColor: image.edgeColor)
                Image(nsImage: image).resizable().interpolation(.high).antialiased(true).scaledToFit()
                    .frame(width: fit, height: fit)
            }
            .frame(width: g.size.width, height: g.size.height)
        }
    }
}

extension NSImage {
    /// Couleur du coin du logo, pour prolonger son fond (blanc s'il est transparent).
    var edgeColor: NSColor {
        guard let tiff = tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
              rep.pixelsWide > 2, rep.pixelsHigh > 2,
              let c = rep.colorAt(x: 1, y: 1)?.usingColorSpace(.sRGB), c.alphaComponent > 0.9 else { return .white }
        return c
    }
}

struct StationArtwork: View {
    let station: Station
    @ViewState var image: NSImage? = nil

    var body: some View {
        ZStack {
            if let image {
                LogoImage(image: image)
            } else {
                Placeholder(text: station.shortTitle, seed: station.group)
            }
        }
        .task(id: station.image) { image = await Artwork.shared.image(for: station) }
    }
}

/// Image distante ou locale (pochette d'album, de podcast).
struct RemoteArtwork: View {
    let url: String?
    let fallback: String
    @ViewState var image: NSImage? = nil

    var body: some View {
        ZStack {
            if let image {
                Image(nsImage: image).resizable().scaledToFill()
            } else {
                Placeholder(text: fallback, seed: fallback)
            }
        }
        .task(id: url) { image = nil; if let url { image = await Artwork.shared.remote(url) } }
    }
}

struct Placeholder: View {
    let text: String
    let seed: String
    private static let colors: [Color] = [
        Color(red: 0.98, green: 0.24, blue: 0.36), Color(red: 1.0, green: 0.58, blue: 0.10),
        Color(red: 0.16, green: 0.66, blue: 0.78), Color(red: 0.42, green: 0.36, blue: 0.92),
        Color(red: 0.20, green: 0.74, blue: 0.42), Color(red: 0.74, green: 0.34, blue: 0.92)
    ]

    var body: some View {
        let c = Self.colors[Int(seed.unicodeScalars.reduce(UInt32(0)) { $0 &+ $1.value } % UInt32(Self.colors.count))]
        GeometryReader { geo in
            ZStack {
                LinearGradient(colors: [c, c.opacity(0.6)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    .background(Color.black)
                Text(text)
                    .font(.system(size: max(11, geo.size.width * (text.count > 12 ? 0.11 : 0.16)), weight: .heavy, design: .rounded))
                    .foregroundStyle(.white).multilineTextAlignment(.center).minimumScaleFactor(0.5)
                    .padding(geo.size.width * 0.09)
                    .frame(width: geo.size.width, height: geo.size.height)
            }
        }
    }
}

struct Notice: View {
    let text: String
    var symbol: String? = nil
    var body: some View {
        VStack(spacing: 10) {
            if let symbol { Image(systemName: symbol).font(.system(size: 34, weight: .light)).foregroundStyle(.tertiary) }
            Text(text.loc).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity).padding(.top, 60).padding(.horizontal, 40)
    }
}

struct SectionTitle: View {
    let text: String
    var big = false
    var body: some View {
        Text(text.loc)
            .font(big ? .system(size: 22, weight: .bold) : .system(size: 15, weight: .semibold))
            .foregroundStyle(big ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
            .padding(.top, big ? 22 : 10)
    }
}

/// Liens de partage et vers Spotify / Apple Music de ce qui joue.
enum Sharing {
    @MainActor
    static func text(_ e: AudioEngine) -> String? {
        guard let c = e.current else { return nil }
        if let t = e.track {
            var s = c.kind == .radio ? String(localized: "🎧 J'écoute « \(t.title) » de \(t.artist) sur \(c.title)")
                : String(localized: "🎧 J'écoute « \(t.title) » de \(t.artist)")
            if let u = t.spotifyURL { s += "\nSpotify : \(u.absoluteString)" }
            if let u = t.appleMusicURL { s += "\nApple Music : \(u.absoluteString)" }
            return s
        }
        switch c.kind {
        case .radio: return String(localized: "📻 J'écoute \(c.title) en direct : \(c.streamURL)")
        case .episode: return String(localized: "🎙️ J'écoute « \(c.title) » (\(c.subtitle)) : \(c.streamURL)")
        case .track:
            let q = "\(c.subtitle.components(separatedBy: " · ").first ?? "") \(c.title)"
            return String(localized: "🎧 J'écoute « \(c.title) » de \(c.subtitle)") + (Links.spotify(q).map { "\nSpotify : \($0.absoluteString)" } ?? "")
        }
    }
}

struct ShareButton: View {
    @EnvironmentObject private var engine: AudioEngine
    var size: CGFloat = 13
    @ViewState var hover = false

    var body: some View {
        if let text = Sharing.text(engine) {
            ShareLink(item: text) {
                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: size, weight: .medium))
                    .foregroundStyle(hover ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
                    .frame(width: size * 2.1, height: size * 2.1)
                    .background(Circle().fill(Color.primary.opacity(hover ? 0.09 : 0)))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .onHover { hover = $0 }
            .help("Partager (Messages, WhatsApp, Slack, Discord…)")
        }
    }
}

/// Icônes des apps Spotify et Musique installées sur le Mac (rien n'est redessiné).
@MainActor
enum ServiceApps {
    static let spotifyID = "com.spotify.client"
    static let musicID = "com.apple.Music"
    private static var cache: [String: NSImage] = [:]

    static func icon(_ bundleID: String) -> NSImage? {
        if let img = cache[bundleID] { return img }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
        let img = NSWorkspace.shared.icon(forFile: url.path)
        cache[bundleID] = img
        return img
    }

    static func installed(_ bundleID: String) -> Bool {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) != nil
    }

    /// Ouvre la recherche dans l'app si elle est installée, sinon sur le web.
    static func openSpotify(_ query: String) {
        let q = query.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? ""
        if installed(spotifyID), let u = URL(string: "spotify:search:" + q) { NSWorkspace.shared.open(u) }
        else if let u = Links.spotify(query) { NSWorkspace.shared.open(u) }
    }

    static func openAppleMusic(_ query: String) {
        let q = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        if installed(musicID), let u = URL(string: "music://music.apple.com/fr/search?term=" + q) { NSWorkspace.shared.open(u) }
        else if let u = Links.appleMusic(query) { NSWorkspace.shared.open(u) }
    }
}

struct ServiceButton: View {
    let bundleID: String
    let name: String
    let color: Color
    var size: CGFloat
    let enabled: Bool
    let action: () -> Void
    @ViewState var hover = false

    var body: some View {
        Button(action: action) {
            Group {
                if let icon = ServiceApps.icon(bundleID) {
                    Image(nsImage: icon).resizable().interpolation(.high).frame(width: size * 1.55, height: size * 1.55)
                } else {
                    Text(name).font(.system(size: size * 0.72, weight: .bold)).foregroundStyle(.white)
                        .padding(.horizontal, 6).padding(.vertical, 3)
                        .background(Capsule().fill(color))
                }
            }
            .frame(minWidth: size * 2.1, minHeight: size * 2.1)
            .background(Circle().fill(Color.primary.opacity(hover && enabled ? 0.09 : 0)))
            .scaleEffect(hover && enabled ? 1.08 : 1)
            .opacity(enabled ? 1 : 0.35)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hover = h } }
        .help(enabled ? "Ouvrir dans \(name)" : "\(name) : disponible quand le titre en cours est connu")
    }
}

struct MusicLinkButtons: View {
    @EnvironmentObject private var engine: AudioEngine
    var size: CGFloat = 13

    var body: some View {
        if engine.current != nil {
            let q = query
            ServiceButton(bundleID: ServiceApps.spotifyID, name: "Spotify", color: Color(red: 0.11, green: 0.73, blue: 0.33),
                          size: size, enabled: q != nil) { if let q { ServiceApps.openSpotify(q) } }
            ServiceButton(bundleID: ServiceApps.musicID, name: "Apple Music", color: Color(red: 0.98, green: 0.24, blue: 0.36),
                          size: size, enabled: q != nil) { if let q { ServiceApps.openAppleMusic(q) } }
        }
    }

    /// Ce qu'on cherche : « artiste titre » du morceau en cours.
    private var query: String? {
        if let t = engine.track { return t.searchQuery }
        if let c = engine.current, c.kind == .track {
            return "\(c.subtitle.components(separatedBy: " · ").first ?? "") \(c.title)"
        }
        return nil
    }
}

struct FavoriteButton: View {
    @EnvironmentObject private var engine: AudioEngine
    @EnvironmentObject private var settings: AppSettings
    var size: CGFloat = 13

    var body: some View {
        if let s = engine.station {
            let on = settings.isFavorite(s)
            IconButton(symbol: on ? "star.fill" : "star", size: size, help: on ? "Retirer des favoris" : "Ajouter aux favoris",
                       active: on, tint: .yellow) { settings.toggleFavorite(s) }
        }
    }
}

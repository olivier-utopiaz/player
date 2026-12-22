import SwiftUI
import AVKit

/// Artwork of what is playing.
struct NowArtwork: View {
    @EnvironmentObject private var engine: AudioEngine

    var body: some View {
        ZStack {
            if let cover = engine.cover {
                if engine.track == nil && engine.isLive {
                    LogoImage(image: cover)
                } else {
                    Image(nsImage: cover).resizable().scaledToFill()
                }
            } else if let s = engine.station {
                StationArtwork(station: s)
            } else if let c = engine.current {
                Placeholder(text: c.title, seed: c.subtitle)
            } else {
                LinearGradient(colors: [Color.gray.opacity(0.5), Color.gray.opacity(0.25)], startPoint: .top, endPoint: .bottom)
                Image(systemName: "music.note").font(.system(size: 22, weight: .light)).foregroundStyle(.white.opacity(0.8))
            }
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

/// Blurred background taken from the artwork.
struct Backdrop: View {
    @EnvironmentObject private var engine: AudioEngine
    var blur: CGFloat = 80

    var body: some View {
        ZStack {
            Color.black
            if let cover = engine.cover {
                Image(nsImage: cover).resizable().scaledToFill()
                    .blur(radius: blur).saturation(1.5).opacity(0.85)
            } else {
                LinearGradient(colors: [Theme.accent.opacity(0.7), Color(red: 0.25, green: 0.1, blue: 0.4)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
            }
            Color.black.opacity(0.35)
        }
        .clipped()
    }
}

/// Transparent background that moves the window when dragged.
/// Entirely in SwiftUI, so it stays below the buttons and texts.
struct WindowDragBackground: View {
    final class DragState { var mouse = NSPoint.zero; var origin = NSPoint.zero; var window: NSWindow? }
    @ViewState var state = DragState()

    var body: some View {
        Color.black.opacity(0.001)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 1)
                .onChanged { _ in
                    let m = NSEvent.mouseLocation
                    if state.window == nil {
                        let n = NSWindow.windowNumber(at: m, belowWindowWithWindowNumber: 0)
                        state.window = NSApp.window(withWindowNumber: n)
                        state.mouse = m
                        state.origin = state.window?.frame.origin ?? .zero
                    }
                    guard let w = state.window, !w.styleMask.contains(.fullScreen) else { return }
                    w.setFrameOrigin(NSPoint(x: state.origin.x + m.x - state.mouse.x, y: state.origin.y + m.y - state.mouse.y))
                }
                .onEnded { _ in state.window = nil })
    }
}

@MainActor
struct NowLines {
    static func primary(_ e: AudioEngine) -> String {
        if let t = e.track { return t.title }
        return e.current?.title ?? "Rien en lecture".loc
    }

    static func secondary(_ e: AudioEngine) -> String {
        if let m = e.errorMessage { return m }
        guard let c = e.current else { return "Choisis une radio, un album ou un podcast".loc }
        if let t = e.track { return c.kind == .radio ? "\(t.artist) · \(c.title)" : t.artist }
        if let p = e.program { return "\(p) · \(c.title)" }
        if e.isLoading && e.isPlaying { return "Connexion…".loc }
        if c.kind == .radio { return e.isPlaying ? c.subtitle : String(localized: "Arrêtée · \(c.subtitle)") }
        return c.subtitle
    }

    static func links(_ e: AudioEngine) -> (URL?, URL?)? {
        if let t = e.track { return (t.spotifyURL, t.appleMusicURL) }
        if let c = e.current, c.kind == .track {
            let q = "\(c.subtitle.components(separatedBy: " · ").first ?? "") \(c.title)"
            return (Links.spotify(q), Links.appleMusic(q))
        }
        return nil
    }
}

// MARK: - Audio outputs: AirPlay and Chromecast

struct AirPlayButton: NSViewRepresentable {
    let player: AVPlayer

    func makeNSView(context: Context) -> AVRoutePickerView {
        let v = AVRoutePickerView()
        v.player = player
        v.isRoutePickerButtonBordered = false
        v.toolTip = "AirPlay : enceintes, Apple TV, HomePod".loc
        return v
    }

    func updateNSView(_ v: AVRoutePickerView, context: Context) { v.player = player }
}

struct CastButton: View {
    @EnvironmentObject private var cast: CastManager

    var body: some View {
        Menu {
            Section("Chromecast et Google Cast") {
                if cast.devices.isEmpty { Text("Recherche d'appareils sur le réseau…") }
                ForEach(cast.devices) { d in
                    Button {
                        if cast.active == d { cast.disconnect() } else { cast.connect(d) }
                    } label: {
                        if cast.active == d { Label(d.name, systemImage: "checkmark") } else { Text(d.name) }
                    }
                }
            }
            if cast.active != nil {
                Divider()
                Button("Revenir sur ce Mac") { cast.disconnect() }
            }
        } label: {
            Image(systemName: cast.active == nil ? "tv" : "tv.fill")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .tint(cast.active == nil ? .secondary : Theme.accent)
        .help(cast.active.map { String(localized: "Diffusion sur \($0.name)") } ?? "Diffuser sur un Chromecast".loc)
        .onAppear { cast.startDiscovery() }
    }
}

struct OutputButtons: View {
    @EnvironmentObject private var engine: AudioEngine
    var body: some View {
        HStack(spacing: 4) {
            AirPlayButton(player: engine.player).frame(width: 26, height: 26)
            CastButton().frame(height: 26)
        }
    }
}

/// "Playing on…" banner when the sound goes elsewhere.
struct CastBanner: View {
    @EnvironmentObject private var cast: CastManager
    var body: some View {
        if let d = cast.active {
            HStack(spacing: 6) {
                Image(systemName: "tv.fill")
                Text("Diffusion sur \(d.name)").lineLimit(1)
            }
            .font(.system(size: 11, weight: .semibold))
            .padding(.horizontal, 9).padding(.vertical, 4)
            .background(Capsule().fill(Theme.accent.opacity(0.9)))
            .foregroundStyle(.white)
        }
    }
}

// MARK: - Playback bar

struct NowPlayingBar: View {
    @EnvironmentObject private var engine: AudioEngine
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        HStack(spacing: 14) {
            Button { if engine.current != nil { openWindow(id: "player") } } label: {
                HStack(spacing: 11) {
                    NowArtwork()
                        .frame(width: 46, height: 46)
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .shadow(color: .black.opacity(0.25), radius: 4, y: 2)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            if engine.isLive && engine.isPlaying && !engine.isLoading { LiveBadge() }
                            Text(NowLines.primary(engine)).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                        }
                        Text(NowLines.secondary(engine))
                            .font(.system(size: 11.5))
                            .foregroundStyle(engine.errorMessage == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(Color.orange))
                            .lineLimit(1)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .frame(minWidth: 200, maxWidth: 330, alignment: .leading)
            .help("Ouvrir le grand lecteur")

            Spacer(minLength: 4)
            VStack(spacing: 2) {
                TransportControls()
                if !engine.isLive, engine.current != nil, engine.duration > 0 { Scrubber().frame(width: 380) }
            }
            Spacer(minLength: 4)

            HStack(spacing: 0) {
                CastBanner().padding(.trailing, 6)
                PodcastControls().padding(.horizontal, 4)
                FavoriteButton()
                ShareButton()
                MusicLinkButtons()
                OutputButtons().padding(.horizontal, 2)
                MoreActionsMenu().padding(.horizontal, 4)
                SleepTimerButton().padding(.horizontal, 2)
                AlarmButton()
                VolumeControl(width: 76).padding(.horizontal, 4)
                IconButton(symbol: "pip.enter", size: 13, help: "Mini lecteur") { openWindow(id: "mini") }
                IconButton(symbol: "party.popper", size: 13, help: "Mode soirée (plein écran)") { openWindow(id: "party") }
                IconButton(symbol: "arrow.up.left.and.arrow.down.right", size: 12, help: "Grand lecteur") {
                    if engine.current != nil { openWindow(id: "player") }
                }
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 70)
        .background(.regularMaterial)
        .overlay(alignment: .top) { Divider() }
    }
}

// MARK: - Window buttons (full screen, back)

struct WindowButtons: View {
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow
    let id: String
    @ViewState var fullScreen = false

    private var window: NSWindow? { NSApp.windows.first { $0.identifier?.rawValue.hasPrefix(id) == true } }

    private func toggleFullScreen() {
        guard let window else { return }
        // SwiftUI forbids full screen for a window sized by its content, and sets this again at each
        // update: it is allowed right before the switch.
        window.collectionBehavior.remove(.fullScreenNone)
        window.collectionBehavior.insert(.fullScreenPrimary)
        window.toggleFullScreen(nil)
    }

    private func isThisWindow(_ n: Notification) -> Bool {
        (n.object as? NSWindow)?.identifier?.rawValue.hasPrefix(id) == true
    }

    private func showMain() {
        dismissWindow(id: id)
        openWindow(id: "main")
    }

    /// Goes back to the main window once full screen has ended. The wait is not tied to this view:
    /// party mode removes its buttons when the pointer leaves the window.
    private func leaveFullScreenThenShowMain() {
        guard let window else { return }
        let center = NotificationCenter.default
        var observer: NSObjectProtocol?
        func stopWaiting() {
            if let o = observer { center.removeObserver(o) }
            observer = nil
        }
        observer = center.addObserver(forName: NSWindow.didExitFullScreenNotification, object: window, queue: .main) { _ in
            MainActor.assumeIsolated {
                stopWaiting()
                showMain()
            }
        }
        toggleFullScreen()
        // macOS ignores the request while the window is still entering full screen: a later exit is not for us.
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { stopWaiting() }
    }

    var body: some View {
        HStack(spacing: 2) {
            IconButton(symbol: fullScreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                       size: 13, help: fullScreen ? "Quitter le plein écran (revenir en fenêtre)" : "Plein écran") {
                toggleFullScreen()
            }
            IconButton(symbol: "macwindow", size: 13, help: "Revenir à la fenêtre principale") {
                if window?.styleMask.contains(.fullScreen) == true {
                    leaveFullScreenThenShowMain()
                } else {
                    showMain()
                }
            }
        }
        // Changing the theme in full screen creates these buttons again.
        .onAppear { fullScreen = window?.styleMask.contains(.fullScreen) == true }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didEnterFullScreenNotification)) { n in
            if isThisWindow(n) { fullScreen = true }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didExitFullScreenNotification)) { n in
            if isThisWindow(n) { fullScreen = false }
        }
    }
}

// MARK: - Full player

struct PlayerWindowView: View {
    @EnvironmentObject private var engine: AudioEngine
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var local: LocalLibrary
    @EnvironmentObject private var plex: PlexLibrary
    @EnvironmentObject private var store: StationStore
    @Environment(\.openWindow) private var openWindow

    @AppStorage("show-lyrics") private var showLyrics = false
    @ViewState var fullScreen = false
    /// Original style chosen in full screen: its large size waits for the return to a window.
    @ViewState var growLater = false

    private var showsQueue: Bool { engine.context != nil || engine.queue.count > 1 }
    /// Lyrics shown: only for an album track.
    private var lyricsOn: Bool { showLyrics && engine.current?.kind == .track }

    var body: some View {
        Group {
            if settings.skin == .standard {
                standard.frame(minWidth: 640, minHeight: 560)
            } else {
                SkinnedPlayerView(skin: settings.skin, fullScreen: fullScreen)
            }
        }
        .environment(\.colorScheme, .dark)
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willEnterFullScreenNotification)) { n in
            if isPlayer(n) { fullScreen = true }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willExitFullScreenNotification)) { n in
            if isPlayer(n) { fullScreen = false }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didExitFullScreenNotification)) { n in
            guard growLater, isPlayer(n) else { return }
            growLater = false
            if settings.skin == .standard { growWindow() }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { n in
            // Closed in full screen: it opens again as a window.
            if isPlayer(n) { fullScreen = false }
        }
        .onChange(of: settings.skin) { _, skin in
            guard skin == .standard else { return }
            // Also true while the window is leaving full screen.
            if playerWindow?.styleMask.contains(.fullScreen) == true { growLater = true } else { growWindow() }
        }
        .background(WindowConfigurator { w in
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            w.backgroundColor = .black
        })
    }

    private var playerWindow: NSWindow? {
        NSApp.windows.first { $0.identifier?.rawValue.hasPrefix("player") == true }
    }

    /// The notification comes from this window.
    private func isPlayer(_ n: Notification) -> Bool {
        (n.object as? NSWindow)?.identifier?.rawValue.hasPrefix("player") == true
    }

    /// Back to the original style: the window returns to its large size, keeping its top in place.
    private func growWindow() {
        guard let w = playerWindow else { return }
        var f = w.frame
        let size = NSSize(width: max(f.width, 1100), height: max(f.height, 880))
        f.origin.y += f.height - size.height
        f.size = size
        w.setFrame(f, display: true, animate: true)
    }

    /// The original player, in the artwork's colors.
    private var standard: some View {
        GeometryReader { geo in
            let suggestions = Recommender.suggestions(engine: engine, local: local, plex: plex, stations: store.stations)
            let showSuggestions = !suggestions.items.isEmpty && geo.size.height > 700
            // The artwork adapts to the window height, so that everything fits without overflowing.
            let reserved: CGFloat = 330 + (showSuggestions ? 215 : 0) + (settings.visualizer ? 40 : 0)
            let art = min(340, max(140, geo.size.height - reserved))

            VStack(spacing: 0) {
                ZStack {
                    CastBanner()
                    HStack(spacing: 2) {
                        Spacer()
                        if engine.current?.kind == .track {
                            IconButton(symbol: showLyrics ? "quote.bubble.fill" : "quote.bubble", size: 13,
                                       help: showLyrics ? "Masquer les paroles" : "Afficher les paroles", active: showLyrics) {
                                showLyrics.toggle()
                            }
                        }
                        SkinMenu()
                        IconButton(symbol: "party.popper", size: 13, help: "Mode soirée") { openWindow(id: "party") }
                        WindowButtons(id: "player")
                    }
                }
                .frame(height: 30)
                .padding(.horizontal, 16).padding(.top, 8)

                Spacer(minLength: 0)
                HStack(alignment: .center, spacing: 44) {
                    let wide = geo.size.width > 900
                    controls(art: art, lyricsInPlace: lyricsOn && !wide)
                    if wide && lyricsOn {
                        LyricsPanel().frame(width: min(440, geo.size.width * 0.38), height: min(art + 200, geo.size.height - reserved + 180))
                    } else if showsQueue && wide {
                        QueuePanel().frame(width: min(440, geo.size.width * 0.38), height: min(art + 200, geo.size.height - reserved + 180))
                    }
                }
                .padding(.horizontal, 34)
                Spacer(minLength: 0)

                if showSuggestions {
                    SuggestionsRow(title: suggestions.title, items: suggestions.items).padding(.bottom, 20)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .background {
            ZStack {
                Backdrop()
                WindowDragBackground()
            }
            .ignoresSafeArea()
        }
    }

    private func controls(art: CGFloat, lyricsInPlace: Bool = false) -> some View {
        VStack(spacing: 0) {
            if lyricsInPlace {
                // Narrow window: the lyrics take the place of the artwork.
                LyricsView(clock: engine.clock, fontSize: 20, alignment: .center)
                    .frame(width: 400, height: art)
                    .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.12),
                                                 .init(color: .black, location: 0.88), .init(color: .clear, location: 1)],
                                         startPoint: .top, endPoint: .bottom))
            } else {
                NowArtwork()
                    .frame(width: art, height: art)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .shadow(color: .black.opacity(0.45), radius: 30, y: 16)
                    .scaleEffect(engine.isPlaying ? 1 : 0.95)
                    .animation(.spring(duration: 0.45, bounce: 0.25), value: engine.isPlaying)
            }
            VStack(spacing: 5) {
                HStack(spacing: 6) {
                    if engine.isLive && engine.isPlaying && !engine.isLoading { LiveBadge() }
                    Text(NowLines.primary(engine)).font(.system(size: 22, weight: .bold)).lineLimit(2)
                }
                Text(NowLines.secondary(engine)).font(.system(size: 14))
                    .foregroundStyle(engine.errorMessage == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(Color.orange))
                    .lineLimit(2)
            }
            .multilineTextAlignment(.center)
            .padding(.top, 18)
            ChapterLabel(clock: engine.clock).padding(.top, 4)
            NowInfoRow().padding(.top, 8)
            if settings.visualizer {
                Visualizer(active: engine.isPlaying && !engine.isLoading, bars: 36, color: .white)
                    .frame(width: 300, height: 28).padding(.top, 12)
                    .opacity(engine.isPlaying && !engine.isLoading ? 1 : 0)
            }
            if !engine.isLive, engine.duration > 0 { Scrubber().frame(width: 360).padding(.top, 10) }
            TransportControls(large: true).padding(.top, 10)
            VolumeControl(width: 190).padding(.top, 10)
            HStack(spacing: 4) {
                PodcastControls(size: 14).padding(.horizontal, 4)
                FavoriteButton(size: 15)
                ShareButton(size: 15)
                MusicLinkButtons(size: 15)
                OutputButtons()
                MoreActionsMenu(size: 15).padding(.horizontal, 4)
            }
            .padding(.top, 8)
        }
        .frame(width: 400)
    }
}

/// Lyrics of the track, instead of the track list.
struct LyricsPanel: View {
    @EnvironmentObject private var engine: AudioEngine

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Paroles").font(.headline)
            LyricsView(clock: engine.clock, fontSize: 22)
                .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.08),
                                             .init(color: .black, location: 0.92), .init(color: .clear, location: 1)],
                                     startPoint: .top, endPoint: .bottom))
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.black.opacity(0.28)))
    }
}

/// List of the album's tracks (or episodes) and adding to the library.
struct QueuePanel: View {
    @EnvironmentObject private var engine: AudioEngine
    @EnvironmentObject private var local: LocalLibrary
    @EnvironmentObject private var plex: PlexLibrary

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(Array(engine.queue.enumerated()), id: \.offset) { i, item in
                            QueueRow(index: i, item: item, current: i == engine.queueIndex)
                                .id(i)
                        }
                    }
                }
                .onAppear { proxy.scrollTo(engine.queueIndex, anchor: .center) }
                .onChange(of: engine.queueIndex) { _, i in withAnimation { proxy.scrollTo(i, anchor: .center) } }
            }
            .frame(maxHeight: 400)
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.black.opacity(0.28)))
    }

    @ViewBuilder private var header: some View {
        switch engine.context {
        case .localAlbum(let id):
            if let a = local.album(id: id) {
                AlbumHeader(title: a.title, subtitle: a.artist + (a.genre.map { " · \($0)" } ?? ""),
                            saved: local.isSaved(a)) { local.toggleSaved(a) }
            }
        case .plexAlbum(let a):
            AlbumHeader(title: a.title, subtitle: a.artist + (a.genres?.first.map { " · \($0)" } ?? ""),
                        saved: plex.isSaved(a)) { plex.toggleSaved(a) }
        case .podcast(let name):
            Text(name).font(.headline)
        case .none:
            Text("À suivre").font(.headline)
        }
    }
}

struct AlbumHeader: View {
    let title: String
    let subtitle: String
    let saved: Bool
    let toggle: () -> Void

    var body: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 16, weight: .bold)).lineLimit(1)
                Text(subtitle).font(.callout).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            Button(action: toggle) {
                Label(saved ? "Dans ma bibliothèque" : "Ajouter à ma bibliothèque", systemImage: saved ? "heart.fill" : "heart")
                    .font(.system(size: 12, weight: .semibold))
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(Capsule().fill(saved ? Theme.accent : Color.white.opacity(0.14)))
                    .foregroundStyle(.white)
            }
            .buttonStyle(.plain)
        }
    }
}

struct QueueRow: View {
    @EnvironmentObject private var engine: AudioEngine
    let index: Int
    let item: MediaItem
    let current: Bool
    @ViewState var hover = false

    var body: some View {
        HStack(spacing: 10) {
            Group {
                if current && engine.isPlaying {
                    Image(systemName: "waveform").symbolEffect(.variableColor.iterative).foregroundStyle(Theme.accent)
                } else if hover {
                    Image(systemName: "play.fill").foregroundStyle(.white)
                } else {
                    Text("\(index + 1)").foregroundStyle(.secondary).monospacedDigit()
                }
            }
            .font(.system(size: 12))
            .frame(width: 24)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title).font(.system(size: 13, weight: current ? .semibold : .regular)).lineLimit(1)
                    .foregroundStyle(current ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.primary))
            }
            Spacer()
            Text(item.duration.map(formatTime) ?? "").font(.system(size: 11).monospacedDigit()).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(current ? 0.1 : (hover ? 0.06 : 0))))
        .contentShape(Rectangle())
        .onTapGesture { engine.jump(to: index) }
        .onHover { hover = $0 }
    }
}

// MARK: - Plexamp-style suggestions

struct Suggestion: Identifiable {
    let id: String
    let title: String
    let artist: String
    let cover: String?
    let local: LocalAlbum?
    let plex: PlexAlbum?
    let station: Station?
}

@MainActor
enum Recommender {
    static func suggestions(engine: AudioEngine, local: LocalLibrary, plex: PlexLibrary, stations: [Station],
                            limit: Int = 14) -> (title: String, items: [Suggestion]) {
        switch engine.context {
        case .localAlbum(let id):
            guard let a = local.album(id: id) else { return ("", []) }
            return albums(genres: [a.genre].compactMap { $0 }, artist: a.artist, exclude: "l-" + a.id,
                          local: local, plex: plex, limit: limit)
        case .plexAlbum(let a):
            return albums(genres: a.genres ?? [], artist: a.artist, exclude: "p-" + a.id, local: local, plex: plex, limit: limit)
        case .podcast:
            return ("", [])
        case .none:
            guard let s = engine.station else { return ("", []) }
            var seen: Set<String> = [s.url]
            let same = stations.filter {
                (s.style.isEmpty ? $0.group == s.group : $0.style == s.style) && seen.insert($0.url).inserted
            }
            let items = same.prefix(limit).map {
                Suggestion(id: "s-" + $0.url, title: $0.cleanTitle, artist: $0.group, cover: nil, local: nil, plex: nil, station: $0)
            }
            return (s.style.isEmpty ? String(localized: "Autres radios · \(s.group.loc)") : String(localized: "Radios du même style · \(s.style)"), Array(items))
        }
    }

    private static func albums(genres: [String], artist: String, exclude: String, local: LocalLibrary, plex: PlexLibrary,
                               limit: Int) -> (title: String, items: [Suggestion]) {
        let wanted = Set(genres.map { $0.lowercased() })
        var scored: [(Int, String, Suggestion)] = []
        for a in local.albums where "l-" + a.id != exclude {
            var score = 0
            if let g = a.genre, wanted.contains(g.lowercased()) { score += 2 }
            if a.artist.lowercased() == artist.lowercased() { score += 1 }
            scored.append((score, Naming.hash(a.id + exclude),
                           Suggestion(id: "l-" + a.id, title: a.title, artist: a.artist,
                                      cover: local.coverURL(a),
                                      local: a, plex: nil, station: nil)))
        }
        for a in plex.albums where "p-" + a.id != exclude {
            var score = 0
            if !wanted.isDisjoint(with: (a.genres ?? []).map { $0.lowercased() }) { score += 2 }
            if a.artist.lowercased() == artist.lowercased() { score += 1 }
            scored.append((score, Naming.hash(a.id + exclude),
                           Suggestion(id: "p-" + a.id, title: a.title, artist: a.artist, cover: plex.artworkURL(a),
                                      local: nil, plex: a, station: nil)))
        }
        scored.sort { $0.0 != $1.0 ? $0.0 > $1.0 : $0.1 < $1.1 }
        var seen = Set<String>()
        scored = scored.filter { seen.insert($0.2.id).inserted }
        let title = genres.first.map { String(localized: "Dans le même style · \($0)") } ?? "Tu pourrais aimer".loc
        return (title, scored.prefix(limit).map { $0.2 })
    }
}

struct SuggestionsRow: View {
    let title: String
    let items: [Suggestion]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.system(size: 15, weight: .bold)).padding(.horizontal, 34)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 16) {
                    ForEach(items) { SuggestionTile(item: $0) }
                }
                .padding(.horizontal, 34)
            }
            .frame(height: 170)
        }
    }
}

struct SuggestionTile: View {
    @EnvironmentObject private var engine: AudioEngine
    @EnvironmentObject private var local: LocalLibrary
    @EnvironmentObject private var plex: PlexLibrary
    let item: Suggestion
    @ViewState var hover = false

    var body: some View {
        Tile(title: item.title, subtitle: item.artist, hover: hover) {
            if let s = item.station { StationArtwork(station: s) } else { RemoteArtwork(url: item.cover, fallback: item.title) }
        }
        .frame(width: 118)
        .contentShape(Rectangle())
        .onTapGesture { play() }
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hover = h } }
        .help("Écouter")
    }

    private func play() {
        if let s = item.station { engine.play(station: s) }
        else if let a = item.local { engine.play(local.items(a), context: .localAlbum(a.id)) }
        else if let a = item.plex {
            Task {
                let tracks = await plex.tracks(of: a)
                engine.play(plex.items(for: a, tracks: tracks), context: .plexAlbum(a))
            }
        }
    }
}

// MARK: - Mini player (Apple Music style)

struct MiniPlayerView: View {
    @EnvironmentObject private var engine: AudioEngine
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow
    @ViewState var hover = false
    /// Height of the (hidden) title bar that macOS keeps at the top of the window.
    @ViewState var titlebar: CGFloat = 0

    var body: some View {
        Group {
            if settings.skin == .standard { standard } else { SkinnedMiniView(skin: settings.skin) }
        }
        .frame(width: 330, height: 128)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .environment(\.colorScheme, .dark)
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hover = h } }
        // macOS adds the title bar to the requested height, hence the empty strip at the bottom.
        // So we ask for 128 points minus that bar, and the player overflows upward, in place of the bar.
        .frame(width: 330, height: max(40, 128 - titlebar), alignment: .bottom)
        .background(WindowConfigurator { w in
            let bar = w.frame.height - w.contentLayoutRect.height
            if bar >= 0, bar < 80, abs(bar - titlebar) > 0.5 { titlebar = bar }
            w.level = settings.miniOnTop ? .floating : .normal
            w.styleMask.insert(.fullSizeContentView)
            w.titlebarAppearsTransparent = true
            w.titlebarSeparatorStyle = .none
            w.isMovableByWindowBackground = true
            // The window kept the height of the old title bar: we bring it back to the mini player's height, keeping its top in place.
            let size = NSSize(width: 330, height: 128)
            if w.frame.size != size {
                var f = w.frame
                f.origin.y += f.height - size.height
                f.size = size
                w.setFrame(f, display: true)
            }
            w.titleVisibility = .hidden
            w.isOpaque = false
            w.backgroundColor = .clear
            w.hasShadow = true
            // Like Apple Music: the window buttons only appear on hover, over the artwork.
            for b in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
                w.standardWindowButton(b)?.isHidden = !hover
            }
            w.standardWindowButton(.zoomButton)?.isEnabled = false
            w.collectionBehavior.insert(.canJoinAllSpaces)
        })
    }

    /// The original mini player.
    private var standard: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                NowArtwork()
                    .frame(width: 38, height: 38)
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                    .shadow(color: .black.opacity(0.35), radius: 3, y: 1)
                    .onTapGesture(count: 2) { openWindow(id: "player") }
                VStack(alignment: .leading, spacing: 1) {
                    Text(NowLines.primary(engine)).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    Text(miniSubtitle).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                if hover {
                    HStack(spacing: 0) {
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
                        } label: { Image(systemName: "ellipsis") }
                        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                        .frame(width: 26)
                        IconButton(symbol: "list.bullet", size: 12, help: "Grand lecteur et liste des morceaux") { openWindow(id: "player") }
                        AirPlayButton(player: engine.player).frame(width: 24, height: 24)
                        CastButton().frame(width: 26)
                    }
                    .padding(.horizontal, 4)
                    .background(Capsule().fill(Color.white.opacity(0.08)))
                    .transition(.opacity)
                }
            }

            MiniTimeline(engine: engine, clock: engine.clock)
                .padding(.top, 12)

            HStack {
                IconButton(symbol: "shuffle", size: 12, help: "Lecture aléatoire", active: engine.shuffled) { engine.toggleShuffle() }
                    .disabled(engine.isLive || engine.queue.count < 2)
                Spacer()
                HStack(spacing: 20) {
                    MiniButton(symbol: "backward.fill", size: 17) { engine.previous() }.help("Précédent")
                    MiniButton(symbol: engine.isPlaying ? (engine.isLive ? "stop.fill" : "pause.fill") : "play.fill", size: 24) {
                        engine.togglePlay()
                    }
                    .help(engine.isPlaying ? "Pause" : "Lecture")
                    MiniButton(symbol: "forward.fill", size: 17) { engine.next() }.help("Suivant")
                }
                Spacer()
                IconButton(symbol: engine.repeatMode == .one ? "repeat.1" : "repeat", size: 12, help: "Répéter",
                           active: engine.repeatMode != .off) { engine.cycleRepeat() }
                    .disabled(engine.isLive)
            }
            .padding(.top, 2)
        }
        .padding(.horizontal, 14).padding(.top, 12).padding(.bottom, 8)
        .frame(width: 330, height: 128)
        .background {
            ZStack {
                Backdrop(blur: 50).opacity(0.55)
                Rectangle().fill(.ultraThinMaterial)
                WindowDragBackground()
            }
        }
    }

    private var miniSubtitle: String {
        if let m = engine.errorMessage { return m }
        guard let c = engine.current else { return "Choisis une radio, un album ou un podcast".loc }
        if let t = engine.track { return c.kind == .radio ? "\(t.artist) — \(c.title)" : t.artist }
        if c.kind == .radio { return engine.program ?? c.subtitle }
        return c.subtitle.replacingOccurrences(of: " · ", with: " — ")
    }
}

/// Transport button without a circle, as in Apple Music.
struct MiniButton: View {
    let symbol: String
    var size: CGFloat
    let action: () -> Void
    @ViewState var pressed = false
    @ViewState var hover = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(.primary.opacity(hover ? 1 : 0.88))
                .frame(width: size * 1.6, height: size * 1.4)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

/// Mini player time bar: elapsed on the left, remaining on the right.
struct MiniTimeline: View {
    @ObservedObject var engine: AudioEngine
    @ObservedObject var clock: PlaybackClock

    var body: some View {
        VStack(spacing: 2) {
            if engine.isLive || engine.duration <= 0 {
                ZStack {
                    Capsule().fill(Color.primary.opacity(0.16)).frame(height: 3.5)
                    if engine.isLive && engine.isPlaying { LiveBadge() }
                }
                .frame(height: 14)
            } else {
                ThinSlider(value: clock.position, range: 0...max(1, engine.duration),
                           onChange: { _ in }, onCommit: { engine.seek(to: $0) })
                HStack {
                    Text(formatTime(clock.position))
                    Spacer()
                    Text("-" + formatTime(max(0, engine.duration - clock.position)))
                }
                .font(.system(size: 10, weight: .medium).monospacedDigit())
                .foregroundStyle(.secondary)
            }
        }
    }
}

struct MiniProgress: View {
    @ObservedObject var engine: AudioEngine
    @ObservedObject var clock: PlaybackClock
    var body: some View {
        ThinSlider(value: clock.position, range: 0...max(1, engine.duration),
                   onChange: { _ in }, onCommit: { engine.seek(to: $0) })
    }
}

// MARK: - Evening mode

struct PartyView: View {
    @EnvironmentObject private var engine: AudioEngine
    @Environment(\.dismissWindow) private var dismissWindow
    @ViewState var hover = false

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: false)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            let beat = engine.isPlaying ? (sin(t * 4.2) + 1) / 2 : 0
            GeometryReader { geo in
                ZStack {
                    Backdrop()
                    ForEach(0..<4, id: \.self) { i in
                        let d = Double(i)
                        Circle()
                            .fill(Theme.party[i].gradient)
                            .frame(width: geo.size.width * 0.55, height: geo.size.width * 0.55)
                            .blur(radius: 120)
                            .opacity(0.55)
                            .offset(x: cos(t * (0.21 + d * 0.07) + d * 1.7) * geo.size.width * 0.32,
                                    y: sin(t * (0.17 + d * 0.05) + d * 2.3) * geo.size.height * 0.30)
                            .blendMode(.plusLighter)
                    }
                    Color.black.opacity(0.25)
                    WindowDragBackground()

                    HStack(spacing: geo.size.width * 0.05) {
                        NowArtwork()
                            .frame(width: geo.size.height * 0.48, height: geo.size.height * 0.48)
                            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                            .shadow(color: .black.opacity(0.5), radius: 40, y: 20)
                            .scaleEffect(1 + 0.025 * beat)
                            .rotation3DEffect(.degrees(sin(t * 0.5) * 6), axis: (x: 0.2, y: 1, z: 0))
                        VStack(alignment: .leading, spacing: 14) {
                            if engine.isLive { LiveBadge().scaleEffect(1.6, anchor: .leading) }
                            Text(NowLines.primary(engine))
                                .font(.system(size: min(64, geo.size.width * 0.042), weight: .heavy))
                                .lineLimit(3)
                            Text(NowLines.secondary(engine))
                                .font(.system(size: min(30, geo.size.width * 0.02), weight: .medium))
                                .foregroundStyle(.white.opacity(0.75)).lineLimit(2)
                            Visualizer(active: engine.isPlaying && !engine.isLoading, bars: 48, color: .white)
                                .frame(height: geo.size.height * 0.14).padding(.top, 20)
                        }
                        .frame(maxWidth: geo.size.width * 0.42, alignment: .leading)
                    }

                    VStack {
                        HStack {
                            Text(ctx.date, style: .time)
                                .font(.system(size: 22, weight: .semibold).monospacedDigit())
                                .foregroundStyle(.white.opacity(0.6))
                            Spacer()
                            if hover {
                                HStack(spacing: 10) {
                                    TransportControls()
                                    WindowButtons(id: "party")
                                    IconButton(symbol: "xmark", size: 14, help: "Quitter le mode soirée (Échap)") {
                                        dismissWindow(id: "party")
                                    }
                                }
                                .padding(8)
                                .background(Capsule().fill(.black.opacity(0.4)))
                            }
                        }
                        Spacer()
                    }
                    .padding(30)
                }
                .frame(width: geo.size.width, height: geo.size.height)
            }
        }
        .ignoresSafeArea()
        .environment(\.colorScheme, .dark)
        .foregroundStyle(.white)
        .onHover { h in withAnimation { hover = h } }
        // A shortcut rather than onExitCommand: nothing has the focus here, and Escape would only
        // leave full screen.
        .background(Button("") { dismissWindow(id: "party") }.keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true))
        .frame(minWidth: 900, minHeight: 560)
        .background(PartyFullScreen())
    }
}

/// Switches the evening mode window to full screen each time it opens.
struct PartyFullScreen: View {
    /// Until the window closes: coming back from the Dock changes nothing.
    @ViewState var opened = false

    var body: some View {
        // Not when the view is made: SwiftUI may load the content before the window is shown.
        WindowProbe { visible in
            let first = visible && !opened
            opened = visible
            guard first else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { enter() }
        }
    }

    private func enter() {
        guard let w = NSApp.windows.first(where: { $0.identifier?.rawValue.hasPrefix("party") == true }), w.isVisible else { return }
        w.titlebarAppearsTransparent = true
        w.titleVisibility = .hidden
        guard !w.styleMask.contains(.fullScreen) else { return }
        // SwiftUI does not allow full screen for this window either (see WindowButtons).
        w.collectionBehavior.remove(.fullScreenNone)
        w.collectionBehavior.insert(.fullScreenPrimary)
        w.toggleFullScreen(nil)
    }
}

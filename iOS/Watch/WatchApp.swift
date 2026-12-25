import SwiftUI
import WatchKit

@main
struct PlayerWatchApp: App {
    @StateObject private var stations = WatchStations.shared
    @StateObject private var engine = WatchEngine.shared
    @StateObject private var podcasts = WatchEpisodes.shared
    @StateObject private var downloads = WatchDownloads.shared
    @StateObject private var albums = WatchAlbumStore.shared
    @Environment(\.scenePhase) private var scenePhase

    init() {
        WatchStations.shared.start()
        WatchEngine.shared.restoreLast()
        WatchDownloads.shared.resume()
    }

    var body: some Scene {
        WindowGroup {
            StationsView()
                .environmentObject(stations)
                .environmentObject(engine)
                .environmentObject(podcasts)
                .environmentObject(downloads)
                .environmentObject(albums)
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            stations.refresh()
            engine.resumeAfterInterruptionIfNeeded()
            Task { await WatchArtwork.shared.retryFailures() }
        }
        // Episodes that finished downloading while Player was closed.
        .backgroundTask(.urlSession(WatchDownloads.sessionID)) { await WatchDownloads.shared.receiveFinished() }
        // Tracks sent by the iPhone while Player was closed: put away at once, and the iPhone knows it.
        .backgroundTask(.watchConnectivity) { await WatchStations.receivePending() }
    }
}

enum WatchScreen: Hashable { case player, group(String), podcasts, show(String), downloaded, albums, album(String) }

/// Home: what is playing, the podcasts, the albums, the favorites, then all the stations by category.
struct StationsView: View {
    @EnvironmentObject private var stations: WatchStations
    @EnvironmentObject private var engine: WatchEngine
    @State private var path: [WatchScreen] = []

    var body: some View {
        NavigationStack(path: $path) {
            List {
                if let m = engine.current {
                    Button { path = [.player] } label: {
                        MediaRow(title: m.title, image: m.image, detail: engine.isOn ? "À l'écoute".loc : "Reprendre".loc, isOn: engine.isOn)
                    }
                    .listItemTint(.accentColor.opacity(0.35))
                }
                NavigationLink(value: WatchScreen.podcasts) { Label("Podcasts", systemImage: "mic.fill") }
                NavigationLink(value: WatchScreen.albums) { Label("Albums", systemImage: "square.stack.fill") }
                if stations.favorites.isEmpty {
                    Text("Tes favoris de l'iPhone apparaîtront ici.")
                        .font(.footnote).foregroundStyle(.secondary)
                        .listRowBackground(Color.clear)
                } else {
                    Section("Favoris") {
                        ForEach(stations.favorites) { s in row(s, amongFavorites: true) }
                    }
                }
                Section("Toutes les radios") {
                    ForEach(stations.groups, id: \.self) { g in
                        NavigationLink(g.loc, value: WatchScreen.group(g))
                    }
                }
            }
            .navigationTitle("Player")
            .navigationDestination(for: WatchScreen.self) { screen in
                switch screen {
                case .player: PlayerView()
                case .podcasts: PodcastsView(path: $path)
                case .show(let id): ShowView(id: id, path: $path)
                case .downloaded: DownloadedView(path: $path)
                case .albums: AlbumsView()
                case .album(let id): AlbumView(id: id, path: $path)
                case .group(let g):
                    List(stations.list.stations.filter { $0.group == g }) { s in row(s, amongFavorites: false) }
                        .navigationTitle(g.loc)
                }
            }
        }
    }

    private func row(_ s: Station, amongFavorites: Bool) -> some View {
        Button {
            engine.play(s, amongFavorites: amongFavorites)
            path.append(.player)
        } label: {
            MediaRow(title: s.cleanTitle, image: s.image, detail: s.style.loc, isOn: engine.isOn && engine.station?.url == s.url)
        }
    }
}

/// A station, a podcast or what is playing: logo, name, detail.
struct MediaRow: View {
    let title: String
    let image: String
    let detail: String
    var isOn = false

    var body: some View {
        HStack(spacing: 8) {
            Logo(title: title, image: image, size: 34)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).lineLimit(2)
                if !detail.isEmpty { Text(detail).font(.caption2).foregroundStyle(.secondary).lineLimit(1) }
            }
            Spacer(minLength: 0)
            if isOn { Image(systemName: "waveform").foregroundStyle(Color.accentColor).accessibilityLabel("À l'écoute") }
        }
        .accessibilityElement(children: .combine)
    }
}

/// A logo or a cover, or initials on a gradient when there is none (same look as on iPhone).
struct Logo: View {
    let title: String
    let image: String
    let size: CGFloat
    @State private var picture: UIImage?

    var body: some View {
        ZStack {
            if let picture {
                Image(uiImage: picture).resizable().scaledToFill()
            } else {
                LinearGradient(colors: [tint, tint.opacity(0.6)], startPoint: .topLeading, endPoint: .bottomTrailing)
                Text(initials)
                    .font(.system(size: size * 0.34, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.2, style: .continuous))
        .accessibilityHidden(true)
        .task(id: image) {
            picture = nil
            let logo = await WatchArtwork.shared.image(image)
            // Another station has taken this place in the meantime.
            if !Task.isCancelled { picture = logo }
        }
    }

    private var initials: String { Station(title: title, url: "", group: "", style: "", image: "").initials }

    /// Stable color derived from the name.
    private var tint: Color {
        let palette: [Color] = [.pink, .orange, .purple, .indigo, .teal, .red, .blue, .mint]
        let n = title.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF }
        return palette[n % palette.count]
    }
}

/// What is being played: its logo and name, the song or the position, then the controls where watchOS puts them.
/// The Digital Crown sets the volume, shown only while it turns.
struct PlayerView: View {
    @EnvironmentObject private var engine: WatchEngine
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced
    /// 40 mm and smaller: the logo needs the room more than the spaces do.
    private static let isSmallScreen = WKInterfaceDevice.current().screenBounds.height < 200

    var body: some View {
        if let m = engine.current {
            // The largest logo that leaves room for the text: small watches, long messages.
            ViewThatFits(in: .vertical) {
                ForEach((m.isLive ? [52, 46, 40, 34, 28] : [52, 46, 40, 34, 28, 24]) as [CGFloat], id: \.self) { size in content(m, logo: size) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 4)
            // The logo may rise between the back button and the time: the room goes to the spaces below.
            .padding(.top, -8)
            // The play button is taller than the bar: the text keeps its distance.
            .padding(.bottom, Self.isSmallScreen ? 13 : 18)
            .overlay(alignment: .trailing) { VolumeIndicator() }
            .containerBackground(for: .navigation) { backdrop }
            .toolbar {
                if let e = m.episode {
                    ToolbarItem(placement: .topBarTrailing) { DownloadButton(episode: e, showsRing: true) }
                }
                ToolbarItemGroup(placement: .bottomBar) {
                    if m.episode != nil {
                        Button { engine.skip(-15) } label: { Image(systemName: "gobackward.15") }
                            .accessibilityLabel("Reculer de 15 secondes")
                    } else {
                        Button { engine.step(-1) } label: { Image(systemName: "backward.fill") }
                            .disabled(!engine.canStep)
                            .accessibilityLabel(m.isLive ? "Radio précédente" : "Précédent")
                    }
                    Button(action: engine.toggle) {
                        Group {
                            if engine.state == .connecting, !isLuminanceReduced { ProgressView().tint(.white) }
                            else { Image(systemName: engine.isOn ? (m.isLive ? "stop.fill" : "pause.fill") : "play.fill") }
                        }
                        // Same size in every state: the bar sizes the button from its first content.
                        .frame(width: 26, height: 26)
                    }
                    .controlSize(.large)
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.circle)
                    .tint(.accentColor)
                    .accessibilityLabel(engine.isOn ? (m.isLive ? Text("Arrêter") : Text("Pause")) : Text("Lecture"))
                    if m.episode != nil {
                        Button { engine.skip(30) } label: { Image(systemName: "goforward.30") }
                            .accessibilityLabel("Avancer de 30 secondes")
                    } else {
                        Button { engine.step(1) } label: { Image(systemName: "forward.fill") }
                            .disabled(!engine.canStep)
                            .accessibilityLabel(m.isLive ? "Radio suivante" : "Suivant")
                    }
                }
            }
        }
    }

    private func content(_ m: WatchMedia, logo: CGFloat) -> some View {
        VStack(spacing: m.isLive ? 10 : 6) {
            Logo(title: m.title, image: m.image, size: logo)
            VStack(spacing: 3) {
                // The message names the station and needs the room.
                if failure == nil {
                    Text(m.title).font(.headline).multilineTextAlignment(.center)
                        // Without a song, a long name has room for a second line.
                        .lineLimit(engine.track == nil ? 2 : 1).minimumScaleFactor(0.8)
                }
                Group {
                    if let track = engine.track, engine.state == .playing {
                        VStack(spacing: 0) {
                            Text(track.title).lineLimit(1)
                            Text(track.artist).lineLimit(1)
                        }
                    } else {
                        Text(detail(m)).lineLimit(failure != nil ? 4 : engine.stopReason != nil ? 2 : 1).minimumScaleFactor(0.8).multilineTextAlignment(.center)
                    }
                }
                .font(.caption2).foregroundStyle(.white.opacity(0.75))
            }
            if !m.isLive, failure == nil { PositionBar(clock: engine.clock) }
        }
    }

    /// The colors of the logo, dark enough for the text.
    private var backdrop: some View {
        ZStack {
            Color.black
            if let logo = engine.logo, !isLuminanceReduced {
                Image(uiImage: logo).resizable().scaledToFill().blur(radius: 40).opacity(0.45)
            }
        }
    }

    private var failure: String? {
        if case .failed(let message) = engine.state { return message }
        return nil
    }

    private func detail(_ m: WatchMedia) -> String {
        if let failure { return failure }
        if engine.state == .connecting { return "Connexion…".loc }
        if let reason = engine.stopReason { return reason }
        guard let s = m.station else { return m.subtitle }
        return s.style.isEmpty ? s.subtitle.loc : s.style.loc
    }
}

/// Discreet level next to the Digital Crown, for the time of a change.
struct VolumeIndicator: View {
    @EnvironmentObject private var engine: WatchEngine
    @State private var isShown = false

    var body: some View {
        ZStack(alignment: .trailing) {
            // The system control must stay on screen to receive the crown.
            VolumeControl().frame(width: 26, height: 26).opacity(0.01).allowsHitTesting(false)
            Capsule().fill(.white.opacity(0.25))
                .overlay(alignment: .bottom) {
                    GeometryReader { box in
                        Capsule().fill(.white).frame(height: box.size.height * CGFloat(engine.volume))
                            .frame(maxHeight: .infinity, alignment: .bottom)
                    }
                }
                .frame(width: 5, height: 56)
                .opacity(isShown ? 1 : 0)
                .accessibilityHidden(true)
        }
        .task(id: engine.volumeChange) {
            guard engine.volumeChange > 0 else { return }
            withAnimation(.easeOut(duration: 0.15)) { isShown = true }
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            withAnimation(.easeIn(duration: 0.3)) { isShown = false }
        }
    }
}

/// System volume, driven by the Digital Crown.
struct VolumeControl: WKInterfaceObjectRepresentable {
    func makeWKInterfaceObject(context: Context) -> WKInterfaceVolumeControl {
        let control = WKInterfaceVolumeControl(origin: .local)
        control.setTintColor(UIColor(named: "AccentColor"))
        return control
    }

    func updateWKInterfaceObject(_ control: WKInterfaceVolumeControl, context: Context) { control.focus() }
}

import SwiftUI
import WatchKit

@main
struct PlayerWatchApp: App {
    @StateObject private var stations = WatchStations.shared
    @StateObject private var engine = WatchEngine.shared
    @Environment(\.scenePhase) private var scenePhase

    init() {
        WatchStations.shared.start()
        WatchEngine.shared.restoreLast()
    }

    var body: some Scene {
        WindowGroup {
            StationsView()
                .environmentObject(stations)
                .environmentObject(engine)
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            stations.refresh()
            engine.resumeAfterInterruptionIfNeeded()
            Task { await WatchArtwork.shared.retryFailures() }
        }
    }
}

enum WatchScreen: Hashable { case player, group(String) }

/// Home: what is playing, the favorites, then all the stations by category.
struct StationsView: View {
    @EnvironmentObject private var stations: WatchStations
    @EnvironmentObject private var engine: WatchEngine
    @State private var path: [WatchScreen] = []

    var body: some View {
        NavigationStack(path: $path) {
            List {
                if let s = engine.station {
                    Button { path = [.player] } label: {
                        StationRow(station: s, detail: engine.isOn ? "À l'écoute".loc : "Reprendre".loc, isOn: engine.isOn)
                    }
                    .listItemTint(.accentColor.opacity(0.35))
                }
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
            StationRow(station: s, detail: s.style.loc, isOn: engine.isOn && engine.station?.url == s.url)
        }
    }
}

struct StationRow: View {
    let station: Station
    let detail: String
    let isOn: Bool

    var body: some View {
        HStack(spacing: 8) {
            StationLogo(station: station, size: 34)
            VStack(alignment: .leading, spacing: 1) {
                Text(station.cleanTitle).lineLimit(2)
                if !detail.isEmpty { Text(detail).font(.caption2).foregroundStyle(.secondary).lineLimit(1) }
            }
            Spacer(minLength: 0)
            if isOn { Image(systemName: "waveform").foregroundStyle(Color.accentColor).accessibilityLabel("À l'écoute") }
        }
        .accessibilityElement(children: .combine)
    }
}

/// A station's logo, or its initials on a gradient when there is none (same look as on iPhone).
struct StationLogo: View {
    let station: Station
    let size: CGFloat
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                LinearGradient(colors: [tint, tint.opacity(0.6)], startPoint: .topLeading, endPoint: .bottomTrailing)
                Text(station.initials)
                    .font(.system(size: size * 0.34, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.2, style: .continuous))
        .accessibilityHidden(true)
        .task(id: station.image) {
            image = nil
            let logo = await WatchArtwork.shared.image(station.image)
            // Another station has taken this place in the meantime.
            if !Task.isCancelled { image = logo }
        }
    }

    /// Stable color derived from the name.
    private var tint: Color {
        let palette: [Color] = [.pink, .orange, .purple, .indigo, .teal, .red, .blue, .mint]
        let n = station.title.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF }
        return palette[n % palette.count]
    }
}

/// The station being played: its logo and name, the song, then the controls where watchOS puts them.
/// The Digital Crown sets the volume, shown only while it turns.
struct PlayerView: View {
    @EnvironmentObject private var engine: WatchEngine
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced
    /// 40 mm and smaller: the logo needs the room more than the spaces do.
    private static let isSmallScreen = WKInterfaceDevice.current().screenBounds.height < 200

    var body: some View {
        if let s = engine.station {
            // The largest logo that leaves room for the text: small watches, long messages.
            ViewThatFits(in: .vertical) {
                ForEach([52, 46, 40, 34, 28] as [CGFloat], id: \.self) { size in content(s, logo: size) }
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
                ToolbarItemGroup(placement: .bottomBar) {
                    Button { engine.step(-1) } label: { Image(systemName: "backward.fill") }
                        .disabled(!engine.canStep)
                        .accessibilityLabel("Radio précédente")
                    Button(action: engine.toggle) {
                        Group {
                            if engine.state == .connecting, !isLuminanceReduced { ProgressView().tint(.white) }
                            else { Image(systemName: engine.isOn ? "stop.fill" : "play.fill") }
                        }
                        // Same size in every state: the bar sizes the button from its first content.
                        .frame(width: 26, height: 26)
                    }
                    .controlSize(.large)
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.circle)
                    .tint(.accentColor)
                    .accessibilityLabel(engine.isOn ? Text("Arrêter") : Text("Lecture"))
                    Button { engine.step(1) } label: { Image(systemName: "forward.fill") }
                        .disabled(!engine.canStep)
                        .accessibilityLabel("Radio suivante")
                }
            }
        }
    }

    private func content(_ s: Station, logo: CGFloat) -> some View {
        VStack(spacing: 10) {
            StationLogo(station: s, size: logo)
            VStack(spacing: 3) {
                // The message names the station and needs the room.
                if failure == nil {
                    Text(s.cleanTitle).font(.headline).multilineTextAlignment(.center)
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
                        Text(detail(s)).lineLimit(failure != nil ? 4 : engine.stopReason != nil ? 2 : 1).multilineTextAlignment(.center)
                    }
                }
                .font(.caption2).foregroundStyle(.white.opacity(0.75))
            }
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

    private func detail(_ s: Station) -> String {
        if let failure { return failure }
        if engine.state == .connecting { return "Connexion…".loc }
        if let reason = engine.stopReason { return reason }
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

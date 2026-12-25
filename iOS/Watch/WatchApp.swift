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

/// The station being played. The Digital Crown sets the volume.
struct PlayerView: View {
    @EnvironmentObject private var engine: WatchEngine
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced

    var body: some View {
        if let s = engine.station {
            VStack(spacing: 4) {
                // The logo stays in the middle, whatever the volume control takes on the side.
                ZStack(alignment: .trailing) {
                    StationLogo(station: s, size: 52).frame(maxWidth: .infinity)
                    // The system draws it at one size only: reduced so that it stays quieter than the logo.
                    VolumeControl().scaleEffect(0.6).frame(width: 26, height: 26).padding(.trailing, 4)
                }
                VStack(spacing: 1) {
                    // The message names the station and needs the room.
                    if failure == nil { Text(engine.track?.title ?? s.cleanTitle).font(.headline).lineLimit(1) }
                    Text(status(s)).font(.caption2).foregroundStyle(.secondary)
                        .lineLimit(failure == nil ? 1 : 3).multilineTextAlignment(.center)
                }
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity)
                // Before the spacer, which would otherwise keep the room of a message's second line.
                .layoutPriority(1)
                Spacer(minLength: 0)
                HStack(spacing: 10) {
                    button("backward.fill", "Radio précédente") { engine.step(-1) }.disabled(!engine.canStep)
                    Button(action: engine.toggle) {
                        ZStack {
                            Circle().fill(Color.accentColor)
                            if engine.state == .connecting, !isLuminanceReduced { ProgressView().tint(.white) }
                            else { Image(systemName: engine.isOn ? "stop.fill" : "play.fill").font(.title3).foregroundStyle(.white) }
                        }
                        .frame(width: 52, height: 52)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(engine.isOn ? Text("Arrêter") : Text("Lecture"))
                    button("forward.fill", "Radio suivante") { engine.step(1) }.disabled(!engine.canStep)
                }
            }
            .padding(.horizontal, 6)
            // The page needs the bottom margin: without it, the logo slides under the back button and the messages are cut.
            .padding(.bottom, 8)
            .ignoresSafeArea(.container, edges: .bottom)
            // Only when the title of a song takes the place of the station's name below.
            .navigationTitle(engine.track == nil ? "" : s.cleanTitle)
        }
    }

    private var failure: String? {
        if case .failed(let message) = engine.state { return message }
        return nil
    }

    private func status(_ s: Station) -> String {
        if let failure { return failure }
        if engine.state == .connecting { return "Connexion…".loc }
        return engine.track?.artist ?? s.subtitle.loc
    }

    private func button(_ icon: String, _ label: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.body).frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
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

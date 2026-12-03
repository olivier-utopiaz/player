import AppIntents
import SwiftUI

@main
struct PlayerApp: App {
    @StateObject private var store = StationStore.shared
    @StateObject private var engine = AudioEngine.shared
    @StateObject private var podcasts = PodcastStore.shared
    @StateObject private var plex = PlexLibrary.shared
    @StateObject private var downloads = Downloads.shared
    @StateObject private var folders = FolderLibrary.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .environmentObject(engine)
                .environmentObject(podcasts)
                .environmentObject(plex)
                .environmentObject(downloads)
                .environmentObject(folders)
                .task {
                    _ = store.loaded()
                    engine.stations = store.stations
                    engine.restoreLastStation()
                    PlayerShortcuts.updateAppShortcutParameters()
                    _ = AlarmClock.shared
                    Task { await podcasts.load() }
                    // Index construit une seule fois ; ensuite, mise à jour à la demande (menu •••).
                    if !folders.isEmpty, folders.albums.isEmpty { Task { await folders.scan() } }
                    await plex.start()
                }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active { AlarmClock.shared.catchUp() }
                }
                .onChange(of: store.stations) { _, list in
                    engine.stations = list
                    PlayerShortcuts.updateAppShortcutParameters()
                }
        }
    }
}

struct ContentView: View {
    @EnvironmentObject private var store: StationStore
    @EnvironmentObject private var podcasts: PodcastStore
    @EnvironmentObject private var downloads: Downloads
    @State private var showPlayer = false

    var body: some View {
        TabView {
            RadiosView()
                .safeAreaInset(edge: .bottom) { MiniPlayer(showPlayer: $showPlayer) }
                .tabItem { Label("Radios", systemImage: "dot.radiowaves.left.and.right") }
            PodcastsView()
                .safeAreaInset(edge: .bottom) { MiniPlayer(showPlayer: $showPlayer) }
                .tabItem { Label("Podcasts", systemImage: "mic") }
            AlbumsView()
                .safeAreaInset(edge: .bottom) { MiniPlayer(showPlayer: $showPlayer) }
                .tabItem { Label("Albums", systemImage: "square.stack") }
            SearchView()
                .safeAreaInset(edge: .bottom) { MiniPlayer(showPlayer: $showPlayer) }
                .tabItem { Label("Rechercher", systemImage: "magnifyingglass") }
            SettingsView()
                .tabItem { Label("Réglages", systemImage: "gearshape") }
        }
        .sheet(isPresented: $showPlayer) { NowPlayingView() }
        .alert(store.message ?? podcasts.message ?? downloads.lastError ?? "",
               isPresented: Binding(get: { store.message != nil || podcasts.message != nil || downloads.lastError != nil },
                                    set: { if !$0 { store.message = nil; podcasts.message = nil; downloads.clearError() } })) {
            Button("OK", role: .cancel) {}
        }
    }
}

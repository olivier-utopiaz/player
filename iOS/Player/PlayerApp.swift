import AppIntents
import BackgroundTasks
import SwiftUI
import UserNotifications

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
                    SyncCenter.shared.start(source: AppSyncSource())
                    engine.restoreLastStation()
                    PlayerShortcuts.updateAppShortcutParameters()
                    _ = AlarmClock.shared
                    UNUserNotificationCenter.current().delegate = NotificationRouter.shared
                    _ = Recorder.shared
                    WidgetSync.shared.update()
                    History.shared.startWatching()
                    Task { await podcasts.load() }
                    // Index construit une seule fois ; ensuite, mise à jour à la demande (menu •••).
                    if !folders.isEmpty, folders.albums.isEmpty { Task { await folders.scan() } }
                    Task { await SubsonicLibrary.shared.start() }
                    await plex.start()
                }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active { AlarmClock.shared.catchUp() }
                    if phase == .background {
                        ListeningStats.shared.save()
                        PlayerApp.scheduleRefresh()
                    }
                }
                .onChange(of: store.favorites) { _, _ in WidgetSync.shared.update() }
                .onChange(of: store.stations) { _, list in
                    engine.stations = list
                    PlayerShortcuts.updateAppShortcutParameters()
                }
        }
        // Nouveaux épisodes vérifiés en arrière-plan, quelques fois par jour selon iOS.
        .backgroundTask(.appRefresh(PlayerApp.refreshID)) {
            await PodcastStore.shared.backgroundRefresh()
            await PlayerApp.scheduleRefresh()
        }
    }

    static let refreshID = "net.utopiaz.player.refresh"

    @MainActor static func scheduleRefresh() {
        let req = BGAppRefreshTaskRequest(identifier: refreshID)
        req.earliestBeginDate = Date().addingTimeInterval(2 * 3600)
        try? BGTaskScheduler.shared.submit(req)
    }
}

/// Le grand lecteur : en feuille sur iPhone, en plein écran sur iPad.
struct PlayerPresentation: ViewModifier {
    @Binding var isPresented: Bool

    func body(content: Content) -> some View {
        if UIDevice.current.userInterfaceIdiom == .pad {
            content.fullScreenCover(isPresented: $isPresented) { NowPlayingView() }
        } else {
            content.sheet(isPresented: $isPresented) { NowPlayingView() }
        }
    }
}

/// Sur iPad (iOS 18 et plus), les onglets deviennent une barre latérale qu'on peut afficher ou masquer.
struct SidebarTabs: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) { content.tabViewStyle(.sidebarAdaptable) } else { content }
    }
}

struct ContentView: View {
    @EnvironmentObject private var store: StationStore
    @EnvironmentObject private var podcasts: PodcastStore
    @EnvironmentObject private var downloads: Downloads
    @ObservedObject private var recorder = Recorder.shared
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
            ForYouView()
                .safeAreaInset(edge: .bottom) { MiniPlayer(showPlayer: $showPlayer) }
                .tabItem { Label("Pour toi", systemImage: "heart.text.square") }
        }
        .modifier(SidebarTabs())
        .modifier(PlayerPresentation(isPresented: $showPlayer))
        .alert(store.message ?? podcasts.message ?? downloads.lastError ?? recorder.message ?? "",
               isPresented: Binding(get: { store.message != nil || podcasts.message != nil || downloads.lastError != nil || recorder.message != nil },
                                    set: { if !$0 { store.message = nil; podcasts.message = nil; downloads.clearError(); recorder.message = nil } })) {
            Button("OK", role: .cancel) {}
        }
    }
}

import SwiftUI
import UserNotifications

@main
struct PlayerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var store = StationStore()
    @StateObject private var plex = PlexLibrary()
    @StateObject private var local = LocalLibrary()
    @StateObject private var podcasts = PodcastStore()
    @StateObject private var engine = AudioEngine()
    @StateObject private var settings = AppSettings.shared
    @StateObject private var ui = UIState()
    @StateObject private var cast = CastManager()

    var body: some Scene {
        Window("Player", id: "main") {
            ContentView()
                .modifier(Models(store: store, plex: plex, local: local, podcasts: podcasts, engine: engine, settings: settings, ui: ui, cast: cast))
                .modifier(SingleWindow(id: "main", ui: ui, settings: settings))
                .frame(minWidth: 820, minHeight: 520)
                .tint(Theme.accent)
                .task { startOnce() }
                .onReceive(store.$stations) { engine.stations = $0 }
        }
        .defaultSize(width: 1220, height: 800)
        .commands {
            CommandMenu("Lecture") {
                Button(engine.isPlaying ? "Pause" : "Lecture") { engine.togglePlay() }
                Button("Suivant") { engine.next() }.keyboardShortcut(.rightArrow, modifiers: .command)
                Button("Précédent") { engine.previous() }.keyboardShortcut(.leftArrow, modifiers: .command)
                Divider()
                OpenWindowButton(title: "Grand lecteur", id: "player").keyboardShortcut("l", modifiers: .command)
                Menu("Arrêt programmé") { SleepTimerMenuItems() }
                Button("Réveil…") { ui.sheet = .alarm }
                Divider()
                OpenWindowButton(title: "Mini lecteur", id: "mini").keyboardShortcut("m", modifiers: [.command, .shift])
                OpenWindowButton(title: "Mode soirée", id: "party").keyboardShortcut("f", modifiers: [.command, .shift])
                Divider()
                Button("Recharger radios, podcasts et albums") {
                    store.load()
                    Task { await podcasts.load() }
                    Task { await local.scan() }
                }
                .keyboardShortcut("r", modifiers: .command)
            }
            CommandGroup(replacing: .appInfo) {
                Button("À propos de Player") { AboutPanel.show() }
            }
            CommandGroup(replacing: .help) {
                OpenWindowButton(title: "Aide de Player", id: "help").keyboardShortcut("?", modifiers: .command)
            }
            CommandGroup(after: .newItem) {
                Button("Nouvelle radio…") {
                    ui.sheet = .editStation(Station(title: "", url: "", group: "Mes ajouts", style: "", image: ""), isNew: true)
                }
                .keyboardShortcut("n", modifiers: .command)
                Button("Chercher une radio dans le monde…") { ui.sheet = .searchRadio("") }
                Button("S'abonner à un podcast…") { ui.sheet = .searchPodcast("") }
                Button("Ajouter un dossier de musique…") { local.addFolder() }
                Divider()
                Button("Importer une playlist de radios…") { store.importPlaylist() }
                Button("Importer des podcasts (OPML)…") { Task { await podcasts.importOPML() } }
                Divider()
                Button("Revoir l'accueil…") { settings.onboarded = false }
            }
        }

        Window("Lecteur", id: "player") {
            PlayerWindowView()
                .modifier(Models(store: store, plex: plex, local: local, podcasts: podcasts, engine: engine, settings: settings, ui: ui, cast: cast))
                .modifier(SingleWindow(id: "player", ui: ui, settings: settings))
                .task { startOnce() }
                .onReceive(store.$stations) { engine.stations = $0 }
        }
        .windowStyle(.hiddenTitleBar)
        // The window takes the size of each theme; the original style stays resizable.
        .windowResizability(.contentSize)
        .defaultSize(width: 1100, height: 880)

        Window("Aide de Player", id: "help") {
            HelpView()
        }
        .defaultSize(width: 760, height: 760)

        Window("Mini lecteur", id: "mini") {
            MiniPlayerView()
                .modifier(Models(store: store, plex: plex, local: local, podcasts: podcasts, engine: engine, settings: settings, ui: ui, cast: cast))
                .modifier(SingleWindow(id: "mini", ui: ui, settings: settings))
                .task { startOnce() }
                .onReceive(store.$stations) { engine.stations = $0 }
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .defaultPosition(.topTrailing)

        Window("Mode soirée", id: "party") {
            PartyView()
                .modifier(Models(store: store, plex: plex, local: local, podcasts: podcasts, engine: engine, settings: settings, ui: ui, cast: cast))
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1280, height: 800)

        Settings {
            SettingsView()
                .modifier(Models(store: store, plex: plex, local: local, podcasts: podcasts, engine: engine, settings: settings, ui: ui, cast: cast))
        }

        MenuBarExtra {
            MenuBarContent().environmentObject(engine)
        } label: {
            MenuBarLabel().environmentObject(engine)
        }
    }

    /// Starts the app's services, once, from whichever window opens first: macOS can bring back
    /// a player without the main window.
    private func startOnce() {
        guard appDelegate.engine == nil else { return }
        appDelegate.engine = engine
        Hub.engine = engine; Hub.store = store; Hub.podcasts = podcasts; Hub.local = local
        UNUserNotificationCenter.current().delegate = NotificationRouter.shared
        // Radio recording is not part of App Store builds (guideline 5.2.3), as on iOS.
        #if !APP_STORE
        _ = Recorder.shared
        #endif
        History.shared.startWatching()
        engine.cast = cast
        cast.engine = engine
        cast.startDiscovery()
        SleepTimer.shared.engine = engine
        AlarmClock.shared.engine = engine
        AlarmClock.shared.start()
        UIStateBridge.ui = ui
        store.load()
        engine.stations = store.stations
        SyncCenter.shared.start(source: AppSyncSource(store: store, podcasts: podcasts, settings: settings))
        engine.restoreLastStation()
        // Quit while listening to an episode with the full player open: it opens again on that episode.
        if engine.current?.kind == .episode, settings.onboarded, UserDefaults.standard.bool(forKey: AppDelegate.playerWindowKey),
           WindowSwitcher.shared.current != "player" {
            ui.reopenPlayerWindow = true
        }
        if settings.notifications && settings.onboarded { Notifier.ask() }
        // Not tied to a window: the main one can close (full or mini player) before the loading ends.
        Task {
            async let p: Void = podcasts.load()
            async let x: Void = plex.start()
            async let l: Void = local.scan()
            async let b: Void = SubsonicLibrary.shared.start()
            _ = await (p, x, l, b)
        }
    }
}

/// All the app's data, for each window.
struct Models: ViewModifier {
    let store: StationStore
    let plex: PlexLibrary
    let local: LocalLibrary
    let podcasts: PodcastStore
    let engine: AudioEngine
    let settings: AppSettings
    let ui: UIState
    let cast: CastManager

    func body(content: Content) -> some View {
        content
            .environmentObject(store).environmentObject(plex).environmentObject(local)
            .environmentObject(podcasts).environmentObject(engine).environmentObject(settings).environmentObject(ui)
            .environmentObject(cast)
    }
}

struct OpenWindowButton: View {
    let title: String
    let id: String
    @Environment(\.openWindow) private var openWindow
    var body: some View { Button(title.loc) { openWindow(id: id) } }
}

/// The app stays in the menu bar when the window is closed, and the space bar
/// pauses everywhere, except while typing text.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    var engine: AudioEngine?
    private var monitor: Any?

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    /// Whether the full player window was open when Player was quit.
    static let playerWindowKey = "player-window-open"

    func applicationWillTerminate(_ notification: Notification) {
        Self.saveState(engine)
    }

    /// Saves what the next launch picks up: listening position and full player window.
    static func saveState(_ engine: AudioEngine?) {
        engine?.saveProgressNow()
        // SwiftUI names the window after its id ("player-AppWindow-1").
        let open = NSApp.windows.contains { $0.isVisible && ($0.identifier?.rawValue.hasPrefix("player") ?? false) }
        UserDefaults.standard.set(open, forKey: playerWindowKey)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == 49, event.modifierFlags.intersection(.deviceIndependentFlagsMask).isEmpty,
                  !(NSApp.keyWindow?.firstResponder is NSText), let engine = self?.engine else { return event }
            MainActor.assumeIsolated { engine.togglePlay() }
            return nil
        }
    }
}

/// "About" window, with the credits.
enum AboutPanel {
    @MainActor
    static func show() {
        let credits = NSMutableAttributedString(
            string: "Radios, albums et podcasts réunis dans une seule app.\n\nConçu par Olivier (utopiaz.net), développé avec Claude, l'IA d'Anthropic.\n\nLogiciel libre sous licence GNU GPL v3.".loc,
            attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.labelColor])
        let center = NSMutableParagraphStyle()
        center.alignment = .center
        credits.addAttribute(.paragraphStyle, value: center, range: NSRange(location: 0, length: credits.length))
        NSApp.orderFrontStandardAboutPanel(options: [.credits: credits])
        NSApp.activate(ignoringOtherApps: true)
    }
}

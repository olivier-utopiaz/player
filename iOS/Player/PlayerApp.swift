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

    init() { WatchSync.shared.start() }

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
                    AppLaunch.start()
                    // Closed while listening to an episode with the full player open: it opens again on that episode.
                    if engine.current?.kind == .episode, UserDefaults.standard.bool(forKey: AppRouter.playerOpenKey) {
                        AppRouter.shared.reopenPlayer = true
                    }
                }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active {
                        engine.resumeAfterInterruptionIfNeeded()
                        AlarmClock.shared.catchUp()
                    }
                    if phase == .background {
                        engine.saveProgressNow()
                        // iOS may suspend Player before the usual wait is over.
                        WatchSync.shared.send()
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
        // New episodes checked in the background, a few times a day as iOS allows.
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

/// What Player prepares once per launch, whichever screen comes first: the iPhone window or CarPlay.
@MainActor enum AppLaunch {
    private static var started = false

    /// Returns false when it was already done.
    @discardableResult
    static func start(fromCar: Bool = false) -> Bool {
        guard !started else { return false }
        started = true
        AlarmClock.launchedByCar = fromCar
        let store = StationStore.shared.loaded()
        if DefaultSelection.installedThisLaunch { UserDefaults.standard.set(true, forKey: AppRouter.welcomeDueKey) }
        let engine = AudioEngine.shared
        let folders = FolderLibrary.shared
        engine.stations = store.stations
        SyncCenter.shared.start(source: AppSyncSource())
        engine.restoreLastStation()
        PlayerShortcuts.updateAppShortcutParameters()
        _ = AlarmClock.shared
        UNUserNotificationCenter.current().delegate = NotificationRouter.shared
        #if !APP_STORE
        _ = Recorder.shared
        #endif
        WidgetSync.shared.update()
        History.shared.startWatching()
        Task { await PodcastStore.shared.load() }
        // Index built only once; afterwards, updated on demand (••• menu).
        if !folders.isEmpty, folders.albums.isEmpty { Task { await folders.scan(); PlayerShortcuts.updateAppShortcutParameters() } }
        // Siri learns the names of the albums once they are there.
        Task { await SubsonicLibrary.shared.start(); PlayerShortcuts.updateAppShortcutParameters() }
        Task { await PlexLibrary.shared.start(); PlayerShortcuts.updateAppShortcutParameters() }
        return true
    }
}

/// The full player: as a sheet on iPhone, full screen on iPad.
struct PlayerPresentation: ViewModifier {
    @Binding var isPresented: Bool
    /// Where the full player zooms out from (the iOS 26 mini player), if any.
    var zoom: Namespace.ID? = nil

    func body(content: Content) -> some View {
        if UIDevice.current.userInterfaceIdiom == .pad {
            content.fullScreenCover(isPresented: $isPresented) { NowPlayingView().modifier(ZoomFromMiniPlayer(zoom: zoom)) }
        } else {
            content.sheet(isPresented: $isPresented) { NowPlayingView().modifier(ZoomFromMiniPlayer(zoom: zoom)) }
        }
    }
}

/// On iPad (iOS 18 and later), the tabs become a sidebar that can be shown or hidden.
struct SidebarTabs: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) { content.tabViewStyle(.sidebarAdaptable) } else { content }
    }
}

/// One tab of the main screen, with the mini player above the tab bar.
/// (A modifier rather than five repeated chains: the compiler could no longer type-check them in reasonable time.)
struct AppTabItem: ViewModifier {
    let title: LocalizedStringKey
    let icon: String
    let tab: AppTab
    @Binding var showPlayer: Bool

    func body(content: Content) -> some View {
        content
            .safeAreaInset(edge: .bottom) {
                // From iOS 26.1 the mini player is the tab bar's accessory instead (MiniPlayerAccessory).
                if !MiniPlayerAccessory.isAvailable { MiniPlayer(showPlayer: $showPlayer) }
            }
            .tabItem { Label(title, systemImage: icon) }
            .tag(tab)
    }
}

struct ContentView: View {
    @EnvironmentObject private var store: StationStore
    @EnvironmentObject private var podcasts: PodcastStore
    @EnvironmentObject private var downloads: Downloads
    @ObservedObject private var recorder = Recorder.shared
    @ObservedObject private var router = AppRouter.shared
    @AppStorage(AppRouter.welcomeKey) private var welcomeSeen = false
    @State private var showPlayer = false
    @Namespace private var playerZoom

    var body: some View {
        TabView(selection: $router.tab) {
            RadiosView()
                .modifier(AppTabItem(title: "Radios", icon: "dot.radiowaves.left.and.right", tab: .radios, showPlayer: $showPlayer))
            PodcastsView()
                .modifier(AppTabItem(title: "Podcasts", icon: "mic", tab: .podcasts, showPlayer: $showPlayer))
            AlbumsView()
                .modifier(AppTabItem(title: "Albums", icon: "square.stack", tab: .albums, showPlayer: $showPlayer))
            SearchView()
                .modifier(AppTabItem(title: "Rechercher", icon: "magnifyingglass", tab: .search, showPlayer: $showPlayer))
            ForYouView()
                .modifier(AppTabItem(title: "Mes écoutes", icon: "heart.text.square", tab: .forYou, showPlayer: $showPlayer))
        }
        .modifier(SidebarTabs())
        .modifier(MiniPlayerAccessory(showPlayer: $showPlayer, zoom: playerZoom))
        .modifier(PlayerPresentation(isPresented: $showPlayer, zoom: MiniPlayerAccessory.isAvailable ? playerZoom : nil))
        .onChange(of: showPlayer) { _, open in UserDefaults.standard.set(open, forKey: AppRouter.playerOpenKey) }
        .onChange(of: router.playerRequests) { _, _ in showPlayer = true }
        .onReceive(router.$reopenPlayer) { reopen in
            // Not on top of the welcome screens.
            guard reopen, !router.showWelcome else { return }
            router.reopenPlayer = false
            showPlayer = true
        }
        .fullScreenCover(isPresented: $router.showWelcome, onDismiss: router.welcomeClosed) { WelcomeView() }
        .task { showWelcomeIfNeeded() }
        .alert(alertMessage, isPresented: showAlert) {
            Button("OK", role: .cancel) {}
        }
    }

    /// The first message to show, from the stores that report errors.
    private var alertMessage: String {
        store.message ?? podcasts.message ?? downloads.lastError ?? recorder.message ?? ""
    }

    private var showAlert: Binding<Bool> {
        Binding(get: { store.message != nil || podcasts.message != nil || downloads.lastError != nil || recorder.message != nil },
                set: { if !$0 { store.message = nil; podcasts.message = nil; downloads.clearError(); recorder.message = nil } })
    }

    /// The welcome screens are shown only once. Someone who already has radio stations, podcasts or albums
    /// (a tester updating the app) does not see them: they can see them again from Settings.
    private func showWelcomeIfNeeded() {
        guard !welcomeSeen else { return }
        // The default selection does not count: it is a new install.
        let isNew = DefaultSelection.installedThisLaunch || UserDefaults.standard.bool(forKey: AppRouter.welcomeDueKey)
        let hasContent = !isNew && (!store.stations.isEmpty
            || FileManager.default.fileExists(atPath: PodcastStore.opml.path)
            || !FolderLibrary.shared.isEmpty
            || PlexLibrary.shared.isSignedIn)
        if hasContent { welcomeSeen = true } else { router.showWelcome = true }
    }
}

// MARK: - Welcome

enum AppTab: String, Hashable { case radios, podcasts, albums, search, forYou }

/// The actions that can be started from the welcome screens. Each one opens the screen that already exists in its tab.
enum StartAction: Hashable { case importRadios, addFolder, connectNextcloud, connectPlex, searchPodcast, importOPML }

/// Displayed tab, welcome screens, and the action to run when the tab concerned appears.
@MainActor final class AppRouter: ObservableObject {
    static let shared = AppRouter()
    static let welcomeKey = "accueil-vu"
    /// New install: the welcome screens may have to wait for a later launch (first launch from a car).
    static let welcomeDueKey = "welcome-due"
    /// Whether the full player was open when Player was closed.
    static let playerOpenKey = "full-player-open"
    private static let tabKey = "tab"

    /// The last tab used: Player reopens on it.
    @Published var tab: AppTab = AppTab(rawValue: UserDefaults.standard.string(forKey: AppRouter.tabKey) ?? "") ?? .radios {
        didSet { UserDefaults.standard.set(tab.rawValue, forKey: Self.tabKey) }
    }
    /// At launch: reopen the full player on the episode that was playing.
    @Published var reopenPlayer = false
    /// Goes up each time a screen asks for the full player.
    @Published private(set) var playerRequests = 0
    @Published var showWelcome = false
    @Published private(set) var pending: StartAction?
    private var queued: StartAction?
    private var replayAfterSettings = false

    func openPlayer() { playerRequests += 1 }

    /// Closes the welcome screens on a tab. The action runs once the welcome screens are closed
    /// (a presentation cannot open another one while it is closing).
    func finishWelcome(on tab: AppTab = .radios, then action: StartAction? = nil) {
        UserDefaults.standard.set(true, forKey: Self.welcomeKey)
        self.tab = tab
        queued = action
        showWelcome = false
    }

    /// Called when the welcome screens have finished closing.
    func welcomeClosed() {
        guard let action = queued else { return }
        queued = nil
        // iOS calls onDismiss before the very end of the animation: we wait a brief moment
        // so that the file picker or the sheet can open.
        Task {
            try? await Task.sleep(for: .milliseconds(400))
            pending = action
        }
    }

    /// "See the welcome screens again": they open once the Settings sheet has finished closing.
    func replayWelcome() { replayAfterSettings = true }

    func settingsClosed() {
        guard replayAfterSettings else { return }
        replayAfterSettings = false
        showWelcome = true
    }

    /// Takes the action if it is the expected one: the view that receives it runs it with its own state.
    func take(_ action: StartAction) -> Bool {
        guard pending == action else { return false }
        pending = nil
        return true
    }
}

/// First launch welcome, in three screens: what Player does, your privacy, where to start.
struct WelcomeView: View {
    @ObservedObject private var router = AppRouter.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var page = 0
    private let pages = 3

    var body: some View {
        NavigationStack {
            ZStack {
                switch page {
                case 0: WelcomeIntroPage().transition(pageTransition)
                case 1: WelcomePrivacyPage().transition(pageTransition)
                default: WelcomeStartPage().transition(pageTransition)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(.systemGroupedBackground))
            .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar }
            .toolbar {
                if page > 0 {
                    ToolbarItem(placement: .topBarLeading) {
                        Button { go(to: page - 1) } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "chevron.backward").fontWeight(.semibold)
                                Text("Retour")
                            }
                        }
                        .accessibilityLabel("Retour")
                    }
                }
                if page < pages - 1 {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Passer") { router.finishWelcome() }
                            .accessibilityHint("Ferme l'accueil")
                    }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private var pageTransition: AnyTransition {
        reduceMotion ? .opacity : .asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .opacity)
    }

    private func go(to p: Int) {
        if reduceMotion { page = p } else { withAnimation(.easeOut(duration: 0.25)) { page = p } }
    }

    private var bottomBar: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                ForEach(0..<pages, id: \.self) { i in
                    Circle().fill(i == page ? Color.accentColor : Color.secondary.opacity(0.35)).frame(width: 8, height: 8)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Étape \(page + 1) sur \(pages)")

            if page < pages - 1 {
                Button { go(to: page + 1) } label: {
                    Text("Continuer").font(.headline).frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
            } else {
                Button { router.finishWelcome() } label: {
                    Text("Plus tard").font(.headline).frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .accessibilityHint("Ferme l'accueil et ouvre tes radios")
            }
        }
        .controlSize(.large)
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
        .background(.bar)
    }
}

/// Screen 1: what Player does.
private struct WelcomeIntroPage: View {
    @ScaledMetric(relativeTo: .largeTitle) private var iconSize: CGFloat = 88

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                VStack(spacing: 14) {
                    AppIconImage(size: min(iconSize, 140))
                    Text("Bienvenue dans Player")
                        .font(.largeTitle.bold())
                        .accessibilityAddTraits(.isHeader)
                    Text("Tes radios, tes albums et tes podcasts, dans une seule app.")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)

                VStack(alignment: .leading, spacing: 24) {
                    WelcomeFeature(symbol: "dot.radiowaves.left.and.right", title: "Des radios du monde entier",
                                   text: "Plus de 50 000 stations, avec le titre en cours et sa pochette.")
                    WelcomeFeature(symbol: "square.stack", title: "Tes albums, où qu'ils soient",
                                   text: "Dans iCloud Drive, Nextcloud, kDrive, Google Drive, OneDrive ou sur ton serveur Plex.")
                    WelcomeFeature(symbol: "heart", title: "Soutiens les artistes",
                                   text: "Player lit ta musique, mais rien ne remplace un vrai soutien : achète leurs albums, en CD, en vinyle ou en téléchargement, et va les voir en concert.")
                    WelcomeFeature(symbol: "mic", title: "Tes podcasts",
                                   text: "Abonne‑toi depuis l'annuaire Apple Podcasts. Player se souvient où tu t'es arrêté.")
                    WelcomeFeature(symbol: "alarm", title: "Réveil en musique et écoute hors ligne",
                                   text: "Réveille‑toi avec ta radio, et garde albums et épisodes dans l'iPhone pour les écouter sans réseau.")
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 20)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
    }
}

/// App icon, read from the bundle; a symbol if it cannot be found.
struct AppIconImage: View {
    let size: CGFloat

    private static let icon: UIImage? = {
        guard let icons = Bundle.main.infoDictionary?["CFBundleIcons"] as? [String: Any],
              let primary = icons["CFBundlePrimaryIcon"] as? [String: Any],
              let files = primary["CFBundleIconFiles"] as? [String],
              let name = files.last else { return nil }
        return UIImage(named: name)
    }()

    var body: some View {
        Group {
            if let icon = Self.icon {
                Image(uiImage: icon).resizable().scaledToFit()
            } else {
                Image(systemName: "dot.radiowaves.left.and.right")
                    .resizable().scaledToFit().padding(size * 0.22)
                    .foregroundStyle(.white)
                    .background(Color.accentColor.gradient)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.225, style: .continuous))
        .accessibilityHidden(true)
    }
}

private struct WelcomeFeature: View {
    let symbol: String
    let title: String
    let text: String
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .title2) private var iconWidth: CGFloat = 36

    var body: some View {
        // At very large text sizes, the icon moves above so the text gets the full width.
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 16))
        layout {
            Image(systemName: symbol)
                .font(.title2)
                .foregroundStyle(.tint)
                .frame(width: iconWidth, alignment: typeSize.isAccessibilitySize ? .leading : .center)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title.loc).font(.headline)
                Text(text.loc).font(.subheadline).foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Screen 2: your privacy. No permission request here: we only explain.
private struct WelcomePrivacyPage: View {
    var body: some View {
        List {
            Section {
            } header: {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Ta vie privée")
                        .font(.largeTitle.bold())
                        .fixedSize(horizontal: false, vertical: true)
                        .foregroundStyle(Color(.label))
                        .accessibilityAddTraits(.isHeader)
                    Label {
                        Text("Ni compte, ni publicité, ni pistage.").font(.title3.weight(.semibold)).foregroundStyle(Color(.label))
                    } icon: {
                        Image(systemName: "hand.raised.fill").foregroundStyle(.green)
                    }
                }
                .textCase(nil)
                .padding(.top, 8)
            }

            Section("Ce qui reste dans ton iPhone") {
                Text("Tes radios, tes abonnements, ce que tu as écouté, ton temps d'écoute et tes téléchargements. Rien n'est envoyé ailleurs.")
            }

            Section {
                Text("Ce que tu écoutes et tes recherches : les radios sur radio‑browser.info, les podcasts sur Apple Podcasts, les pochettes et les infos sur les titres sur MusicBrainz et Deezer.")
                Text("Plex et Nextcloud se connectent directement à ton propre serveur.")
            } header: {
                Text("Ce qui passe par Internet")
            }

            Section {
                WelcomeRow(symbol: "bell.badge", title: "Notifications",
                           text: "Pour le réveil, les nouveaux épisodes, les artistes que tu suis et les enregistrements programmés. Player les demande la première fois que tu actives l'une de ces fonctions.")
                WelcomeRow(symbol: "network", title: "Réseau local",
                           text: "Pour joindre ton serveur Plex ou Nextcloud à la maison. Player le demande à la première connexion.")
                WelcomeRow(symbol: "folder", title: "Tes dossiers",
                           text: "Player ne lit que les dossiers de musique que tu choisis dans Fichiers.")
            } header: {
                Text("Ce que Player te demandera, plus tard")
            } footer: {
                Text("Si tu refuses, seule la fonction concernée ne marchera pas : tout le reste fonctionne. Tu pourras changer d'avis dans Réglages › Player.")
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .frame(maxWidth: 760)
        .frame(maxWidth: .infinity)
    }
}

private struct WelcomeRow: View {
    let symbol: String
    let title: String
    let text: String

    var body: some View {
        WelcomeRowLabel(symbol: symbol, title: title, text: text)
            .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

/// Icon and two lines of text of a welcome row. At very large text sizes,
/// the icon moves above the text so it keeps the full width (a Label put it inline with the title).
private struct WelcomeRowLabel: View {
    let symbol: String
    let title: String
    let text: String
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .body) private var iconWidth: CGFloat = 28

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 14))
        layout {
            Image(systemName: symbol)
                .font(.body)
                .foregroundStyle(.tint)
                .frame(width: iconWidth, alignment: typeSize.isAccessibilitySize ? .leading : .center)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title.loc).font(.body.weight(.semibold)).foregroundStyle(Color(.label))
                Text(text.loc).font(.subheadline).foregroundStyle(Color(.secondaryLabel))
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Screen 3: where to start. Each choice closes the welcome screens and opens the screen that already exists.
private struct WelcomeStartPage: View {
    @ObservedObject private var router = AppRouter.shared

    var body: some View {
        List {
            Section {
            } header: {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Par où commencer ?")
                        .font(.largeTitle.bold())
                        .fixedSize(horizontal: false, vertical: true)
                        .foregroundStyle(Color(.label))
                        .accessibilityAddTraits(.isHeader)
                    Text("Choisis une première étape. Tout reste possible plus tard, depuis chaque onglet.")
                        .font(.body)
                        .foregroundStyle(Color(.secondaryLabel))
                }
                .textCase(nil)
                .padding(.top, 8)
            }

            Section("Radios") {
                StartRow(symbol: "magnifyingglass", title: "Écouter une radio",
                         text: "FIP, jazz, rock… parmi plus de 50 000 stations") { router.finishWelcome(on: .search) }
                StartRow(symbol: "square.and.arrow.down", title: "Importer mes radios",
                         text: "Depuis Player Mac ou VLC (.xspf, .m3u)") { router.finishWelcome(on: .radios, then: .importRadios) }
            }
            Section("Albums") {
                StartRow(symbol: "folder.badge.plus", title: "Ajouter mon dossier de musique",
                         text: "iCloud Drive, kDrive, Google Drive, OneDrive…") { router.finishWelcome(on: .albums, then: .addFolder) }
                StartRow(symbol: "cloud", title: "Connecter Nextcloud",
                         text: "Tes morceaux lus en direct, sans les télécharger") { router.finishWelcome(on: .albums, then: .connectNextcloud) }
                StartRow(symbol: "play.square.stack", title: "Connecter Plex",
                         text: "Avec un code, sans mot de passe dans l'app") { router.finishWelcome(on: .albums, then: .connectPlex) }
            }
            Section("Podcasts") {
                StartRow(symbol: "mic.badge.plus", title: "Suivre un podcast",
                         text: "Dans l'annuaire Apple Podcasts") { router.finishWelcome(on: .podcasts, then: .searchPodcast) }
                StartRow(symbol: "doc.badge.plus", title: "Importer mes abonnements",
                         text: "Fichier OPML de Player Mac ou d'une autre app") { router.finishWelcome(on: .podcasts, then: .importOPML) }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .frame(maxWidth: 760)
        .frame(maxWidth: .infinity)
    }
}

private struct StartRow: View {
    let symbol: String
    let title: String
    let text: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                WelcomeRowLabel(symbol: symbol, title: title, text: text)
                Spacer(minLength: 0)
                Image(systemName: "chevron.forward")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color(.tertiaryLabel))
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

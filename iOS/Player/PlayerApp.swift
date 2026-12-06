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
    @ObservedObject private var router = AppRouter.shared
    @AppStorage(AppRouter.welcomeKey) private var welcomeSeen = false
    @State private var showPlayer = false

    var body: some View {
        TabView(selection: $router.tab) {
            RadiosView()
                .safeAreaInset(edge: .bottom) { MiniPlayer(showPlayer: $showPlayer) }
                .tabItem { Label("Radios", systemImage: "dot.radiowaves.left.and.right") }
                .tag(AppTab.radios)
            PodcastsView()
                .safeAreaInset(edge: .bottom) { MiniPlayer(showPlayer: $showPlayer) }
                .tabItem { Label("Podcasts", systemImage: "mic") }
                .tag(AppTab.podcasts)
            AlbumsView()
                .safeAreaInset(edge: .bottom) { MiniPlayer(showPlayer: $showPlayer) }
                .tabItem { Label("Albums", systemImage: "square.stack") }
                .tag(AppTab.albums)
            SearchView()
                .safeAreaInset(edge: .bottom) { MiniPlayer(showPlayer: $showPlayer) }
                .tabItem { Label("Rechercher", systemImage: "magnifyingglass") }
                .tag(AppTab.search)
            ForYouView()
                .safeAreaInset(edge: .bottom) { MiniPlayer(showPlayer: $showPlayer) }
                .tabItem { Label("Pour toi", systemImage: "heart.text.square") }
                .tag(AppTab.forYou)
        }
        .modifier(SidebarTabs())
        .modifier(PlayerPresentation(isPresented: $showPlayer))
        .fullScreenCover(isPresented: $router.showWelcome, onDismiss: router.welcomeClosed) { WelcomeView() }
        .task { showWelcomeIfNeeded() }
        .alert(store.message ?? podcasts.message ?? downloads.lastError ?? recorder.message ?? "",
               isPresented: Binding(get: { store.message != nil || podcasts.message != nil || downloads.lastError != nil || recorder.message != nil },
                                    set: { if !$0 { store.message = nil; podcasts.message = nil; downloads.clearError(); recorder.message = nil } })) {
            Button("OK", role: .cancel) {}
        }
    }

    /// L'accueil s'affiche une seule fois. Une personne qui a déjà des radios, des podcasts ou des albums
    /// (testeur qui met l'app à jour) ne le voit pas : elle peut le revoir depuis Réglages.
    private func showWelcomeIfNeeded() {
        guard !welcomeSeen else { return }
        // La sélection par défaut, copiée à ce lancement, ne compte pas : c'est une nouvelle installation.
        let hasContent = !DefaultSelection.installedThisLaunch && (!store.stations.isEmpty
            || FileManager.default.fileExists(atPath: PodcastStore.opml.path)
            || !FolderLibrary.shared.isEmpty
            || PlexLibrary.shared.isSignedIn)
        if hasContent { welcomeSeen = true } else { router.showWelcome = true }
    }
}

// MARK: - Accueil

enum AppTab: Hashable { case radios, podcasts, albums, search, forYou }

/// Les actions qu'on peut lancer depuis l'accueil. Chacune ouvre l'écran qui existe déjà dans son onglet.
enum StartAction: Hashable { case importRadios, addFolder, connectNextcloud, connectPlex, searchPodcast, importOPML }

/// Onglet affiché, accueil, et action à lancer quand l'onglet concerné apparaît.
@MainActor final class AppRouter: ObservableObject {
    static let shared = AppRouter()
    static let welcomeKey = "accueil-vu"

    @Published var tab: AppTab = .radios
    @Published var showWelcome = false
    @Published private(set) var pending: StartAction?
    private var queued: StartAction?
    private var replayAfterSettings = false

    /// Ferme l'accueil sur un onglet. L'action part une fois l'accueil refermé
    /// (une présentation ne peut pas en ouvrir une autre tant qu'elle se ferme).
    func finishWelcome(on tab: AppTab = .radios, then action: StartAction? = nil) {
        UserDefaults.standard.set(true, forKey: Self.welcomeKey)
        self.tab = tab
        queued = action
        showWelcome = false
    }

    /// Appelé quand l'accueil a fini de se fermer.
    func welcomeClosed() {
        guard let action = queued else { return }
        queued = nil
        // iOS appelle onDismiss avant la toute fin de l'animation : on laisse un court instant
        // pour que le sélecteur de fichiers ou la feuille puisse s'ouvrir.
        Task {
            try? await Task.sleep(for: .milliseconds(400))
            pending = action
        }
    }

    /// « Revoir l'accueil » : il s'ouvre quand la feuille des Réglages a fini de se fermer.
    func replayWelcome() { replayAfterSettings = true }

    func settingsClosed() {
        guard replayAfterSettings else { return }
        replayAfterSettings = false
        showWelcome = true
    }

    /// Prend l'action si c'est celle attendue : la vue qui la reçoit l'exécute avec son propre état.
    func take(_ action: StartAction) -> Bool {
        guard pending == action else { return false }
        pending = nil
        return true
    }
}

/// Accueil du premier lancement, en trois écrans : ce que fait Player, ta vie privée, par où commencer.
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

/// Écran 1 : ce que fait Player.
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

/// Icône de l'app, lue dans le paquet ; un symbole si elle est introuvable.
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
        // Aux très grandes tailles de texte, l'icône passe au‑dessus pour laisser toute la largeur au texte.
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

/// Écran 2 : ta vie privée. Aucune demande d'autorisation ici : on explique seulement.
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

/// Icône et deux lignes de texte d'une rangée de l'accueil. Aux très grandes tailles de texte,
/// l'icône passe au‑dessus du texte pour qu'il garde toute la largeur (un Label la mettait en ligne avec le titre).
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

/// Écran 3 : par où commencer. Chaque choix ferme l'accueil et ouvre l'écran qui existe déjà.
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

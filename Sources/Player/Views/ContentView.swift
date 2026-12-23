import SwiftUI

/// Sidebar sections.
enum SidebarItem: Hashable {
    case favorites
    case allRadios
    case radioGroup(String)
    case albumsSaved
    case albumsLocal
    case albumsPlex
    case albumsSubsonic
    case podcastsLatest
    case podcastsAll
    case listening
    case journal
    case recordings
}

struct ContentView: View {
    @EnvironmentObject private var store: StationStore
    @EnvironmentObject private var plex: PlexLibrary
    @EnvironmentObject private var local: LocalLibrary
    @EnvironmentObject private var podcasts: PodcastStore
    @EnvironmentObject private var engine: AudioEngine
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var ui: UIState
    @EnvironmentObject private var cast: CastManager
    @Environment(\.openWindow) private var openWindow
    @ViewState var selection: SidebarItem? = SidebarItem.restored
    @ViewState var query = ""

    var body: some View {
        NavigationSplitView {
            sidebar
        } detail: {
            VStack(spacing: 0) {
                Group {
                    if !query.trimmingCharacters(in: .whitespaces).isEmpty {
                        SearchResultsView(query: query)
                    } else {
                        switch selection ?? .allRadios {
                        case .favorites: StationGrid(filter: .favorites)
                        case .allRadios: StationGrid(filter: .all)
                        case .radioGroup(let g): StationGrid(filter: .group(g))
                        case .albumsSaved: SavedAlbumsView()
                        case .albumsLocal: LocalAlbumsView()
                        case .albumsPlex: PlexAlbumsView()
                        case .albumsSubsonic: SubsonicAlbumsView()
                        case .podcastsLatest: LatestEpisodesView()
                        case .podcastsAll: PodcastsView()
                        case .listening: ListeningView()
                        case .journal: JournalView()
                        case .recordings: RecordingsView()
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                // A fresh view for each section: keeps the list from holding on to the previous one's content.
                .id(selection)
                NowPlayingBar()
            }
            .sheet(isPresented: Binding(get: { !settings.onboarded }, set: { if !$0 { settings.onboarded = true } })) {
                WelcomeView()
                    .environmentObject(store).environmentObject(plex).environmentObject(local)
                    .environmentObject(podcasts).environmentObject(engine).environmentObject(settings).environmentObject(ui)
                    .environmentObject(cast)
                    .interactiveDismissDisabled()
            }
            .background(TranslucentBackground())
            .navigationTitle(title.loc)
            .searchable(text: $query, placement: .toolbar, prompt: "Radios, albums, podcasts…")
            .toolbar { toolbar }
        }
        .onChange(of: selection) { _, new in new?.remember() }
        .onReceive(ui.$reopenPlayerWindow) { reopen in
            // Before this window shows, SingleWindow opens the player instead.
            guard reopen, WindowSwitcher.shared.current != nil else { return }
            ui.reopenPlayerWindow = false
            openWindow(id: "player")
        }
        .onChange(of: ui.showLocalAlbums) { _, show in
            guard show else { return }
            ui.showLocalAlbums = false
            query = ""
            selection = .albumsLocal
        }
        .sheet(item: $ui.sheet) { sheet in
            sheetContent(sheet)
                .environmentObject(store).environmentObject(plex).environmentObject(local)
                .environmentObject(podcasts).environmentObject(engine).environmentObject(settings).environmentObject(ui)
                .environmentObject(cast)
        }
        .confirmationDialog("Supprimer cette radio ?", isPresented: Binding(
            get: { ui.stationToDelete != nil }, set: { if !$0 { ui.stationToDelete = nil } }
        ), presenting: ui.stationToDelete) { s in
            Button("Supprimer « \(s.cleanTitle) »", role: .destructive) { store.delete(s) }
        } message: { _ in
            Text("Elle sera retirée de la playlist, aussi pour VLC.")
        }
    }

    // MARK: Sidebar

    private var sidebar: some View {
        List(selection: $selection) {
            Section("Radios") {
                Label("Favoris", systemImage: "star.fill").badge(settings.favorites.count).tag(SidebarItem.favorites)
                Label("Toutes les radios", systemImage: "radio").badge(store.stations.count).tag(SidebarItem.allRadios)
                ForEach(store.displayGroups.filter { !store.isCountry($0) }, id: \.self) { g in
                    Label(g.loc, systemImage: "dot.radiowaves.left.and.right").badge(count(g)).tag(SidebarItem.radioGroup(g))
                }
            }
            let countries = store.displayGroups.filter { store.isCountry($0) }
            if !countries.isEmpty {
                Section("Radios du monde") {
                    ForEach(countries, id: \.self) { g in
                        Label(g.loc, systemImage: "globe.europe.africa").badge(count(g)).tag(SidebarItem.radioGroup(g))
                    }
                }
            }
            Section("Albums") {
                Label("Ma bibliothèque", systemImage: "heart.fill")
                    .badge(local.saved.count + plex.saved.count).tag(SidebarItem.albumsSaved)
                Label("Serveur de musique", systemImage: "externaldrive.connected.to.line.below")
                    .badge(local.albums.count).tag(SidebarItem.albumsLocal)
                Label("Plex", systemImage: "play.square.stack").badge(plex.albums.count).tag(SidebarItem.albumsPlex)
                SubsonicSidebarLabel().tag(SidebarItem.albumsSubsonic)
            }
            Section("Podcasts") {
                Label("Nouveaux épisodes", systemImage: "sparkles").tag(SidebarItem.podcastsLatest)
                Label("Mes podcasts", systemImage: "mic.fill").badge(podcasts.podcasts.count).tag(SidebarItem.podcastsAll)
            }
            Section("Mes écoutes") {
                Label("Ton écoute", systemImage: "chart.bar.xaxis").tag(SidebarItem.listening)
                Label("Entendu à la radio", systemImage: "music.note.list").badge(History.shared.heard.count).tag(SidebarItem.journal)
                #if !APP_STORE
                Label("Enregistrements", systemImage: "record.circle").badge(Recorder.shared.recordings.count).tag(SidebarItem.recordings)
                #endif
            }
        }
        .listStyle(.sidebar)
        .navigationSplitViewColumnWidth(min: 210, ideal: 240, max: 320)
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Menu {
                Button {
                    ui.sheet = .editStation(Station(title: "", url: "", group: currentGroup, style: "", image: ""), isNew: true)
                } label: {
                    Label("Ajouter une radio à la main…", systemImage: "plus")
                }
                Button { ui.sheet = .searchRadio("") } label: {
                    Label("Chercher une radio dans le monde…", systemImage: "globe")
                }
                Divider()
                Button { ui.sheet = .searchPodcast("") } label: {
                    Label("S'abonner à un podcast…", systemImage: "mic.badge.plus")
                }
                Divider()
                Button { local.addFolder() } label: {
                    Label("Ajouter un dossier de musique…", systemImage: "folder.badge.plus")
                }
                Button { ui.sheet = .nextcloud } label: {
                    Label("Connecter Nextcloud…", systemImage: "cloud")
                }
            } label: {
                Label("Ajouter", systemImage: "plus")
            }
            .help("Ajouter une radio, un podcast ou un dossier de musique")
        }
    }

    @ViewBuilder
    private func sheetContent(_ sheet: UIState.Sheet) -> some View {
        switch sheet {
        case .editStation(let s, let isNew):
            StationEditor(original: s, isNew: isNew)
        case .searchRadio(let q):
            RadioSearchView(initialQuery: q)
        case .searchPodcast(let q):
            PodcastSearchView(initialQuery: q)
        case .editPodcast(let p):
            PodcastEditor(podcast: p)
        case .podcast(let id):
            PodcastDetail(podcastID: id).frame(minWidth: 640, minHeight: 620)
        case .localAlbum(let id):
            LocalAlbumDetail(albumID: id).frame(minWidth: 600, minHeight: 600)
        case .plexAlbum(let a):
            PlexAlbumDetail(album: a).frame(minWidth: 600, minHeight: 600)
        case .subsonicAlbum(let a):
            SubsonicAlbumDetail(album: a).frame(minWidth: 600, minHeight: 600)
        case .subsonicPlaylist(let p):
            SubsonicPlaylistDetail(playlist: p).frame(minWidth: 600, minHeight: 600)
        case .alarm:
            AlarmView()
        case .morning(let m):
            MorningAlbumView(source: m)
        case .nextcloud:
            NextcloudMountView()
        }
    }

    private var currentGroup: String {
        if case .radioGroup(let g) = selection ?? .allRadios { return g }
        return "Mes ajouts"
    }

    private var title: String {
        if !query.trimmingCharacters(in: .whitespaces).isEmpty { return "Recherche" }
        switch selection ?? .allRadios {
        case .favorites: return "Favoris"
        case .allRadios: return "Toutes les radios"
        case .radioGroup(let g): return g
        case .albumsSaved: return "Ma bibliothèque"
        case .albumsLocal: return "Serveur de musique"
        case .albumsPlex: return "Plex"
        case .albumsSubsonic: return SubsonicLibrary.shared.displayName
        case .podcastsLatest: return "Nouveaux épisodes"
        case .podcastsAll: return "Mes podcasts"
        case .listening: return "Ton écoute"
        case .journal: return "Entendu à la radio"
        case .recordings: return "Enregistrements"
        }
    }

    private func count(_ g: String) -> Int { store.stations.filter { $0.group == g }.count }
}

extension SidebarItem {
    private var key: String {
        switch self {
        case .favorites: return "favorites"
        case .allRadios: return "radios"
        case .radioGroup(let g): return "group:" + g
        case .albumsSaved: return "albumsSaved"
        case .albumsLocal: return "albumsLocal"
        case .albumsPlex: return "albumsAll"
        case .albumsSubsonic: return "albumsSubsonic"
        case .podcastsLatest: return "podcastsLatest"
        case .podcastsAll: return "podcastsAll"
        case .listening: return "listening"
        case .journal: return "journal"
        case .recordings: return "recordings"
        }
    }

    func remember() { UserDefaults.standard.set(key, forKey: "sidebar") }

    static var restored: SidebarItem {
        let k = UserDefaults.standard.string(forKey: "sidebar") ?? ""
        if k.hasPrefix("group:") { return .radioGroup(String(k.dropFirst(6))) }
        let map: [String: SidebarItem] = [
            "favorites": .favorites, "albumsSaved": .albumsSaved, "albumsLocal": .albumsLocal, "albumsAll": .albumsPlex, "albumsSubsonic": .albumsSubsonic,
            "podcastsLatest": .podcastsLatest, "podcastsAll": .podcastsAll,
            "listening": .listening, "journal": .journal, "recordings": .recordings
        ]
        return map[k] ?? .allRadios
    }
}

// MARK: - Search across all of Player

struct SearchResultsView: View {
    @EnvironmentObject private var store: StationStore
    @EnvironmentObject private var local: LocalLibrary
    @EnvironmentObject private var plex: PlexLibrary
    @EnvironmentObject private var podcasts: PodcastStore
    @EnvironmentObject private var ui: UIState
    let query: String
    private let columns = [GridItem(.adaptive(minimum: 140, maximum: 190), spacing: 18)]

    var body: some View {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        let radios = store.stations.filter { "\($0.title) \($0.group) \($0.style)".lowercased().contains(q) }
        let localAlbums = local.albums.filter { "\($0.title) \($0.artist)".lowercased().contains(q) }
        let plexAlbums = plex.albums.filter { "\($0.title) \($0.artist)".lowercased().contains(q) }
        let shows = podcasts.podcasts.filter { "\($0.title) \($0.author)".lowercased().contains(q) }
        let episodes = Array(podcasts.podcasts.flatMap(\.episodes).filter { $0.title.lowercased().contains(q) }.prefix(15))

        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                SectionTitle(text: "Radios", big: true)
                if radios.isEmpty { Text("Aucune de tes radios ne correspond.").foregroundStyle(.secondary) }
                LazyVGrid(columns: columns, alignment: .leading, spacing: 20) {
                    ForEach(radios) { StationTile(station: $0) }
                }
                Button { ui.sheet = .searchRadio(query) } label: {
                    Label("Chercher « \(query) » parmi les radios du monde entier", systemImage: "globe")
                }
                .buttonStyle(.link)

                if !localAlbums.isEmpty || !plexAlbums.isEmpty {
                    SectionTitle(text: "Albums", big: true)
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 20) {
                        ForEach(localAlbums) { LocalAlbumTile(album: $0) }
                        ForEach(plexAlbums) { PlexAlbumTile(album: $0) }
                    }
                }

                SectionTitle(text: "Podcasts", big: true)
                if !shows.isEmpty {
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 20) {
                        ForEach(shows) { PodcastTile(podcast: $0) }
                    }
                }
                if !episodes.isEmpty {
                    EpisodeRows(episodes: episodes, showPodcast: true)
                }
                Button { ui.sheet = .searchPodcast(query) } label: {
                    Label("Chercher « \(query) » dans tous les podcasts", systemImage: "mic.badge.plus")
                }
                .buttonStyle(.link)
                .padding(.bottom, 20)
            }
            .padding(.horizontal, 26).padding(.bottom, 20)
        }
    }
}

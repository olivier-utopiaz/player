import SwiftUI
import UniformTypeIdentifiers

/// Albums: your music folders (iCloud Drive, Nextcloud, kDrive, Google Drive, OneDrive…), your Plex server
/// and your Bandcamp collection (or a Subsonic server).
struct AlbumsView: View {
    @AppStorage("albums-source") private var source = "dossiers"
    @AppStorage(AlbumDisplay.key) private var display = AlbumDisplay.grid
    @AppStorage("crate-invited") private var invited = false
    @AppStorage("crate-guide-seen") private var guideSeen = false
    @EnvironmentObject private var plex: PlexLibrary
    @EnvironmentObject private var folders: FolderLibrary
    @ObservedObject private var subsonic = SubsonicLibrary.shared
    @ObservedObject private var router = AppRouter.shared
    @Environment(\.colorScheme) private var colorScheme

    /// The crate needs records: without any, each source shows its usual screen.
    private var hasAlbums: Bool {
        switch source {
        case "plex": return !plex.albums.isEmpty || !plex.saved.isEmpty
        case "subsonic": return !subsonic.albums.isEmpty || !subsonic.saved.isEmpty
        default: return !folders.albums.isEmpty
        }
    }
    private var inCrate: Bool { display == .crate && AlbumDisplay.crateAvailable && hasAlbums && !signingInToPlex }
    /// The code to enter is shown by the usual screen.
    private var signingInToPlex: Bool {
        if source == "plex", case .waitingForCode = plex.state { return true }
        return false
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Source", selection: $source) {
                    Text("Mes dossiers").tag("dossiers")
                    Text("Plex").tag("plex")
                    Text("Bandcamp").tag("subsonic")
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.bottom, 8)
                // The room of the record crate goes up behind the picker and the navigation bar.
                .environment(\.colorScheme, inCrate ? .dark : colorScheme)
                .zIndex(1)
                if AlbumDisplay.crateAvailable, hasAlbums, !inCrate, !invited {
                    CrateInvitation { display = .crate; invited = true } close: { invited = true }
                }
                switch source {
                case "plex": if inCrate { PlexCrate() } else { PlexAlbumsContent() }
                case "subsonic": if inCrate { SubsonicCrate() } else { SubsonicAlbumsContent() }
                default: if inCrate { FolderCrate() } else { FolderAlbumsContent() }
                }
            }
            .overlay {
                if inCrate, !guideSeen { CrateGuide { guideSeen = true }.transition(.opacity) }
            }
            .animation(.easeOut(duration: 0.2), value: guideSeen)
            .navigationTitle("Albums")
            .navigationBarTitleDisplayMode(inCrate ? .inline : .automatic)
            .toolbarColorScheme(inCrate ? .dark : nil, for: .navigationBar)
            .toolbarBackground(inCrate ? .hidden : .automatic, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { SettingsButton() }
                if AlbumDisplay.crateAvailable, hasAlbums {
                    if inCrate {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button { guideSeen = false } label: { Image(systemName: "questionmark.circle") }
                                .accessibilityLabel("Comment utiliser le bac à vinyles")
                        }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        // With its name: the icon alone went unnoticed.
                        Button { display = inCrate ? .grid : .crate; invited = true } label: {
                            HStack(spacing: 5) {
                                Image(systemName: inCrate ? "square.grid.2x2" : "opticaldisc")
                                Text(inCrate ? "Grille" : "Vinyles")
                            }
                            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                        }
                        .accessibilityLabel(inCrate ? "Afficher en grille" : "Afficher dans le bac à vinyles")
                    }
                }
            }
            .navigationDestination(for: PlexAlbum.self) { AlbumDetail(album: $0) }
            .navigationDestination(for: SubsonicAlbum.self) { SubsonicAlbumDetail(album: $0) }
            .navigationDestination(for: SubsonicPlaylist.self) { SubsonicPlaylistDetail(playlist: $0) }
            .navigationDestination(for: FolderAlbum.self) { FolderAlbumDetail(album: $0) }
            .navigationDestination(for: FolderPath.self) { FolderBrowserView(path: $0) }
            .onChange(of: router.pending, initial: true) { _, action in
                // From the home screen: choose the right source; the folder and Nextcloud open in "My folders".
                // The grid does it, not the crate.
                if action == .addFolder || action == .connectNextcloud { source = "dossiers"; display = .grid }
                if router.take(.connectPlex) {
                    source = "plex"
                    if !plex.isSignedIn { Task { await plex.signIn() } }
                }
            }
        }
    }
}

// MARK: Record crate

/// Folders are sorted by genre, then artist: one crate per genre, or everything in the same one.
private struct FolderCrate: View {
    @EnvironmentObject private var library: FolderLibrary
    /// Empty: every genre.
    @AppStorage("crate-genre") private var chosenGenre = ""

    var body: some View {
        let genres = library.genres
        // The genre may be gone since the last time.
        let genre = genres.contains(chosenGenre) ? chosenGenre : ""
        VStack(spacing: 0) {
            if genres.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        GenreChip(title: "Tous", selected: genre.isEmpty) { chosenGenre = "" }
                            .accessibilityAddTraits(genre.isEmpty ? .isSelected : [])
                        ForEach(genres, id: \.self) { g in
                            GenreChip(title: g, selected: genre == g) { chosenGenre = genre == g ? "" : g }
                                .accessibilityAddTraits(genre == g ? .isSelected : [])
                        }
                    }
                    .padding(.horizontal)
                }
                .padding(.bottom, 8)
                .environment(\.colorScheme, .dark)
                .zIndex(1)
            }
            AlbumCrate(albums: genre.isEmpty ? library.albums : library.albums.filter { $0.genre == genre }) {
                CrateSleeve(id: $0.id, title: $0.title, artist: $0.artist)
            }
            artwork: { library.artworkURL($0) }
            tracks: { library.items(for: $0) }
            // Another crate: it starts from its first record.
            .id(genre)
        }
    }
}

/// "My library" when there is one, otherwise the whole server.
private struct PlexCrate: View {
    @EnvironmentObject private var plex: PlexLibrary
    /// Decided once: adding a first album to "My library" must not empty the crate.
    @State private var showAll: Bool?

    private var all: Bool { plex.saved.isEmpty || (showAll == true && !plex.albums.isEmpty) }

    var body: some View {
        VStack(spacing: 0) {
            if !plex.saved.isEmpty, !plex.albums.isEmpty {
                Picker("Albums", selection: Binding { all } set: { showAll = $0 }) {
                    Text("Ma bibliothèque").tag(false)
                    Text("Tout \(plex.serverName.isEmpty ? "Plex" : plex.serverName)").tag(true)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.bottom, 8)
                .environment(\.colorScheme, .dark)
                .zIndex(1)
            }
            AlbumCrate(albums: all ? plex.albums : plex.saved) { CrateSleeve(id: $0.id, title: $0.title, artist: $0.artist) }
                artwork: { plex.artworkURL($0) ?? plex.cachedItems[$0.id]?.first?.artworkURL }
                tracks: { await plex.playableItems(of: $0) }
        }
        .onAppear { if showAll == nil { showAll = plex.saved.isEmpty } }
    }
}

private struct SubsonicCrate: View {
    @ObservedObject private var lib = SubsonicLibrary.shared

    var body: some View {
        AlbumCrate(albums: lib.albums.isEmpty ? lib.saved : lib.albums) { CrateSleeve(id: $0.id, title: $0.title, artist: $0.artist) }
            artwork: { lib.artworkURL($0) }
            tracks: { await lib.playableItems(of: $0) }
    }
}

/// Albums from your Plex server, with "My library" playable offline.
struct PlexAlbumsContent: View {
    @EnvironmentObject private var plex: PlexLibrary
    @State private var showAll = false
    @State private var filter = ""

    private var albums: [PlexAlbum] {
        let base = showAll && plex.state == .ready ? plex.albums : plex.saved
        let q = filter.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return base }
        return base.filter {
            $0.title.localizedCaseInsensitiveContains(q) || $0.artist.localizedCaseInsensitiveContains(q)
                || ($0.genres ?? []).contains { $0.localizedCaseInsensitiveContains(q) }
        }
    }

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .toolbar {
                if plex.isSignedIn {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { Task { await plex.start() } } label: { Image(systemName: "arrow.clockwise") }
                            .accessibilityLabel("Actualiser")
                    }
                }
            }
    }

    @ViewBuilder private var content: some View {
        switch plex.state {
        case .signedOut where plex.saved.isEmpty:
            ContentUnavailableView {
                Label("Connecte ton serveur Plex", systemImage: "opticaldisc")
            } description: {
                Text("Player affiche les albums de ta médiathèque Plex, chez toi comme en déplacement. La connexion se fait par un code, sans saisir ton mot de passe dans l'app.")
            } actions: {
                Button { Task { await plex.signIn() } } label: { Label("Se connecter à Plex", systemImage: "link") }
                    .buttonStyle(.borderedProminent)
            }
        case .waitingForCode(let code):
            ContentUnavailableView {
                Label("Valide la connexion", systemImage: "key")
            } description: {
                Text("Safari s'est ouvert sur Plex : connecte‑toi et autorise Player, puis reviens ici.\n\nCode : \(code)")
            } actions: {
                ProgressView()
            }
        case .connecting where plex.saved.isEmpty:
            ProgressView("Connexion à Plex…").frame(maxWidth: .infinity, maxHeight: .infinity)
        default:
            grid
        }
    }

    private var grid: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if case .failed(let message) = plex.state {
                    Label(message, systemImage: "exclamationmark.triangle")
                        .font(.footnote).foregroundStyle(.secondary)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
                }
                if plex.state == .ready {
                    Picker("Albums", selection: $showAll) {
                        Text("Ma bibliothèque").tag(false)
                        Text("Tout \(plex.serverName.isEmpty ? "Plex" : plex.serverName)").tag(true)
                    }
                    .pickerStyle(.segmented)
                }
                if albums.isEmpty {
                    Text(showAll ? "Aucun album trouvé." : "Ta bibliothèque est vide. Ouvre « Tout Plex » et ajoute des albums avec le bouton +. Tu pourras ensuite les télécharger pour les écouter hors ligne.")
                        .font(.subheadline).foregroundStyle(.secondary)
                        .padding(.top, 30)
                        .frame(maxWidth: .infinity)
                        .multilineTextAlignment(.center)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 108), spacing: 12)], spacing: 16) {
                    ForEach(albums) { a in
                        NavigationLink(value: a) { AlbumTile(album: a) }
                            .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal)
            .padding(.bottom, 20)
        }
        .searchable(text: $filter, prompt: "Album, artiste ou style")
        .refreshable { await plex.start() }
        .overlay { if plex.loading && albums.isEmpty { ProgressView() } }
    }
}

struct AlbumTile: View {
    let album: PlexAlbum
    @EnvironmentObject private var plex: PlexLibrary

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            GeometryReader { geo in
                CoverImage(url: plex.artworkURL(album) ?? plex.cachedItems[album.id]?.first?.artworkURL,
                           size: geo.size.width, corner: 10, placeholder: "opticaldisc")
            }
            .aspectRatio(1, contentMode: .fit)
            Text(album.title).font(.footnote.weight(.semibold)).lineLimit(1)
            Text(album.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
    }
}

struct AlbumDetail: View {
    let album: PlexAlbum
    @EnvironmentObject private var plex: PlexLibrary
    @EnvironmentObject private var engine: AudioEngine
    @ObservedObject private var downloads = Downloads.shared
    @State private var items: [MediaItem] = []
    @State private var loading = true

    private var artwork: String? { plex.artworkURL(album, size: 600) ?? plex.cachedItems[album.id]?.first?.artworkURL }

    var body: some View {
        List {
            Section {
                AlbumHeader(title: album.title, artist: album.artist, detail: album.year.map { String($0) },
                            artwork: artwork, items: items)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .id(items.count)
            }
            Section {
                if loading && items.isEmpty { HStack { Spacer(); ProgressView(); Spacer() } }
                if !loading && items.isEmpty {
                    Text("Morceaux indisponibles : le serveur Plex ne répond pas et cet album n'est pas téléchargé.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
                    let playing = engine.current?.id == item.id
                    HStack(spacing: 12) {
                        Text("\(i + 1)").font(.callout.monospacedDigit()).foregroundStyle(.secondary).frame(width: 24)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.title).font(.body).lineLimit(1)
                                .foregroundStyle(playing ? Color.accentColor : Color.primary)
                        }
                        Spacer(minLength: 0)
                        if downloads.isDownloaded(item.id) {
                            Image(systemName: "arrow.down.circle.fill").font(.caption).foregroundStyle(.secondary)
                        }
                        if let d = item.duration { Text(formatTime(d)).font(.caption.monospacedDigit()).foregroundStyle(.secondary) }
                    }
                    .tappableRow { engine.play(items, from: i) }
                }
            }
            AlbumCreditsSection(artist: album.artist, title: album.title)
        }
        .listStyle(.insetGrouped)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if !items.isEmpty {
                    DownloadButton(items: items)
                        .simultaneousGesture(TapGesture().onEnded {
                            plex.remember(items, for: album)
                            if !plex.isSaved(album) { plex.toggleSaved(album) }
                        })
                }
                Button { plex.toggleSaved(album); if plex.isSaved(album) { plex.remember(items, for: album) } } label: {
                    Image(systemName: plex.isSaved(album) ? "checkmark.circle.fill" : "plus.circle")
                }
                .accessibilityLabel(plex.isSaved(album) ? "Retirer de Ma bibliothèque" : "Ajouter à Ma bibliothèque")
            }
        }
        .task {
            loading = true
            items = await plex.playableItems(of: album)
            loading = false
        }
    }
}


// MARK: My folders

/// Your music folders: browsed folder by folder (Genre › Artist › Album), with no waiting.
/// The full index, built in the background, is used for search and the "All albums" view.
struct FolderAlbumsContent: View {
    @EnvironmentObject private var library: FolderLibrary
    @AppStorage("folders-mode") private var mode = "dossiers"
    @State private var picking = false
    @State private var managing = false
    @State private var connectingNextcloud = false
    @State private var removing: MusicFolder?
    @State private var coverFor: FolderAlbum?
    @State private var filter = ""
    @State private var genre: String?
    @ObservedObject private var router = AppRouter.shared

    private var results: [FolderAlbum] {
        let q = filter.trimmingCharacters(in: .whitespaces)
        return library.albums.filter { a in
            (genre == nil || a.genre == genre)
                && (q.isEmpty || a.title.localizedCaseInsensitiveContains(q) || a.artist.localizedCaseInsensitiveContains(q)
                    || (a.genre ?? "").localizedCaseInsensitiveContains(q))
        }
    }

    var body: some View {
        Group {
            if library.isEmpty {
                ContentUnavailableView {
                    Label("Ajoute ton dossier de musique", systemImage: "folder.badge.plus")
                } description: {
                    Text("Choisis le dossier où sont rangés tes albums, par style, artiste puis album : iCloud Drive, kDrive, Google Drive, OneDrive… Avec Nextcloud, Player lit tes morceaux en direct, sans les télécharger.")
                } actions: {
                    Button { picking = true } label: { Label("Choisir un dossier", systemImage: "folder") }
                        .buttonStyle(.borderedProminent)
                    Button { connectingNextcloud = true } label: { Label("Connecter Nextcloud", systemImage: "cloud") }
                        .buttonStyle(.bordered)
                }
            } else if !filter.trimmingCharacters(in: .whitespaces).isEmpty || mode == "albums" {
                allAlbums
            } else if library.folders.count == 1, let f = library.folders.first {
                FolderBrowserView(path: FolderPath(rootID: f.id, rel: "", title: f.name), isRoot: true)
            } else {
                rootsGrid
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .searchable(text: $filter, prompt: "Album, artiste ou style")
        .safeAreaInset(edge: .top) {
            if let status = library.scanStatus {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(status).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    Spacer()
                    Text("\(library.albums.count) albums").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
                .padding(.horizontal).padding(.vertical, 6)
                .background(.bar)
            }
        }
        .toolbar {
            if !library.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker("Affichage", selection: $mode) {
                            Label("Parcourir les dossiers", systemImage: "folder").tag("dossiers")
                            Label("Tous les albums", systemImage: "square.grid.2x2").tag("albums")
                        }
                        Divider()
                        Button { picking = true } label: { Label("Ajouter un dossier", systemImage: "folder.badge.plus") }
                        Button { connectingNextcloud = true } label: { Label("Ajouter Nextcloud", systemImage: "cloud") }
                        Button { Task { await library.scan() } } label: { Label("Mettre à jour l'index", systemImage: "arrow.clockwise") }
                        Button { managing = true } label: { Label("Gérer mes dossiers", systemImage: "gearshape") }
                    } label: { Image(systemName: "ellipsis.circle") }
                }
            }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result { Task { await library.add(url) } }
        }
        .sheet(isPresented: $managing) { FoldersSheet() }
        .sheet(isPresented: $connectingNextcloud) { NextcloudConnectView() }
        .onChange(of: router.pending, initial: true) { _, _ in
            if router.take(.addFolder) { picking = true }
            if router.take(.connectNextcloud) { connectingNextcloud = true }
        }
        .sheet(item: $coverFor) { a in
            CoverPickerView(artist: a.artist, title: a.title) { c, save in await library.setCover(c.image, for: a, saveToFolder: save) }
        }
        .confirmationDialog(removing.map { String(localized: "Retirer « \($0.name) » de Player ?") } ?? "", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                            titleVisibility: .visible) {
            Button("Retirer", role: .destructive) { if let f = removing { library.remove(f) }; removing = nil }
        } message: {
            Text(removing?.isRemote == true ? "Aucun fichier n'est supprimé sur ton Nextcloud. Player oublie simplement ce dossier et la connexion." : "Aucun fichier n'est supprimé : Player arrête simplement de lire ce dossier.")
        }
        .alert(library.message ?? "", isPresented: Binding(get: { library.message != nil }, set: { if !$0 { library.message = nil } })) {
            Button("OK", role: .cancel) {}
        }
    }

    /// Several folders chosen: one thumbnail per folder.
    private var rootsGrid: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 108), spacing: 12)], spacing: 16) {
                ForEach(library.folders) { f in
                    NavigationLink(value: FolderPath(rootID: f.id, rel: "", title: f.name)) {
                        VStack(alignment: .leading, spacing: 1) {
                            FolderTile(path: FolderPath(rootID: f.id, rel: "", title: f.name))
                            Label(f.isRemote ? "Nextcloud" : "Dossier", systemImage: f.isRemote ? "cloud.fill" : "folder.fill")
                                .font(.caption2).foregroundStyle(.secondary).labelStyle(.titleAndIcon)
                        }
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button(role: .destructive) { removing = f } label: { Label("Retirer de Player", systemImage: "trash") }
                    }
                }
            }
            .padding()
        }
    }

    /// All the albums in the index (and the search results), filterable by genre.
    private var allAlbums: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if !library.genres.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            GenreChip(title: "Tous", selected: genre == nil) { genre = nil }
                            ForEach(library.genres, id: \.self) { g in
                                GenreChip(title: g, selected: genre == g) { genre = genre == g ? nil : g }
                            }
                        }
                    }
                }
                if results.isEmpty {
                    Text(library.scanning ? "L'index se construit, les albums apparaissent au fur et à mesure…"
                         : library.albums.isEmpty ? "L'index n'est pas encore prêt. Touche « Mettre à jour l'index » dans le menu •••." : "Aucun album trouvé.")
                        .font(.subheadline).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity).padding(.top, 30).multilineTextAlignment(.center)
                } else {
                    Text(results.count == 1 ? "1 album" : "\(results.count) albums").font(.footnote).foregroundStyle(.secondary)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 108), spacing: 12)], spacing: 16) {
                    ForEach(results) { a in
                        NavigationLink(value: a) { FolderAlbumTile(album: a) }.buttonStyle(.plain)
                            .contextMenu { Button { coverFor = a } label: { Label("Changer la pochette", systemImage: "photo.on.rectangle.angled") } }
                    }
                }
            }
            .padding(.horizontal)
            .padding(.bottom, 20)
        }
        .refreshable { await library.scan() }
    }
}

/// A folder: its subfolders as thumbnails, or the album if it contains tracks.
struct FolderBrowserView: View {
    let path: FolderPath
    var isRoot = false
    @EnvironmentObject private var library: FolderLibrary
    @Environment(\.dismiss) private var dismiss
    @State private var confirmRemove: MusicFolder?

    private var entries: [FolderEntry]? { library.cached(path.rootID, path.rel) }

    var body: some View {
        Group {
            if let entries {
                if entries.contains(where: { !$0.isDir && $0.isAudio }) {
                    FolderAlbumDetail(album: library.album(path.rootID, path.rel, entries: entries))
                } else {
                    grid(entries.filter(\.isDir))
                }
            } else {
                ProgressView("Ouverture du dossier…").frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .navigationTitle(isRoot ? "Albums" : path.title)
        .task(id: path) { await library.list(path.rootID, path.rel) }
        .toolbar {
            if path.rel.isEmpty, !isRoot, let f = library.folders.first(where: { $0.id == path.rootID }) {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button { Task { await library.list(path.rootID, "", refresh: true) } } label: { Label("Actualiser", systemImage: "arrow.clockwise") }
                        Button(role: .destructive) { confirmRemove = f } label: { Label("Retirer de Player", systemImage: "trash") }
                    } label: { Image(systemName: "ellipsis.circle") }
                }
            }
        }
        .confirmationDialog(confirmRemove.map { String(localized: "Retirer « \($0.name) » de Player ?") } ?? "",
                            isPresented: Binding(get: { confirmRemove != nil }, set: { if !$0 { confirmRemove = nil } }), titleVisibility: .visible) {
            Button("Retirer", role: .destructive) {
                if let f = confirmRemove { library.remove(f); dismiss() }
                confirmRemove = nil
            }
        } message: {
            Text("Aucun fichier n'est supprimé : Player oublie simplement ce dossier.")
        }
    }

    private func grid(_ dirs: [FolderEntry]) -> some View {
        ScrollView {
            if dirs.isEmpty {
                Text("Ce dossier ne contient ni morceaux ni sous-dossiers.")
                    .font(.subheadline).foregroundStyle(.secondary).padding(.top, 40)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 108), spacing: 12)], spacing: 16) {
                ForEach(dirs, id: \.name) { d in
                    let child = FolderPath(rootID: path.rootID, rel: path.rel.isEmpty ? d.name : path.rel + "/" + d.name, title: d.name)
                    NavigationLink(value: child) { FolderTile(path: child) }.buttonStyle(.plain)
                }
            }
            .padding(.horizontal)
            .padding(.bottom, 20)
        }
        .refreshable { await library.list(path.rootID, path.rel, refresh: true) }
    }
}

/// Folder thumbnail: the cover if it is an album, otherwise a color and the name.
struct FolderTile: View {
    let path: FolderPath
    @EnvironmentObject private var library: FolderLibrary

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            GeometryReader { geo in
                if let c = library.folderCovers[path.rootID + "/" + path.rel], !c.isEmpty {
                    CoverImage(url: c, size: geo.size.width, corner: 10, placeholder: "opticaldisc")
                } else {
                    GenreArt(name: path.title, side: geo.size.width)
                }
            }
            .aspectRatio(1, contentMode: .fit)
            Text(path.title).font(.footnote.weight(.semibold)).lineLimit(1)
        }
        .task(id: path) { _ = library.cover(path.rootID, path.rel) }
    }
}

/// Filter chip per genre.
struct GenreChip: View {
    let title: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title.loc).font(.subheadline.weight(.medium))
                .padding(.horizontal, 14).padding(.vertical, 7)
                .background(selected ? Color.accentColor : Color(.tertiarySystemFill), in: Capsule())
                .foregroundStyle(selected ? Color.white : Color.primary)
        }
        .buttonStyle(.plain)
    }
}

struct FolderAlbumTile: View {
    let album: FolderAlbum
    @EnvironmentObject private var library: FolderLibrary

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            GeometryReader { geo in
                CoverImage(url: library.artworkURL(album), size: geo.size.width, corner: 10, placeholder: "opticaldisc")
            }
            .aspectRatio(1, contentMode: .fit)
            Text(album.title).font(.footnote.weight(.semibold)).lineLimit(1)
            Text(album.artist.isEmpty ? String(localized: "\(album.tracks.count) morceaux") : album.artist)
                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
    }
}

struct FolderAlbumDetail: View {
    let album: FolderAlbum
    @EnvironmentObject private var library: FolderLibrary
    @EnvironmentObject private var engine: AudioEngine
    @ObservedObject private var downloads = Downloads.shared
    @ObservedObject private var inspector = TrackInspector.shared
    @State private var pickingCover = false

    var body: some View {
        let items = library.items(for: album)
        List {
            Section {
                AlbumHeader(title: album.title, artist: album.artist, detail: album.genre,
                            artwork: library.artworkURL(album), items: items)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            Section {
                if items.isEmpty {
                    Text("Ce dossier n'est plus accessible. Ajoute‑le de nouveau depuis « Gérer mes dossiers ».")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
                    let playing = engine.current?.id == item.id
                    HStack(spacing: 12) {
                        Text("\(i + 1)").font(.callout.monospacedDigit()).foregroundStyle(.secondary).frame(width: 24)
                        Text(item.title).lineLimit(1)
                            .foregroundStyle(playing ? Color.accentColor : Color.primary)
                        Spacer(minLength: 0)
                        if playing && engine.isLoading { ProgressView().controlSize(.small) }
                        if downloads.isDownloaded(item.id) {
                            Image(systemName: "arrow.down.circle.fill").font(.caption).foregroundStyle(.secondary)
                        }
                        if let d = inspector.info[item.id]?.duration, d > 0 {
                            Text(formatTime(d)).font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                        }
                    }
                    .tappableRow { engine.play(items, from: i) }
                }
            } footer: {
                Text(library.isRemote(album.rootID)
                     ? "Lu en direct depuis ton Nextcloud. Pour écouter sans réseau, touche le bouton de téléchargement."
                     : "Les morceaux viennent de ton dossier dans le nuage : le premier lancement peut prendre quelques secondes, le temps de les récupérer.")
            }
            AlbumCreditsSection(artist: album.artist, title: album.title)
        }
        .listStyle(.insetGrouped)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button { pickingCover = true } label: { Image(systemName: "photo.on.rectangle.angled") }
                    .accessibilityLabel("Changer la pochette")
                if !items.isEmpty { DownloadButton(items: items) }
            }
        }
        .sheet(isPresented: $pickingCover) {
            CoverPickerView(artist: album.artist, title: album.title) { c, save in
                await library.setCover(c.image, for: album, saveToFolder: save)
            }
        }
    }
}

/// List of the chosen folders, to remove one.
struct FoldersSheet: View {
    @EnvironmentObject private var library: FolderLibrary
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(library.folders) { f in
                        let count = library.albums.filter { $0.rootID == f.id }.count
                        Label {
                            VStack(alignment: .leading) {
                                Text(f.name)
                                Text(count == 1 ? "1 album" : "\(count) albums").font(.caption).foregroundStyle(.secondary)
                            }
                        } icon: { Image(systemName: f.isRemote ? "cloud" : "folder") }
                        .swipeActions {
                            Button(role: .destructive) { library.remove(f) } label: { Label("Retirer", systemImage: "trash") }
                        }
                        .overlay(alignment: .trailing) {
                            Button(role: .destructive) { library.remove(f) } label: {
                                Image(systemName: "minus.circle.fill").font(.title3).symbolRenderingMode(.multicolor)
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Retirer \(f.name)")
                        }
                    }
                } footer: {
                    Text("Retirer un dossier ne supprime aucun fichier : Player arrête simplement de le lire.")
                }
            }
            .navigationTitle("Mes dossiers")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("OK") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}

import SwiftUI
import UniformTypeIdentifiers

/// Albums : tes dossiers de musique (iCloud Drive, Nextcloud, kDrive, Google Drive, OneDrive…) et ton serveur Plex.
struct AlbumsView: View {
    @AppStorage("albums-source") private var source = "dossiers"

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Source", selection: $source) {
                    Text("Mes dossiers").tag("dossiers")
                    Text("Plex").tag("plex")
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.bottom, 8)
                if source == "plex" { PlexAlbumsContent() } else { FolderAlbumsContent() }
            }
            .navigationTitle("Albums")
            .navigationDestination(for: PlexAlbum.self) { AlbumDetail(album: $0) }
            .navigationDestination(for: FolderAlbum.self) { FolderAlbumDetail(album: $0) }
            .navigationDestination(for: FolderPath.self) { FolderBrowserView(path: $0) }
        }
    }
}

/// Albums de ton serveur Plex, avec « Ma bibliothèque » écoutable hors ligne.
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
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 14)], spacing: 18) {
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
            Text(album.title).font(.subheadline.weight(.semibold)).lineLimit(1)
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
                VStack(spacing: 10) {
                    CoverImage(url: artwork, size: 240, corner: 14, placeholder: "opticaldisc")
                        .shadow(color: .black.opacity(0.2), radius: 14, y: 8)
                    Text(album.title).font(.title3.weight(.bold)).multilineTextAlignment(.center)
                    Text([album.artist, album.year.map { String($0) }].compactMap { $0 }.joined(separator: " · "))
                        .font(.subheadline).foregroundStyle(.secondary)
                    HStack(spacing: 12) {
                        Button { engine.play(items) } label: { Label("Lecture", systemImage: "play.fill").frame(maxWidth: .infinity) }
                            .buttonStyle(.borderedProminent)
                        Button { engine.play(items.shuffled()) } label: { Label("Aléatoire", systemImage: "shuffle").frame(maxWidth: .infinity) }
                            .buttonStyle(.bordered)
                    }
                    .disabled(items.isEmpty)
                    .padding(.top, 4)
                }
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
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
                    .contentShape(Rectangle())
                    .onTapGesture { engine.play(items, from: i) }
                }
            }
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
            let tracks = await plex.tracks(of: album)
            let fresh = plex.items(for: album, tracks: tracks)
            items = fresh.isEmpty ? (plex.cachedItems[album.id] ?? []) : fresh
            if !fresh.isEmpty, plex.isSaved(album) { plex.remember(fresh, for: album) }
            loading = false
        }
    }
}


// MARK: Mes dossiers

/// Tes dossiers de musique : on les parcourt dossier par dossier (Style › Artiste › Album), sans attendre.
/// L'index complet, construit en arrière-plan, sert à la recherche et à la vue « Tous les albums ».
struct FolderAlbumsContent: View {
    @EnvironmentObject private var library: FolderLibrary
    @AppStorage("folders-mode") private var mode = "dossiers"
    @State private var picking = false
    @State private var managing = false
    @State private var connectingNextcloud = false
    @State private var filter = ""
    @State private var genre: String?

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
        .alert(library.message ?? "", isPresented: Binding(get: { library.message != nil }, set: { if !$0 { library.message = nil } })) {
            Button("OK", role: .cancel) {}
        }
    }

    /// Plusieurs dossiers choisis : une vignette par dossier.
    private var rootsGrid: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 14)], spacing: 18) {
                ForEach(library.folders) { f in
                    NavigationLink(value: FolderPath(rootID: f.id, rel: "", title: f.name)) {
                        FolderTile(path: FolderPath(rootID: f.id, rel: "", title: f.name))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding()
        }
    }

    /// Tous les albums de l'index (et les résultats de recherche), filtrables par style.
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
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 14)], spacing: 18) {
                    ForEach(results) { a in
                        NavigationLink(value: a) { FolderAlbumTile(album: a) }.buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal)
            .padding(.bottom, 20)
        }
        .refreshable { await library.scan() }
    }
}

/// Un dossier : ses sous-dossiers en vignettes, ou l'album s'il contient des morceaux.
struct FolderBrowserView: View {
    let path: FolderPath
    var isRoot = false
    @EnvironmentObject private var library: FolderLibrary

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
    }

    private func grid(_ dirs: [FolderEntry]) -> some View {
        ScrollView {
            if dirs.isEmpty {
                Text("Ce dossier ne contient ni morceaux ni sous-dossiers.")
                    .font(.subheadline).foregroundStyle(.secondary).padding(.top, 40)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 14)], spacing: 18) {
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

/// Vignette d'un dossier : la pochette s'il s'agit d'un album, sinon une couleur et le nom.
struct FolderTile: View {
    let path: FolderPath
    @EnvironmentObject private var library: FolderLibrary

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            GeometryReader { geo in
                if let c = library.folderCovers[path.rootID + "/" + path.rel], !c.isEmpty {
                    CoverImage(url: c, size: geo.size.width, corner: 10, placeholder: "opticaldisc")
                } else {
                    ZStack {
                        LinearGradient(colors: [StationLogo.tint(for: path.title), StationLogo.tint(for: path.title).opacity(0.55)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing)
                        VStack(spacing: 6) {
                            Image(systemName: "folder.fill").font(.system(size: geo.size.width * 0.18))
                            Text(path.title).font(.system(size: geo.size.width * 0.1, weight: .bold)).lineLimit(2)
                                .multilineTextAlignment(.center).padding(.horizontal, 8)
                        }
                        .foregroundStyle(.white)
                    }
                    .frame(width: geo.size.width, height: geo.size.width)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }
            .aspectRatio(1, contentMode: .fit)
            Text(path.title).font(.subheadline.weight(.semibold)).lineLimit(1)
        }
        .task(id: path) { _ = library.cover(path.rootID, path.rel) }
    }
}

/// Pastille de filtre par style.
struct GenreChip: View {
    let title: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title).font(.subheadline.weight(.medium))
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
            Text(album.title).font(.subheadline.weight(.semibold)).lineLimit(1)
            Text(album.artist.isEmpty ? "\(album.tracks.count) morceaux" : album.artist)
                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
    }
}

struct FolderAlbumDetail: View {
    let album: FolderAlbum
    @EnvironmentObject private var library: FolderLibrary
    @EnvironmentObject private var engine: AudioEngine
    @ObservedObject private var downloads = Downloads.shared

    var body: some View {
        let items = library.items(for: album)
        List {
            Section {
                VStack(spacing: 10) {
                    CoverImage(url: library.artworkURL(album), size: 240, corner: 14, placeholder: "opticaldisc")
                        .shadow(color: .black.opacity(0.2), radius: 14, y: 8)
                    Text(album.title).font(.title3.weight(.bold)).multilineTextAlignment(.center)
                    Text([album.artist, album.genre ?? ""].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.subheadline).foregroundStyle(.secondary)
                    HStack(spacing: 12) {
                        Button { engine.play(items) } label: { Label("Lecture", systemImage: "play.fill").frame(maxWidth: .infinity) }
                            .buttonStyle(.borderedProminent)
                        Button { engine.play(items.shuffled()) } label: { Label("Aléatoire", systemImage: "shuffle").frame(maxWidth: .infinity) }
                            .buttonStyle(.bordered)
                    }
                    .disabled(items.isEmpty)
                    .padding(.top, 4)
                }
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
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
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { engine.play(items, from: i) }
                }
            } footer: {
                Text(library.isRemote(album.rootID)
                     ? "Lu en direct depuis ton Nextcloud. Pour écouter sans réseau, touche le bouton de téléchargement."
                     : "Les morceaux viennent de ton dossier dans le nuage : le premier lancement peut prendre quelques secondes, le temps de les récupérer.")
            }
        }
        .listStyle(.insetGrouped)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if !items.isEmpty { DownloadButton(items: items) }
            }
        }
    }
}

/// Liste des dossiers choisis, pour en retirer un.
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

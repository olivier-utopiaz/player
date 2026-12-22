import SwiftUI

private let albumColumns = [GridItem(.adaptive(minimum: 160, maximum: 220), spacing: 20)]

// MARK: - Album search and sorting

enum AlbumSort: String, CaseIterable, Identifiable {
    case artist = "Artiste", title = "Titre", year = "Année", recent = "Ajouts récents"
    var id: String { rawValue }
    var sortLabel: LocalizedStringKey {
        switch self {
        case .artist: return "Trier par artiste"
        case .title: return "Trier par titre"
        case .year: return "Trier par année"
        case .recent: return "Trier par ajouts récents"
        }
    }
}

struct AlbumFilter {
    var text = ""
    var genre: String? = nil
    var sort: AlbumSort = .artist

    func matches(title: String, artist: String, genres: [String]) -> Bool {
        let q = text.trimmingCharacters(in: .whitespaces).lowercased()
        if !q.isEmpty, !"\(title) \(artist) \(genres.joined(separator: " "))".lowercased().contains(q) { return false }
        if let genre, !genres.contains(where: { $0.caseInsensitiveCompare(genre) == .orderedSame }) { return false }
        return true
    }

    func apply(_ list: [LocalAlbum]) -> [LocalAlbum] {
        let f = list.filter { matches(title: $0.title, artist: $0.artist, genres: [$0.genre].compactMap { $0 }) }
        switch sort {
        case .artist: return f
        case .title: return f.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        case .year: return f.sorted { ($0.year ?? 0) > ($1.year ?? 0) }
        case .recent: return f.sorted { $0.added > $1.added }
        }
    }

    func apply(_ list: [PlexAlbum]) -> [PlexAlbum] {
        let f = list.filter { matches(title: $0.title, artist: $0.artist, genres: $0.genres ?? []) }
        switch sort {
        case .artist: return f
        case .title: return f.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        case .year: return f.sorted { ($0.year ?? 0) > ($1.year ?? 0) }
        case .recent: return f.sorted { ($0.addedAt ?? 0) > ($1.addedAt ?? 0) }
        }
    }

    static func genres(local: [LocalAlbum], plex: [PlexAlbum]) -> [String] {
        var seen = Set<String>(), out: [String] = []
        for g in local.compactMap(\.genre) + plex.flatMap({ $0.genres ?? [] }) where seen.insert(g.lowercased()).inserted {
            out.append(g)
        }
        return out.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }
}

struct AlbumFilterBar: View {
    @Binding var filter: AlbumFilter
    let genres: [String]
    let count: Int

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Album, artiste ou style", text: $filter.text).textFieldStyle(.plain)
                if !filter.text.isEmpty {
                    Button { filter.text = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                        .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.07)))
            .frame(maxWidth: 340)
            if !genres.isEmpty {
                Picker("Style", selection: $filter.genre) {
                    Text("Tous les styles").tag(String?.none)
                    Divider()
                    ForEach(genres, id: \.self) { g in Text(g).tag(String?.some(g)) }
                }
                .pickerStyle(.menu).labelsHidden().fixedSize()
            }
            Picker("Trier par", selection: $filter.sort) {
                ForEach(AlbumSort.allCases) { s in Text(s.sortLabel).tag(s) }
            }
            .pickerStyle(.menu).labelsHidden().fixedSize()
            Spacer()
            Text(count == 1 ? "1 album" : "\(count) albums").font(.callout).foregroundStyle(.secondary)
        }
        .padding(.top, 14)
    }
}

// MARK: - Albums

struct SavedAlbumsView: View {
    @EnvironmentObject private var local: LocalLibrary
    @EnvironmentObject private var plex: PlexLibrary
    @ViewState var filter = AlbumFilter()

    var body: some View {
        let localSaved = filter.apply(local.albums.filter { local.isSaved($0) })
        let plexSaved = filter.apply(plex.saved)
        let subsonicSaved = filter.apply(SubsonicLibrary.shared.saved)
        let genres = AlbumFilter.genres(local: local.albums.filter { local.isSaved($0) }, plex: plex.saved)
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                if local.saved.isEmpty && plex.saved.isEmpty && SubsonicLibrary.shared.saved.isEmpty {
                    Notice(text: "Ta bibliothèque est vide. Ouvre un album (serveur de musique ou Plex) et clique sur le cœur pour l'ajouter ici. Les albums du serveur sont alors copiés pour s'écouter même quand il est éteint.",
                           symbol: "heart")
                } else {
                    AlbumFilterBar(filter: $filter, genres: genres, count: localSaved.count + plexSaved.count + subsonicSaved.count)
                    if !local.offlineMessage.isEmpty {
                        Label(local.offlineMessage, systemImage: "externaldrive.badge.exclamationmark")
                            .font(.callout).foregroundStyle(.orange)
                    }
                }
                if !localSaved.isEmpty {
                    SectionTitle(text: "Serveur de musique", big: true)
                    LazyVGrid(columns: albumColumns, alignment: .leading, spacing: 22) {
                        ForEach(localSaved) { LocalAlbumTile(album: $0) }
                    }
                }
                if !plexSaved.isEmpty {
                    SectionTitle(text: "Plex", big: true)
                    LazyVGrid(columns: albumColumns, alignment: .leading, spacing: 22) {
                        ForEach(plexSaved) { PlexAlbumTile(album: $0) }
                    }
                }
                if !subsonicSaved.isEmpty {
                    SectionTitle(text: SubsonicLibrary.shared.displayName, big: true)
                    LazyVGrid(columns: albumColumns, alignment: .leading, spacing: 22) {
                        ForEach(subsonicSaved) { SubsonicAlbumTile(album: $0) }
                    }
                }
            }
            .padding(.horizontal, 26).padding(.bottom, 26)
        }
    }
}

struct LocalAlbumsView: View {
    @EnvironmentObject private var local: LocalLibrary
    @ViewState var filter = AlbumFilter()

    var body: some View {
        let list = filter.apply(local.albums)
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if local.folders.isEmpty {
                    VStack(spacing: 14) {
                        Image(systemName: "externaldrive.connected.to.line.below").font(.system(size: 44, weight: .light))
                            .foregroundStyle(.tertiary)
                        Text("Tes albums, directement depuis ton serveur").font(.title2.bold())
                        Text("Ajoute un dossier de musique : sur ce Mac, sur un disque, ou sur ton serveur (NAS, Raspberry Pi) une fois son partage connecté dans le Finder. Player lit les tags et les pochettes, et garde le tout en cache.")
                            .multilineTextAlignment(.center).foregroundStyle(.secondary).frame(maxWidth: 460)
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Adresse de ton serveur (facultatif)").font(.callout.weight(.semibold))
                            HStack {
                                TextField("Adresse du serveur", text: $local.serverAddress,
                                          prompt: Text("smb://mon-serveur.local/Musique"))
                                    .textFieldStyle(.roundedBorder)
                                Button { local.connectServer() } label: { Label("Se connecter", systemImage: "network") }
                                    .disabled(local.serverAddress.trimmingCharacters(in: .whitespaces).isEmpty)
                            }
                            Text("Exemples : smb://nas.local/Musique, smb://192.168.1.20/partage. Laisse vide si ta musique est sur ce Mac ou sur un disque.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: 520)
                        .padding(.top, 6)
                        Button { local.addFolder() } label: { Label("Ajouter le dossier de musique…", systemImage: "folder.badge.plus") }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.large)
                    }
                    .frame(maxWidth: .infinity).padding(.top, 50)
                } else {
                    status
                    ForEach(local.foldersNeedingAccess, id: \.self) { f in
                        HStack(spacing: 10) {
                            Image(systemName: "lock.fill").foregroundStyle(.orange)
                            Text("Player a besoin de ton accord pour lire « \(URL(fileURLWithPath: f).lastPathComponent) ».")
                                .font(.callout).foregroundStyle(.secondary)
                            Spacer()
                            Button("Autoriser…") { local.grantAccess(to: f) }
                        }
                    }
                    if !local.albums.isEmpty {
                        AlbumFilterBar(filter: $filter, genres: AlbumFilter.genres(local: local.albums, plex: []), count: list.count)
                    }
                    if local.albums.isEmpty && !local.scanning {
                        Notice(text: "Aucun morceau trouvé pour l'instant.", symbol: "music.note")
                    } else if list.isEmpty && !local.albums.isEmpty {
                        Notice(text: "Aucun album ne correspond.", symbol: "magnifyingglass")
                    }
                }
                LazyVGrid(columns: albumColumns, alignment: .leading, spacing: 22) {
                    ForEach(list) { LocalAlbumTile(album: $0) }
                }
            }
            .padding(.horizontal, 26).padding(.bottom, 26)
        }
    }

    private var status: some View {
        HStack(spacing: 10) {
            if local.scanning {
                ProgressView().controlSize(.small)
                Text(local.status).font(.callout).foregroundStyle(.secondary)
            } else if !local.serverOnline {
                Image(systemName: "wifi.slash").foregroundStyle(.orange)
                Text("Serveur non connecté : seuls les albums copiés hors ligne se lisent.").font(.callout).foregroundStyle(.secondary)
                Button("Se connecter") { local.connectServer() }
            } else {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                Text("\(local.albums.count) albums · \(local.albums.reduce(0) { $0 + $1.tracks.count }) morceaux")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            Button { Task { await local.scan() } } label: { Label("Actualiser", systemImage: "arrow.clockwise") }
                .disabled(local.scanning || !local.serverOnline)
            Button { local.addFolder() } label: { Label("Ajouter un dossier", systemImage: "folder.badge.plus") }
            Menu {
                ForEach(local.folders, id: \.self) { f in
                    Button(f) { local.removeFolder(f) }
                }
            } label: { Label("Retirer un dossier", systemImage: "folder.badge.minus") }
                .fixedSize()
                .help("Retirer un dossier ne supprime aucun fichier : Player arrête simplement de le lire.")
        }
        .padding(.top, 14)
    }
}

struct PlexAlbumsView: View {
    @EnvironmentObject private var plex: PlexLibrary
    @ViewState var filter = AlbumFilter()

    var body: some View {
        switch plex.state {
        case .signedOut:
            ConnectPlex()
        case .waitingForCode(let code):
            VStack(spacing: 14) {
                ProgressView()
                Text("Valide la connexion dans la page Plex qui vient de s'ouvrir.").font(.headline)
                Text("Code : \(code)").font(.title2.monospaced())
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .connecting:
            ProgressView("Connexion à ton serveur Plex…").frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let msg):
            VStack(spacing: 12) {
                Text(msg).multilineTextAlignment(.center)
                Button("Réessayer") { Task { await plex.start() } }
                Button("Se déconnecter de Plex") { plex.signOut() }.buttonStyle(.link)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity).padding()
        case .ready:
            let list = filter.apply(plex.albums)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    AlbumFilterBar(filter: $filter, genres: AlbumFilter.genres(local: [], plex: plex.albums), count: list.count)
                    if plex.loading { ProgressView("Chargement de tes albums…").frame(maxWidth: .infinity).padding(.top, 30) }
                    LazyVGrid(columns: albumColumns, alignment: .leading, spacing: 22) {
                        ForEach(list) { PlexAlbumTile(album: $0) }
                    }
                }
                .padding(.horizontal, 26).padding(.bottom, 26)
            }
        }
    }
}

struct ConnectPlex: View {
    @EnvironmentObject private var plex: PlexLibrary
    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "play.square.stack").font(.system(size: 44, weight: .light)).foregroundStyle(.tertiary)
            Text("Tes albums Plex").font(.title2.bold())
            Text("Player se connecte à Plex avec un code, comme une télé : aucun mot de passe n'est enregistré dans l'app.")
                .multilineTextAlignment(.center).foregroundStyle(.secondary).frame(maxWidth: 420)
            Button("Se connecter à Plex") { Task { await plex.signIn() } }
                .buttonStyle(.borderedProminent).controlSize(.large)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).padding()
    }
}

struct LocalAlbumTile: View {
    @EnvironmentObject private var local: LocalLibrary
    @EnvironmentObject private var engine: AudioEngine
    @EnvironmentObject private var ui: UIState
    let album: LocalAlbum
    @ViewState var hover = false

    var body: some View {
        let saved = local.isSaved(album)
        let state = local.offlineState(album)
        let playable = local.serverOnline || state == .ready
        let playing = engine.context == .localAlbum(album.id)
        Tile(title: album.title, subtitle: album.artist + (album.year.map { " · \($0)" } ?? ""),
             highlighted: playing, playing: playing && engine.isPlaying, hover: hover && playable) {
            RemoteArtwork(url: local.coverURL(album), fallback: album.title)
        } accessory: {
            HStack(spacing: 4) {
                switch state {
                case .copying(let p):
                    ProgressView(value: p).progressViewStyle(.circular).controlSize(.mini)
                        .frame(width: 24, height: 24).background(Circle().fill(.black.opacity(0.5)))
                        .help("Copie hors ligne : \(Int(p * 100)) %")
                case .ready:
                    Image(systemName: "arrow.down.circle.fill").font(.system(size: 12, weight: .bold)).foregroundStyle(.white)
                        .frame(width: 24, height: 24).background(Circle().fill(Color.green.opacity(0.85)))
                        .help("Disponible hors ligne")
                default:
                    EmptyView()
                }
                if saved {
                    Image(systemName: "heart.fill").font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                        .frame(width: 24, height: 24).background(Circle().fill(Theme.accent))
                }
            }
        }
        .opacity(playable ? 1 : 0.45)
        .contentShape(Rectangle())
        .onTapGesture { ui.sheet = .localAlbum(album.id) }
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hover = h } }
        .help(playable ? "" : "Serveur non connecté, et cet album n'est pas copié hors ligne".loc)
        .contextMenu {
            Button("Lecture") { engine.play(local.items(album), context: .localAlbum(album.id)) }.disabled(!playable)
            Button("Lecture aléatoire") { engine.play(local.items(album).shuffled(), context: .localAlbum(album.id)) }.disabled(!playable)
            Button(saved ? "Retirer de ma bibliothèque" : "Ajouter à ma bibliothèque") { local.toggleSaved(album) }
            Button("Changer la pochette…") { ui.sheet = .localAlbum(album.id) }
            if let path = album.tracks.first?.path {
                Button("Afficher dans le Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)]) }
            }
        }
    }
}

struct PlexAlbumTile: View {
    @EnvironmentObject private var plex: PlexLibrary
    @EnvironmentObject private var ui: UIState
    let album: PlexAlbum
    @ViewState var hover = false

    var body: some View {
        let saved = plex.isSaved(album)
        Tile(title: album.title, subtitle: album.artist + (album.year.map { " · \($0)" } ?? ""), hover: hover) {
            RemoteArtwork(url: plex.artworkURL(album), fallback: album.title)
        } accessory: {
            if saved { Image(systemName: "heart.fill").font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                .frame(width: 24, height: 24).background(Circle().fill(Theme.accent)) }
        }
        .contentShape(Rectangle())
        .onTapGesture { ui.sheet = .plexAlbum(album) }
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hover = h } }
        .contextMenu {
            Button(saved ? "Retirer de ma bibliothèque" : "Ajouter à ma bibliothèque") { plex.toggleSaved(album) }
        }
    }
}

struct AlbumRow: Identifiable {
    var id: String
    var number: String
    var title: String
    var artist: String?
    var duration: Double?
}

/// Album page, shared by the music server and Plex.
struct AlbumSheet: View {
    @EnvironmentObject private var engine: AudioEngine
    @Environment(\.dismiss) private var dismiss
    let title: String
    let artist: String
    let year: Int?
    let artwork: String?
    let rows: [AlbumRow]
    let loading: Bool
    let saved: Bool
    let toggleSaved: () -> Void
    let play: (Int, Bool) -> Void
    let setCover: (String?) -> Void
    var items: [MediaItem] = []
    /// Album page at the record store (Bandcamp), to buy it or support the artist.
    var storeLink: URL? = nil
    @Environment(\.openURL) private var openURL
    @ViewState var chooseCover = false
    @ViewState var tab = 0
    @ObservedObject var facts = AlbumFactsStore.shared
    @ViewState var hoverCover = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .bottom, spacing: 20) {
                RemoteArtwork(url: artwork, fallback: title)
                    .overlay {
                        if hoverCover {
                            ZStack {
                                Color.black.opacity(0.45)
                                Label("Changer", systemImage: "photo").font(.callout.weight(.semibold)).foregroundStyle(.white)
                            }
                        }
                    }
                    .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hoverCover = h } }
                    .onTapGesture { chooseCover = true }
                    .help("Changer la pochette (web ou fichier)")
                    .frame(width: 170, height: 170)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .shadow(color: .black.opacity(0.35), radius: 14, y: 8)
                VStack(alignment: .leading, spacing: 5) {
                    Text("ALBUM").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                    Text(title).font(.system(size: 26, weight: .bold)).lineLimit(2)
                    Text(artist).font(.title3).foregroundStyle(Theme.accent)
                    Text(meta).font(.callout).foregroundStyle(.secondary)
                    HStack(spacing: 10) {
                        Button { play(0, false) } label: { Label("Lecture", systemImage: "play.fill").padding(.horizontal, 6) }
                            .buttonStyle(.borderedProminent).tint(Theme.accent)
                        Button { play(0, true) } label: { Label("Aléatoire", systemImage: "shuffle") }
                        Button(action: toggleSaved) {
                            Label(saved ? "Dans ma bibliothèque" : "Ajouter à ma bibliothèque", systemImage: saved ? "heart.fill" : "heart")
                        }
                        Button { chooseCover = true } label: { Label("Pochette…", systemImage: "photo") }
                        if let storeLink {
                            Button { openURL(storeLink) } label: { Label("Bandcamp", systemImage: "bag") }
                                .help("Ouvrir la page de l'album sur Bandcamp")
                        }
                    }
                    .controlSize(.large).disabled(rows.isEmpty).padding(.top, 8)
                }
                Spacer()
                IconButton(symbol: "xmark", size: 13, help: "Fermer") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .frame(maxHeight: .infinity, alignment: .top)
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(24)
            Picker("", selection: $tab) {
                Text("Morceaux").tag(0)
                Text("Crédits et infos").tag(1)
            }
            .pickerStyle(.segmented).labelsHidden().frame(width: 280)
            .padding(.bottom, 10).padding(.horizontal, 24)
            Divider()
            if tab == 1 {
                AlbumExtrasView(title: title, artist: artist, items: items)
            } else {
            ZStack {
                List(Array(rows.enumerated()), id: \.element.id) { i, r in
                    let current = engine.current?.id == r.id
                    HStack(spacing: 12) {
                        Group {
                            if current && engine.isPlaying {
                                Image(systemName: "waveform").symbolEffect(.variableColor.iterative).foregroundStyle(Theme.accent)
                            } else {
                                Text(r.number).foregroundStyle(.secondary)
                            }
                        }
                        .frame(width: 26, alignment: .trailing)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(r.title).fontWeight(current ? .semibold : .regular)
                                .foregroundStyle(current ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.primary))
                            if let a = r.artist { Text(a).font(.caption).foregroundStyle(.secondary) }
                        }
                        Spacer()
                        Text(r.duration.map(formatTime) ?? "").foregroundStyle(.secondary).monospacedDigit()
                    }
                    .padding(.vertical, 3)
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) { play(i, false) }
                    .contextMenu { Button("Lire à partir d'ici") { play(i, false) } }
                }
                .scrollContentBackground(.hidden)
                if loading { ProgressView() }
            }
            }
        }
        .background(TranslucentBackground())
        .onAppear { facts.load(artist: artist, title: title) }
        .sheet(isPresented: $chooseCover) {
            CoverChooser(kind: .album, query: "\(artist) \(title)", current: artwork, onChoose: setCover)
        }
    }

    private var meta: String {
        var parts: [String] = []
        if let year { parts.append(String(year)) }
        else if let y = facts.facts[AlbumFactsStore.key(artist, title)]?.year { parts.append(y) }
        parts.append(String(localized: "\(rows.count) morceaux"))
        let total = rows.compactMap(\.duration).reduce(0, +)
        if total > 0 { parts.append(String(localized: "\(Int(total / 60)) min")) }
        return parts.joined(separator: " · ")
    }
}

struct LocalAlbumDetail: View {
    @EnvironmentObject private var local: LocalLibrary
    @EnvironmentObject private var engine: AudioEngine
    let albumID: String

    var body: some View {
        if let a = local.album(id: albumID) {
            let rows = a.tracks.enumerated().map { i, t in
                AlbumRow(id: "local-\(t.path)", number: t.track.map(String.init) ?? "\(i + 1)", title: t.title,
                         artist: t.artist == a.artist ? nil : t.artist, duration: t.duration)
            }
            AlbumSheet(title: a.title, artist: a.artist, year: a.year,
                       artwork: local.coverURL(a),
                       rows: rows, loading: false, saved: local.isSaved(a), toggleSaved: { local.toggleSaved(a) },
                       play: { i, shuffle in
                           let items = local.items(a)
                           engine.play(shuffle ? items.shuffled() : items, from: shuffle ? 0 : i, context: .localAlbum(a.id))
                       },
                       setCover: { local.setCover($0, for: a) },
                       items: local.items(a))
        } else {
            Notice(text: "Album introuvable.")
        }
    }
}

struct PlexAlbumDetail: View {
    @EnvironmentObject private var plex: PlexLibrary
    @EnvironmentObject private var engine: AudioEngine
    let album: PlexAlbum
    @ViewState var tracks: [PlexTrack] = []
    @ViewState var loading = true

    var body: some View {
        let rows = tracks.enumerated().map { i, t in
            AlbumRow(id: "plex-\(t.id)", number: t.index.map(String.init) ?? "\(i + 1)", title: t.title,
                     artist: t.artist == album.artist ? nil : t.artist, duration: t.duration)
        }
        AlbumSheet(title: album.title, artist: album.artist, year: album.year, artwork: plex.artworkURL(album, size: 600),
                   rows: rows, loading: loading, saved: plex.isSaved(album), toggleSaved: { plex.toggleSaved(album) },
                   play: { i, shuffle in
                       let items = plex.items(for: album, tracks: tracks)
                       engine.play(shuffle ? items.shuffled() : items, from: shuffle ? 0 : i, context: .plexAlbum(album))
                   },
                   setCover: { plex.setCover($0, for: album) },
                   items: plex.items(for: album, tracks: tracks))
        .task { tracks = await plex.tracks(of: album); loading = false }
    }
}

// MARK: - Podcasts

struct PodcastsView: View {
    @EnvironmentObject private var podcasts: PodcastStore
    @EnvironmentObject private var ui: UIState

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let e = podcasts.error { Notice(text: e, symbol: "exclamationmark.triangle") }
                LazyVGrid(columns: albumColumns, alignment: .leading, spacing: 22) {
                    ForEach(podcasts.podcasts) { PodcastTile(podcast: $0) }
                }
                Button { ui.sheet = .searchPodcast("") } label: { Label("S'abonner à un podcast", systemImage: "plus") }
                    .buttonStyle(.link).padding(.top, 20)
            }
            .padding(26)
        }
    }
}

struct PodcastTile: View {
    @EnvironmentObject private var podcasts: PodcastStore
    @EnvironmentObject private var ui: UIState
    let podcast: Podcast
    @ViewState var hover = false
    @ViewState var choosingCover = false

    var body: some View {
        Tile(title: podcast.title, subtitle: podcast.loaded ? (podcast.author.isEmpty ? String(localized: "\(podcast.episodes.count) épisodes") : podcast.author) : "Chargement…".loc,
             hover: hover) {
            RemoteArtwork(url: podcast.artwork, fallback: podcast.title)
        }
        .contentShape(Rectangle())
        .onTapGesture { ui.sheet = .podcast(podcast.id) }
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hover = h } }
        .contextMenu {
            Button("Modifier…") { ui.sheet = .editPodcast(podcast) }
            Button("Changer la pochette…") { choosingCover = true }
            ShareLink(item: "🎙️ \(podcast.title) : \(podcast.feedURL)") { Label("Partager…", systemImage: "square.and.arrow.up") }
            Divider()
            Button("Se désabonner", role: .destructive) { podcasts.unsubscribe(podcast) }
        }
        .sheet(isPresented: $choosingCover) {
            CoverChooser(kind: .podcast, query: podcast.title, current: podcast.artwork) { podcasts.setArtwork(podcast, $0) }
        }
    }
}

struct PodcastDetail: View {
    @EnvironmentObject private var podcasts: PodcastStore
    @EnvironmentObject private var engine: AudioEngine
    @EnvironmentObject private var ui: UIState
    @Environment(\.dismiss) private var dismiss
    let podcastID: String

    var body: some View {
        if let p = podcasts.podcasts.first(where: { $0.id == podcastID }) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .bottom, spacing: 20) {
                    RemoteArtwork(url: p.artwork, fallback: p.title)
                        .frame(width: 150, height: 150)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .shadow(color: .black.opacity(0.3), radius: 12, y: 6)
                    VStack(alignment: .leading, spacing: 5) {
                        Text("PODCAST").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                        Text(p.title).font(.system(size: 24, weight: .bold)).lineLimit(2)
                        Text(p.author).font(.title3).foregroundStyle(Theme.accent)
                        Text("\(p.episodes.count) épisodes").foregroundStyle(.secondary)
                        HStack(spacing: 10) {
                            Button { engine.play(podcasts.items(p.episodes)) } label: { Label("Dernier épisode", systemImage: "play.fill") }
                                .buttonStyle(.borderedProminent).tint(Theme.accent).disabled(p.episodes.isEmpty)
                            Button { dismiss(); ui.sheet = .editPodcast(p) } label: { Label("Modifier", systemImage: "pencil") }
                            ShareLink(item: "🎙️ \(p.title) : \(p.feedURL)") { Label("Partager", systemImage: "square.and.arrow.up") }
                        }
                        .controlSize(.large).padding(.top, 8)
                    }
                    Spacer()
                    IconButton(symbol: "xmark", size: 13, help: "Fermer") { dismiss() }
                        .keyboardShortcut(.cancelAction)
                        .frame(maxHeight: .infinity, alignment: .top)
                }
                .fixedSize(horizontal: false, vertical: true)
                .padding(24)
                Divider()
                ScrollView { EpisodeRows(episodes: p.episodes, showPodcast: false).padding(.horizontal, 20) }
            }
            .background(TranslucentBackground())
        } else {
            Notice(text: "Podcast introuvable.")
        }
    }
}

struct LatestEpisodesView: View {
    @EnvironmentObject private var podcasts: PodcastStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if podcasts.loading {
                    HStack { ProgressView().controlSize(.small); Text("Mise à jour de tes podcasts…").foregroundStyle(.secondary) }
                        .padding(.top, 14)
                }
                if let e = podcasts.error { Notice(text: e, symbol: "exclamationmark.triangle") }
                EpisodeRows(episodes: podcasts.latest, showPodcast: true)
            }
            .padding(.horizontal, 26).padding(.bottom, 20)
        }
    }
}

struct EpisodeRows: View {
    @EnvironmentObject private var podcasts: PodcastStore
    @EnvironmentObject private var engine: AudioEngine
    let episodes: [Episode]
    let showPodcast: Bool
    private static let dateFormat: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale.app; f.dateStyle = .medium; return f
    }()

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(Array(episodes.enumerated()), id: \.element.id) { i, e in
                EpisodeRow(episode: e, meta: meta(e)) {
                    if engine.current?.id == e.id { engine.togglePlay() } else {
                        engine.play(podcasts.items(episodes), from: i, context: .podcast(e.podcastTitle))
                    }
                }
                Divider().opacity(0.5)
            }
        }
    }

    private func meta(_ e: Episode) -> String {
        var parts: [String] = []
        if showPodcast { parts.append(e.podcastTitle) }
        if let d = e.date { parts.append(Self.dateFormat.string(from: d)) }
        if let du = e.duration, du > 0 { parts.append(formatTime(du)) }
        return parts.joined(separator: " · ")
    }
}

struct EpisodeRow: View {
    @EnvironmentObject private var engine: AudioEngine
    let episode: Episode
    let meta: String
    let action: () -> Void
    @ViewState var hover = false
    @ViewState var refresh = 0

    var body: some View {
        let current = engine.current?.id == episode.id
        let played = EpisodeProgress.isPlayed(episode.id)
        HStack(alignment: .top, spacing: 14) {
            RemoteArtwork(url: episode.artwork, fallback: episode.podcastTitle)
                .frame(width: 58, height: 58)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(meta).font(.caption).foregroundStyle(.secondary)
                Text(episode.title).font(.system(size: 13.5, weight: .semibold)).lineLimit(2)
                    .foregroundStyle(current ? AnyShapeStyle(Theme.accent) : (played ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary)))
                Text(episode.summary).font(.callout).foregroundStyle(.secondary).lineLimit(2)
                if let f = EpisodeProgress.fraction(for: episode.id), f > 0.01, !played {
                    ProgressView(value: f).frame(maxWidth: 160).tint(Theme.accent)
                }
            }
            Spacer()
            Button(action: action) {
                Image(systemName: current && engine.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 13, weight: .bold)).foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(Theme.accent.opacity(hover || current ? 1 : 0.8)))
            }
            .buttonStyle(.plain)
            .padding(.top, 10)
        }
        .padding(.vertical, 10).padding(.horizontal, 8)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(hover ? 0.05 : 0)))
        .onHover { hover = $0 }
        .id("\(episode.id)-\(refresh)")
        .contextMenu {
            Button(current && engine.isPlaying ? "Pause" : "Écouter", action: action)
            Button(played ? "Marquer comme non écouté" : "Marquer comme écouté") {
                if played { EpisodeProgress.save(0, duration: 0, for: episode.id) } else { EpisodeProgress.markPlayed(episode.id) }
                refresh += 1
            }
            ShareLink(item: "🎙️ « \(episode.title) » (\(episode.podcastTitle)) : \(episode.audioURL)") {
                Label("Partager…", systemImage: "square.and.arrow.up")
            }
        }
    }
}

struct PodcastEditor: View {
    @EnvironmentObject private var podcasts: PodcastStore
    @Environment(\.dismiss) private var dismiss
    let podcast: Podcast
    @ViewState var title: String
    @ViewState var feed: String

    init(podcast: Podcast) {
        self.podcast = podcast
        _title = ViewState(wrappedValue: podcast.title)
        _feed = ViewState(wrappedValue: podcast.feedURL)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 16) {
                RemoteArtwork(url: podcast.artwork, fallback: podcast.title)
                    .frame(width: 72, height: 72).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text("Modifier le podcast").font(.title2.bold())
                    Text("Enregistré dans \(PodcastStore.opml.lastPathComponent).").font(.callout).foregroundStyle(.secondary)
                }
            }
            .padding(22)
            Form {
                TextField("Nom", text: $title)
                TextField("Flux RSS", text: $feed)
                CoverField(kind: .podcast, query: title, current: podcasts.podcasts.first { $0.feedURL == podcast.feedURL }?.artwork) {
                    podcasts.setArtwork(podcast, $0)
                }
            }
            .formStyle(.grouped).scrollDisabled(true)
            HStack {
                Button("Se désabonner", role: .destructive) { podcasts.unsubscribe(podcast); dismiss() }
                Spacer()
                Button("Annuler") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Enregistrer") {
                    let t = title.trimmingCharacters(in: .whitespaces), f = feed.trimmingCharacters(in: .whitespaces)
                    Task { await podcasts.edit(podcast, title: t, feedURL: f) }
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty || !feed.hasPrefix("http"))
            }
            .padding(.horizontal, 22).padding(.bottom, 20)
        }
        .frame(width: 560, height: 400)
    }
}

struct PodcastSearchView: View {
    @EnvironmentObject private var podcasts: PodcastStore
    @Environment(\.dismiss) private var dismiss
    @ViewState var query: String
    @ViewState var results: [PodcastResult] = []
    @ViewState var searching = false
    @ViewState var searched = false
    @ViewState var manualFeed = ""

    init(initialQuery: String) {
        _query = ViewState(wrappedValue: initialQuery)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("S'abonner à un podcast").font(.title2.bold())
                Spacer()
                Button("Fermer") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 22).padding(.top, 20)
            HStack {
                TextField("Nom du podcast ou de l'auteur", text: $query)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { Task { await search() } }
                Button("Chercher") { Task { await search() } }
                    .keyboardShortcut(.defaultAction)
                    .disabled(query.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(22)
            ZStack {
                List(results) { r in
                    HStack(spacing: 12) {
                        RemoteArtwork(url: r.artwork, fallback: r.title)
                            .frame(width: 50, height: 50).clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(r.title).font(.headline).lineLimit(1)
                            Text(r.author).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer()
                        if podcasts.isSubscribed(r.feedURL) {
                            Label("Abonné", systemImage: "checkmark").foregroundStyle(.green).frame(width: 90)
                        } else {
                            Button("S'abonner") { Task { await podcasts.subscribe(title: r.title, feedURL: r.feedURL) } }
                                .frame(width: 90)
                        }
                    }
                    .padding(.vertical, 3)
                }
                .scrollContentBackground(.hidden)
                if searching { ProgressView() }
                else if searched && results.isEmpty { Notice(text: "Aucun podcast trouvé.", symbol: "magnifyingglass") }
            }
            HStack {
                TextField("Ou colle directement l'adresse d'un flux RSS", text: $manualFeed).textFieldStyle(.roundedBorder)
                Button("Ajouter") {
                    let f = manualFeed.trimmingCharacters(in: .whitespaces)
                    Task { await podcasts.subscribe(title: f, feedURL: f) }
                    manualFeed = ""
                }
                .disabled(!manualFeed.hasPrefix("http"))
            }
            .padding(22)
        }
        .frame(width: 620, height: 600)
        .task { if !query.isEmpty && !searched { await search() } }
    }

    private func search() async {
        searching = true
        results = await PodcastDirectory.search(query)
        searching = false
        searched = true
    }
}

import SwiftUI

// Écrans Bandcamp / Subsonic du Mac : connexion, albums, playlists.

private let subsonicColumns = [GridItem(.adaptive(minimum: 160, maximum: 220), spacing: 20)]

extension AlbumFilter {
    func apply(_ list: [SubsonicAlbum]) -> [SubsonicAlbum] {
        let f = list.filter { matches(title: $0.title, artist: $0.artist, genres: [$0.genre].compactMap { $0 }) }
        switch sort {
        case .artist, .recent: return f
        case .title: return f.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        case .year: return f.sorted { ($0.year ?? 0) > ($1.year ?? 0) }
        }
    }
}

struct SubsonicAlbumsView: View {
    @ObservedObject private var lib = SubsonicLibrary.shared
    @EnvironmentObject private var ui: UIState
    @ViewState var filter = AlbumFilter()

    var body: some View {
        switch lib.state {
        case .signedOut:
            ScrollView { SubsonicConnectForm().frame(maxWidth: 520).padding(30) }
                .frame(maxWidth: .infinity)
        case .connecting:
            ProgressView("Connexion à \(lib.displayName)…").frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let msg):
            VStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle").font(.system(size: 36, weight: .light)).foregroundStyle(.secondary)
                Text(msg).multilineTextAlignment(.center).frame(maxWidth: 420)
                Button("Réessayer") { Task { await lib.start() } }
                Button("Changer d'identifiants") { lib.signOut() }.buttonStyle(.link)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity).padding()
        case .ready:
            let list = filter.apply(lib.albums)
            let genres = Array(Set(lib.albums.compactMap(\.genre))).sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if !lib.playlists.isEmpty {
                        SectionTitle(text: "Playlists", big: true)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 18) {
                                ForEach(lib.playlists) { p in
                                    SubsonicPlaylistTile(playlist: p).frame(width: 150)
                                }
                            }
                        }
                        SectionTitle(text: "Albums", big: true)
                    }
                    AlbumFilterBar(filter: $filter, genres: genres, count: list.count)
                    if lib.loading { ProgressView("Chargement de ta collection…").frame(maxWidth: .infinity).padding(.top, 30) }
                    if !lib.loading && lib.albums.isEmpty {
                        Notice(text: String(localized: "Aucun album dans ta collection \(lib.displayName)."), symbol: "music.note.list")
                    }
                    LazyVGrid(columns: subsonicColumns, alignment: .leading, spacing: 22) {
                        ForEach(list) { SubsonicAlbumTile(album: $0) }
                    }
                }
                .padding(.horizontal, 26).padding(.bottom, 26)
            }
        }
    }
}

/// Connexion à Bandcamp (ou à un autre serveur Subsonic, comme Navidrome).
struct SubsonicConnectForm: View {
    @ObservedObject private var lib = SubsonicLibrary.shared
    @Environment(\.openURL) private var openURL
    @ViewState var bandcamp = true
    @ViewState var server = ""
    @ViewState var user = ""
    @ViewState var password = ""
    @ViewState var busy = false
    @ViewState var error: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: "bag").font(.system(size: 34, weight: .light)).foregroundStyle(Theme.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Ta collection Bandcamp").font(.title2.bold())
                    Text("Les albums que tu as achetés et tes playlists, dans Player.").foregroundStyle(.secondary)
                }
            }
            Picker("", selection: $bandcamp) {
                Text("Bandcamp").tag(true)
                Text("Autre serveur (Navidrome…)").tag(false)
            }
            .pickerStyle(.segmented).labelsHidden()
            if bandcamp {
                VStack(alignment: .leading, spacing: 6) {
                    Text("1. Sur Bandcamp, ouvre Réglages › Fan, puis la partie Subsonic, et crée un identifiant. Ce n'est pas ton mot de passe Bandcamp.")
                    Text("2. Colle ici l'identifiant et le mot de passe affichés.")
                    Button { openURL(SubsonicLibrary.bandcampSettings) } label: {
                        Label("Ouvrir les réglages Bandcamp", systemImage: "arrow.up.right.square")
                    }
                    .buttonStyle(.link)
                }
                .font(.callout).foregroundStyle(.secondary)
            } else {
                TextField("Adresse du serveur (https://musique.exemple.fr)", text: $server)
                    .textFieldStyle(.roundedBorder)
            }
            TextField("Identifiant", text: $user).textFieldStyle(.roundedBorder)
            SecureField("Mot de passe", text: $password).textFieldStyle(.roundedBorder)
            if let error { Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.orange).font(.callout) }
            HStack {
                Button {
                    busy = true; error = nil
                    Task {
                        error = await lib.connect(server: bandcamp ? SubsonicLibrary.bandcampServer : server,
                                                  username: user, password: password)
                        busy = false
                    }
                } label: { Text("Se connecter").padding(.horizontal, 8) }
                .buttonStyle(.borderedProminent).controlSize(.large)
                .disabled(busy || user.isEmpty || password.isEmpty || (!bandcamp && server.isEmpty))
                if busy { ProgressView().controlSize(.small) }
            }
            Text("Le mot de passe est rangé, chiffré, dans le trousseau de macOS. Bandcamp ne propose pas d'achat depuis une autre app : le bouton « Bandcamp » d'un album ouvre sa page.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .onAppear {
            let current = UserDefaults.standard.string(forKey: "subsonic-server") ?? ""
            if !current.isEmpty, !lib.isBandcamp { bandcamp = false; server = current }
            user = lib.username
        }
    }
}

struct SubsonicAlbumTile: View {
    @ObservedObject private var lib = SubsonicLibrary.shared
    @EnvironmentObject private var engine: AudioEngine
    @EnvironmentObject private var ui: UIState
    @Environment(\.openURL) private var openURL
    let album: SubsonicAlbum
    @ViewState var hover = false

    var body: some View {
        let saved = lib.isSaved(album)
        Tile(title: album.title, subtitle: album.artist + (album.year.map { " · \($0)" } ?? ""), hover: hover) {
            RemoteArtwork(url: lib.artworkURL(album), fallback: album.title)
        } accessory: {
            if saved { Image(systemName: "heart.fill").font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                .frame(width: 24, height: 24).background(Circle().fill(Theme.accent)) }
        }
        .contentShape(Rectangle())
        .onTapGesture { ui.sheet = .subsonicAlbum(album) }
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hover = h } }
        .contextMenu {
            Button("Lecture") { Task { let t = await lib.tracks(of: album); engine.play(lib.items(t)) } }
            Button("Lecture aléatoire") { Task { let t = await lib.tracks(of: album); engine.play(lib.items(t).shuffled()) } }
            Button(saved ? "Retirer de ma bibliothèque" : "Ajouter à ma bibliothèque") { lib.toggleSaved(album) }
            if let u = SubsonicLibrary.bandcampPage(artist: album.artist, album: album.title) {
                Button("Voir sur Bandcamp") { openURL(u) }
            }
        }
    }
}

struct SubsonicAlbumDetail: View {
    @ObservedObject private var lib = SubsonicLibrary.shared
    @EnvironmentObject private var engine: AudioEngine
    let album: SubsonicAlbum
    @ViewState var tracks: [SubsonicTrack] = []
    @ViewState var loading = true

    var body: some View {
        let rows = tracks.enumerated().map { i, t in
            AlbumRow(id: "sub-\(t.id)", number: t.index.map(String.init) ?? "\(i + 1)", title: t.title,
                     artist: t.artist == album.artist ? nil : t.artist, duration: t.duration)
        }
        AlbumSheet(title: album.title, artist: album.artist, year: album.year, artwork: lib.artworkURL(album, size: 600),
                   rows: rows, loading: loading, saved: lib.isSaved(album), toggleSaved: { lib.toggleSaved(album) },
                   play: { i, shuffle in
                       let items = lib.items(tracks)
                       engine.play(shuffle ? items.shuffled() : items, from: shuffle ? 0 : i)
                   },
                   setCover: { lib.setCover($0, for: album) },
                   items: lib.items(tracks),
                   storeLink: SubsonicLibrary.bandcampPage(artist: album.artist, album: album.title))
        .task { tracks = await lib.tracks(of: album); loading = false }
    }
}

struct SubsonicPlaylistTile: View {
    @ObservedObject private var lib = SubsonicLibrary.shared
    @EnvironmentObject private var ui: UIState
    let playlist: SubsonicPlaylist
    @ViewState var hover = false

    var body: some View {
        Tile(title: playlist.name, subtitle: playlist.songCount == 1 ? String(localized: "1 morceau") : String(localized: "\(playlist.songCount) morceaux"), hover: hover) {
            RemoteArtwork(url: playlist.coverArt.flatMap { lib.coverURL($0) }, fallback: playlist.name)
        } accessory: { EmptyView() }
        .contentShape(Rectangle())
        .onTapGesture { ui.sheet = .subsonicPlaylist(playlist) }
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hover = h } }
    }
}

struct SubsonicPlaylistDetail: View {
    @ObservedObject private var lib = SubsonicLibrary.shared
    @EnvironmentObject private var engine: AudioEngine
    @Environment(\.dismiss) private var dismiss
    let playlist: SubsonicPlaylist
    @ViewState var tracks: [SubsonicTrack] = []
    @ViewState var loading = true

    var body: some View {
        let items = lib.items(tracks)
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .bottom, spacing: 20) {
                RemoteArtwork(url: playlist.coverArt.flatMap { lib.coverURL($0, size: 600) }, fallback: playlist.name)
                    .frame(width: 150, height: 150)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 5) {
                    Text("PLAYLIST \(lib.displayName.uppercased())").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                    Text(playlist.name).font(.system(size: 26, weight: .bold)).lineLimit(2)
                    Text(tracks.count == 1 ? "1 morceau" : "\(tracks.count) morceaux").foregroundStyle(.secondary)
                    HStack(spacing: 10) {
                        Button { engine.play(items) } label: { Label("Lecture", systemImage: "play.fill").padding(.horizontal, 6) }
                            .buttonStyle(.borderedProminent).tint(Theme.accent)
                        Button { engine.play(items.shuffled()) } label: { Label("Aléatoire", systemImage: "shuffle") }
                    }
                    .controlSize(.large).disabled(items.isEmpty).padding(.top, 8)
                }
                Spacer()
                IconButton(symbol: "xmark", size: 13, help: "Fermer") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .frame(maxHeight: .infinity, alignment: .top)
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(24)
            Divider()
            ZStack {
                List(Array(tracks.enumerated()), id: \.element.id) { i, t in
                    let current = engine.current?.id == "sub-\(t.id)"
                    HStack(spacing: 12) {
                        Text("\(i + 1)").foregroundStyle(.secondary).frame(width: 26, alignment: .trailing)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(t.title).fontWeight(current ? .semibold : .regular)
                                .foregroundStyle(current ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.primary))
                            Text(t.album.isEmpty ? t.artist : "\(t.artist) · \(t.album)").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(t.duration.map(formatTime) ?? "").foregroundStyle(.secondary).monospacedDigit()
                    }
                    .padding(.vertical, 3)
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) { engine.play(items, from: i) }
                    .contextMenu { Button("Lire à partir d'ici") { engine.play(items, from: i) } }
                }
                .scrollContentBackground(.hidden)
                if loading { ProgressView() }
            }
        }
        .background(TranslucentBackground())
        .task { tracks = await lib.tracks(of: playlist); loading = false }
    }
}

/// Réglages : état de la connexion Bandcamp / Subsonic.
struct SubsonicSettingsSection: View {
    @ObservedObject private var lib = SubsonicLibrary.shared

    var body: some View {
        Section("Bandcamp et serveurs Subsonic") {
            switch lib.state {
            case .ready:
                LabeledContent("Connecté", value: "\(lib.displayName) · \(lib.username)")
                LabeledContent("Albums", value: "\(lib.albums.count)")
                Button("Se déconnecter") { lib.signOut() }
            case .connecting:
                ProgressView().controlSize(.small)
            case .failed(let msg):
                Text(msg).foregroundStyle(.secondary)
                Button("Réessayer") { Task { await lib.start() } }
                Button("Changer d'identifiants") { lib.signOut() }
            case .signedOut:
                SubsonicConnectForm()
            }
        }
    }
}

/// Entrée de la barre latérale : « Bandcamp » ou le nom du serveur Subsonic.
struct SubsonicSidebarLabel: View {
    @ObservedObject private var lib = SubsonicLibrary.shared
    var body: some View {
        Label(lib.isConfigured ? lib.displayName : "Bandcamp", systemImage: "bag").badge(lib.albums.count)
    }
}

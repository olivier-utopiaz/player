import SwiftUI

// Bandcamp and Subsonic servers on iPhone and iPad.
// The client (Subsonic.swift) is the same as on Mac.

/// Tracks of albums already opened, to find a downloaded album without a network.
@MainActor
enum SubsonicCache {
    private static let key = "subsonic-cached-items"
    private static var all: [String: [MediaItem]] {
        get {
            guard let d = UserDefaults.standard.data(forKey: key) else { return [:] }
            return (try? JSONDecoder().decode([String: [MediaItem]].self, from: d)) ?? [:]
        }
        set { if let d = try? JSONEncoder().encode(newValue) { UserDefaults.standard.set(d, forKey: key) } }
    }
    static func items(_ id: String) -> [MediaItem] { all[id] ?? [] }
    static func remember(_ items: [MediaItem], for id: String) {
        guard !items.isEmpty else { return }
        var a = all; a[id] = items; all = a
    }
}

extension SubsonicLibrary {
    /// The tracks of an album ready to play: from the server, or those already seen when it does not answer.
    func playableItems(of album: SubsonicAlbum) async -> [MediaItem] {
        let fresh = items(await tracks(of: album))
        guard !fresh.isEmpty else { return SubsonicCache.items(album.id) }
        SubsonicCache.remember(fresh, for: album.id)
        return fresh
    }
}

struct SubsonicAlbumsContent: View {
    @ObservedObject private var lib = SubsonicLibrary.shared
    @State private var showAll = true
    @State private var filter = ""

    private var albums: [SubsonicAlbum] {
        let base = showAll && lib.state == .ready ? lib.albums : lib.saved
        let q = filter.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return base }
        return base.filter {
            $0.title.localizedCaseInsensitiveContains(q) || $0.artist.localizedCaseInsensitiveContains(q)
                || ($0.genre ?? "").localizedCaseInsensitiveContains(q)
        }
    }

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .toolbar {
                if lib.isConfigured {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { Task { await lib.start() } } label: { Image(systemName: "arrow.clockwise") }
                            .accessibilityLabel("Actualiser")
                    }
                }
            }
    }

    @ViewBuilder private var content: some View {
        switch lib.state {
        case .signedOut where lib.saved.isEmpty:
            Form { SubsonicConnectForm() }
        case .connecting where lib.saved.isEmpty:
            ProgressView("Connexion à \(lib.displayName)…").frame(maxWidth: .infinity, maxHeight: .infinity)
        default:
            grid
        }
    }

    private var grid: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if case .failed(let message) = lib.state {
                    VStack(alignment: .leading, spacing: 8) {
                        Label(message, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(.secondary)
                        Button("Changer d'identifiants") { lib.signOut() }.font(.footnote)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
                }
                if lib.state == .ready {
                    Picker("Albums", selection: $showAll) {
                        Text("Ma bibliothèque").tag(false)
                        Text("Tout \(lib.displayName)").tag(true)
                    }
                    .pickerStyle(.segmented)
                    if showAll && !lib.playlists.isEmpty && filter.isEmpty {
                        Text("Playlists").font(.headline)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 12) {
                                ForEach(lib.playlists) { p in
                                    NavigationLink(value: p) { SubsonicPlaylistTile(playlist: p).frame(width: 120) }
                                        .buttonStyle(.plain)
                                }
                            }
                        }
                        Text("Albums").font(.headline)
                    }
                }
                if albums.isEmpty && !lib.loading {
                    Text(showAll ? "Aucun album trouvé." : "Ta bibliothèque est vide. Ouvre « Tout \(lib.displayName) » et ajoute des albums avec le bouton +.")
                        .font(.subheadline).foregroundStyle(.secondary)
                        .padding(.top, 30)
                        .frame(maxWidth: .infinity)
                        .multilineTextAlignment(.center)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 108), spacing: 12)], spacing: 16) {
                    ForEach(albums) { a in
                        NavigationLink(value: a) { SubsonicAlbumTile(album: a) }
                            .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal)
            .padding(.bottom, 20)
        }
        .searchable(text: $filter, prompt: "Album, artiste ou style")
        .refreshable { await lib.start() }
        .overlay { if lib.loading && albums.isEmpty { ProgressView("Chargement de ta collection…") } }
    }
}

/// Sign-in to Bandcamp, or to another Subsonic server (Navidrome…). Shown in a Form.
struct SubsonicConnectForm: View {
    @ObservedObject private var lib = SubsonicLibrary.shared
    @Environment(\.openURL) private var openURL
    @State private var bandcamp = true
    @State private var server = ""
    @State private var user = ""
    @State private var password = ""
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        Section {
            Picker("Service", selection: $bandcamp) {
                Text("Bandcamp").tag(true)
                Text("Autre serveur").tag(false)
            }
            .pickerStyle(.segmented)
            if bandcamp {
                Button { openURL(SubsonicLibrary.bandcampSettings) } label: {
                    Label("Créer un identifiant sur Bandcamp", systemImage: "arrow.up.right.square")
                }
            } else {
                TextField("https://musique.exemple.fr", text: $server)
                    .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
            }
            TextField("Identifiant", text: $user)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
            SecureField("Mot de passe", text: $password)
            if let error { Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.orange).font(.footnote) }
            Button {
                busy = true; error = nil
                Task {
                    error = await lib.connect(server: bandcamp ? SubsonicLibrary.bandcampServer : server,
                                              username: user, password: password)
                    busy = false
                }
            } label: {
                HStack { Text("Se connecter"); if busy { Spacer(); ProgressView() } }
            }
            .disabled(busy || user.isEmpty || password.isEmpty || (!bandcamp && server.isEmpty))
        } header: {
            Text("Ta collection Bandcamp")
        } footer: {
            Text(bandcamp
                 ? "Sur bandcamp.com : Réglages › Fan › Subsonic. Crée un identifiant (ce n'est pas ton mot de passe Bandcamp) et colle-le ici. Tes albums achetés et tes playlists apparaissent dans Player."
                 : "Navidrome, Gonic, Airsonic ou tout serveur compatible Subsonic. Le mot de passe est rangé dans le trousseau de l'iPhone.")
        }
        .onAppear {
            let current = UserDefaults.standard.string(forKey: "subsonic-server") ?? ""
            if !current.isEmpty, !lib.isBandcamp { bandcamp = false; server = current }
            user = lib.username
        }
    }
}

struct SubsonicAlbumTile: View {
    let album: SubsonicAlbum
    @ObservedObject private var lib = SubsonicLibrary.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            GeometryReader { geo in
                CoverImage(url: lib.artworkURL(album) ?? SubsonicCache.items(album.id).first?.artworkURL,
                           size: geo.size.width, corner: 10, placeholder: "opticaldisc")
            }
            .aspectRatio(1, contentMode: .fit)
            Text(album.title).font(.footnote.weight(.semibold)).lineLimit(1)
            Text(album.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
    }
}

struct SubsonicPlaylistTile: View {
    let playlist: SubsonicPlaylist
    @ObservedObject private var lib = SubsonicLibrary.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            GeometryReader { geo in
                CoverImage(url: playlist.coverArt.flatMap { lib.coverURL($0) },
                           size: geo.size.width, corner: 10, placeholder: "music.note.list")
            }
            .aspectRatio(1, contentMode: .fit)
            Text(playlist.name).font(.footnote.weight(.semibold)).lineLimit(1)
            Text(playlist.songCount == 1 ? "1 morceau" : "\(playlist.songCount) morceaux")
                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
    }
}

/// Track list, shared by albums and playlists.
private struct SubsonicTrackRows: View {
    let items: [MediaItem]
    let showSubtitle: Bool
    @EnvironmentObject private var engine: AudioEngine
    @ObservedObject private var downloads = Downloads.shared

    var body: some View {
        ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
            let playing = engine.current?.id == item.id
            HStack(spacing: 12) {
                Text("\(i + 1)").font(.callout.monospacedDigit()).foregroundStyle(.secondary).frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title).font(.body).lineLimit(1)
                        .foregroundStyle(playing ? Color.accentColor : Color.primary)
                    if showSubtitle { Text(item.subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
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
}

struct SubsonicAlbumDetail: View {
    let album: SubsonicAlbum
    @ObservedObject private var lib = SubsonicLibrary.shared
    @Environment(\.openURL) private var openURL
    @State private var items: [MediaItem] = []
    @State private var loading = true

    private var artwork: String? { lib.artworkURL(album, size: 600) ?? items.first?.artworkURL }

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
                    Text("Morceaux indisponibles : \(lib.displayName) ne répond pas et cet album n'est pas téléchargé.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                SubsonicTrackRows(items: items, showSubtitle: false)
            }
            if let u = SubsonicLibrary.bandcampPage(artist: album.artist, album: album.title) {
                Section {
                    Button { openURL(u) } label: { Label("Voir sur Bandcamp", systemImage: "bag") }
                } footer: {
                    Text("Bandcamp ne permet pas d'acheter depuis une autre app : la page de l'album s'ouvre sur le site.")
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
                            SubsonicCache.remember(items, for: album.id)
                            if !lib.isSaved(album) { lib.toggleSaved(album) }
                        })
                }
                Button { lib.toggleSaved(album) } label: {
                    Image(systemName: lib.isSaved(album) ? "checkmark.circle.fill" : "plus.circle")
                }
                .accessibilityLabel(lib.isSaved(album) ? "Retirer de Ma bibliothèque" : "Ajouter à Ma bibliothèque")
            }
        }
        .task {
            loading = true
            items = await lib.playableItems(of: album)
            loading = false
        }
    }
}

struct SubsonicPlaylistDetail: View {
    let playlist: SubsonicPlaylist
    @ObservedObject private var lib = SubsonicLibrary.shared
    @EnvironmentObject private var engine: AudioEngine
    @State private var items: [MediaItem] = []
    @State private var loading = true

    var body: some View {
        List {
            Section {
                HStack(spacing: 12) {
                    Button { engine.play(items) } label: { Label("Lecture", systemImage: "play.fill").frame(maxWidth: .infinity) }
                        .buttonStyle(.borderedProminent)
                    Button { engine.play(items.shuffled()) } label: { Label("Aléatoire", systemImage: "shuffle").frame(maxWidth: .infinity) }
                        .buttonStyle(.bordered)
                }
                .disabled(items.isEmpty)
                .listRowBackground(Color.clear)
            }
            Section {
                if loading && items.isEmpty { HStack { Spacer(); ProgressView(); Spacer() } }
                SubsonicTrackRows(items: items, showSubtitle: true)
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(playlist.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !items.isEmpty {
                ToolbarItem(placement: .topBarTrailing) { DownloadButton(items: items) }
            }
        }
        .task {
            let tracks = await lib.tracks(of: playlist)
            let fresh = lib.items(tracks)
            items = fresh.isEmpty ? SubsonicCache.items(playlist.id) : fresh
            if !fresh.isEmpty { SubsonicCache.remember(fresh, for: playlist.id) }
            loading = false
        }
    }
}

/// Settings: Bandcamp / Subsonic connection state.
struct SubsonicSettingsSection: View {
    @ObservedObject private var lib = SubsonicLibrary.shared

    var body: some View {
        if lib.isConfigured {
            Section("Bandcamp et Subsonic") {
                LabeledContent("Compte", value: "\(lib.displayName) · \(lib.username)")
                switch lib.state {
                case .ready: LabeledContent("Albums", value: "\(lib.albums.count)")
                case .failed(let msg): Text(msg).font(.footnote).foregroundStyle(.secondary)
                default: ProgressView()
                }
                Button(role: .destructive) { lib.signOut() } label: {
                    Label("Se déconnecter", systemImage: "rectangle.portrait.and.arrow.right")
                }
            }
        } else {
            SubsonicConnectForm()
        }
    }
}

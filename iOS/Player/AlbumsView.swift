import SwiftUI

/// Albums de ton serveur Plex, avec « Ma bibliothèque » écoutable hors ligne.
struct AlbumsView: View {
    @EnvironmentObject private var plex: PlexLibrary
    @Environment(\.openURL) private var openURL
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
        NavigationStack {
            content
                .navigationTitle("Albums")
                .navigationDestination(for: PlexAlbum.self) { AlbumDetail(album: $0) }
                .toolbar {
                    if plex.isSignedIn {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button { Task { await plex.start() } } label: { Image(systemName: "arrow.clockwise") }
                                .accessibilityLabel("Actualiser")
                        }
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

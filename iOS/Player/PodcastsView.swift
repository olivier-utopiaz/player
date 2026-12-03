import SwiftUI
import UniformTypeIdentifiers

/// Image distante (pochette d'album, de podcast, d'épisode), avec un dégradé en attendant.
struct CoverImage: View {
    let url: String?
    var size: CGFloat = 56
    var corner: CGFloat = 8
    var placeholder = "music.note"
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                LinearGradient(colors: [Color(.systemGray4), Color(.systemGray5)], startPoint: .topLeading, endPoint: .bottomTrailing)
                Image(systemName: placeholder).font(.system(size: size * 0.32)).foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: corner, style: .continuous).strokeBorder(.primary.opacity(0.08)))
        .task(id: url) {
            image = nil
            if let url { image = await Artwork.shared.remote(url) }
        }
    }
}

/// Bouton de téléchargement pour l'écoute hors ligne.
struct DownloadButton: View {
    let items: [MediaItem]
    @ObservedObject private var downloads = Downloads.shared

    private var ids: [String] { items.map(\.id) }
    private var done: Bool { !items.isEmpty && ids.allSatisfy { downloads.isDownloaded($0) } }
    private var running: Bool { ids.contains { downloads.isDownloading($0) } }

    var body: some View {
        Button {
            if running { downloads.cancel(ids) }
            else if done { downloads.remove(ids) }
            else { downloads.download(items) }
        } label: {
            Group {
                if running { ProgressView() }
                else { Image(systemName: done ? "arrow.down.circle.fill" : "arrow.down.circle") }
            }
            .font(.title3)
            .frame(width: 32, height: 32)
        }
        .buttonStyle(.plain)
        .foregroundStyle(done ? Color.accentColor : Color.secondary)
        .accessibilityLabel(running ? "Annuler le téléchargement" : done ? "Supprimer de l'iPhone" : "Télécharger pour l'écoute hors ligne")
    }
}

// MARK: Podcasts

struct PodcastsView: View {
    @EnvironmentObject private var podcasts: PodcastStore
    @State private var searching = false
    @State private var importing = false

    var body: some View {
        NavigationStack {
            Group {
                if podcasts.podcasts.isEmpty {
                    ContentUnavailableView {
                        Label("Aucun podcast pour l'instant", systemImage: "mic")
                    } description: {
                        Text("Cherche un podcast dans l'annuaire d'Apple Podcasts, ou importe tes abonnements depuis Player Mac ou une autre app (fichier .opml).")
                    } actions: {
                        Button { searching = true } label: { Label("Chercher un podcast", systemImage: "magnifyingglass") }
                            .buttonStyle(.borderedProminent)
                        Button { importing = true } label: { Label("Importer un fichier OPML", systemImage: "square.and.arrow.down") }
                    }
                } else {
                    list
                }
            }
            .navigationTitle("Podcasts")
            .navigationDestination(for: Podcast.self) { PodcastDetail(feedURL: $0.feedURL) }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button { searching = true } label: { Label("Chercher un podcast", systemImage: "magnifyingglass") }
                        Button { importing = true } label: { Label("Importer un fichier OPML", systemImage: "square.and.arrow.down") }
                        if !podcasts.podcasts.isEmpty {
                            ShareLink(item: PodcastStore.opml) { Label("Exporter mes abonnements", systemImage: "square.and.arrow.up") }
                        }
                    } label: { Image(systemName: "plus") }
                    .accessibilityLabel("Ajouter")
                }
            }
            .sheet(isPresented: $searching) { PodcastSearch() }
            .fileImporter(isPresented: $importing, allowedContentTypes: opmlTypes, allowsMultipleSelection: true) { result in
                if case .success(let urls) = result { Task { await podcasts.importOPML(urls) } }
            }
        }
    }

    private var opmlTypes: [UTType] {
        ["opml"].compactMap { UTType(filenameExtension: $0) } + [.xml]
    }

    private var list: some View {
        List {
            Section("Mes podcasts") {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 14) {
                        ForEach(podcasts.podcasts) { p in
                            NavigationLink(value: p) {
                                VStack(alignment: .leading, spacing: 6) {
                                    CoverImage(url: p.artwork, size: 120, corner: 12, placeholder: "mic")
                                    Text(p.title).font(.caption.weight(.medium)).lineLimit(2)
                                        .frame(width: 120, alignment: .leading)
                                        .foregroundStyle(.primary)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)
                }
                .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
            }
            Section("Derniers épisodes") {
                if podcasts.loading && podcasts.latest.isEmpty {
                    HStack { Spacer(); ProgressView(); Spacer() }
                }
                ForEach(podcasts.latest) { e in EpisodeRow(episode: e, showPodcast: true) }
            }
        }
        .listStyle(.insetGrouped)
        .refreshable { await podcasts.refresh() }
    }
}

struct EpisodeRow: View {
    let episode: Episode
    var showPodcast = false
    @EnvironmentObject private var engine: AudioEngine

    private static let dateFormat: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "fr_FR"); f.dateStyle = .medium; return f
    }()

    private var details: String {
        var parts: [String] = []
        if showPodcast { parts.append(episode.podcastTitle) }
        if let d = episode.date { parts.append(Self.dateFormat.string(from: d)) }
        if let d = episode.duration, d > 0 { parts.append(formatTime(d)) }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        let playing = engine.current?.id == episode.id && engine.isPlaying
        HStack(alignment: .top, spacing: 12) {
            CoverImage(url: episode.artwork, size: 52, placeholder: "mic")
            VStack(alignment: .leading, spacing: 4) {
                Text(episode.title).font(.subheadline.weight(.semibold)).lineLimit(2)
                    .foregroundStyle(EpisodeProgress.isPlayed(episode.id) ? Color.secondary : Color.primary)
                Text(details).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                if let f = EpisodeProgress.fraction(for: episode.id), f > 0 {
                    ProgressView(value: f).tint(.accentColor)
                }
            }
            Spacer(minLength: 0)
            VStack(spacing: 6) {
                Button { playing ? engine.pause() : engine.play([episode.item]) } label: {
                    Image(systemName: playing ? "pause.circle.fill" : "play.circle.fill").font(.title2)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.tint)
                .accessibilityLabel(playing ? "Pause" : "Écouter")
                DownloadButton(items: [episode.item])
            }
        }
        .padding(.vertical, 2)
        .contextMenu {
            Button { EpisodeProgress.markPlayed(episode.id) } label: { Label("Marquer comme écouté", systemImage: "checkmark") }
            if !episode.summary.isEmpty { Text(episode.summary) }
        }
    }
}

struct PodcastDetail: View {
    let feedURL: String
    @EnvironmentObject private var podcasts: PodcastStore
    @Environment(\.dismiss) private var dismiss
    @State private var confirmUnsubscribe = false

    var body: some View {
        if let p = podcasts.podcast(feedURL) {
            List {
                Section {
                    HStack(spacing: 16) {
                        CoverImage(url: p.artwork, size: 110, corner: 14, placeholder: "mic")
                        VStack(alignment: .leading, spacing: 6) {
                            Text(p.title).font(.headline)
                            if !p.author.isEmpty { Text(p.author).font(.subheadline).foregroundStyle(.secondary) }
                            Text("\(p.episodes.count) épisodes").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .listRowBackground(Color.clear)
                }
                Section("Épisodes") {
                    if !p.loaded { HStack { Spacer(); ProgressView(); Spacer() } }
                    ForEach(p.episodes) { EpisodeRow(episode: $0) }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle(p.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button(role: .destructive) { confirmUnsubscribe = true } label: {
                            Label("Se désabonner", systemImage: "minus.circle")
                        }
                    } label: { Image(systemName: "ellipsis.circle") }
                }
            }
            .confirmationDialog("Se désabonner de \(p.title) ?", isPresented: $confirmUnsubscribe, titleVisibility: .visible) {
                Button("Se désabonner", role: .destructive) { podcasts.unsubscribe(p); dismiss() }
            }
        } else {
            ContentUnavailableView("Podcast introuvable", systemImage: "mic.slash")
        }
    }
}

/// Recherche dans l'annuaire d'Apple Podcasts.
struct PodcastSearch: View {
    @EnvironmentObject private var podcasts: PodcastStore
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var results: [PodcastResult] = []
    @State private var searching = false

    var body: some View {
        NavigationStack {
            List(results) { r in
                HStack(spacing: 12) {
                    CoverImage(url: r.artwork, size: 56, placeholder: "mic")
                    VStack(alignment: .leading, spacing: 2) {
                        Text(r.title).font(.subheadline.weight(.semibold)).lineLimit(2)
                        Text(r.author).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    let subscribed = podcasts.isSubscribed(r.feedURL)
                    Button {
                        if !subscribed { Task { await podcasts.subscribe(title: r.title, feedURL: r.feedURL, artwork: r.artwork) } }
                    } label: {
                        Text(subscribed ? "Abonné" : "S'abonner").font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.bordered)
                    .disabled(subscribed)
                }
            }
            .listStyle(.plain)
            .overlay {
                if searching { ProgressView() }
                else if results.isEmpty {
                    ContentUnavailableView("Chercher un podcast", systemImage: "magnifyingglass",
                                           description: Text("Nom du podcast, de l'émission ou de l'auteur."))
                }
            }
            .navigationTitle("Chercher un podcast")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Podcast, émission, auteur")
            .onSubmit(of: .search) {
                let q = query
                searching = true
                Task {
                    let found = await PodcastDirectory.search(q)
                    if q == query { results = found }
                    searching = false
                }
            }
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("OK") { dismiss() } } }
        }
    }
}

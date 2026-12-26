import SwiftUI
import UniformTypeIdentifiers

/// Remote image (album, podcast or episode cover), with a gradient while waiting.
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

/// Download button for offline listening.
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
        // Success tick when a download finishes while the button is on screen.
        .sensoryFeedback(.success, trigger: done) { old, new in !old && new }
        .accessibilityLabel(running ? "Annuler le téléchargement" : done ? "Supprimer de l'iPhone" : "Télécharger pour l'écoute hors ligne")
    }
}

// MARK: Podcasts

struct PodcastsView: View {
    @EnvironmentObject private var podcasts: PodcastStore
    @ObservedObject private var progress = ProgressSignal.shared
    @State private var searching = false
    @State private var opened: String?
    @State private var coverFor: Podcast?
    @State private var importing = false
    @State private var theme: String?
    @ObservedObject private var router = AppRouter.shared

    /// Podcasts of the chosen topic (or all of them).
    private var shown: [Podcast] {
        guard let theme else { return podcasts.podcasts }
        return podcasts.podcasts.filter { podcasts.theme(of: $0) == theme }
    }

    /// Started episodes, to resume.
    private var inProgress: [Episode] {
        shown.flatMap { $0.episodes.prefix(30) }
            .filter { EpisodeProgress.isInProgress($0.id) }
            .sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
    }

    /// New episodes not played yet.
    private var fresh: [Episode] {
        let latest = shown.flatMap { $0.episodes.prefix(5) }.sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
        return Array(latest.filter { !EpisodeProgress.isPlayed($0.id) && !EpisodeProgress.isInProgress($0.id) }.prefix(40))
    }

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
            .navigationDestination(for: String.self) { PodcastDetail(feedURL: $0) }
            .navigationDestination(item: $opened) { PodcastDetail(feedURL: $0) }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { SettingsButton() }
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
            .sheet(item: $coverFor) { PodcastCoverPicker(podcast: $0) }
            .fileImporter(isPresented: $importing, allowedContentTypes: opmlTypes, allowsMultipleSelection: true) { result in
                if case .success(let urls) = result { Task { await podcasts.importOPML(urls) } }
            }
            .onChange(of: router.pending, initial: true) { _, _ in
                if router.take(.searchPodcast) { searching = true }
                if router.take(.importOPML) { importing = true }
            }
        }
    }

    private var opmlTypes: [UTType] {
        ["opml"].compactMap { UTType(filenameExtension: $0) } + [.xml]
    }

    private var list: some View {
        List {
            if !inProgress.isEmpty {
                Section {
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(alignment: .top, spacing: 14) {
                            ForEach(inProgress) { ResumeCard(episode: $0) }
                        }
                        .padding(.horizontal, 16)
                    }
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 12, trailing: 0))
                    .listRowSeparator(.hidden)
                } header: { SectionTitle("Reprendre") }
            }
            Section {
                if podcasts.themes.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            GenreChip(title: "Tous", selected: theme == nil) { theme = nil }
                            ForEach(podcasts.themes, id: \.self) { t in
                                GenreChip(title: t, selected: theme == t) { theme = theme == t ? nil : t }
                            }
                        }
                    }
                    .listRowSeparator(.hidden)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 14, alignment: .top)], spacing: 14) {
                    ForEach(shown) { p in
                        // Gestures per thumbnail (rather than links or a context menu): in a list, the whole grid
                        // forms a single row. All the links opened, and the context menu lifted the entire grid.
                        // Tapping opens the podcast; a long press opens the cover choice directly.
                        ShowTile(podcast: p)
                            .contentShape(Rectangle())
                            .onTapGesture { opened = p.feedURL }
                            .onLongPressGesture(minimumDuration: 0.4) {
                                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                                coverFor = p
                            }
                            .accessibilityAddTraits(.isButton)
                            .accessibilityAction(named: "Changer la pochette") { coverFor = p }
                    }
                }
                .padding(.vertical, 4)
                .listRowSeparator(.hidden)
            } header: { SectionTitle("Mes podcasts") }
            Section {
                if podcasts.loading && fresh.isEmpty { HStack { Spacer(); ProgressView(); Spacer() } }
                if !podcasts.loading && fresh.isEmpty {
                    Text("Tu es à jour : aucun nouvel épisode à écouter.").font(.subheadline).foregroundStyle(.secondary)
                }
                ForEach(fresh) { EpisodeRow(episode: $0, showPodcast: true) }
            } header: { SectionTitle("Nouveaux épisodes") }
        }
        .listStyle(.plain)
        .refreshable { await podcasts.refresh() }
    }
}

struct SectionTitle: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text.loc).font(.title2.weight(.bold)).foregroundStyle(.primary).textCase(nil)
            .padding(.top, 6)
    }
}

/// Podcast cover, with the number of recent episodes not yet played.
struct ShowTile: View {
    let podcast: Podcast
    @ObservedObject private var progress = ProgressSignal.shared

    private var unplayed: Int {
        let limit = Date().addingTimeInterval(-30 * 86_400)
        return podcast.episodes.filter { ($0.date ?? .distantPast) > limit && !EpisodeProgress.isPlayed($0.id) }.count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            GeometryReader { geo in
                CoverImage(url: podcast.artwork, size: geo.size.width, corner: 10, placeholder: "mic")
            }
            .aspectRatio(1, contentMode: .fit)
            .overlay(alignment: .topTrailing) {
                if unplayed > 0 {
                    Text(unplayed > 99 ? "99+" : "\(unplayed)")
                        .font(.caption2.weight(.bold)).monospacedDigit()
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Color.accentColor, in: Capsule())
                        .foregroundStyle(.white)
                        .padding(6)
                }
            }
            Text(podcast.title).font(.caption.weight(.medium)).lineLimit(2)
        }
    }
}

/// "Resume" card: cover, title, remaining time.
struct ResumeCard: View {
    let episode: Episode
    @EnvironmentObject private var engine: AudioEngine

    var body: some View {
        Button { engine.play([episode.item]) } label: {
            VStack(alignment: .leading, spacing: 6) {
                CoverImage(url: episode.artwork, size: 150, corner: 12, placeholder: "mic")
                    .overlay(alignment: .bottom) {
                        ProgressView(value: EpisodeProgress.fraction(for: episode.id) ?? 0)
                            .tint(.white).padding(8)
                    }
                Text(episode.podcastTitle.uppercased()).font(.caption2.weight(.semibold)).foregroundStyle(.secondary).lineLimit(1)
                Text(episode.title).font(.subheadline.weight(.semibold)).lineLimit(2)
                if let r = EpisodeProgress.remaining(for: episode.id) {
                    Label("\(shortDuration(r)) restantes", systemImage: "play.fill")
                        .font(.caption.weight(.semibold)).foregroundStyle(.tint)
                }
            }
            .frame(width: 150, alignment: .leading)
        }
        .buttonStyle(.plain)
    }
}

/// An episode, presented as in the Podcasts app: date, title, summary,
/// and a button that says how much listening time is left.
struct EpisodeRow: View {
    let episode: Episode
    var showPodcast = false
    @EnvironmentObject private var engine: AudioEngine
    @ObservedObject private var progress = ProgressSignal.shared

    /// Bumped when the episode is marked played or unplayed by hand, for the haptic tick.
    @State private var marks = 0

    private var played: Bool { EpisodeProgress.isPlayed(episode.id) }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            // The cover, date, title and summary form one button that plays the episode,
            // so tapping anywhere on the text starts it (as the play pill below does).
            // The pill, download and menu stay separate buttons: in a list, each plain-styled
            // button keeps its own hit area instead of triggering the whole row.
            Button { playOrToggle(episode, engine: engine) } label: {
                HStack(alignment: .top, spacing: 12) {
                    if showPodcast { CoverImage(url: episode.artwork, size: 64, corner: 8, placeholder: "mic") }
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 6) {
                            if let d = episode.date { Text(episodeDate(d)) }
                            if showPodcast { Text("·"); Text(episode.podcastTitle.uppercased()).lineLimit(1) }
                        }
                        .font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                        Text(episode.title).font(.headline).lineLimit(3)
                            .foregroundStyle(played ? Color.secondary : Color.primary)
                        if !episode.summary.isEmpty {
                            Text(episode.summary).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(RowPressStyle())
            .accessibilityHint(Text("Lance la lecture de l'épisode"))
            HStack(spacing: 10) {
                PlayPill(episode: episode)
                Spacer(minLength: 0)
                DownloadButton(items: [episode.item])
                Menu {
                    if played {
                        Button { EpisodeProgress.markUnplayed(episode.id); marks += 1 } label: { Label("Marquer comme non écouté", systemImage: "circle") }
                    } else {
                        Button { EpisodeProgress.markPlayed(episode.id); marks += 1 } label: { Label("Marquer comme écouté", systemImage: "checkmark.circle") }
                    }
                    if let u = URL(string: episode.audioURL) {
                        ShareLink(item: u) { Label("Partager l'épisode", systemImage: "square.and.arrow.up") }
                    }
                } label: {
                    Image(systemName: "ellipsis").font(.body.weight(.semibold)).frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .foregroundStyle(.secondary)
            }
            // Line the controls up with the text when a cover sits on the left.
            .padding(.leading, showPodcast ? 76 : 0)
        }
        .padding(.vertical, 6)
        .sensoryFeedback(.success, trigger: marks)
        .swipeActions(edge: .leading) {
            if played {
                Button { EpisodeProgress.markUnplayed(episode.id); marks += 1 } label: { Label("Non écouté", systemImage: "circle") }.tint(.blue)
            } else {
                Button { EpisodeProgress.markPlayed(episode.id); marks += 1 } label: { Label("Écouté", systemImage: "checkmark.circle") }.tint(.green)
            }
        }
    }
}

/// Episode play button: "▶ 45 min", "◔ 12 min restantes", "✓ Écouté".
struct PlayPill: View {
    let episode: Episode
    @EnvironmentObject private var engine: AudioEngine
    @ObservedObject private var progress = ProgressSignal.shared

    var body: some View {
        let current = engine.current?.id == episode.id
        let playing = current && engine.isPlaying
        let played = EpisodeProgress.isPlayed(episode.id)
        let remaining = EpisodeProgress.remaining(for: episode.id)
        Button { playOrToggle(episode, engine: engine) } label: {
            HStack(spacing: 6) {
                if playing {
                    Image(systemName: "pause.fill")
                    Text("En cours")
                } else if let remaining, !played {
                    ProgressRing(fraction: EpisodeProgress.fraction(for: episode.id) ?? 0)
                    Text("\(shortDuration(remaining)) restantes")
                } else if played {
                    Image(systemName: "checkmark")
                    Text("Écouté")
                } else {
                    Image(systemName: "play.fill")
                    Text(episode.duration.map { shortDuration($0) } ?? "Écouter")
                }
            }
            .font(.caption.weight(.bold))
            .padding(.horizontal, 12).padding(.vertical, 7)
            .background(Color.accentColor.opacity(played && !playing ? 0.08 : 0.14), in: Capsule())
            .foregroundStyle(played && !playing ? Color.secondary : Color.accentColor)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(playing ? "Pause" : "Écouter \(episode.title)")
    }
}

/// Plays an episode, or pauses / resumes it when it is already the current one.
@MainActor
func playOrToggle(_ episode: Episode, engine: AudioEngine) {
    let current = engine.current?.id == episode.id
    if current && engine.isPlaying { engine.pause() }
    else if current { engine.togglePlay() }
    else { engine.play([episode.item]) }
}

/// Press feedback for a tappable list row: the content dims the moment the finger
/// lands, and comes back as soon as it lifts or slides away.
struct RowPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.55 : 1)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}

/// Small progress ring, as in Podcasts.
struct ProgressRing: View {
    let fraction: Double
    var body: some View {
        ZStack {
            Circle().stroke(Color.accentColor.opacity(0.25), lineWidth: 2.5)
            Circle().trim(from: 0, to: fraction).stroke(Color.accentColor, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: 12, height: 12)
    }
}

struct PodcastDetail: View {
    let feedURL: String
    @EnvironmentObject private var podcasts: PodcastStore
    @EnvironmentObject private var engine: AudioEngine
    @ObservedObject private var progress = ProgressSignal.shared
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var notifications = NotificationPermission.shared
    @State private var confirmUnsubscribe = false
    @State private var onlyUnplayed = false
    @State private var choosingTheme = false
    @State private var choosingCover = false

    var body: some View {
        if let p = podcasts.podcast(feedURL) {
            let episodes = onlyUnplayed ? p.episodes.filter { !EpisodeProgress.isPlayed($0.id) } : p.episodes
            let next = p.episodes.first { EpisodeProgress.isInProgress($0.id) } ?? p.episodes.first { !EpisodeProgress.isPlayed($0.id) }
            List {
                Section {
                    VStack(spacing: 12) {
                        Button { choosingCover = true } label: {
                            CoverImage(url: p.artwork, size: 200, corner: 14, placeholder: "mic")
                                .shadow(color: .black.opacity(0.2), radius: 16, y: 8)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Pochette. Changer")
                        Text(p.title).font(.title2.weight(.bold)).multilineTextAlignment(.center)
                        if !p.author.isEmpty { Text(p.author).font(.subheadline).foregroundStyle(.secondary) }
                        Button { choosingTheme = true } label: {
                            Label(podcasts.theme(of: p).loc, systemImage: "tag")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 10).padding(.vertical, 5)
                                .background(Color(.tertiarySystemFill), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Thématique : \(podcasts.theme(of: p).loc). Changer")
                        if let next {
                            Button { engine.play([next.item]) } label: {
                                // Explicit white: the icon otherwise took the accent color and vanished on the filled button.
                                Label(EpisodeProgress.isInProgress(next.id) ? "Reprendre" : "Écouter le dernier épisode", systemImage: "play.fill")
                                    .labelStyle(.titleAndIcon).foregroundStyle(.white)
                                    .font(.headline).frame(maxWidth: 280).padding(.vertical, 4)
                            }
                            .buttonStyle(.borderedProminent)
                            .buttonBorderShape(.capsule)
                        }
                        Picker("Épisodes", selection: $onlyUnplayed) {
                            Text("Tous").tag(false)
                            Text("Non écoutés").tag(true)
                        }
                        .pickerStyle(.segmented)
                        .padding(.top, 6)
                    }
                    .frame(maxWidth: .infinity)
                    .listRowSeparator(.hidden)
                }
                if !podcasts.muted.contains(p.feedURL), notifications.needsAsking || notifications.status == .denied {
                    Section {
                        NotificationHint(reason: "Pour t'avertir de chaque nouvel épisode, Player a besoin de ton accord pour afficher des notifications.",
                                         askTitle: "Autoriser les notifications") { podcasts.setAlerts(true, for: p) }
                            .font(.subheadline)
                    }
                }
                Section {
                    if !p.loaded { HStack { Spacer(); ProgressView(); Spacer() } }
                    if p.loaded && episodes.isEmpty {
                        Text("Tous les épisodes sont écoutés.").font(.subheadline).foregroundStyle(.secondary)
                    }
                    ForEach(episodes) { EpisodeRow(episode: $0) }
                }
            }
            .listStyle(.plain)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Toggle(isOn: Binding(get: { podcasts.autoDownload.contains(p.feedURL) },
                                             set: { podcasts.setAutoDownload($0, for: p) })) {
                            Label("Télécharger les nouveaux épisodes", systemImage: "arrow.down.circle")
                        }
                        Toggle(isOn: Binding(get: { !podcasts.muted.contains(p.feedURL) },
                                             set: { podcasts.setAlerts($0, for: p) })) {
                            Label("M'avertir des nouveaux épisodes", systemImage: "bell")
                        }
                        Divider()
                        Button { choosingTheme = true } label: { Label("Changer de thématique", systemImage: "tag") }
                        Button { choosingCover = true } label: { Label("Changer la pochette", systemImage: "photo") }
                        Button { EpisodeProgress.markPlayed(p.episodes.map(\.id)) } label: {
                            Label("Tout marquer comme écouté", systemImage: "checkmark.circle")
                        }
                        Button(role: .destructive) { confirmUnsubscribe = true } label: {
                            Label("Se désabonner", systemImage: "minus.circle")
                        }
                    } label: { Image(systemName: "ellipsis.circle") }
                }
            }
            .sheet(isPresented: $choosingTheme) { ThemePicker(podcast: p) }
            .sheet(isPresented: $choosingCover) { PodcastCoverPicker(podcast: p) }
            .confirmationDialog("Se désabonner de \(p.title) ?", isPresented: $confirmUnsubscribe, titleVisibility: .visible) {
                Button("Se désabonner", role: .destructive) { podcasts.unsubscribe(p); dismiss() }
            }
        } else {
            ContentUnavailableView("Podcast introuvable", systemImage: "mic.slash")
        }
    }
}

/// Search in the Apple Podcasts directory.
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


/// Choose a podcast's topic: an existing one, a suggested one, or a new one.
struct ThemePicker: View {
    let podcast: Podcast
    @EnvironmentObject private var podcasts: PodcastStore
    @Environment(\.dismiss) private var dismiss
    @State private var custom = ""

    private var choices: [String] {
        var list = podcasts.themes.filter { $0 != "Autres" }
        for t in PodcastStore.suggestedThemes where !list.contains(t) { list.append(t) }
        return list
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        TextField("Nouvelle thématique", text: $custom)
                            .submitLabel(.done)
                            .onSubmit(save)
                        Button("Ajouter", action: save).disabled(custom.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
                Section("Thématiques") {
                    ForEach(choices, id: \.self) { t in
                        Button {
                            podcasts.setTheme(t, for: podcast)
                            dismiss()
                        } label: {
                            HStack {
                                Text(t.loc).foregroundStyle(.primary)
                                Spacer()
                                if podcasts.theme(of: podcast) == t { Image(systemName: "checkmark").foregroundStyle(.tint) }
                            }
                        }
                    }
                }
                if podcasts.themeOverrides[podcast.feedURL] != nil {
                    Section {
                        Button("Revenir à la thématique du flux") {
                            podcasts.setTheme(nil, for: podcast)
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle("Thématique")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }

    private func save() {
        let t = custom.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return }
        podcasts.setTheme(t, for: podcast)
        dismiss()
    }
}

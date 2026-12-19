import AVFoundation
import AppKit
import SwiftUI

// "For you" section of Player for Mac: your listening, the log of songs heard on the radio,
// followed artists, recordings and the morning album.

private let violet = Color(red: 0.36, green: 0.16, blue: 0.85)
private let rose = Color(red: 0.93, green: 0.2, blue: 0.45)
private let orangeTone = Color(red: 1, green: 0.62, blue: 0.2)

private extension MediaKind {
    var label: String { (self == .radio ? "Radios" : self == .track ? "Albums" : "Podcasts").loc }
    var color: Color {
        switch self {
        case .radio: return Color(red: 1.0, green: 0.27, blue: 0.36)
        case .track: return Color(red: 0.55, green: 0.38, blue: 1.0)
        case .episode: return Color(red: 0.98, green: 0.62, blue: 0.18)
        }
    }
}

/// Subtle card background, in light and dark mode.
private struct CardBackground: ViewModifier {
    func body(content: Content) -> some View {
        content.background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

// MARK: Your listening

struct ListeningView: View {
    @ObservedObject private var stats = ListeningStats.shared
    @EnvironmentObject private var engine: AudioEngine
    @ViewState var period: ListeningStats.Period = .year

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                hero
                if let m = MorningSource.current(engine) { MorningCard(source: m) }
                HStack(spacing: 12) {
                    ForEach([MediaKind.radio, .track, .episode], id: \.self) { k in
                        VStack(alignment: .leading, spacing: 6) {
                            Circle().fill(k.color).frame(width: 10, height: 10)
                            Text(ListeningStats.hours(stats.total(period, kind: k))).font(.title2.weight(.bold)).monospacedDigit()
                            Text(k.label).foregroundStyle(.secondary)
                        }
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .modifier(CardBackground())
                    }
                }
                chart
                HStack(alignment: .top, spacing: 28) {
                    RankColumn(title: "Artistes", ranks: stats.topArtists(period), round: true)
                    RankColumn(title: "Albums", ranks: stats.top(.track, period), round: false)
                }
                HStack(alignment: .top, spacing: 28) {
                    RankColumn(title: "Radios", ranks: stats.top(.radio, period), round: false)
                    RankColumn(title: "Podcasts", ranks: stats.top(.episode, period), round: false)
                }
                Text("Ces chiffres restent sur ton Mac : Player ne les envoie nulle part.")
                    .font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity)
            }
            .padding(28)
            .frame(maxWidth: 980)
            .frame(maxWidth: .infinity)
        }
    }

    private var hero: some View {
        let total = stats.total(period)
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("TON ÉCOUTE").font(.system(size: 12, weight: .bold)).tracking(1.4).foregroundStyle(.white.opacity(0.75))
                Spacer()
                Picker("", selection: $period) {
                    ForEach(ListeningStats.Period.allCases) { Text($0.rawValue.loc).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden().frame(width: 280)
            }
            Text(total < 60 ? "À toi de jouer".loc : ListeningStats.hours(total))
                .font(.system(size: 54, weight: .heavy, design: .rounded))
            Text(total < 60 ? "Ton temps d'écoute s'affichera ici." : "d'écoute, sur \(stats.activeDays(period)) jours")
                .font(.headline).foregroundStyle(.white.opacity(0.85))
        }
        .foregroundStyle(.white)
        .padding(24)
        .background {
            ZStack {
                LinearGradient(colors: [violet, rose], startPoint: .topLeading, endPoint: .bottomTrailing)
                RadialGradient(colors: [orangeTone.opacity(0.7), .clear], center: .bottomTrailing, startRadius: 10, endRadius: 360)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .shadow(color: violet.opacity(0.3), radius: 18, y: 10)
    }

    /// Bars stacked by type of listening, drawn by hand.
    private var chart: some View {
        let buckets = Dictionary(grouping: stats.buckets(period), by: \.label)
        let labels = stats.buckets(period).map(\.label).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        let totals = labels.map { l in buckets[l]?.reduce(0) { $0 + $1.hours } ?? 0 }
        let maxH = max(totals.max() ?? 0, 0.01)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .bottom, spacing: 6) {
                ForEach(Array(labels.enumerated()), id: \.offset) { i, l in
                    VStack(spacing: 6) {
                        VStack(spacing: 0) {
                            Spacer(minLength: 0)
                            ForEach([MediaKind.episode, .track, .radio], id: \.self) { k in
                                let h = buckets[l]?.first { $0.kind == k }?.hours ?? 0
                                if h > 0 { Rectangle().fill(k.color).frame(height: CGFloat(h / maxH) * 160) }
                            }
                            if totals[i] == 0 { Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 2) }
                        }
                        .frame(height: 160)
                        .clipShape(RoundedRectangle(cornerRadius: 3))
                        Text(l).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            HStack(spacing: 14) {
                ForEach([MediaKind.radio, .track, .episode], id: \.self) { k in
                    Label { Text(k.label) } icon: { Circle().fill(k.color).frame(width: 8, height: 8) }.font(.caption)
                }
            }
        }
        .padding(18)
        .modifier(CardBackground())
    }
}

private struct RankColumn: View {
    let title: String
    let ranks: [ListeningStats.Rank]
    let round: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title.loc).font(.title2.weight(.bold))
            if ranks.isEmpty {
                Text("Rien pour l'instant").foregroundStyle(.secondary)
            }
            ForEach(Array(ranks.enumerated()), id: \.element.id) { i, r in
                HStack(spacing: 12) {
                    Text("\(i + 1)").font(.system(size: 22, weight: .heavy, design: .rounded))
                        .foregroundStyle(i == 0 ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.tertiary)).frame(width: 26)
                    if round {
                        ArtistCircle(name: r.name, size: 40)
                    } else {
                        RemoteArtwork(url: r.artwork, fallback: r.name).frame(width: 40, height: 40)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(r.name).fontWeight(.semibold).lineLimit(1)
                        if !r.detail.isEmpty { Text(r.detail).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                    }
                    Spacer()
                    Text(ListeningStats.hours(r.seconds)).foregroundStyle(.secondary).monospacedDigit()
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct ArtistCircle: View {
    let name: String
    var size: CGFloat = 40

    var body: some View {
        ZStack {
            Circle().fill(LinearGradient(colors: [Palette.tint(for: name), Palette.tint(for: name).opacity(0.55)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
            Text(name.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined().uppercased())
                .font(.system(size: size * 0.34, weight: .bold, design: .rounded)).foregroundStyle(.white)
        }
        .frame(width: size, height: size)
    }
}

// MARK: Song log and followed artists

struct JournalView: View {
    @ObservedObject private var history = History.shared
    @EnvironmentObject private var store: StationStore
    @EnvironmentObject private var engine: AudioEngine
    @ViewState var query = ""
    @ViewState var confirmClear = false

    private static let dayFormat: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale.app; f.setLocalizedDateFormatFromTemplate("EEEEdMMMM")
        return f
    }()

    private func title(_ d: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(d) { return "Aujourd'hui".loc }
        if cal.isDateInYesterday(d) { return "Hier".loc }
        return Self.dayFormat.string(from: d).capitalized(with: Locale.app)
    }

    var body: some View {
        let days = history.days(matching: query)
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                TextField("Artiste, titre ou radio", text: $query).textFieldStyle(.roundedBorder).frame(maxWidth: 320)
                Spacer()
                if !history.heard.isEmpty {
                    Button("Effacer le journal…") { confirmClear = true }
                }
            }
            .padding(.horizontal, 20).padding(.vertical, 12)
            if !history.followed.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 14) {
                        Label("Artistes suivis", systemImage: "bell.fill").font(.callout.weight(.semibold)).foregroundStyle(.orange)
                        ForEach(history.followed, id: \.self) { a in
                            HStack(spacing: 6) {
                                ArtistCircle(name: a, size: 24)
                                Text(a)
                                Button { history.toggleFollow(a) } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary) }
                                    .buttonStyle(.plain).help("Ne plus suivre")
                            }
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background(Color.primary.opacity(0.06), in: Capsule())
                        }
                    }
                    .padding(.horizontal, 20)
                }
                .padding(.bottom, 10)
            }
            Divider()
            if days.isEmpty {
                Notice(text: query.isEmpty
                       ? "Les morceaux qui passent sur tes radios s'inscrivent ici, avec l'heure et la station. Un clic droit pour les retrouver dans Spotify ou Apple Music, ou suivre l'artiste : Player te prévient quand il passe sur une de tes radios favorites de Radio France."
                       : "Aucun titre ne correspond.", symbol: "music.note.list")
                Spacer()
            } else {
                List {
                    ForEach(days) { d in
                        Section(title(d.day)) {
                            ForEach(d.tracks) { t in row(t) }
                        }
                    }
                }
                .scrollContentBackground(.hidden)
            }
        }
        .confirmationDialog("Effacer tout le journal ?", isPresented: $confirmClear) {
            Button("Effacer", role: .destructive) { history.clear() }
        }
    }

    private func row(_ t: HeardTrack) -> some View {
        HStack(spacing: 12) {
            RemoteArtwork(url: t.coverURL, fallback: t.artist).frame(width: 42, height: 42)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(t.title).fontWeight(.semibold).lineLimit(1)
                    if history.isFollowed(t.artist) { Image(systemName: "bell.fill").font(.caption2).foregroundStyle(.orange) }
                }
                Text(t.artist).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(t.date.formatted(date: .omitted, time: .shortened)).monospacedDigit().foregroundStyle(.secondary)
                Text(t.station).font(.caption).foregroundStyle(.tertiary)
            }
            if let u = t.info.spotifyURL {
                IconButton(symbol: "music.note", size: 12, help: "Ouvrir dans Spotify") { NSWorkspace.shared.open(u) }
            }
            if let u = t.info.appleMusicURL {
                IconButton(symbol: "music.note.list", size: 12, help: "Ouvrir dans Apple Music") { NSWorkspace.shared.open(u) }
            }
        }
        .padding(.vertical, 3)
        .contextMenu {
            Button(history.isFollowed(t.artist) ? "Ne plus suivre \(t.artist)" : "Suivre \(t.artist)") { history.toggleFollow(t.artist) }
            if let s = store.stations.first(where: { $0.url == t.stationURL }) {
                Button("Écouter \(t.station)") { engine.play(station: s) }
            }
            Button("Copier") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(String(localized: "« \(t.title) » de \(t.artist), entendu sur \(t.station)"), forType: .string)
            }
            Divider()
            Button("Retirer du journal", role: .destructive) { history.remove([t.id]) }
        }
    }
}

// MARK: Recordings

struct RecordingsView: View {
    @ObservedObject private var recorder = Recorder.shared
    @EnvironmentObject private var engine: AudioEngine
    @EnvironmentObject private var store: StationStore
    @ViewState var scheduling = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Enregistrées dans Musique › Player Enregistrements").foregroundStyle(.secondary)
                Spacer()
                Button { NSWorkspace.shared.open(Recorder.folder) } label: { Label("Ouvrir le dossier", systemImage: "folder") }
                Button { scheduling = true } label: { Label("Programmer…", systemImage: "calendar.badge.plus") }
                    .buttonStyle(.borderedProminent).tint(Theme.accent)
            }
            .padding(.horizontal, 20).padding(.vertical, 12)
            Divider()
            List {
                if let a = recorder.active {
                    Section("En cours") {
                        HStack(spacing: 12) {
                            Circle().fill(.red).frame(width: 10, height: 10)
                            Text(a.station.cleanTitle).fontWeight(.semibold)
                            Text(a.started, style: .timer).monospacedDigit().foregroundStyle(.secondary)
                            Text(ByteCountFormatter.string(fromByteCount: a.bytes, countStyle: .file)).foregroundStyle(.secondary)
                            Spacer()
                            Button("Arrêter") { recorder.stop() }.tint(.red)
                        }
                    }
                }
                if !recorder.scheduled.isEmpty {
                    Section("Programmés") {
                        ForEach(recorder.scheduled) { r in
                            HStack {
                                Image(systemName: "clock")
                                Text(r.station).fontWeight(.medium)
                                Text(r.start.formatted(.dateTime.weekday(.wide).day().month().hour().minute().locale(Locale.app)) + " · \(r.minutes) min")
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Button("Annuler") { recorder.unschedule(r) }
                            }
                        }
                    }
                }
                Section("Enregistrées") {
                    if recorder.recordings.isEmpty {
                        Text("Pendant l'écoute d'une radio, choisis « Enregistrer » dans le menu ••• du lecteur, ou programme une émission.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(recorder.recordings) { r in
                        HStack(spacing: 12) {
                            RemoteArtwork(url: r.image, fallback: r.station).frame(width: 40, height: 40)
                                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(r.title).fontWeight(.medium)
                                Text(formatTime(r.duration)).foregroundStyle(.secondary).monospacedDigit()
                            }
                            Spacer()
                            IconButton(symbol: "play.fill", size: 12, help: "Écouter") { engine.play([r.item]) }
                            IconButton(symbol: "magnifyingglass", size: 12, help: "Afficher dans le Finder") {
                                NSWorkspace.shared.activateFileViewerSelecting([r.url])
                            }
                            IconButton(symbol: "trash", size: 12, help: "Supprimer") { recorder.delete(r) }
                        }
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2) { engine.play([r.item]) }
                    }
                }
            }
            .scrollContentBackground(.hidden)
        }
        .sheet(isPresented: $scheduling) { ScheduleRecordingView(stations: store.stations, current: engine.station?.url) }
        .alert(recorder.message ?? "", isPresented: Binding(get: { recorder.message != nil }, set: { if !$0 { recorder.message = nil } })) {
            Button("OK", role: .cancel) {}
        }
    }
}

struct ScheduleRecordingView: View {
    let stations: [Station]
    let current: String?
    @Environment(\.dismiss) private var dismiss
    @ViewState var stationURL = ""
    @ViewState var date = Date().addingTimeInterval(3600)
    @ViewState var minutes = 60

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Programmer un enregistrement").font(.title2.weight(.bold))
            Form {
                Picker("Radio", selection: $stationURL) {
                    ForEach(stations) { s in Text(s.cleanTitle).tag(s.url) }
                }
                DatePicker("Début", selection: $date, in: Date()...)
                Picker("Durée", selection: $minutes) {
                    ForEach([15, 30, 45, 60, 90, 120, 180], id: \.self) { m in
                        Text(m < 60 ? "\(m) min" : m % 60 == 0 ? "\(m / 60) h" : "\(m / 60) h \(m % 60)").tag(m)
                    }
                }
            }
            Text("Laisse Player ouvert : une alerte te prévient à l'heure prévue.").font(.footnote).foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Annuler") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Programmer") {
                    if let s = stations.first(where: { $0.url == stationURL }) { Recorder.shared.schedule(s, at: date, minutes: minutes) }
                    dismiss()
                }
                .keyboardShortcut(.defaultAction).disabled(stationURL.isEmpty)
            }
        }
        .padding(24)
        .frame(width: 440)
        .onAppear { if stationURL.isEmpty { stationURL = current ?? stations.first?.url ?? "" } }
    }
}

// MARK: Morning album

struct MorningSource: Identifiable, Equatable {
    var artist: String
    var album: String?
    var song: String?
    var artwork: String?
    var id: String { artist + (album ?? song ?? "") }

    @MainActor static func current(_ engine: AudioEngine) -> MorningSource? {
        guard let c = engine.current else { return nil }
        if c.kind == .track {
            let parts = c.subtitle.components(separatedBy: " · ")
            guard parts.count > 1 else { return nil }
            return MorningSource(artist: parts[0], album: parts.dropFirst().joined(separator: " · "), song: nil, artwork: c.artworkURL)
        }
        if c.kind == .radio, let t = engine.track {
            return MorningSource(artist: t.artist, album: nil, song: t.title, artwork: t.coverURL)
        }
        return nil
    }
}

struct MorningCard: View {
    let source: MorningSource
    @EnvironmentObject private var ui: UIState

    var body: some View {
        Button { ui.sheet = .morning(source) } label: {
            HStack(spacing: 14) {
                RemoteArtwork(url: source.artwork, fallback: source.album ?? source.song ?? "").frame(width: 60, height: 60)
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Label("Album du matin", systemImage: "sun.horizon.fill").font(.caption.weight(.bold)).foregroundStyle(.orange)
                    Text(source.album ?? source.song ?? "").font(.headline).lineLimit(1)
                    Text("Prépare ton post Threads avec \(source.artist)").foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
            }
            .padding(14)
            .modifier(CardBackground())
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct MorningAlbumView: View {
    let source: MorningSource
    @Environment(\.dismiss) private var dismiss
    @AppStorage("morning-intro") private var intro = "Bonjour, bonjour les amis Threads ☀️"
    @ViewState var card: CoverCandidate? = nil
    @ViewState var year = ""
    @ViewState var appleURL: URL? = nil
    @ViewState var text = ""
    @ViewState var loading = true
    @ViewState var copied = false

    var body: some View {
        HStack(alignment: .top, spacing: 28) {
            poster.frame(width: 300)
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Album du matin").font(.title2.weight(.bold))
                    Spacer()
                    IconButton(symbol: "xmark", size: 12, help: "Fermer") { dismiss() }.keyboardShortcut(.cancelAction)
                }
                TextField("Ta formule du matin", text: $intro, onCommit: compose).textFieldStyle(.roundedBorder)
                if loading {
                    ProgressView("Recherche de l'album…").frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    TextEditor(text: $text).font(.body).frame(minHeight: 200)
                        .padding(6).background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
                    Text("\(text.count) / 500 caractères").font(.caption).foregroundStyle(text.count > 500 ? .red : .secondary)
                    HStack(spacing: 10) {
                        Button { publish() } label: { Label("Publier sur Threads", systemImage: "at").padding(.horizontal, 6) }
                            .buttonStyle(.borderedProminent).tint(Theme.accent).controlSize(.large)
                            .disabled(text.isEmpty || text.count > 500)
                        Button { copyText() } label: { Label(copied ? "Copié" : "Copier le texte", systemImage: "doc.on.doc") }.controlSize(.large)
                        Button { copyImage() } label: { Label("Copier l'affiche", systemImage: "photo") }.controlSize(.large)
                    }
                    Text("« Publier » ouvre Threads avec le texte prêt. Colle ensuite l'affiche dans ton post si tu veux l'image.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
        .padding(26)
        .frame(width: 820, height: 500)
        .task { await load() }
    }

    private var poster: some View {
        MorningPoster(title: card?.title ?? source.album ?? source.song ?? "", artist: card?.artist ?? source.artist,
                      year: year, artwork: card?.image ?? source.artwork)
            .shadow(color: .black.opacity(0.35), radius: 20, y: 12)
    }

    private func load() async {
        let byAlbum = source.album?.isEmpty == false
        let found = byAlbum ? await CoverCascade.apple(source.artist, NameCleaner.album(source.album ?? ""))
            : await CoverCascade.apple(source.artist, source.song ?? "")
        card = found.first { History.normalize($0.artist).contains(History.normalize(source.artist)) } ?? found.first
        year = card?.year ?? ""
        compose()
        loading = false
    }

    private func compose() {
        let title = card?.title ?? source.album ?? source.song ?? ""
        let who = card?.artist ?? source.artist
        var lines = [intro, ""]
        lines.append(String(localized: "L'album de ce matin : « \(title) » de \(who)") + (year.isEmpty ? "" : " (\(year))") + ".")
        lines.append("")
        if let u = Links.spotify("\(who) \(title)") { lines.append("🎧 Spotify : \(u.absoluteString)") }
        if let u = Links.appleMusic("\(who) \(title)") { lines.append("🍎 Apple Music : \(u.absoluteString)") }
        text = lines.joined(separator: "\n")
    }

    private func publish() {
        var c = URLComponents(string: "https://www.threads.net/intent/post")!
        c.queryItems = [URLQueryItem(name: "text", value: text)]
        if let u = c.url { NSWorkspace.shared.open(u) }
    }

    private func copyText() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        copied = true
    }

    @MainActor private func copyImage() {
        Task {
            let src = card?.image ?? source.artwork
            let img: NSImage? = src == nil ? nil : await Artwork.shared.remote(src!)
            let r = ImageRenderer(content: MorningPoster(title: card?.title ?? source.album ?? source.song ?? "", artist: card?.artist ?? source.artist,
                                                         year: year, artwork: nil, image: img).frame(width: 540))
            r.scale = 2
            if let ns = r.nsImage {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.writeObjects([ns])
            }
        }
    }
}

/// The poster: cover, "Morning album" label, title, artist and today's date.
struct MorningPoster: View {
    let title: String
    let artist: String
    let year: String
    let artwork: String?
    var image: NSImage? = nil

    private var today: String {
        let f = DateFormatter(); f.locale = Locale.app; f.setLocalizedDateFormatFromTemplate("EEEEdMMMM")
        return f.string(from: Date()).capitalized(with: Locale.app)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Group {
                if let image { Image(nsImage: image).resizable().scaledToFill() }
                else { RemoteArtwork(url: artwork, fallback: title) }
            }
            .aspectRatio(1, contentMode: .fit)
            .clipped()
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: "sun.horizon.fill")
                    Text("ALBUM DU MATIN")
                    Spacer()
                    Text(today)
                }
                .font(.system(size: 10, weight: .semibold)).tracking(1.1).foregroundStyle(.white.opacity(0.7))
                Text(title).font(.system(size: 22, weight: .heavy, design: .serif)).lineLimit(2).minimumScaleFactor(0.7)
                Text([artist, year].filter { !$0.isEmpty }.joined(separator: " · ")).font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.white.opacity(0.8)).lineLimit(1)
            }
            .foregroundStyle(.white)
            .padding(16)
        }
        .background(Color(white: 0.08))
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

// MARK: Player buttons: speed and effects, and ••• menu

/// Playback speed, shortened silences, voice boost and chapters (episodes).
struct PodcastControls: View {
    @EnvironmentObject private var engine: AudioEngine
    var size: CGFloat = 13

    var body: some View {
        if engine.current?.kind == .episode {
            Menu {
                Section("Vitesse") {
                    ForEach([0.75, 1, 1.25, 1.5, 1.75, 2] as [Float], id: \.self) { r in
                        Button { engine.setRate(r) } label: {
                            if r == engine.rate { Label(Self.speed(r), systemImage: "checkmark") } else { Text(Self.speed(r)) }
                        }
                    }
                }
                Section(engine.silenceSaved >= 60 ? "\(ListeningStats.hours(engine.silenceSaved)) gagnées sur les silences" : "Effets") {
                    Toggle("Raccourcir les silences", isOn: Binding(get: { engine.skipSilence }, set: { engine.setSkipSilence($0) }))
                    Toggle("Voix renforcée", isOn: Binding(get: { engine.voiceBoost }, set: { engine.setVoiceBoost($0) }))
                }
                if !engine.chapters.isEmpty {
                    Section("Chapitres") {
                        ForEach(Array(engine.chapters.enumerated()), id: \.element.id) { i, c in
                            Button("\(formatTime(c.start))  \(c.title.isEmpty ? String(localized: "Chapitre \(i + 1)") : c.title)") { engine.seek(to: c.start) }
                        }
                    }
                }
            } label: {
                Text(Self.speed(engine.rate)).font(.system(size: size, weight: .bold, design: .rounded))
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .overlay(Capsule().strokeBorder(Color.secondary.opacity(0.6)))
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .help("Vitesse, effets et chapitres")
        }
    }

    static func speed(_ r: Float) -> String {
        let f = NumberFormatter(); f.locale = Locale.app; f.maximumFractionDigits = 2
        return (f.string(from: NSNumber(value: r)) ?? "1") + "×"
    }
}

/// Title of the current chapter, below the episode title.
struct ChapterLabel: View {
    @EnvironmentObject private var engine: AudioEngine
    @ObservedObject var clock: PlaybackClock

    var body: some View {
        if let c = Chapters.current(in: engine.chapters, at: clock.position), !c.title.isEmpty {
            Label(c.title, systemImage: "list.bullet.rectangle.portrait")
                .font(.caption.weight(.semibold)).foregroundStyle(.secondary).lineLimit(1)
        }
    }
}

/// ••• menu: morning album, follow the artist, record.
struct MoreActionsMenu: View {
    @EnvironmentObject private var engine: AudioEngine
    @EnvironmentObject private var ui: UIState
    #if !APP_STORE
    @ObservedObject private var recorder = Recorder.shared
    #endif
    @ObservedObject private var history = History.shared
    var size: CGFloat = 13

    #if APP_STORE
    private var recording: Bool { false }
    /// Without recording, the menu can have nothing to offer: it is then disabled rather than empty.
    private var empty: Bool { MorningSource.current(engine) == nil && !(engine.track != nil && engine.isLive) }
    private var help: LocalizedStringKey { "Album du matin, suivre l'artiste" }
    #else
    private var recording: Bool { recorder.isRecording }
    private var empty: Bool { false }
    private var help: LocalizedStringKey { "Album du matin, suivre l'artiste, enregistrer" }
    #endif

    var body: some View {
        Menu {
            if let m = MorningSource.current(engine) {
                Button { ui.sheet = .morning(m) } label: { Label("Album du matin…", systemImage: "sun.horizon") }
            }
            if let t = engine.track, engine.isLive {
                Button { history.toggleFollow(t.artist) } label: {
                    Label(history.isFollowed(t.artist) ? "Ne plus suivre \(t.artist)" : "Suivre \(t.artist)",
                          systemImage: history.isFollowed(t.artist) ? "bell.slash" : "bell")
                }
            }
            // Radio recording is not part of App Store builds (guideline 5.2.3), as on iOS.
            #if !APP_STORE
            if let s = engine.station {
                if recorder.isRecording(s) {
                    Button { recorder.stop() } label: { Label("Arrêter l'enregistrement", systemImage: "stop.circle") }
                } else if !recorder.isRecording {
                    Menu("Enregistrer") {
                        Button("Jusqu'à ce que je l'arrête") { Task { await recorder.start(s) } }
                        ForEach([30, 60, 120], id: \.self) { m in
                            Button(m < 60 ? "\(m) minutes" : "\(m / 60) heure\(m > 60 ? "s" : "")") { Task { await recorder.start(s, minutes: m) } }
                        }
                    }
                }
            }
            #endif
        } label: {
            Image(systemName: recording ? "record.circle" : "ellipsis.circle")
                .font(.system(size: size + 2))
                .foregroundStyle(recording ? AnyShapeStyle(Color.red) : AnyShapeStyle(.secondary))
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .help(help)
        .disabled(engine.current == nil || empty)
    }
}

// MARK: Credits and information about an album

struct AlbumExtrasView: View {
    let title: String
    let artist: String
    let items: [MediaItem]
    @ObservedObject private var facts = AlbumFactsStore.shared
    @ObservedObject private var inspector = TrackInspector.shared
    @ObservedObject private var stats = ListeningStats.shared

    private var known: [TrackTech] { items.compactMap { inspector.info[$0.id] } }

    var body: some View {
        let f = facts.facts[AlbumFactsStore.key(artist, title)]
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 8) {
                    if let q = mainFormat {
                        Label((q.isHiRes ? "Hi‑Res sans perte · ".loc : q.isLossless ? "Sans perte · ".loc : "") + q.quality,
                              systemImage: q.isLossless ? "waveform.badge.checkmark" : "waveform")
                            .chip(tint: q.isLossless ? Theme.accent : .secondary)
                    }
                    let listened = stats.listened(album: title, artist: artist)
                    if listened >= 60 { Label(String(localized: "Écouté \(ListeningStats.hours(listened))"), systemImage: "headphones").chip(tint: .secondary) }
                    if let d = f?.releaseText { Label("Sorti le \(d)", systemImage: "calendar").chip(tint: .secondary) }
                    if let l = f?.label { Label(l, systemImage: "building.columns").chip(tint: .secondary) }
                }
                if let f {
                    if f.credits.isEmpty {
                        Text(f.musicBrainzID == nil
                             ? "Album introuvable dans MusicBrainz. Vérifie le nom de l'album et de l'artiste."
                             : "Pas encore de crédits détaillés pour cet album dans MusicBrainz. La base est collaborative : tu peux les y ajouter.")
                            .foregroundStyle(.secondary)
                    } else {
                        let groups = Dictionary(grouping: f.credits, by: \.group).sorted { $0.value[0].groupOrder < $1.value[0].groupOrder }
                        ForEach(groups, id: \.key) { entry in
                            VStack(alignment: .leading, spacing: 10) {
                                Text(entry.key.loc.uppercased()).font(.caption.weight(.bold)).tracking(0.8).foregroundStyle(.secondary)
                                LazyVGrid(columns: [GridItem(.adaptive(minimum: 240), alignment: .topLeading)], alignment: .leading, spacing: 12) {
                                    ForEach(entry.value) { c in
                                        HStack(spacing: 10) {
                                            ArtistCircle(name: c.name, size: 32)
                                            VStack(alignment: .leading, spacing: 1) {
                                                Text(c.name).fontWeight(.semibold).lineLimit(1)
                                                Text([c.role.prefix(1).uppercased() + c.role.dropFirst(), c.tracksText].compactMap { $0 }.joined(separator: " · "))
                                                    .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                    if let id = f.musicBrainzID, let u = URL(string: "https://musicbrainz.org/release/\(id)") {
                        Link("Voir sur MusicBrainz", destination: u).font(.callout)
                    }
                } else {
                    HStack(spacing: 10) { ProgressView().controlSize(.small); Text("Recherche de la date de sortie et des crédits…").foregroundStyle(.secondary) }
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onAppear {
            facts.load(artist: artist, title: title)
            inspector.inspect(items)
        }
    }

    private var mainFormat: TrackTech? {
        let groups = Dictionary(grouping: known.filter { !$0.codec.isEmpty }, by: \.quality)
        return groups.max { $0.value.count < $1.value.count }?.value.first
    }
}

private extension View {
    func chip(tint: Color) -> some View {
        self.font(.caption.weight(.medium)).foregroundStyle(tint)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(tint.opacity(0.12), in: Capsule())
    }
}

// MARK: Information in the full player: year, stream quality, credits

/// Below the full player's title: year and label of the album, quality and codec, "Credits" button.
struct NowInfoRow: View {
    @EnvironmentObject private var engine: AudioEngine
    @ObservedObject private var facts = AlbumFactsStore.shared
    @ObservedObject private var inspector = TrackInspector.shared
    @ViewState var stream: TrackTech? = nil
    @ViewState var showCredits = false

    /// Artist and album of the current track ("Artist · Album").
    private var album: (artist: String, title: String)? {
        guard let c = engine.current, c.kind == .track else { return nil }
        let parts = c.subtitle.components(separatedBy: " · ")
        return parts.count > 1 ? (parts[0], parts.dropFirst().joined(separator: " · ")) : nil
    }

    private var quality: TrackTech? {
        if let c = engine.current, c.kind == .track, let t = inspector.info[c.id], !t.codec.isEmpty { return t }
        return stream
    }

    var body: some View {
        HStack(spacing: 8) {
            if let a = album, let f = facts.facts[AlbumFactsStore.key(a.artist, a.title)] {
                if let y = f.year { InfoPill(icon: "calendar", text: y) }
            }
            if let q = quality, !q.codec.isEmpty {
                InfoPill(icon: q.isLossless ? "waveform.badge.checkmark" : "waveform",
                         text: (q.isHiRes ? "Hi‑Res · " : q.isLossless ? "Sans perte · ".loc : "") + q.quality,
                         tint: q.isLossless ? Theme.accent : nil)
            }
            if let a = album {
                Button { showCredits = true } label: { InfoPill(icon: "person.2", text: "Crédits", tint: .white) }
                    .buttonStyle(.plain)
                    .help("Date de sortie, label et crédits de l'album")
                    .popover(isPresented: $showCredits, arrowEdge: .bottom) {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(a.title).font(.headline).padding([.top, .horizontal], 20)
                            Text(a.artist).foregroundStyle(.secondary).padding(.horizontal, 20)
                            AlbumExtrasView(title: a.title, artist: a.artist,
                                            items: engine.queue.filter { $0.subtitle == engine.current?.subtitle })
                        }
                        .frame(width: 560, height: 520)
                    }
            }
        }
        .lineLimit(1)
        .task(id: engine.current?.id) { await refresh() }
    }

    /// Reads the format of the current stream (radio, episode); for a track, its file.
    private func refresh() async {
        stream = nil
        guard let c = engine.current else { return }
        if c.kind == .track {
            inspector.inspect([c])
            if let a = album { facts.load(artist: a.artist, title: a.title) }
            return
        }
        // The stream takes a few seconds to deliver its format and bitrate.
        for _ in 0..<6 {
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard engine.current?.id == c.id, let item = engine.player.currentItem,
                  let t = TrackTech.stream(of: item) else { continue }
            stream = t
            if t.bitrate > 0 { return }
        }
    }
}

struct InfoPill: View {
    let icon: String
    let text: String
    var tint: Color? = nil

    var body: some View {
        Label(text.loc, systemImage: icon)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(tint.map { AnyShapeStyle($0) } ?? AnyShapeStyle(.secondary))
            .padding(.horizontal, 9).padding(.vertical, 4)
            .background((tint ?? .white).opacity(0.12), in: Capsule())
    }
}

extension TrackTech {
    /// Format and bitrate of a stream being played (radio, episode). The stream takes a few seconds to deliver them.
    @MainActor static func stream(of item: AVPlayerItem) -> TrackTech? {
        var t = TrackTech(duration: 0, codec: "", sampleRate: 0, bits: 0, bitrate: 0)
        if let f = item.tracks.compactMap({ $0.assetTrack }).first.flatMap({ track -> CMFormatDescription? in
            (track.formatDescriptions as? [CMFormatDescription])?.first
        }) {
            switch CMFormatDescriptionGetMediaSubType(f) {
            case kAudioFormatMPEGLayer3: t.codec = "MP3"
            case kAudioFormatMPEG4AAC: t.codec = "AAC"
            case kAudioFormatMPEG4AAC_HE, kAudioFormatMPEG4AAC_HE_V2: t.codec = "HE‑AAC"
            case kAudioFormatFLAC: t.codec = "FLAC"
            case kAudioFormatOpus: t.codec = "Opus"
            case kAudioFormatAppleLossless: t.codec = "ALAC"
            default: break
            }
            if let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(f)?.pointee { t.sampleRate = asbd.mSampleRate }
        }
        if let e = item.accessLog()?.events.last {
            let b = e.indicatedBitrate > 0 ? e.indicatedBitrate : e.observedBitrate
            if b > 0, b < 2_000_000 { t.bitrate = b }
        }
        if t.bitrate == 0, let r = item.tracks.compactMap({ $0.assetTrack }).first?.estimatedDataRate, r > 0 { t.bitrate = Double(r) }
        guard !t.codec.isEmpty || t.bitrate > 0 else { return nil }
        if t.codec.isEmpty { t.codec = "Flux".loc }
        return t
    }
}

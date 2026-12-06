import Charts
import SwiftUI

/// Onglet « Pour toi » : ton année en musique, l'album du matin, le journal des titres
/// entendus à la radio et les artistes que tu suis.
struct ForYouView: View {
    @EnvironmentObject private var engine: AudioEngine
    @ObservedObject private var history = History.shared
    @ObservedObject private var stats = ListeningStats.shared
    @State private var showSettings = false
    @State private var morning: MorningSource?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    NavigationLink { StatsView() } label: { YearCard() }
                        .buttonStyle(.plain)

                    if let source = MorningSource.current(engine) {
                        MorningCard(source: source) { morning = source }
                    }

                    heardSection
                    followedSection
                    recordingsLink
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 8)
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
            }
            .navigationTitle("Pour toi")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showSettings = true } label: { Image(systemName: "gearshape") }
                        .accessibilityLabel("Réglages")
                }
            }
            .sheet(isPresented: $showSettings) { SettingsView() }
            .sheet(item: $morning) { s in MorningAlbumView(artist: s.artist, album: s.album, song: s.song) }
        }
    }

    // MARK: Entendu à la radio

    private var heardSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                SectionTitle("Entendu à la radio")
                Spacer()
                if !history.heard.isEmpty {
                    NavigationLink("Tout voir") { JournalView() }.font(.body.weight(.medium))
                }
            }
            if history.heard.isEmpty {
                EmptyCard(icon: "music.note.list",
                          text: "Les morceaux qui passent sur tes radios s'inscrivent ici, avec l'heure et la station. Un geste suffit pour les retrouver dans Spotify ou Apple Music.")
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(history.heard.prefix(6).enumerated()), id: \.element.id) { i, t in
                        HeardRow(track: t)
                            .padding(.vertical, 8)
                        if i < min(6, history.heard.count) - 1 { Divider().padding(.leading, 64) }
                    }
                }
            }
        }
    }

    // MARK: Enregistrements

    @ObservedObject private var recorder = Recorder.shared

    private var recordingsLink: some View {
        NavigationLink { RecordingsView() } label: {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.red.gradient)
                    Image(systemName: recorder.isRecording ? "record.circle.fill" : "record.circle").font(.title2).foregroundStyle(.white)
                        .symbolEffect(.pulse, isActive: recorder.isRecording)
                }
                .frame(width: 52, height: 52)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Enregistrements").font(.headline)
                    Text(recorder.isRecording ? "Enregistrement en cours" :
                         recorder.recordings.isEmpty ? "Enregistre ou programme une émission" :
                         "\(recorder.recordings.count) émission\(recorder.recordings.count > 1 ? "s" : "")")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .padding(14)
            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: Artistes suivis

    private var followedSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                SectionTitle("Artistes suivis")
                Spacer()
                if !history.followed.isEmpty {
                    NavigationLink("Gérer") { FollowedView() }.font(.body.weight(.medium))
                }
            }
            if history.followed.isEmpty {
                EmptyCard(icon: "bell.badge",
                          text: "Touche longuement un titre du journal puis « Suivre l'artiste » : Player te prévient quand il passe sur une de tes radios favorites de Radio France (FIP, Inter, Mouv'…), tant que l'app est ouverte ou joue.")
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 14) {
                        ForEach(history.followed, id: \.self) { a in ArtistBubble(name: a) }
                    }
                }
                .scrollClipDisabled()
            }
        }
    }
}

// MARK: Cartes

/// La carte d'ouverture : heures d'écoute de l'année et un petit graphique par mois.
struct YearCard: View {
    @ObservedObject private var stats = ListeningStats.shared
    private var year: String { String(Calendar.current.component(.year, from: Date())) }

    var body: some View {
        let total = stats.total(.year)
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("TON ANNÉE \(year)").font(.system(size: 12, weight: .bold)).tracking(1.4).foregroundStyle(.white.opacity(0.75))
                Spacer()
                Image(systemName: "chevron.right").font(.footnote.weight(.bold)).foregroundStyle(.white.opacity(0.6))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(total < 60 ? "À toi de jouer".loc : ListeningStats.hours(total))
                    .font(.system(size: 44, weight: .heavy, design: .rounded))
                    .contentTransition(.numericText())
                Text(total < 60 ? "Ton temps d'écoute s'affichera ici." : "d'écoute, sur \(stats.activeDays(.year)) jours")
                    .font(.subheadline.weight(.medium)).foregroundStyle(.white.opacity(0.8))
            }
            if total >= 60 {
                Chart(stats.buckets(.year)) { b in
                    BarMark(x: .value("Mois", b.label), y: .value("Heures", b.hours), width: .ratio(0.55))
                        .foregroundStyle(.white.opacity(0.85))
                        .cornerRadius(2)
                }
                .chartXAxis(.hidden).chartYAxis(.hidden)
                .frame(height: 54)
                HStack(spacing: 8) {
                    ForEach([MediaKind.radio, .track, .episode], id: \.self) { k in
                        let s = stats.total(.year, kind: k)
                        if s >= 60 {
                            Text("\(k.statsLabel) \(ListeningStats.hours(s))")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 10).padding(.vertical, 5)
                                .background(.white.opacity(0.18), in: Capsule())
                        }
                    }
                }
            }
        }
        .foregroundStyle(.white)
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            ZStack {
                LinearGradient(colors: [Color(red: 0.36, green: 0.16, blue: 0.85), Color(red: 0.93, green: 0.2, blue: 0.45)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                RadialGradient(colors: [Color(red: 1, green: 0.62, blue: 0.2).opacity(0.7), .clear],
                               center: .bottomTrailing, startRadius: 10, endRadius: 260)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .shadow(color: Color(red: 0.6, green: 0.2, blue: 0.7).opacity(0.3), radius: 18, y: 10)
    }
}

/// D'où vient l'album du matin : l'album en cours, ou l'album du titre qui passe à la radio.
struct MorningSource: Identifiable {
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
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                CoverImage(url: source.artwork, size: 64, corner: 10)
                VStack(alignment: .leading, spacing: 3) {
                    Label("Album du matin", systemImage: "sun.horizon.fill")
                        .font(.caption.weight(.bold)).foregroundStyle(.orange)
                    Text(source.album ?? source.song ?? "").font(.headline).lineLimit(1)
                    Text("Prépare ton post Threads avec \(source.artist)").font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .padding(14)
            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

struct EmptyCard: View {
    let icon: String
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon).font(.title2).foregroundStyle(.tint).frame(width: 32)
            Text(text.loc).font(.subheadline).foregroundStyle(.secondary)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

struct ArtistBubble: View {
    let name: String
    private var initials: String {
        name.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined().uppercased()
    }

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                Circle().fill(LinearGradient(colors: [StationLogo.tint(for: name), StationLogo.tint(for: name).opacity(0.55)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing))
                Text(initials).font(.system(size: 24, weight: .bold, design: .rounded)).foregroundStyle(.white)
            }
            .frame(width: 76, height: 76)
            Text(name).font(.caption.weight(.medium)).lineLimit(1).frame(width: 84)
        }
    }
}

// MARK: Journal

/// Une ligne du journal : pochette, titre, artiste, station et heure.
struct HeardRow: View {
    let track: HeardTrack
    @Environment(\.openURL) private var openURL
    @ObservedObject private var history = History.shared

    private var time: String { track.date.formatted(date: .omitted, time: .shortened) }

    var body: some View {
        HStack(spacing: 14) {
            CoverImage(url: track.coverURL, size: 50, corner: 8)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(track.title).font(.body.weight(.medium)).lineLimit(1)
                    if history.isFollowed(track.artist) {
                        Image(systemName: "bell.fill").font(.caption2).foregroundStyle(.orange)
                    }
                }
                Text(track.artist).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text(time).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                Text(track.station).font(.caption2).foregroundStyle(.tertiary).lineLimit(1)
            }
            .frame(maxWidth: 90, alignment: .trailing)
        }
        .contentShape(Rectangle())
        .contextMenu { HeardMenu(track: track) } preview: {
            VStack(alignment: .leading, spacing: 10) {
                CoverImage(url: track.coverURL, size: 260, corner: 14)
                Text(track.title).font(.headline)
                Text("\(track.artist) · \(track.station), \(time)").font(.subheadline).foregroundStyle(.secondary)
            }
            .padding(16)
            .frame(width: 292)
        }
    }
}

struct HeardMenu: View {
    let track: HeardTrack
    @Environment(\.openURL) private var openURL
    @ObservedObject private var history = History.shared

    var body: some View {
        if let u = track.info.spotifyURL { Button { openURL(u) } label: { Label("Ouvrir dans Spotify", systemImage: "music.note") } }
        if let u = track.info.appleMusicURL { Button { openURL(u) } label: { Label("Ouvrir dans Apple Music", systemImage: "music.note.list") } }
        Button { history.toggleFollow(track.artist) } label: {
            history.isFollowed(track.artist)
                ? Label("Ne plus suivre \(track.artist)", systemImage: "bell.slash")
                : Label("Suivre \(track.artist)", systemImage: "bell")
        }
        if let s = StationStore.shared.stations.first(where: { $0.url == track.stationURL }) {
            Button { AudioEngine.shared.play(s) } label: { Label("Écouter \(track.station)", systemImage: "dot.radiowaves.left.and.right") }
        }
        ShareLink(item: String(localized: "« \(track.title) » de \(track.artist), entendu sur \(track.station) avec Player")) {
            Label("Partager", systemImage: "square.and.arrow.up")
        }
        Button(role: .destructive) { history.remove([track.id]) } label: { Label("Retirer du journal", systemImage: "trash") }
    }
}

struct JournalView: View {
    @ObservedObject private var history = History.shared
    @Environment(\.openURL) private var openURL
    @State private var query = ""
    @State private var confirmClear = false

    private static let dayFormat: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale.app; f.setLocalizedDateFormatFromTemplate("EEEEdMMMM")
        return f
    }()

    private func title(_ day: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(day) { return "Aujourd'hui".loc }
        if cal.isDateInYesterday(day) { return "Hier".loc }
        return Self.dayFormat.string(from: day).capitalized(with: Locale.app)
    }

    var body: some View {
        let days = history.days(matching: query)
        List {
            ForEach(days) { d in
                Section {
                    ForEach(d.tracks) { t in
                        HeardRow(track: t)
                            .swipeActions(edge: .leading) {
                                if let u = t.info.spotifyURL {
                                    Button { openURL(u) } label: { Label("Spotify", systemImage: "music.note") }
                                        .tint(Color(red: 0.11, green: 0.73, blue: 0.33))
                                }
                                if let u = t.info.appleMusicURL {
                                    Button { openURL(u) } label: { Label("Apple Music", systemImage: "music.note.list") }
                                        .tint(Color(red: 0.98, green: 0.24, blue: 0.35))
                                }
                            }
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) { history.remove([t.id]) } label: { Label("Retirer", systemImage: "trash") }
                                Button { history.toggleFollow(t.artist) } label: {
                                    Label(history.isFollowed(t.artist) ? "Ne plus suivre" : "Suivre", systemImage: history.isFollowed(t.artist) ? "bell.slash" : "bell")
                                }
                                .tint(.orange)
                            }
                    }
                } header: {
                    Text(title(d.day)).font(.headline).foregroundStyle(.primary).textCase(nil)
                }
            }
        }
        .listStyle(.plain)
        .navigationTitle("Journal")
        .searchable(text: $query, prompt: "Artiste, titre ou radio")
        .overlay {
            if days.isEmpty {
                if query.isEmpty {
                    ContentUnavailableView("Journal vide", systemImage: "music.note.list",
                                           description: Text("Écoute une radio : ses morceaux s'inscriront ici."))
                } else {
                    ContentUnavailableView.search(text: query)
                }
            }
        }
        .toolbar {
            if !history.heard.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button(role: .destructive) { confirmClear = true } label: { Label("Effacer le journal", systemImage: "trash") }
                    } label: { Image(systemName: "ellipsis.circle") }
                }
            }
        }
        .confirmationDialog("Effacer tout le journal ?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Effacer", role: .destructive) { history.clear() }
        }
    }
}

struct FollowedView: View {
    @ObservedObject private var history = History.shared

    var body: some View {
        List {
            Section {
                ForEach(history.followed, id: \.self) { a in
                    HStack(spacing: 14) {
                        ArtistBubble(name: a).scaleEffect(0.55).frame(width: 44, height: 44)
                        Text(a)
                        Spacer()
                        let count = history.heard.filter { History.normalize($0.artist).contains(History.normalize(a)) }.count
                        if count > 0 {
                            Text("\(count) passage\(count > 1 ? "s" : "")").font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                }
                .onDelete { history.unfollow(at: $0) }
            } footer: {
                Text("Player surveille tes radios favorites de Radio France toutes les 90 secondes, tant qu'il est ouvert ou qu'il joue en arrière‑plan. Pour les autres radios, l'artiste est repéré quand tu les écoutes.")
            }
        }
        .navigationTitle("Artistes suivis")
        .toolbar { EditButton() }
    }
}

// MARK: Ton année en musique

struct StatsView: View {
    @ObservedObject private var stats = ListeningStats.shared
    @State private var period: ListeningStats.Period = .year
    @State private var shareImage: Image?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                Picker("Période", selection: $period) {
                    ForEach(ListeningStats.Period.allCases) { Text($0.rawValue.loc).tag($0) }
                }
                .pickerStyle(.segmented)

                hero
                chart
                RankList(title: "Artistes", ranks: stats.topArtists(period), round: true)
                RankList(title: "Albums", ranks: stats.top(.track, period), round: false)
                RankList(title: "Radios", ranks: stats.top(.radio, period), round: false)
                RankList(title: "Podcasts", ranks: stats.top(.episode, period), round: false)

                Text("Ces chiffres restent dans ton iPhone : Player ne les envoie nulle part.")
                    .font(.footnote).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
            }
            .padding(20)
        }
        .navigationTitle("Ton écoute")
        .toolbar {
            if let shareImage {
                ToolbarItem(placement: .topBarTrailing) {
                    ShareLink(item: shareImage, preview: SharePreview("Mon écoute avec Player", image: shareImage)) {
                        Image(systemName: "square.and.arrow.up")
                    }
                }
            }
        }
        .task(id: period) { render() }
    }

    private var hero: some View {
        let total = stats.total(period)
        return VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(ListeningStats.hours(total))
                    .font(.system(size: 56, weight: .heavy, design: .rounded))
                    .contentTransition(.numericText())
                Text("d'écoute, sur \(stats.activeDays(period)) jour\(stats.activeDays(period) > 1 ? "s" : "")")
                    .font(.headline).foregroundStyle(.secondary)
            }
            HStack(spacing: 10) {
                ForEach([MediaKind.radio, .track, .episode], id: \.self) { k in
                    StatTile(kind: k, seconds: stats.total(period, kind: k))
                }
            }
        }
    }

    private var chart: some View {
        Chart(stats.buckets(period)) { b in
            BarMark(x: .value("Période", b.label), y: .value("Heures", b.hours))
                .foregroundStyle(by: .value("Type", b.kind.statsLabel))
                .cornerRadius(3)
        }
        .chartForegroundStyleScale([MediaKind.radio.statsLabel: MediaKind.radio.statsColor,
                                    MediaKind.track.statsLabel: MediaKind.track.statsColor,
                                    MediaKind.episode.statsLabel: MediaKind.episode.statsColor])
        .chartLegend(position: .bottom, alignment: .leading)
        .chartYAxis { AxisMarks(position: .leading) { v in
            AxisGridLine()
            AxisValueLabel { if let h = v.as(Double.self) { Text("\(Int(h)) h") } }
        } }
        .frame(height: 200)
    }

    @MainActor private func render() {
        let card = ShareStatsCard(period: period).environment(\.colorScheme, .dark)
        let r = ImageRenderer(content: card)
        r.scale = 3
        shareImage = r.uiImage.map { Image(uiImage: $0) }
    }
}

struct StatTile: View {
    let kind: MediaKind
    let seconds: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Circle().fill(kind.statsColor).frame(width: 10, height: 10)
            Text(ListeningStats.hours(seconds)).font(.title3.weight(.bold)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.7)
            Text(kind.statsLabel).font(.caption).foregroundStyle(.secondary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

/// Un classement : grand numéro, image, nom et temps.
struct RankList: View {
    let title: String
    let ranks: [ListeningStats.Rank]
    let round: Bool

    var body: some View {
        if !ranks.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                SectionTitle(title)
                ForEach(Array(ranks.enumerated()), id: \.element.id) { i, r in
                    HStack(spacing: 14) {
                        Text("\(i + 1)").font(.system(size: 26, weight: .heavy, design: .rounded))
                            .foregroundStyle(i == 0 ? AnyShapeStyle(TintShapeStyle()) : AnyShapeStyle(HierarchicalShapeStyle.tertiary))
                            .frame(width: 30)
                        if round {
                            ArtistBubble(name: r.name).scaleEffect(0.6).frame(width: 48, height: 48).clipped()
                        } else {
                            CoverImage(url: r.artwork, size: 48, corner: 8)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(r.name).font(.body.weight(.semibold)).lineLimit(1)
                            if !r.detail.isEmpty { Text(r.detail).font(.subheadline).foregroundStyle(.secondary).lineLimit(1) }
                        }
                        Spacer()
                        Text(ListeningStats.hours(r.seconds)).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}

/// L'image à partager : format vertical, comme une story.
struct ShareStatsCard: View {
    let period: ListeningStats.Period
    @ObservedObject private var stats = ListeningStats.shared

    var body: some View {
        let artists = stats.topArtists(period, limit: 3)
        let radios = stats.top(.radio, period, limit: 3)
        VStack(alignment: .leading, spacing: 22) {
            HStack {
                Image(systemName: "dot.radiowaves.left.and.right")
                Text("PLAYER · \(period.rawValue.loc.uppercased())")
            }
            .font(.system(size: 12, weight: .bold)).tracking(1.4).foregroundStyle(.white.opacity(0.75))
            VStack(alignment: .leading, spacing: 0) {
                Text(ListeningStats.hours(stats.total(period))).font(.system(size: 64, weight: .heavy, design: .rounded))
                Text("de musique, de radio et de podcasts").font(.headline).foregroundStyle(.white.opacity(0.8))
            }
            if !artists.isEmpty { column("Mes artistes", artists.map(\.name)) }
            if !radios.isEmpty { column("Mes radios", radios.map(\.name)) }
        }
        .foregroundStyle(.white)
        .padding(28)
        .frame(width: 360, height: 560, alignment: .topLeading)
        .background {
            LinearGradient(colors: [Color(red: 0.36, green: 0.16, blue: 0.85), Color(red: 0.93, green: 0.2, blue: 0.45),
                                    Color(red: 1, green: 0.6, blue: 0.2)], startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }

    private func column(_ title: String, _ names: [String]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title.loc.uppercased()).font(.system(size: 11, weight: .bold)).tracking(1.2).foregroundStyle(.white.opacity(0.7))
            ForEach(Array(names.enumerated()), id: \.offset) { i, n in
                Text("\(i + 1). \(n)").font(.system(size: 20, weight: .bold)).lineLimit(1)
            }
        }
    }
}

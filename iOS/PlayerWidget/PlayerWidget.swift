import AppIntents
import SwiftUI
import WidgetKit

// Widgets de Player : tes radios favorites à portée de doigt, et la lecture en cours.

struct Entry: TimelineEntry {
    var date: Date
    var snap: WidgetBridge.Snapshot
}

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry { Entry(date: Date(), snap: .sample) }
    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        let s = WidgetBridge.read()
        completion(Entry(date: Date(), snap: s.favorites.isEmpty && context.isPreview ? .sample : s))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        // L'app demande une mise à jour à chaque changement ; sinon, une fois par heure.
        completion(Timeline(entries: [Entry(date: Date(), snap: WidgetBridge.read())],
                            policy: .after(Date().addingTimeInterval(3600))))
    }
}

extension WidgetBridge.Snapshot {
    static var sample: Self {
        Self(favorites: [.init(title: "FIP", url: "a", logo: nil, hue: 0.93), .init(title: "France Inter", url: "b", logo: nil, hue: 0.6),
                         .init(title: "Nova", url: "c", logo: nil, hue: 0.08), .init(title: "TSF Jazz", url: "d", logo: nil, hue: 0.78)],
             now: .init(title: "Pump Up the Jam", subtitle: "Technotronic", kind: "radio", isPlaying: true, progress: nil, remaining: nil, art: nil))
    }
}

// MARK: Pièces communes

struct LogoView: View {
    let fav: WidgetBridge.Favorite
    var corner: CGFloat = 14

    var body: some View {
        ZStack {
            if let name = fav.logo, let f = WidgetBridge.folder?.appendingPathComponent(name),
               let img = UIImage(contentsOfFile: f.path) {
                Image(uiImage: img).resizable().scaledToFill()
            } else {
                LinearGradient(colors: [Color(hue: fav.hue, saturation: 0.75, brightness: 0.9),
                                        Color(hue: fav.hue, saturation: 0.75, brightness: 0.6)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                Text(initials).font(.system(size: 20, weight: .heavy, design: .rounded)).foregroundStyle(.white)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
    }

    private var initials: String {
        fav.title.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).prefix(2).compactMap(\.first).map(String.init).joined().uppercased()
    }
}

struct Cover: View {
    let now: WidgetBridge.NowPlaying?

    var body: some View {
        ZStack {
            if let name = now?.art, let f = WidgetBridge.folder?.appendingPathComponent(name), let img = UIImage(contentsOfFile: f.path) {
                Image(uiImage: img).resizable().scaledToFill()
            } else {
                LinearGradient(colors: [Color(red: 0.36, green: 0.16, blue: 0.85), Color(red: 0.93, green: 0.2, blue: 0.45)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                Image(systemName: "dot.radiowaves.left.and.right").font(.title).foregroundStyle(.white)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

// MARK: Favoris

struct FavoritesView: View {
    @Environment(\.widgetFamily) private var family
    let entry: Entry

    private var columns: Int { family == .systemSmall ? 2 : 4 }
    private var rows: Int { family == .systemLarge ? 2 : (family == .systemSmall ? 2 : 1) }

    var body: some View {
        let favs = Array(entry.snap.favorites.prefix(columns * rows))
        VStack(alignment: .leading, spacing: 10) {
            if family != .systemSmall {
                HStack {
                    Text("Mes radios").font(.headline)
                    Spacer()
                    if let now = entry.snap.now, now.kind == "radio", now.isPlaying {
                        Label(now.subtitle.isEmpty ? now.title : now.subtitle, systemImage: "waveform")
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            }
            if favs.isEmpty {
                Text("Ajoute des radios à tes favoris dans Player.").font(.footnote).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Grid(horizontalSpacing: 10, verticalSpacing: 10) {
                    ForEach(0..<rows, id: \.self) { r in
                        GridRow {
                            ForEach(0..<columns, id: \.self) { c in
                                let i = r * columns + c
                                if i < favs.count { tile(favs[i]) } else { Color.clear }
                            }
                        }
                    }
                }
            }
        }
    }

    private func tile(_ f: WidgetBridge.Favorite) -> some View {
        Button(intent: WidgetPlayStationIntent(url: f.url)) {
            VStack(spacing: 4) {
                LogoView(fav: f)
                    .aspectRatio(1, contentMode: .fit)
                if family != .systemSmall {
                    Text(f.title).font(.caption2.weight(.medium)).lineLimit(1)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Écouter \(f.title)")
    }
}

struct FavoritesWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "favoris", provider: Provider()) { entry in
            FavoritesView(entry: entry).containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Mes radios")
        .description("Tes radios favorites : touche un logo pour l'écouter.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

// MARK: Lecture en cours

struct NowPlayingWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: Entry

    var body: some View {
        let now = entry.snap.now
        Group {
            if family == .accessoryRectangular {
                HStack {
                    VStack(alignment: .leading) {
                        Text(now?.title ?? "Player").font(.headline).lineLimit(1)
                        Text(now?.subtitle ?? "Rien en cours".loc).font(.caption).lineLimit(1)
                    }
                    Spacer()
                    Button(intent: WidgetTogglePlayIntent()) {
                        Image(systemName: now?.isPlaying == true ? "pause.fill" : "play.fill")
                    }
                    .buttonStyle(.plain)
                }
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .top) {
                        Cover(now: now).frame(width: family == .systemSmall ? 64 : 84, height: family == .systemSmall ? 64 : 84)
                        Spacer()
                        Button(intent: WidgetTogglePlayIntent()) {
                            Image(systemName: now?.isPlaying == true ? (now?.kind == "radio" ? "stop.fill" : "pause.fill") : "play.fill")
                                .font(.system(size: 18, weight: .bold))
                                .frame(width: 40, height: 40)
                                .background(.primary.opacity(0.1), in: Circle())
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer(minLength: 0)
                    Text(now?.title ?? "Reprendre l'écoute".loc).font(.headline).lineLimit(1)
                    Text(now?.subtitle ?? "Player").font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                    if let p = now?.progress {
                        ProgressView(value: p).tint(.primary)
                    } else if now?.kind == "radio" {
                        Text("EN DIRECT").font(.caption2.weight(.heavy)).foregroundStyle(.red)
                    }
                }
            }
        }
    }
}

struct NowPlayingWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "en-cours", provider: Provider()) { entry in
            NowPlayingWidgetView(entry: entry).containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("En cours")
        .description("La radio, l'album ou l'épisode en cours, avec lecture et pause.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
    }
}

@main
struct PlayerWidgets: WidgetBundle {
    var body: some Widget {
        FavoritesWidget()
        NowPlayingWidget()
    }
}

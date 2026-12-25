import SwiftUI

/// The podcasts followed on the iPhone, and the episodes kept on the watch.
struct PodcastsView: View {
    @Binding var path: [WatchScreen]
    @EnvironmentObject private var podcasts: WatchEpisodes
    @EnvironmentObject private var downloads: WatchDownloads

    var body: some View {
        List {
            if !downloads.episodes.isEmpty || !downloads.progress.isEmpty {
                NavigationLink(value: WatchScreen.downloaded) { Label("Sur la montre", systemImage: "arrow.down.circle.fill") }
            }
            if podcasts.list.shows.isEmpty {
                Text("Tes podcasts de l'iPhone apparaîtront ici.")
                    .font(.footnote).foregroundStyle(.secondary)
                    .listRowBackground(Color.clear)
            }
            ForEach(podcasts.list.shows) { show in
                NavigationLink(value: WatchScreen.show(show.id)) {
                    MediaRow(title: show.title, image: show.artwork ?? "", detail: "")
                }
            }
        }
        .navigationTitle("Podcasts")
    }
}

/// Recent episodes of a podcast.
struct ShowView: View {
    let id: String
    @Binding var path: [WatchScreen]
    @EnvironmentObject private var podcasts: WatchEpisodes

    var body: some View {
        let show = podcasts.list.shows.first { $0.id == id }
        List {
            if show?.episodes.isEmpty != false {
                Text("Aucun épisode pour le moment.")
                    .font(.footnote).foregroundStyle(.secondary)
                    .listRowBackground(Color.clear)
            }
            ForEach(show?.episodes ?? []) { EpisodeRow(episode: $0, path: $path) }
        }
        .navigationTitle(show?.title ?? "")
    }
}

/// Episodes that play without a network.
struct DownloadedView: View {
    @Binding var path: [WatchScreen]
    @EnvironmentObject private var podcasts: WatchEpisodes
    @EnvironmentObject private var downloads: WatchDownloads

    var body: some View {
        let arriving = podcasts.list.shows.flatMap(\.episodes).filter { downloads.progress[$0.id] != nil }
        List {
            ForEach(arriving + downloads.episodes) { EpisodeRow(episode: $0, path: $path, showsPodcast: true) }
        }
        .navigationTitle("Sur la montre")
    }
}

struct EpisodeRow: View {
    let episode: WatchEpisode
    @Binding var path: [WatchScreen]
    var showsPodcast = false
    @EnvironmentObject private var engine: WatchEngine
    @EnvironmentObject private var podcasts: WatchEpisodes
    @EnvironmentObject private var downloads: WatchDownloads

    var body: some View {
        Button {
            engine.play(episode)
            path.append(.player)
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(episode.title).lineLimit(3)
                    .foregroundStyle(podcasts.isPlayed(episode.id) ? .secondary : .primary)
                if showsPodcast { Text(episode.show).font(.caption2).foregroundStyle(.secondary).lineLimit(1) }
                HStack(spacing: 4) {
                    if engine.isOn, engine.episode?.id == episode.id {
                        Image(systemName: "waveform").foregroundStyle(Color.accentColor).accessibilityLabel("À l'écoute")
                    }
                    if downloads.localURL(for: episode.id) != nil {
                        Image(systemName: "arrow.down.circle.fill").accessibilityLabel("Sur la montre")
                    }
                    Text(detail).lineLimit(1)
                }
                .font(.caption2).foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
        }
        .swipeActions(edge: .trailing) { DownloadButton(episode: episode) }
    }

    /// "12 Dec · 45 min", or what remains of an episode already started.
    private var detail: String {
        if let done = downloads.progress[episode.id] { return done.formatted(.percent.precision(.fractionLength(0)).locale(.app)) }
        if downloads.failed.contains(episode.id) { return "Échec du téléchargement".loc }
        if podcasts.isPlayed(episode.id) { return "Écouté".loc }
        let total = podcasts.duration(episode), position = podcasts.position(episode.id)
        if position > 0, total > 0 { return String(localized: "\(Self.minutes(total - position)) restantes") }
        let day = episode.date?.formatted(.dateTime.day().month(.abbreviated).locale(.app))
        return [day, total > 0 ? Self.minutes(total) : nil].compactMap { $0 }.joined(separator: " · ")
    }

    private static func minutes(_ seconds: Double) -> String {
        let m = max(1, Int((seconds / 60).rounded()))
        if m < 60 { return "\(m) min" }
        return m % 60 == 0 ? "\(m / 60) h" : "\(m / 60) h \(String(format: "%02d", m % 60))"
    }
}

/// Copies an episode to the watch, gives up the copy, or deletes it.
struct DownloadButton: View {
    let episode: WatchEpisode
    @EnvironmentObject private var downloads: WatchDownloads

    var body: some View {
        if downloads.localURL(for: episode.id) != nil {
            Button { downloads.remove(episode.id) } label: { Image(systemName: "trash") }
                .accessibilityLabel("Retirer de la montre")
        } else if downloads.progress[episode.id] != nil {
            Button { downloads.cancel(episode.id) } label: { Image(systemName: "xmark.circle") }
                .accessibilityLabel("Annuler le téléchargement")
        } else {
            Button { downloads.download(episode) } label: { Image(systemName: "arrow.down.circle") }
                .accessibilityLabel("Télécharger sur la montre")
        }
    }
}

/// Position in the episode or the track: observes the clock alone, so that the rest of the screen is not redrawn every second.
struct PositionBar: View {
    @ObservedObject var clock: WatchClock

    var body: some View {
        if clock.duration > 0 {
            VStack(spacing: 2) {
                // Thinner than the system bar: a title on two lines needs the room.
                Capsule().fill(.white.opacity(0.25)).frame(height: 4)
                    .overlay(alignment: .leading) {
                        GeometryReader { box in
                            Capsule().fill(.white).frame(width: box.size.width * min(1, max(0, clock.position / clock.duration)))
                        }
                    }
                    .clipShape(Capsule())
                HStack {
                    Text(Self.time(clock.position))
                    Spacer()
                    Text("-" + Self.time(clock.duration - clock.position))
                }
                .font(.system(size: 11)).monospacedDigit().foregroundStyle(.white.opacity(0.75))
            }
            .accessibilityElement(children: .combine)
        }
    }

    private static func time(_ seconds: Double) -> String {
        let t = max(0, Int(seconds)), h = t / 3600, m = t % 3600 / 60, s = t % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }
}

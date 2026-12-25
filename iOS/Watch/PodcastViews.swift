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
            StorageLine()
        }
        .onAppear { WatchAlbumStore.shared.report() }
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
                if let done = downloads.progress[episode.id] {
                    ThinBar(fraction: done, color: .accentColor).padding(.top, 2).accessibilityHidden(true)
                }
            }
            .accessibilityElement(children: .combine)
        }
        .swipeActions(edge: .trailing) { DownloadButton(episode: episode) }
    }

    /// "12 Dec · 45 min", or what remains of an episode already started.
    private var detail: String {
        if let done = downloads.progress[episode.id] {
            if done <= 0 { return "Téléchargement…".loc }
            return done.formatted(.percent.precision(.fractionLength(0)).locale(.app))
        }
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
    /// The buttons revealed by swiping only show symbols.
    var showsRing = false
    @EnvironmentObject private var downloads: WatchDownloads

    var body: some View {
        if downloads.localURL(for: episode.id) != nil {
            Button { downloads.remove(episode.id) } label: { Image(systemName: "trash") }
                .accessibilityLabel("Retirer de la montre")
        } else if let done = downloads.progress[episode.id] {
            Button { downloads.cancel(episode.id) } label: {
                if showsRing { ProgressRing(fraction: done) } else { Image(systemName: "xmark.circle") }
            }
            .accessibilityLabel("Annuler le téléchargement")
            .accessibilityValue(Text(done.formatted(.percent.precision(.fractionLength(0)).locale(.app))))
        } else {
            let hasFailed = downloads.failed.contains(episode.id)
            Button { downloads.download(episode) } label: { Image(systemName: hasFailed ? "exclamationmark.arrow.circlepath" : "arrow.down.circle") }
                .accessibilityLabel(hasFailed ? "Échec du téléchargement" : "Télécharger sur la montre")
        }
    }
}

/// How much of the download has arrived, around the square that stops it. Turns until the first bytes are there.
struct ProgressRing: View {
    let fraction: Double
    /// Wrist down: a frozen arc would look like a part already downloaded.
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced

    var body: some View {
        ZStack {
            Circle().stroke(.white.opacity(0.25), lineWidth: 3)
            if fraction <= 0 {
                if !isLuminanceReduced { TurningArc() }
            } else {
                Circle().trim(from: 0, to: max(0.03, min(1, fraction)))
                    .stroke(.white, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.easeOut(duration: 0.3), value: fraction)
            }
            RoundedRectangle(cornerRadius: 1.5).fill(.white).frame(width: 7, height: 7)
        }
        .frame(width: 22, height: 22)
    }
}

/// The angle comes from the clock: an endless animation started in the toolbar also caught the placing of the button,
/// and the arc turned around a point beside the ring.
private struct TurningArc: View {
    var body: some View {
        TimelineView(.animation) { context in
            let turn = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1)
            Circle().trim(from: 0, to: 0.2)
                .stroke(.white, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(turn * 360 - 90))
        }
        .frame(width: 22, height: 22)
    }
}

/// Thinner than the system bar.
struct ThinBar: View {
    let fraction: Double
    var color = Color.white

    var body: some View {
        Capsule().fill(.white.opacity(0.25)).frame(height: 4)
            .overlay(alignment: .leading) {
                GeometryReader { box in Capsule().fill(color).frame(width: box.size.width * min(1, max(0, fraction))) }
            }
            .clipShape(Capsule())
    }
}

/// Position in the episode or the track: observes the clock alone, so that the rest of the screen is not redrawn every second.
struct PositionBar: View {
    @ObservedObject var clock: WatchClock

    var body: some View {
        if clock.duration > 0 {
            VStack(spacing: 2) {
                // A title on two lines needs the room.
                ThinBar(fraction: clock.position / clock.duration)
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

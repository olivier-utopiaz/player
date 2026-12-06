import AVFoundation
import SwiftUI

/// Un chapitre d'épisode : début (en secondes), titre, image et lien éventuels.
struct Chapter: Codable, Hashable, Identifiable {
    var start: Double
    var title: String
    var image: String?
    var link: String?
    var id: Double { start }
}

enum Chapters {
    /// Chapitres d'un épisode : ceux du flux (Podlove ou Podcasting 2.0), sinon ceux du fichier.
    static func load(for item: MediaItem, asset: AVAsset?) async -> [Chapter] {
        if let list = item.chapters, !list.isEmpty { return list }
        if let src = item.chaptersURL, let data = await Net.download(src), let list = parseJSON(data), !list.isEmpty { return list }
        if let asset { return await embedded(asset) }
        return []
    }

    /// Format JSON de Podcasting 2.0 : {"chapters": [{"startTime": 0, "title": "…", "img": "…", "url": "…"}]}
    static func parseJSON(_ data: Data) -> [Chapter]? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = json["chapters"] as? [[String: Any]] else { return nil }
        return list.compactMap { c in
            guard let start = (c["startTime"] as? Double) ?? (c["startTime"] as? Int).map(Double.init) else { return nil }
            if c["toc"] as? Bool == false { return nil }
            return Chapter(start: start, title: c["title"] as? String ?? "", image: c["img"] as? String, link: c["url"] as? String)
        }
        .sorted { $0.start < $1.start }
    }

    /// Chapitres inscrits dans le fichier (AAC, M4A).
    static func embedded(_ asset: AVAsset) async -> [Chapter] {
        guard let locales = try? await asset.load(.availableChapterLocales), !locales.isEmpty,
              let groups = try? await asset.loadChapterMetadataGroups(withTitleLocale: locales[0], containingItemsWithCommonKeys: [.commonKeyTitle])
        else { return [] }
        var out: [Chapter] = []
        for g in groups {
            var title = ""
            if let t = g.items.first(where: { $0.commonKey == .commonKeyTitle }), let v = try? await t.load(.stringValue) {
                title = v
            }
            out.append(Chapter(start: g.timeRange.start.seconds, title: title))
        }
        return out
    }

    static func current(in list: [Chapter], at position: Double) -> Chapter? {
        list.last { $0.start <= position + 0.5 }
    }
}

/// Liste des chapitres de l'épisode en cours : on touche pour y aller.
struct ChaptersSheet: View {
    @EnvironmentObject private var engine: AudioEngine
    @ObservedObject var clock: PlaybackClock
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                List {
                    ForEach(Array(engine.chapters.enumerated()), id: \.element.id) { i, c in
                        let current = Chapters.current(in: engine.chapters, at: clock.position)?.id == c.id
                        let end = i + 1 < engine.chapters.count ? engine.chapters[i + 1].start : engine.duration
                        HStack(spacing: 12) {
                            if let img = c.image {
                                CoverImage(url: img, size: 44, corner: 6)
                            } else {
                                Text("\(i + 1)").font(.callout.monospacedDigit().weight(.semibold))
                                    .foregroundStyle(current ? Color.accentColor : .secondary).frame(width: 28)
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text(c.title.isEmpty ? String(localized: "Chapitre \(i + 1)") : c.title)
                                    .font(.body.weight(current ? .semibold : .regular)).lineLimit(2)
                                Text(formatTime(c.start) + (end > c.start ? " · " + shortDuration(end - c.start) : ""))
                                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 0)
                            if current {
                                Image(systemName: "waveform").foregroundStyle(.tint)
                                    .symbolEffect(.variableColor.iterative, isActive: engine.isPlaying)
                            }
                            if let l = c.link, let u = URL(string: l) {
                                Button { openURL(u) } label: { Image(systemName: "link") }.buttonStyle(.borderless)
                            }
                        }
                        .contentShape(Rectangle())
                        .onTapGesture { engine.seek(to: c.start); if !engine.isPlaying { engine.togglePlay() } }
                        .id(c.id)
                    }
                }
                .listStyle(.plain)
                .onAppear {
                    if let c = Chapters.current(in: engine.chapters, at: clock.position) { proxy.scrollTo(c.id, anchor: .center) }
                }
            }
            .navigationTitle("Chapitres")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("OK") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}

/// Titre du chapitre en cours, au-dessus de la barre d'avancement.
struct ChapterLine: View {
    @ObservedObject var clock: PlaybackClock
    @EnvironmentObject private var engine: AudioEngine
    var action: () -> Void

    var body: some View {
        if let c = Chapters.current(in: engine.chapters, at: clock.position) {
            Button(action: action) {
                HStack(spacing: 6) {
                    Image(systemName: "list.bullet.rectangle.portrait").font(.caption)
                    Text(c.title.isEmpty ? "Chapitre".loc : c.title).font(.footnote.weight(.semibold)).lineLimit(1)
                    Image(systemName: "chevron.right").font(.caption2.weight(.bold))
                }
                .foregroundStyle(.white.opacity(0.8))
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(.white.opacity(0.14), in: Capsule())
            }
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity, alignment: .leading)
            .transition(.opacity)
            .animation(.easeInOut, value: c.id)
        }
    }
}

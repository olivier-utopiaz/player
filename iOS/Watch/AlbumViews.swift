import SwiftUI

/// The albums sent by the iPhone.
struct AlbumsView: View {
    @EnvironmentObject private var store: WatchAlbumStore

    var body: some View {
        List {
            if store.albums.isEmpty {
                Text("Sur l'iPhone, ouvre un album et touche « Mettre sur la montre ».")
                    .font(.footnote).foregroundStyle(.secondary)
                    .listRowBackground(Color.clear)
            }
            ForEach(store.albums) { a in
                NavigationLink(value: WatchScreen.album(a.id)) {
                    VStack(alignment: .leading, spacing: 4) {
                        MediaRow(title: a.title, image: WatchAlbumStore.cover(a.id),
                                 detail: a.tracks.count < a.count ? String(localized: "\(a.tracks.count) titres sur \(a.count) reçus") : a.artist)
                        if a.tracks.count < a.count {
                            ThinBar(fraction: Double(a.tracks.count) / Double(a.count), color: .accentColor).accessibilityHidden(true)
                        }
                    }
                }
                .swipeActions(edge: .trailing) {
                    Button(role: .destructive) { store.remove(a.id) } label: { Image(systemName: "trash") }
                        .accessibilityLabel("Retirer de la montre")
                }
            }
        }
        .navigationTitle("Albums")
    }
}

struct AlbumView: View {
    let id: String
    @Binding var path: [WatchScreen]
    @EnvironmentObject private var store: WatchAlbumStore
    @EnvironmentObject private var engine: WatchEngine

    var body: some View {
        let album = store.album(id)
        List {
            ForEach(album?.tracks ?? []) { t in
                Button {
                    engine.play(t)
                    path.append(.player)
                } label: {
                    HStack(spacing: 8) {
                        Text("\(t.index + 1)").font(.caption2).monospacedDigit().foregroundStyle(.secondary)
                        Text(t.title).lineLimit(2)
                        Spacer(minLength: 0)
                        if engine.isOn, engine.current?.track?.id == t.id {
                            Image(systemName: "waveform").foregroundStyle(Color.accentColor).accessibilityLabel("À l'écoute")
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            if let album, album.tracks.count < album.count {
                Text("\(album.tracks.count) titres sur \(album.count) reçus")
                    .font(.footnote).foregroundStyle(.secondary)
                    .listRowBackground(Color.clear)
            }
        }
        .navigationTitle(album?.title ?? "")
    }
}

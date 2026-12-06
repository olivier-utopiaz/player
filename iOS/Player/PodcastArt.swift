import SwiftUI
import PhotosUI

/// Pochettes de podcasts trouvées en ligne : l'annuaire Apple Podcasts d'abord, puis Deezer.
/// Deux sources gratuites et sans clé ; les grandes images sont demandées directement (1400 px chez Apple).
enum PodcastArt {
    /// Toutes les propositions, pour le choix manuel.
    static func candidates(_ query: String) async -> [CoverCandidate] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return [] }
        async let a = apple(q)
        async let d = deezer(q)
        let all = await a + d
        var seen = Set<String>()
        return all.filter { seen.insert($0.image).inserted }
    }

    /// La meilleure image trouvée toute seule : un nom qui correspond, Apple puis Deezer.
    static func best(title: String) async -> String? {
        for source in [apple, deezer] as [(String) async -> [CoverCandidate]] {
            if let c = await source(title).first(where: { sameTitle($0.title, title) }) { return c.image }
        }
        return nil
    }

    static func apple(_ q: String) async -> [CoverCandidate] {
        var c = URLComponents(string: "https://itunes.apple.com/search")!
        c.queryItems = [URLQueryItem(name: "term", value: q), URLQueryItem(name: "media", value: "podcast"),
                        URLQueryItem(name: "country", value: "fr"), URLQueryItem(name: "limit", value: "12")]
        guard let src = c.url?.absoluteString, let data = await Net.download(src),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = json["results"] as? [[String: Any]] else { return [] }
        return list.compactMap { r in
            guard let art = (r["artworkUrl600"] as? String) ?? (r["artworkUrl100"] as? String) else { return nil }
            return CoverCandidate(image: sized(art, 1400), thumb: sized(art, 300), source: "Apple Podcasts",
                                  title: r["collectionName"] as? String ?? "", artist: r["artistName"] as? String ?? "", year: "")
        }
    }

    static func deezer(_ q: String) async -> [CoverCandidate] {
        var c = URLComponents(string: "https://api.deezer.com/search/podcast")!
        c.queryItems = [URLQueryItem(name: "q", value: q), URLQueryItem(name: "limit", value: "8")]
        guard let src = c.url?.absoluteString, let data = await Net.download(src),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = json["data"] as? [[String: Any]] else { return [] }
        return list.compactMap { r in
            guard let xl = (r["picture_xl"] as? String) ?? (r["picture_big"] as? String), !xl.isEmpty else { return nil }
            return CoverCandidate(image: xl, thumb: r["picture_medium"] as? String ?? xl, source: "Deezer",
                                  title: r["title"] as? String ?? "", artist: "", year: "")
        }
    }

    /// Les images d'Apple existent en plusieurs tailles : il suffit de changer « 600x600bb » dans l'adresse.
    static func sized(_ url: String, _ side: Int) -> String {
        url.replacingOccurrences(of: #"/\d+x\d+(bb)?\.(jpg|png|webp)$"#, with: "/\(side)x\(side)bb.jpg", options: .regularExpression)
    }

    /// Range une image de la photothèque dans les pochettes personnelles de Player.
    static func store(_ data: Data) -> String? {
        guard let image = UIImage(data: data) else { return nil }
        let side: CGFloat = 1400
        let scale = min(1, side / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let resized = UIGraphicsImageRenderer(size: size).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        guard let jpg = resized.jpegData(compressionQuality: 0.88) else { return nil }
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Pochettes perso", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent(UUID().uuidString + ".jpg")
        guard (try? jpg.write(to: file)) != nil else { return nil }
        return file.absoluteString
    }
}

/// « Changer la pochette » d'un podcast : propositions d'Apple Podcasts et Deezer, photothèque, ou retour à l'image du flux.
struct PodcastCoverPicker: View {
    let podcast: Podcast
    @EnvironmentObject private var podcasts: PodcastStore
    @Environment(\.dismiss) private var dismiss
    @State private var candidates: [CoverCandidate]?
    @State private var query = ""
    @State private var photo: PhotosPickerItem?
    @State private var error: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 14) {
                        CoverImage(url: podcasts.podcast(podcast.feedURL)?.artwork ?? podcast.artwork, size: 64, corner: 10, placeholder: "mic")
                        VStack(alignment: .leading, spacing: 2) {
                            Text(podcast.title).font(.headline).lineLimit(2)
                            Text(podcasts.hasOwnArtwork(podcast) ? "Pochette choisie pour Player" : "Pochette du flux RSS")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    HStack(spacing: 10) {
                        PhotosPicker(selection: $photo, matching: .images) {
                            Label("Photothèque", systemImage: "photo.on.rectangle").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        if podcasts.hasOwnArtwork(podcast) {
                            Button {
                                podcasts.setArtwork(nil, for: podcast)
                                dismiss()
                            } label: {
                                Label("Image du flux", systemImage: "arrow.uturn.backward").frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                    if let error {
                        Label(error, systemImage: "exclamationmark.triangle.fill").font(.footnote).foregroundStyle(.orange)
                    }
                    if let candidates {
                        if candidates.isEmpty {
                            Text("Aucune image trouvée. Essaie une autre recherche.").font(.subheadline).foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity).padding(.top, 30)
                        }
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 14)], spacing: 18) {
                            ForEach(candidates) { c in
                                Button {
                                    podcasts.setArtwork(c.image, for: podcast)
                                    dismiss()
                                } label: {
                                    VStack(alignment: .leading, spacing: 4) {
                                        GeometryReader { geo in
                                            CoverImage(url: c.thumb, size: geo.size.width, corner: 10, placeholder: "mic")
                                        }
                                        .aspectRatio(1, contentMode: .fit)
                                        Text(c.title).font(.footnote.weight(.semibold)).lineLimit(1)
                                        if !c.artist.isEmpty {
                                            Text(c.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                        }
                                        Text(c.source).font(.caption2.weight(.bold)).foregroundStyle(Color.accentColor)
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    } else {
                        ProgressView("Recherche dans Apple Podcasts et Deezer…").frame(maxWidth: .infinity).padding(.top, 40)
                    }
                }
                .padding(20)
            }
            .searchable(text: $query, prompt: "Nom du podcast")
            .onSubmit(of: .search) { Task { await search(query) } }
            .navigationTitle("Changer la pochette")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } } }
            .task { await search(podcast.title) }
            .onChange(of: photo) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self), let file = PodcastArt.store(data) {
                        podcasts.setArtwork(file, for: podcast)
                        dismiss()
                    } else {
                        error = "Cette image n'a pas pu être lue.".loc
                    }
                }
            }
        }
    }

    private func search(_ text: String) async {
        let q = text.trimmingCharacters(in: .whitespaces)
        candidates = nil
        candidates = await PodcastArt.candidates(q.isEmpty ? podcast.title : q)
    }
}

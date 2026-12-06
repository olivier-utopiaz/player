import SwiftUI

/// Un album retrouvé dans l'annuaire d'Apple Music, pour le partager.
struct AlbumCard: Equatable {
    var title: String
    var artist: String
    var year: String
    var genre: String
    var artworkURL: String?
    var appleMusicURL: URL?

    var spotifyURL: URL? { Links.spotify("\(artist) \(title)") }

    /// Retrouve l'album à partir d'un album (Plex, Mes dossiers) ou d'un titre entendu à la radio.
    static func lookup(artist: String, album: String?, song: String?) async -> AlbumCard? {
        var c = URLComponents(string: "https://itunes.apple.com/search")!
        let byAlbum = album?.isEmpty == false
        c.queryItems = [URLQueryItem(name: "term", value: "\(artist) \(byAlbum ? album! : song ?? "")"),
                        URLQueryItem(name: "entity", value: byAlbum ? "album" : "song"),
                        URLQueryItem(name: "country", value: "fr"),
                        URLQueryItem(name: "limit", value: "5")]
        guard let src = c.url?.absoluteString, let data = await Net.download(src),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let results = json["results"] as? [[String: Any]] else { return nil }
        let wanted = History.normalize(artist)
        let first = results.first { History.normalize($0["artistName"] as? String ?? "").contains(wanted) } ?? results.first
        guard let r = first else { return nil }
        let art = (r["artworkUrl100"] as? String)?.replacingOccurrences(of: "100x100", with: "1000x1000")
        return AlbumCard(title: (r["collectionName"] as? String ?? album ?? "").cleanAlbumTitle,
                         artist: r["artistName"] as? String ?? artist,
                         year: String((r["releaseDate"] as? String ?? "").prefix(4)),
                         genre: r["primaryGenreName"] as? String ?? "",
                         artworkURL: art,
                         appleMusicURL: (r["collectionViewUrl"] as? String).flatMap(URL.init(string:)))
    }
}

extension String {
    /// « Discovery (Remastered) - EP » devient « Discovery ».
    var cleanAlbumTitle: String {
        replacingOccurrences(of: #"\s*[\(\[][^\)\]]*(Remaster|Deluxe|Edition|Version|Expanded)[^\)\]]*[\)\]]"#, with: "",
                             options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #"\s+-\s+(EP|Single)$"#, with: "", options: .regularExpression)
    }
}

/// « Album du matin » : prépare le post Threads du jour à partir de l'album en cours.
struct MorningAlbumView: View {
    let artist: String
    let album: String?
    let song: String?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @AppStorage("morning-intro") private var intro = "Bonjour, bonjour les amis Threads ☀️"
    @State private var card: AlbumCard?
    @State private var cover: UIImage?
    @State private var text = ""
    @State private var loading = true
    @State private var editingIntro = false
    @State private var shareImage: Image?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    poster
                        .padding(.top, 8)
                    if loading {
                        ProgressView("Recherche de l'album…").padding(.vertical, 30)
                    } else {
                        editor
                        actions
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 30)
            }
            .background(background)
            .navigationTitle("Album du matin".loc)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Fermer") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button { editingIntro = true } label: { Image(systemName: "text.quote") }
                        .accessibilityLabel("Modifier la formule d'accueil")
                }
            }
            .alert("Ta formule du matin", isPresented: $editingIntro) {
                TextField("Bonjour…", text: $intro)
                Button("Enregistrer") { compose() }
                Button("Annuler", role: .cancel) {}
            } message: {
                Text("Elle ouvre chaque post.")
            }
            .task { await load() }
        }
    }

    // MARK: L'affiche, telle qu'elle sera partagée

    private var poster: some View {
        MorningPoster(card: card, cover: cover, fallbackArtist: artist, fallbackTitle: album ?? song ?? "")
            .frame(maxWidth: 360)
            .shadow(color: .black.opacity(0.35), radius: 24, y: 14)
    }

    private var background: some View {
        ZStack {
            Color(.systemBackground)
            if let cover {
                Image(uiImage: cover).resizable().scaledToFill().blur(radius: 60).opacity(0.45)
            }
        }
        .ignoresSafeArea()
    }

    // MARK: Texte du post

    private var editor: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Ton post").font(.headline)
            TextEditor(text: $text)
                .font(.body)
                .scrollContentBackground(.hidden)
                .frame(minHeight: 190)
                .padding(10)
                .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            Text("\(text.count) / 500 caractères").font(.caption)
                .foregroundStyle(text.count > 500 ? .red : .secondary)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    private var actions: some View {
        VStack(spacing: 12) {
            Button { publish() } label: {
                Label("Publier sur Threads", systemImage: "at")
                    .font(.headline).frame(maxWidth: .infinity, minHeight: 50)
            }
            .buttonStyle(.borderedProminent)
            .tint(.primary)
            .foregroundStyle(Color(.systemBackground))
            .clipShape(Capsule())
            .disabled(text.isEmpty || text.count > 500)

            HStack(spacing: 12) {
                if let shareImage {
                    ShareLink(item: shareImage, message: Text(text), preview: SharePreview(card?.title ?? "Album du matin".loc, image: shareImage)) {
                        Label("Avec l'image", systemImage: "photo").frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered).clipShape(Capsule())
                }
                Button { UIPasteboard.general.string = text } label: {
                    Label("Copier", systemImage: "doc.on.doc").frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered).clipShape(Capsule())
            }
            Text("« Publier » ouvre Threads avec le texte prêt. « Avec l'image » partage l'affiche ci‑dessus en plus du texte.")
                .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .tint(.primary)
    }

    // MARK: Chargement

    private func load() async {
        card = await AlbumCard.lookup(artist: artist, album: album, song: song)
        if let src = card?.artworkURL { cover = await Artwork.shared.remote(src) }
        if cover == nil { cover = AudioEngine.shared.cover }
        compose()
        loading = false
        renderShareImage()
    }

    private func compose() {
        let title = card?.title ?? album ?? song ?? ""
        let who = card?.artist ?? artist
        var lines = [intro, ""]
        var line = String(localized: "L'album de ce matin : « \(title) » de \(who)")
        if let y = card?.year, !y.isEmpty { line += " (\(y))" }
        lines.append(line + ".")
        lines.append("")
        if let u = card?.spotifyURL ?? Links.spotify("\(who) \(title)") { lines.append("🎧 Spotify : \(u.absoluteString)") }
        if let u = card?.appleMusicURL { lines.append("🍎 Apple Music : \(u.absoluteString)") }
        text = lines.joined(separator: "\n")
    }

    @MainActor private func renderShareImage() {
        let r = ImageRenderer(content: MorningPoster(card: card, cover: cover, fallbackArtist: artist, fallbackTitle: album ?? song ?? "")
            .frame(width: 540))
        r.scale = 2
        if let ui = r.uiImage { shareImage = Image(uiImage: ui) }
    }

    private func publish() {
        var c = URLComponents(string: "https://www.threads.net/intent/post")!
        c.queryItems = [URLQueryItem(name: "text", value: text)]
        if let u = c.url { openURL(u) }
    }
}

/// L'affiche carrée : pochette, mention « Album du matin », titre, artiste et date du jour.
struct MorningPoster: View {
    let card: AlbumCard?
    let cover: UIImage?
    let fallbackArtist: String
    let fallbackTitle: String

    private var today: String {
        let f = DateFormatter(); f.locale = Locale.app; f.setLocalizedDateFormatFromTemplate("EEEEdMMMM")
        return f.string(from: Date()).capitalized(with: Locale.app)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack {
                if let cover {
                    Image(uiImage: cover).resizable().scaledToFill()
                } else {
                    LinearGradient(colors: [.purple, .orange], startPoint: .topLeading, endPoint: .bottomTrailing)
                    Image(systemName: "sun.max.fill").font(.system(size: 80)).foregroundStyle(.white.opacity(0.8))
                }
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
                .font(.system(size: 11, weight: .semibold)).tracking(1.2)
                .foregroundStyle(.white.opacity(0.7))
                Text(card?.title ?? fallbackTitle)
                    .font(.system(size: 26, weight: .heavy, design: .serif)).lineLimit(2)
                    .minimumScaleFactor(0.7)
                Text([card?.artist ?? fallbackArtist, card?.year ?? ""].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.system(size: 17, weight: .medium)).foregroundStyle(.white.opacity(0.8)).lineLimit(1)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 20).padding(.top, 16).padding(.bottom, 20)
        }
        .background(Color(white: 0.08))
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

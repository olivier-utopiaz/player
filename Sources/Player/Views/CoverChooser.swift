import SwiftUI
import UniformTypeIdentifiers

/// Ce dont on cherche l'image : change les sources interrogées.
enum CoverKind {
    case radio, album, podcast

    var changeTitle: LocalizedStringKey {
        switch self {
        case .radio: return "Changer le logo"
        case .album: return "Changer la pochette"
        case .podcast: return "Changer l'image"
        }
    }
}

struct CoverResult: Identifiable, Hashable {
    var id: String { url }
    let url: String
    let thumb: String
    let label: String
}

/// Recherche d'images sur le web : Apple et Deezer (albums, podcasts), MusicBrainz, annuaire des radios.
enum CoverSearch {
    static func search(_ kind: CoverKind, _ query: String) async -> [CoverResult] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return [] }
        var out: [CoverResult] = []
        switch kind {
        case .album:
            out += await itunes(q, entity: "album")
            out += await CoverCascade.deezer("", NameCleaner.album(q)).map {
                CoverResult(url: $0.image, thumb: $0.thumb, label: [$0.title, $0.artist].filter { !$0.isEmpty }.joined(separator: " · ") + " (Deezer)")
            }
            out += await musicBrainz(q)
        case .podcast:
            out += await PodcastArt.candidates(q)
        case .radio:
            out += await RadioBrowser.search(q).compactMap { r in
                r.favicon.isEmpty ? nil : CoverResult(url: r.favicon, thumb: r.favicon, label: r.name)
            }
            // Les radios publient souvent leurs émissions en podcast, avec leur logo.
            out += await itunes(q, entity: "podcast")
        }
        var seen = Set<String>()
        return out.filter { seen.insert($0.url).inserted }
    }

    private static func itunes(_ q: String, entity: String) async -> [CoverResult] {
        var c = URLComponents(string: "https://itunes.apple.com/search")!
        c.queryItems = [URLQueryItem(name: "term", value: q), URLQueryItem(name: "entity", value: entity),
                        URLQueryItem(name: "limit", value: "24"), URLQueryItem(name: "country", value: "FR")]
        guard let src = c.url?.absoluteString, let data = await Artwork.download(src),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let results = json["results"] as? [[String: Any]] else { return [] }
        return results.compactMap { r in
            guard let small = r["artworkUrl100"] as? String else { return nil }
            let label = [r["collectionName"] as? String, r["artistName"] as? String].compactMap { $0 }.joined(separator: " · ")
            return CoverResult(url: small.replacingOccurrences(of: "100x100", with: "1000x1000"),
                               thumb: small.replacingOccurrences(of: "100x100", with: "300x300"), label: label)
        }
    }

    private static func musicBrainz(_ q: String) async -> [CoverResult] {
        var c = URLComponents(string: "https://musicbrainz.org/ws/2/release-group/")!
        c.queryItems = [URLQueryItem(name: "query", value: q), URLQueryItem(name: "fmt", value: "json"),
                        URLQueryItem(name: "limit", value: "8")]
        guard let src = c.url?.absoluteString, let data = await Artwork.download(src),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let groups = json["release-groups"] as? [[String: Any]] else { return [] }
        return groups.compactMap { g in
            guard let id = g["id"] as? String else { return nil }
            let artist = ((g["artist-credit"] as? [[String: Any]])?.first?["name"] as? String) ?? ""
            let title = g["title"] as? String ?? ""
            return CoverResult(url: "https://coverartarchive.org/release-group/\(id)/front-500",
                               thumb: "https://coverartarchive.org/release-group/\(id)/front-250",
                               label: [title, artist].filter { !$0.isEmpty }.joined(separator: " · ") + " (MusicBrainz)")
        }
    }

    /// Choisit une image sur le disque et la copie dans les pochettes personnelles de Player.
    @MainActor
    static func pickFile() -> String? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.prompt = "Choisir".loc
        panel.message = "Choisis une image (JPEG, PNG, HEIC…).".loc
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        let folder = LibraryPaths.support.appendingPathComponent("Pochettes perso", isDirectory: true)
        let dest = folder.appendingPathComponent(Naming.hash(url.path + "\(Date().timeIntervalSince1970)") + "." + url.pathExtension.lowercased())
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        guard (try? FileManager.default.copyItem(at: url, to: dest)) != nil else { return url.absoluteString }
        return dest.absoluteString
    }
}

/// Fenêtre pour changer une pochette, un logo ou une image de podcast : web, disque ou adresse.
struct CoverChooser: View {
    @Environment(\.dismiss) private var dismiss
    let kind: CoverKind
    let current: String?
    let onChoose: (String?) -> Void
    @ViewState var query: String
    @ViewState var results: [CoverResult] = []
    @ViewState var searching = false
    @ViewState var searched = false
    @ViewState var address = ""
    @AppStorage("cover-save-to-folder") private var saveToFolder = true
    private let columns = [GridItem(.adaptive(minimum: 120, maximum: 150), spacing: 14)]

    init(kind: CoverKind, query: String, current: String?, onChoose: @escaping (String?) -> Void) {
        self.kind = kind
        self.current = current
        self.onChoose = onChoose
        _query = ViewState(wrappedValue: query)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                RemoteArtwork(url: current, fallback: query)
                    .frame(width: 64, height: 64)
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text(kind.changeTitle).font(.title2.bold())
                    Text("Cherche sur le web, prends une image sur ton Mac ou colle une adresse.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Fermer") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            .padding(20)

            HStack {
                TextField("Rechercher", text: $query).textFieldStyle(.roundedBorder)
                    .onSubmit { Task { await search() } }
                Button("Chercher sur le web") { Task { await search() } }
                    .keyboardShortcut(.defaultAction)
                Button {
                    if let file = CoverSearch.pickFile() { choose(file) }
                } label: { Label("Fichier sur le Mac…", systemImage: "folder") }
            }
            .padding(.horizontal, 20)
            if kind == .album {
                Toggle("Enregistrer aussi en cover.jpg dans le dossier de l'album (serveur de musique)", isOn: $saveToFolder)
                    .font(.callout).padding(.horizontal, 20).padding(.top, 8)
            }

            ZStack {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 16) {
                        ForEach(results) { r in
                            Button { choose(r.url) } label: {
                                VStack(alignment: .leading, spacing: 5) {
                                    RemoteArtwork(url: r.thumb, fallback: r.label)
                                        .aspectRatio(1, contentMode: .fit)
                                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                        .shadow(color: .black.opacity(0.15), radius: 4, y: 2)
                                    Text(r.label).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .help("Utiliser cette image")
                        }
                    }
                    .padding(20)
                }
                if searching { ProgressView() }
                else if searched && results.isEmpty { Notice(text: "Aucune image trouvée. Essaie d'autres mots.", symbol: "photo") }
                else if !searched { Notice(text: "Lance une recherche pour voir les images proposées.", symbol: "magnifyingglass") }
            }

            Divider()
            HStack {
                TextField("Ou colle l'adresse d'une image (https://…)", text: $address).textFieldStyle(.roundedBorder)
                Button("Utiliser") { choose(address.trimmingCharacters(in: .whitespaces)) }
                    .disabled(!address.hasPrefix("http"))
                if current != nil {
                    Button("Retirer", role: .destructive) { onChoose(nil); dismiss() }
                        .help("Revenir à l'image d'origine")
                }
            }
            .padding(16)
        }
        .frame(width: 680, height: 620)
        .task { if !searched && !query.isEmpty { await search() } }
    }

    private func choose(_ url: String) {
        onChoose(url)
        dismiss()
    }

    private func search() async {
        searching = true
        results = await CoverSearch.search(kind, query)
        searching = false
        searched = true
    }
}

/// Bouton « Changer… » avec aperçu, à poser dans un formulaire d'édition.
struct CoverField: View {
    let kind: CoverKind
    let query: String
    let current: String?
    let onChoose: (String?) -> Void
    @ViewState var open = false

    var body: some View {
        HStack(spacing: 12) {
            RemoteArtwork(url: current, fallback: query)
                .frame(width: 44, height: 44)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(kind == .radio ? "Logo" : (kind == .album ? "Pochette" : "Image")).font(.headline)
                Text(current == nil ? "Aucune image" : "Image personnalisée possible")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button { open = true } label: { Label("Chercher sur le web…", systemImage: "globe") }
            Button {
                if let file = CoverSearch.pickFile() { onChoose(file) }
            } label: { Label("Fichier…", systemImage: "folder") }
        }
        .sheet(isPresented: $open) {
            CoverChooser(kind: kind, query: query, current: current, onChoose: onChoose)
        }
    }
}

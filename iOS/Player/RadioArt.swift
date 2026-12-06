import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

/// Logos de radios trouvés en ligne : l'annuaire des radios (radio-browser.info), puis l'annuaire
/// Apple Podcasts, où les radios publient leurs émissions avec leur logo en grand.
enum RadioArt {
    static func candidates(_ query: String) async -> [CoverCandidate] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return [] }
        async let radios = RadioBrowser.search(q)
        async let podcasts = PodcastArt.apple(q)
        var out: [CoverCandidate] = (await radios).compactMap { r in
            r.favicon.isEmpty ? nil : CoverCandidate(image: r.favicon, thumb: r.favicon, source: "Annuaire des radios",
                                                     title: r.name, artist: "", year: "")
        }
        out += await podcasts
        var seen = Set<String>()
        return out.filter { seen.insert($0.image).inserted }
    }

    /// Lit une image choisie dans l'app Fichiers et la range dans les pochettes personnelles de Player.
    static func store(file url: URL) -> String? {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else { return nil }
        return PodcastArt.store(data)
    }
}

/// « Changer le logo » d'une radio : propositions en ligne, photothèque, app Fichiers, ou sans logo.
struct RadioLogoPicker: View {
    let station: Station
    /// L'image choisie (nil : revenir aux initiales de la radio).
    let onChoose: (String?) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var candidates: [CoverCandidate]?
    @State private var query = ""
    @State private var photo: PhotosPickerItem?
    @State private var importing = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 14) {
                        StationLogo(station: station, size: 64)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(station.cleanTitle).font(.headline).lineLimit(2)
                            Text(station.image.isEmpty ? "Pas encore de logo" : "Logo actuel")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    HStack(spacing: 10) {
                        PhotosPicker(selection: $photo, matching: .images) {
                            Label("Photothèque", systemImage: "photo.on.rectangle").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        Button { importing = true } label: {
                            Label("Fichiers", systemImage: "folder").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                    }
                    if !station.image.isEmpty {
                        Button(role: .destructive) {
                            onChoose(nil)
                            dismiss()
                        } label: {
                            Label("Retirer le logo", systemImage: "xmark.circle").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                    }
                    if let error {
                        Label(error, systemImage: "exclamationmark.triangle.fill").font(.footnote).foregroundStyle(.orange)
                    }
                    if let candidates {
                        if candidates.isEmpty {
                            Text("Aucun logo trouvé. Essaie une autre recherche, par exemple le nom court de la radio.")
                                .font(.subheadline).foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity).padding(.top, 30).multilineTextAlignment(.center)
                        }
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 14)], spacing: 18) {
                            ForEach(candidates) { c in
                                Button {
                                    onChoose(c.image)
                                    dismiss()
                                } label: {
                                    VStack(alignment: .leading, spacing: 4) {
                                        GeometryReader { geo in
                                            CoverImage(url: c.thumb, size: geo.size.width, corner: 12, placeholder: "dot.radiowaves.left.and.right")
                                        }
                                        .aspectRatio(1, contentMode: .fit)
                                        Text(c.title).font(.caption.weight(.semibold)).lineLimit(1)
                                        Text(c.source).font(.caption2.weight(.bold)).foregroundStyle(Color.accentColor).lineLimit(1)
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    } else {
                        ProgressView("Recherche des logos…").frame(maxWidth: .infinity).padding(.top, 40)
                    }
                }
                .padding(20)
            }
            .searchable(text: $query, prompt: "Nom de la radio")
            .onSubmit(of: .search) { Task { await search(query) } }
            .navigationTitle("Changer le logo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } } }
            .task { await search(station.cleanTitle) }
            .onChange(of: photo) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self), let file = PodcastArt.store(data) {
                        onChoose(file)
                        dismiss()
                    } else {
                        error = "Cette image n'a pas pu être lue.".loc
                    }
                }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.image]) { result in
                guard case .success(let url) = result else { return }
                if let file = RadioArt.store(file: url) {
                    onChoose(file)
                    dismiss()
                } else {
                    error = "Cette image n'a pas pu être lue.".loc
                }
            }
        }
    }

    private func search(_ text: String) async {
        let q = text.trimmingCharacters(in: .whitespaces)
        candidates = nil
        candidates = await RadioArt.candidates(q.isEmpty ? station.cleanTitle : q)
    }
}

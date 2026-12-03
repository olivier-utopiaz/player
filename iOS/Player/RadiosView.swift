import SwiftUI
import UniformTypeIdentifiers

/// Types de fichiers acceptés à l'import : playlists de VLC, de Player Mac et M3U.
let playlistTypes: [UTType] = {
    var types = ["xspf", "m3u", "m3u8"].compactMap { UTType(filenameExtension: $0) }
    types += [.m3uPlaylist, .xml, .plainText]
    return types
}()

/// Mes radios : favoris, puis chaque catégorie, avec une recherche.
struct RadiosView: View {
    @EnvironmentObject private var store: StationStore
    @EnvironmentObject private var engine: AudioEngine
    @State private var filter = ""
    @State private var editing: Station?
    @State private var adding = false
    @State private var importing = false

    private var filtered: [Station] {
        let q = filter.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return store.stations }
        return store.stations.filter {
            $0.title.localizedCaseInsensitiveContains(q) || $0.group.localizedCaseInsensitiveContains(q)
                || $0.style.localizedCaseInsensitiveContains(q)
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if store.stations.isEmpty {
                    EmptyRadios(importing: $importing, adding: $adding)
                } else {
                    list
                }
            }
            .navigationTitle("Radios")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button { adding = true } label: { Label("Ajouter une radio", systemImage: "plus") }
                        Button { importing = true } label: { Label("Importer une playlist", systemImage: "square.and.arrow.down") }
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Ajouter")
                }
            }
            .sheet(isPresented: $adding) { StationEditor(original: nil) }
            .sheet(item: $editing) { StationEditor(original: $0) }
            .fileImporter(isPresented: $importing, allowedContentTypes: playlistTypes, allowsMultipleSelection: true) { result in
                if case .success(let urls) = result { store.importFiles(urls) }
            }
        }
    }

    private var list: some View {
        List {
            if filter.isEmpty, !store.favoriteStations.isEmpty {
                Section("Favoris") {
                    ForEach(store.favoriteStations) { row($0) }
                }
            }
            ForEach(store.groups, id: \.self) { group in
                let items = filtered.filter { $0.group == group }
                if !items.isEmpty {
                    Section(group) {
                        ForEach(items) { row($0) }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .searchable(text: $filter, prompt: "Filtrer mes radios")
    }

    private func row(_ s: Station) -> some View {
        StationRow(station: s, playing: engine.current?.id == s.url && engine.isPlaying)
            .contentShape(Rectangle())
            .onTapGesture { engine.play(s) }
            .swipeActions(edge: .leading) {
                Button { store.toggleFavorite(s) } label: {
                    Label(store.isFavorite(s) ? "Retirer" : "Favori", systemImage: store.isFavorite(s) ? "star.slash" : "star")
                }
                .tint(.yellow)
            }
            .swipeActions(edge: .trailing) {
                Button(role: .destructive) { store.delete(s) } label: { Label("Supprimer", systemImage: "trash") }
                Button { editing = s } label: { Label("Modifier", systemImage: "pencil") }.tint(.gray)
            }
            .contextMenu {
                Button { store.toggleFavorite(s) } label: {
                    Label(store.isFavorite(s) ? "Retirer des favoris" : "Ajouter aux favoris", systemImage: "star")
                }
                Button { editing = s } label: { Label("Modifier", systemImage: "pencil") }
                Button(role: .destructive) { store.delete(s) } label: { Label("Supprimer", systemImage: "trash") }
            }
    }
}

struct StationRow: View {
    let station: Station
    var playing = false

    var body: some View {
        HStack(spacing: 12) {
            StationLogo(station: station, size: 48)
            VStack(alignment: .leading, spacing: 2) {
                Text(station.cleanTitle).font(.body.weight(.medium)).lineLimit(1)
                if !station.style.isEmpty {
                    Text(station.style).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            if playing {
                Image(systemName: "waveform").foregroundStyle(.tint).symbolEffect(.variableColor.iterative)
            }
        }
        .padding(.vertical, 2)
    }
}

/// Premier lancement : la liste est vide, on explique comment la remplir.
struct EmptyRadios: View {
    @Binding var importing: Bool
    @Binding var adding: Bool

    var body: some View {
        ContentUnavailableView {
            Label("Aucune radio pour l'instant", systemImage: "dot.radiowaves.left.and.right")
        } description: {
            Text("Cherche parmi plus de 50 000 radios dans l'onglet Rechercher, importe la playlist de Player Mac ou de VLC (.xspf, .m3u), ou ajoute une webradio avec son adresse.")
        } actions: {
            Button { importing = true } label: { Label("Importer une playlist", systemImage: "square.and.arrow.down") }
                .buttonStyle(.borderedProminent)
            Button { adding = true } label: { Label("Ajouter une radio", systemImage: "plus") }
        }
    }
}

/// Ajouter ou modifier une radio.
struct StationEditor: View {
    let original: Station?
    @EnvironmentObject private var store: StationStore
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var url = ""
    @State private var group = ""
    @State private var style = ""
    @State private var image = ""

    private var valid: Bool {
        !title.trimmingCharacters(in: .whitespaces).isEmpty
            && (url.hasPrefix("http://") || url.hasPrefix("https://"))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Spacer()
                        StationLogo(station: Station(title: title.isEmpty ? "?" : title, url: url, group: group, style: style, image: image), size: 88)
                        Spacer()
                    }
                    .listRowBackground(Color.clear)
                }
                Section("Radio") {
                    TextField("Nom", text: $title)
                    TextField("Adresse du flux (https://…)", text: $url)
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                }
                Section {
                    TextField("Catégorie (ex. FIP, Hip-Hop, Angleterre)", text: $group)
                    TextField("Style (facultatif)", text: $style)
                } header: {
                    Text("Classement")
                } footer: {
                    if !store.groups.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack {
                                ForEach(store.groups, id: \.self) { g in
                                    Button(g) { group = g }.buttonStyle(.bordered).controlSize(.small)
                                }
                            }
                        }
                    }
                }
                Section {
                    TextField("Adresse du logo (https://…)", text: $image)
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                } header: {
                    Text("Logo")
                } footer: {
                    Text("Facultatif. Sans logo, Player affiche les initiales de la radio.")
                }
            }
            .navigationTitle(original == nil ? "Nouvelle radio" : "Modifier")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer") {
                        let s = Station(title: title.trimmingCharacters(in: .whitespaces),
                                        url: url.trimmingCharacters(in: .whitespaces),
                                        group: group.trimmingCharacters(in: .whitespaces).isEmpty ? "Mes ajouts" : group.trimmingCharacters(in: .whitespaces),
                                        style: style.trimmingCharacters(in: .whitespaces),
                                        image: image.trimmingCharacters(in: .whitespaces))
                        if let original { store.update(original, with: s) } else { store.add(s) }
                        dismiss()
                    }
                    .disabled(!valid)
                }
            }
            .onAppear {
                guard let o = original else { return }
                title = o.title; url = o.url; group = o.group; style = o.style; image = o.image
            }
        }
    }
}

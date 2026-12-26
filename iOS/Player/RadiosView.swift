import SwiftUI
import UniformTypeIdentifiers

/// File types accepted for import: playlists from VLC, Player for Mac and M3U.
let playlistTypes: [UTType] = {
    var types = ["xspf", "m3u", "m3u8"].compactMap { UTType(filenameExtension: $0) }
    types += [.m3uPlaylist, .xml, .plainText]
    return types
}()

/// My stations: favorites, then each category, with a search.
struct RadiosView: View {
    @EnvironmentObject private var store: StationStore
    @EnvironmentObject private var engine: AudioEngine
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Bumped each time a favorite is added or removed here, for the haptic tick.
    @State private var favoriteToggles = 0
    @State private var filter = ""
    @State private var editing: Station?
    @State private var adding = false
    @State private var searching = false
    @State private var importing = false
    @State private var editingFavorites = false
    @State private var logoFor: Station?
    @AppStorage("radios-layout") private var layout = "liste"
    @ObservedObject private var router = AppRouter.shared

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
                } else if layout == "grille" {
                    grid
                } else {
                    list
                }
            }
            .navigationTitle("Radios")
            .sensoryFeedback(.selection, trigger: favoriteToggles)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { SettingsButton() }
                if !store.stations.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { withAnimation(reduceMotion ? nil : .default) { layout = layout == "grille" ? "liste" : "grille" } } label: {
                            Image(systemName: layout == "grille" ? "list.bullet" : "square.grid.2x2")
                        }
                        .accessibilityLabel(layout == "grille" ? "Afficher en liste" : "Afficher en grille")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button { searching = true } label: { Label("Chercher une radio", systemImage: "magnifyingglass") }
                        Button { adding = true } label: { Label("Ajouter une radio à la main…", systemImage: "plus") }
                        Button { importing = true } label: { Label("Importer une playlist", systemImage: "square.and.arrow.down") }
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Ajouter")
                }
            }
            .sheet(isPresented: $searching) { SearchView(inSheet: true) }
            .sheet(isPresented: $adding) { StationEditor(original: nil) }
            .sheet(isPresented: $editingFavorites) { FavoritesEditor() }
            .sheet(item: $editing) { StationEditor(original: $0) }
            .sheet(item: $logoFor) { s in
                RadioLogoPicker(station: s) { image in
                    var changed = s
                    changed.image = image ?? ""
                    store.update(s, with: changed)
                }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: playlistTypes, allowsMultipleSelection: true) { result in
                if case .success(let urls) = result { store.importFiles(urls) }
            }
            .onChange(of: router.pending, initial: true) { _, _ in
                if router.take(.importRadios) { importing = true }
            }
        }
    }

    private var list: some View {
        List {
            if filter.isEmpty, !store.favoriteStations.isEmpty {
                Section {
                    favoritesScroller
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                } header: {
                    HStack {
                        Text("Favoris")
                        Spacer()
                        Button("Organiser") { editingFavorites = true }.font(.subheadline).textCase(nil)
                    }
                }
            }
            ForEach(store.displayGroups, id: \.self) { group in
                let items = filtered.filter { $0.group == group }
                if !items.isEmpty {
                    Section(group.loc) {
                        ForEach(items) { row($0) }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .searchable(text: $filter, prompt: "Filtrer mes radios")
    }

    /// Favorites as large scrolling thumbnails.
    private var favoritesScroller: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            // Not lazy: a LazyHStack takes the height of its first tile, and cuts the names on two lines.
            HStack(alignment: .top, spacing: 14) {
                ForEach(store.favoriteStations) { s in
                    // A Menu rather than a .contextMenu: in list mode all the tiles share one List row,
                    // and the row would open the menu of another station than the one held.
                    Menu {
                        Button { store.toggleFavorite(s); favoriteToggles += 1 } label: { Label("Retirer des favoris", systemImage: "star.slash") }
                        Button { logoFor = s } label: { Label("Changer le logo", systemImage: "photo") }
                        Button { editing = s } label: { Label("Modifier", systemImage: "pencil") }
                    } label: {
                        FavoriteTile(station: s, playing: engine.current?.id == s.url && engine.isPlaying)
                            .foregroundStyle(.primary)
                    } primaryAction: {
                        engine.play(s)
                    }
                    .menuStyle(.button)
                    .buttonStyle(RowPressStyle())
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 4)
        }
    }

    /// Grid mode: logos in columns, category by category.
    private var grid: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 22) {
                if filter.isEmpty, !store.favoriteStations.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("Favoris").font(.title3.weight(.bold))
                            Spacer()
                            Button("Organiser") { editingFavorites = true }.font(.subheadline)
                        }
                        .padding(.horizontal, 16)
                        favoritesScroller
                    }
                }
                ForEach(store.displayGroups, id: \.self) { group in
                    let items = filtered.filter { $0.group == group }
                    if !items.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(group.loc).font(.title3.weight(.bold)).padding(.horizontal, 16)
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 14, alignment: .topLeading)], spacing: 16) {
                                ForEach(items) { s in
                                    FavoriteTile(station: s, playing: engine.current?.id == s.url && engine.isPlaying)
                                        .tappableRow { engine.play(s) }
                                        .contextMenu { menu(s) }
                                }
                            }
                            .padding(.horizontal, 16)
                        }
                    }
                }
            }
            .padding(.vertical, 8)
        }
        .searchable(text: $filter, prompt: "Filtrer mes radios")
    }

    @ViewBuilder private func menu(_ s: Station) -> some View {
        Button { store.toggleFavorite(s); favoriteToggles += 1 } label: {
            Label(store.isFavorite(s) ? "Retirer des favoris" : "Ajouter aux favoris", systemImage: store.isFavorite(s) ? "star.slash" : "star")
        }
        Button { logoFor = s } label: { Label("Changer le logo", systemImage: "photo") }
        Button { editing = s } label: { Label("Modifier", systemImage: "pencil") }
        Button(role: .destructive) { store.delete(s) } label: { Label("Supprimer", systemImage: "trash") }
    }

    private func row(_ s: Station) -> some View {
        StationRow(station: s, playing: engine.current?.id == s.url && engine.isPlaying)
            .tappableRow { engine.play(s) }
            .swipeActions(edge: .leading) {
                Button { store.toggleFavorite(s); favoriteToggles += 1 } label: {
                    Label(store.isFavorite(s) ? "Retirer" : "Favori", systemImage: store.isFavorite(s) ? "star.slash" : "star")
                }
                .tint(.yellow)
            }
            .swipeActions(edge: .trailing) {
                Button(role: .destructive) { store.delete(s) } label: { Label("Supprimer", systemImage: "trash") }
                Button { editing = s } label: { Label("Modifier", systemImage: "pencil") }.tint(.gray)
            }
            .contextMenu {
                Button { store.toggleFavorite(s); favoriteToggles += 1 } label: {
                    Label(store.isFavorite(s) ? "Retirer des favoris" : "Ajouter aux favoris", systemImage: "star")
                }
                Button { logoFor = s } label: { Label("Changer le logo", systemImage: "photo") }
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

/// Empty list (default selection removed): we explain how to fill it.
struct EmptyRadios: View {
    @Binding var importing: Bool
    @Binding var adding: Bool

    var body: some View {
        ContentUnavailableView {
            Label("Aucune radio pour l'instant", systemImage: "dot.radiowaves.left.and.right")
        } description: {
            Text("Cherche parmi plus de 50 000 radios dans l'onglet Rechercher, importe la playlist de Player Mac ou de VLC (.xspf, .m3u), ou ajoute une webradio avec son adresse.")
        } actions: {
            Button { importing = true } label: { Label("Importer une playlist", systemImage: "square.and.arrow.down") }
                .buttonStyle(.borderedProminent)
            Button { adding = true } label: { Label("Ajouter une radio", systemImage: "plus") }
        }
    }
}

/// Add or edit a radio station.
struct StationEditor: View {
    let original: Station?
    @EnvironmentObject private var store: StationStore
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var url = ""
    @State private var group = ""
    @State private var style = ""
    @State private var image = ""
    @State private var choosingLogo = false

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
                                ForEach(store.displayGroups, id: \.self) { g in
                                    Button(g) { group = g }.buttonStyle(.bordered).controlSize(.small)
                                }
                            }
                        }
                    }
                }
                Section {
                    Button { choosingLogo = true } label: {
                        Label("Chercher un logo…", systemImage: "magnifyingglass")
                    }
                    .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
                    TextField("Adresse du logo (https://…)", text: $image)
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                } header: {
                    Text("Logo")
                } footer: {
                    Text("Facultatif : cherche‑le en ligne, prends une image de ta photothèque ou de Fichiers, ou colle son adresse. Sans logo, Player affiche les initiales de la radio.")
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
            .sheet(isPresented: $choosingLogo) {
                RadioLogoPicker(station: Station(title: title, url: url, group: group, style: style, image: image)) { image = $0 ?? "" }
            }
            .onAppear {
                guard let o = original else { return }
                title = o.title; url = o.url; group = o.group; style = o.style; image = o.image
            }
        }
    }
}


/// A favorite station: large logo, name, and a wave when it is playing.
struct FavoriteTile: View {
    let station: Station
    var playing = false

    var body: some View {
        VStack(spacing: 6) {
            StationLogo(station: station, size: 96)
                .overlay(alignment: .bottomTrailing) {
                    if playing {
                        Image(systemName: "waveform")
                            .font(.caption.weight(.bold))
                            .padding(5)
                            .background(.ultraThinMaterial, in: Circle())
                            .symbolEffect(.variableColor.iterative)
                            .padding(5)
                    }
                }
                .shadow(color: .black.opacity(0.12), radius: 6, y: 3)
            Text(station.cleanTitle).font(.caption.weight(.medium)).lineLimit(2)
                .multilineTextAlignment(.center)
                .frame(width: 96)
        }
        .contentShape(Rectangle())
    }
}

/// Organize favorites: drag to change the order, swipe to remove.
struct FavoritesEditor: View {
    @EnvironmentObject private var store: StationStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(store.favoriteStations) { s in
                        HStack(spacing: 12) {
                            StationLogo(station: s, size: 40)
                            Text(s.cleanTitle)
                        }
                    }
                    .onMove { store.moveFavorites(from: $0, to: $1) }
                    .onDelete { store.removeFavorites(at: $0) }
                } footer: {
                    Text("Glisse une radio pour changer l'ordre. L'ordre des favoris est aussi celui proposé à Siri et au réveil.")
                }
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Mes favoris")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("OK") { dismiss() } } }
            .overlay {
                if store.favoriteStations.isEmpty {
                    ContentUnavailableView("Aucun favori", systemImage: "star",
                                           description: Text("Balaye une radio vers la droite, ou touche l'étoile dans le grand lecteur."))
                }
            }
        }
    }
}

import SwiftUI

enum StationFilter: Hashable {
    case all, favorites, group(String)
}

struct StationGrid: View {
    @EnvironmentObject private var store: StationStore
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var ui: UIState
    let filter: StationFilter
    private let columns = [GridItem(.adaptive(minimum: 150, maximum: 210), spacing: 20)]

    var body: some View {
        let list = visible
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                if let e = store.loadError ?? store.saveError { Notice(text: e, symbol: "exclamationmark.triangle") }
                if list.isEmpty && store.loadError == nil {
                    if filter == .favorites {
                        Notice(text: "Pas encore de favoris. Survole une radio et clique sur l'étoile, ou fais un clic droit.", symbol: "star")
                    } else {
                        Notice(text: "Aucune station ici.", symbol: "radio")
                    }
                }
                ForEach(store.displayGroups.filter { g in list.contains { $0.group == g } }, id: \.self) { g in
                    if filter != .group(g) { SectionTitle(text: g, big: true) }
                    ForEach(store.styles(in: g, among: list), id: \.self) { style in
                        if !style.isEmpty { SectionTitle(text: style) }
                        LazyVGrid(columns: columns, alignment: .leading, spacing: 22) {
                            ForEach(list.filter { $0.group == g && $0.style == style }) { StationTile(station: $0) }
                        }
                    }
                }
                if filter != .favorites {
                    HStack(spacing: 14) {
                        Button { ui.sheet = .searchRadio("") } label: { Label("Chercher une radio dans le monde", systemImage: "globe") }
                        Button {
                            var g = "Mes ajouts"
                            if case .group(let x) = filter { g = x }
                            ui.sheet = .editStation(Station(title: "", url: "", group: g, style: "", image: ""), isNew: true)
                        } label: { Label("Ajouter à la main", systemImage: "plus") }
                    }
                    .buttonStyle(.link)
                    .padding(.top, 26)
                }
            }
            .padding(.horizontal, 26).padding(.bottom, 26).padding(.top, 4)
        }
        .id(filter)
    }

    private var visible: [Station] {
        store.stations.filter { s in
            switch filter {
            case .all: return true
            case .favorites: return settings.isFavorite(s)
            case .group(let g): return s.group == g
            }
        }
    }
}

struct StationTile: View {
    @EnvironmentObject private var engine: AudioEngine
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var ui: UIState
    let station: Station
    @ViewState var hover = false
    private var isCurrent: Bool { engine.station?.url == station.url }

    var body: some View {
        let fav = settings.isFavorite(station)
        Tile(title: station.cleanTitle, subtitle: station.style.isEmpty ? station.group.loc : station.style,
             highlighted: isCurrent, playing: isCurrent && engine.isPlaying, loading: isCurrent && engine.isLoading,
             hover: hover) {
            StationArtwork(station: station)
        } accessory: {
            if hover || fav { StarBadge(on: fav) { settings.toggleFavorite(station) } }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            if isCurrent && engine.isPlaying { engine.stop() } else { engine.play(station: station) }
        }
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hover = h } }
        .help("Écouter \(station.cleanTitle)")
        .contextMenu {
            Button(isCurrent && engine.isPlaying ? "Arrêter" : "Écouter") {
                if isCurrent && engine.isPlaying { engine.stop() } else { engine.play(station: station) }
            }
            Button(fav ? "Retirer des favoris" : "Ajouter aux favoris") { settings.toggleFavorite(station) }
            Button("Modifier…") { ui.sheet = .editStation(station, isNew: false) }
            ShareLink(item: "📻 \(station.cleanTitle) : \(station.url)") { Label("Partager…", systemImage: "square.and.arrow.up") }
            Divider()
            Button("Supprimer…", role: .destructive) { ui.stationToDelete = station }
        }
    }
}

// MARK: - Add or edit a radio station

struct StationEditor: View {
    @EnvironmentObject private var store: StationStore
    @EnvironmentObject private var engine: AudioEngine
    @EnvironmentObject private var ui: UIState
    @Environment(\.dismiss) private var dismiss
    let original: Station
    let isNew: Bool
    @ViewState var title: String
    @ViewState var url: String
    @ViewState var group: String
    @ViewState var style: String
    @ViewState var image: String

    init(original: Station, isNew: Bool) {
        self.original = original
        self.isNew = isNew
        _title = ViewState(wrappedValue: original.title)
        _url = ViewState(wrappedValue: original.url)
        _group = ViewState(wrappedValue: original.group.isEmpty ? "Mes ajouts" : original.group)
        _style = ViewState(wrappedValue: original.style)
        _image = ViewState(wrappedValue: original.image)
    }

    private var draft: Station {
        Station(title: title.trimmingCharacters(in: .whitespaces), url: url.trimmingCharacters(in: .whitespaces),
                group: group.trimmingCharacters(in: .whitespaces), style: style.trimmingCharacters(in: .whitespaces),
                image: image.trimmingCharacters(in: .whitespaces))
    }

    private var valid: Bool {
        !draft.title.isEmpty && !draft.group.isEmpty && URL(string: draft.url)?.scheme?.hasPrefix("http") == true
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 16) {
                StationArtwork(station: draft)
                    .id(draft.image)
                    .frame(width: 84, height: 84)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .shadow(color: .black.opacity(0.2), radius: 6, y: 3)
                VStack(alignment: .leading, spacing: 4) {
                    Text(isNew ? "Nouvelle radio" : "Modifier la radio").font(.title2.bold())
                    Text("Enregistrée dans \(Paths.playlist.lastPathComponent) et .m3u, donc aussi visible dans VLC.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(22)

            Form {
                TextField("Nom", text: $title, prompt: Text("Ex. Hot 97"))
                TextField("Adresse du flux", text: $url, prompt: Text("https://…/stream.mp3, .aac, .m3u8 ou .pls"))
                HStack {
                    TextField("Catégorie ou pays", text: $group)
                    Menu {
                        ForEach(store.displayGroups, id: \.self) { g in Button(g) { group = g } }
                    } label: { Image(systemName: "chevron.up.chevron.down") }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                }
                TextField("Style (facultatif)", text: $style, prompt: Text("Ex. Hip-hop, Soul, Classique"))
                CoverField(kind: .radio, query: title.isEmpty ? url : title, current: image.isEmpty ? nil : image) { image = $0 ?? "" }
                TextField("Adresse du logo", text: $image, prompt: Text("https://… (facultatif)"))
            }
            .formStyle(.grouped)
            .scrollDisabled(true)

            HStack {
                if !isNew {
                    Button("Supprimer…", role: .destructive) { dismiss(); ui.stationToDelete = original }
                }
                Button { engine.play(station: draft) } label: { Label("Tester", systemImage: "play.fill") }
                    .disabled(!valid)
                Spacer()
                Button("Annuler") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(isNew ? "Ajouter" : "Enregistrer") {
                    if isNew { store.add(draft) } else { store.update(original, with: draft) }
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!valid)
            }
            .padding(.horizontal, 22).padding(.bottom, 20)
        }
        .frame(width: 560, height: 580)
    }
}

// MARK: - Find a radio station worldwide

struct RadioSearchView: View {
    @EnvironmentObject private var store: StationStore
    @EnvironmentObject private var engine: AudioEngine
    @Environment(\.dismiss) private var dismiss
    @ViewState var query: String
    @ViewState var results: [RadioResult] = []
    @ViewState var searching = false
    @ViewState var searched = false
    @ViewState var editing: Station? = nil

    init(initialQuery: String) {
        _query = ViewState(wrappedValue: initialQuery)
    }

    var body: some View {
        Group {
            if let s = editing {
                StationEditor(original: s, isNew: true)
            } else {
                searchBody
            }
        }
    }

    private var searchBody: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Chercher une radio").font(.title2.bold())
                Spacer()
                Button("Fermer") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 22).padding(.top, 20)
            Text("Plus de 50 000 radios du monde entier, par nom, ville ou style (jazz, zouk, hip-hop…).")
                .font(.callout).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 22).padding(.top, 4)
            HStack {
                TextField("Nom, ville ou style", text: $query)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { Task { await search() } }
                Button("Chercher") { Task { await search() } }
                    .keyboardShortcut(.defaultAction)
                    .disabled(query.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(22)

            ZStack {
                List(results) { r in
                    HStack(spacing: 12) {
                        RemoteArtwork(url: r.favicon.isEmpty ? nil : r.favicon, fallback: r.name)
                            .frame(width: 44, height: 44)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(r.name).font(.headline).lineLimit(1)
                            Text(r.details).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer()
                        IconButton(symbol: engine.current?.streamURL == r.url && engine.isPlaying ? "stop.fill" : "play.fill",
                                   size: 13, help: "Écouter") {
                            if engine.current?.streamURL == r.url && engine.isPlaying { engine.stop() } else { engine.play(station: r.station) }
                        }
                        if store.stations.contains(where: { $0.url == r.url }) {
                            Label("Déjà ajoutée", systemImage: "checkmark").labelStyle(.iconOnly).foregroundStyle(.green)
                                .frame(width: 70)
                        } else {
                            Button("Ajouter") { editing = r.station }.frame(width: 70)
                        }
                    }
                    .padding(.vertical, 3)
                }
                .scrollContentBackground(.hidden)
                if searching { ProgressView() }
                else if searched && results.isEmpty { Notice(text: "Aucune radio trouvée.", symbol: "magnifyingglass") }
            }
        }
        .frame(width: 640, height: 600)
        .task { if !query.isEmpty && !searched { await search() } }
    }

    private func search() async {
        searching = true
        results = await RadioBrowser.search(query)
        searching = false
        searched = true
    }
}

import SwiftUI

/// Search in the worldwide radio-browser.info directory: listen, then add to my stations.
struct SearchView: View {
    /// Opened from the + menu of the Radios tab: an OK button closes it, in place of the settings button.
    var inSheet = false
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: StationStore
    @EnvironmentObject private var engine: AudioEngine
    @State private var query = ""
    @State private var results: [RadioResult] = []
    @State private var searching = false
    @State private var searched = false

    private let suggestions = ["FIP", "Jazz", "Hip-Hop", "Reggae", "Soul", "Rock", "Classique", "Electro", "Lo-fi", "France Inter", "Actualité", "Sport"]
    /// Search text of an idea when its name finds little: few stations are named or tagged "actualité".
    private let searchTexts = ["Actualité": "Info"]

    var body: some View {
        NavigationStack {
            Group {
                if searching && results.isEmpty {
                    ProgressView("Recherche…").frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if results.isEmpty {
                    if searched {
                        ContentUnavailableView.search(text: query)
                    } else {
                        suggestionsView
                    }
                } else {
                    List(results) { r in resultRow(r) }
                        .listStyle(.plain)
                }
            }
            .navigationTitle(inSheet ? "Chercher une radio" : "Rechercher")
            .navigationBarTitleDisplayMode(inSheet ? .inline : .automatic)
            .toolbar {
                if inSheet {
                    ToolbarItem(placement: .confirmationAction) { Button("OK") { dismiss() } }
                } else {
                    ToolbarItem(placement: .topBarLeading) { SettingsButton() }
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Nom, ville ou style")
            .modifier(KeepsToolbarWhileSearching(enabled: inSheet))
            .onSubmit(of: .search) { run() }
            .onChange(of: query) { _, q in if q.isEmpty { results = []; searched = false } }
        }
    }

    private var suggestionsView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Plus de 50 000 radios du monde entier, grâce à l'annuaire libre radio-browser.info.")
                    .font(.subheadline).foregroundStyle(.secondary)
                Text("Idées").font(.headline)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 10)], spacing: 10) {
                    ForEach(suggestions, id: \.self) { s in
                        Button { query = searchTexts[s] ?? s; run() } label: {
                            Text(s).font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity, minHeight: 54)
                                .foregroundStyle(.white)
                                .background(StationLogo.tint(for: s).gradient, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding()
        }
    }

    private func resultRow(_ r: RadioResult) -> some View {
        let s = r.station
        let added = store.contains(s.url)
        return HStack(spacing: 12) {
            StationLogo(station: s, size: 48)
            VStack(alignment: .leading, spacing: 2) {
                Text(r.name).font(.body.weight(.medium)).lineLimit(1)
                Text(r.details).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            if engine.current?.id == s.url && engine.isPlaying {
                Image(systemName: "waveform").foregroundStyle(.tint).symbolEffect(.variableColor.iterative)
            }
            Button {
                if !added { store.add(s) }
            } label: {
                Image(systemName: added ? "checkmark.circle.fill" : "plus.circle")
                    .font(.title2)
                    .foregroundStyle(added ? Color.green : Color.accentColor)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(added ? "Déjà dans mes radios" : "Ajouter à mes radios")
        }
        .contentShape(Rectangle())
        .onTapGesture { engine.play(s) }
    }

    private func run() {
        let q = query
        guard !q.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        searching = true
        Task {
            let found = await RadioBrowser.search(q)
            guard q == query else { return }
            results = found
            searching = false
            searched = true
        }
    }
}

/// Keeps the navigation bar, and so the OK button of the sheet, on screen while a search is typed.
private struct KeepsToolbarWhileSearching: ViewModifier {
    let enabled: Bool

    func body(content: Content) -> some View {
        if #available(iOS 17.1, *) {
            content.searchPresentationToolbarBehavior(enabled ? .avoidHidingContent : .automatic)
        } else {
            content
        }
    }
}

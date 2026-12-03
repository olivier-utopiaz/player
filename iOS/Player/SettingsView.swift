import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var store: StationStore
    @EnvironmentObject private var plex: PlexLibrary
    @EnvironmentObject private var downloads: Downloads
    @State private var importing = false
    @State private var confirmClear = false
    @State private var showAlarm = false
    @ObservedObject private var alarm = AlarmClock.shared

    private var version: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        return "\(v) bêta"
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button { importing = true } label: { Label("Importer une playlist", systemImage: "square.and.arrow.down") }
                    if !store.stations.isEmpty {
                        ShareLink(item: StationStore.file, preview: SharePreview("Mes radios", image: Image(systemName: "dot.radiowaves.left.and.right"))) {
                            Label("Exporter mes radios", systemImage: "square.and.arrow.up")
                        }
                    }
                } header: {
                    Text("Mes radios")
                } footer: {
                    Text("Tes radios et tes podcasts sont enregistrés dans Fichiers › Sur mon iPhone › Player, au même format que Player Mac et VLC. Pour récupérer ceux de ton Mac, envoie‑toi le fichier .xspf (Musique › Radios) ou .opml (Musique › Podcasts) par AirDrop ou iCloud Drive, puis importe‑le.")
                }

                Section {
                    Button { showAlarm = true } label: {
                        LabeledContent {
                            Text(alarm.settings.enabled ? (alarm.nextFireText ?? "Activé") : "Désactivé")
                        } label: {
                            Label("Réveil en musique", systemImage: "alarm")
                        }
                    }
                    .foregroundStyle(.primary)
                } header: {
                    Text("Réveil et minuteur")
                } footer: {
                    Text("Le minuteur (lune) se règle depuis le grand lecteur : il arrête la lecture au bout de quelques minutes ou à la fin de l'épisode, avec un fondu.")
                }

                Section("Plex") {
                    if plex.isSignedIn {
                        LabeledContent("Serveur", value: plex.serverName.isEmpty ? "Recherche…" : plex.serverName)
                        Button(role: .destructive) { plex.signOut() } label: { Label("Se déconnecter de Plex", systemImage: "rectangle.portrait.and.arrow.right") }
                    } else {
                        Button { Task { await plex.signIn() } } label: { Label("Se connecter à Plex", systemImage: "link") }
                    }
                }

                Section {
                    LabeledContent("Place utilisée", value: ByteCountFormatter.string(fromByteCount: downloads.totalSize, countStyle: .file))
                    if !downloads.files.isEmpty {
                        Button(role: .destructive) { confirmClear = true } label: { Label("Tout supprimer de l'iPhone", systemImage: "trash") }
                    }
                } header: {
                    Text("Écoute hors ligne")
                } footer: {
                    Text("Les albums et épisodes téléchargés restent dans l'iPhone, sans réseau. Ils ne sont pas sauvegardés dans iCloud.")
                }

                Section("Player") {
                    Link(destination: Links.github) { Label("Le projet sur GitHub", systemImage: "chevron.left.forwardslash.chevron.right") }
                    Link(destination: Links.issues) { Label("Signaler un bug", systemImage: "ladybug") }
                    Link(destination: Links.discord) { Label("Partager une idée sur Discord", systemImage: "bubble.left.and.bubble.right") }
                }

                Section {
                    LabeledContent("Version", value: version)
                } footer: {
                    Text("Astuce : dis « Dis Siri, écoute FIP dans Player », ou retrouve les actions de Player dans l'app Raccourcis.\n\nPlayer est un logiciel libre sous licence GNU GPL v3, créé par Olivier avec Claude (Anthropic). Ni compte, ni publicité, ni statistiques.")
                }
            }
            .navigationTitle("Réglages")
            .fileImporter(isPresented: $importing, allowedContentTypes: playlistTypes, allowsMultipleSelection: true) { result in
                if case .success(let urls) = result { store.importFiles(urls) }
            }
            .sheet(isPresented: $showAlarm) { AlarmView() }
            .confirmationDialog("Supprimer tous les albums et épisodes téléchargés ?", isPresented: $confirmClear, titleVisibility: .visible) {
                Button("Tout supprimer", role: .destructive) { downloads.removeAll() }
            }
        }
    }
}

import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var store: StationStore
    @EnvironmentObject private var plex: PlexLibrary
    @EnvironmentObject private var downloads: Downloads
    @State private var importing = false
    @State private var confirmClear = false
    @State private var confirmStats = false
    @EnvironmentObject private var podcasts: PodcastStore
    @AppStorage("episode-alerts") private var episodeAlerts = true
    @AppStorage("replaygain") private var replayGain = true
    @AppStorage("lyrics-online") private var lyricsOnline = true
    @State private var showAlarm = false
    @ObservedObject private var alarm = AlarmClock.shared
    @ObservedObject private var equalizer = Equalizer.shared
    @Environment(\.dismiss) private var dismiss
    @State private var language = AppLanguage.saved
    private let languageAtLaunch = AppLanguage.saved

    private var version: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        #if APP_STORE
        // App Review does not accept apps presented as betas (guideline 2.2).
        return v
        #else
        return String(localized: "\(v) bêta")
        #endif
    }

    private var equalizerStatus: Text {
        guard equalizer.enabled else { return Text("Désactivé") }
        return equalizer.preset.map { Text($0.name) } ?? Text("Personnalisé")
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

                SyncSettingsSection()

                WatchSettingsSection()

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

                Section {
                    Picker("Langue de Player", selection: $language) {
                        ForEach(AppLanguage.allCases) { Text($0.label).tag($0) }
                    }
                    .onChange(of: language) { _, new in AppLanguage.save(new) }
                } header: {
                    Text("Langue")
                } footer: {
                    Text(language == languageAtLaunch
                         ? "Par défaut, Player suit la langue de l'iPhone."
                         : "La nouvelle langue s'applique quand tu rouvres Player : ferme‑le depuis le sélecteur d'apps, puis relance‑le.")
                }

                Section("Plex") {
                    if plex.isSignedIn {
                        LabeledContent("Serveur", value: plex.serverName.isEmpty ? "Recherche…".loc : plex.serverName)
                        Button(role: .destructive) { plex.signOut() } label: { Label("Se déconnecter de Plex", systemImage: "rectangle.portrait.and.arrow.right") }
                    } else {
                        Button { Task { await plex.signIn() } } label: { Label("Se connecter à Plex", systemImage: "link") }
                    }
                }

                SubsonicSettingsSection()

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

                Section {
                    Toggle(isOn: $episodeAlerts) { Label("Nouveaux épisodes", systemImage: "bell.badge") }
                    Toggle(isOn: $podcasts.autoplayNext) { Label("Enchaîner les épisodes", systemImage: "text.line.first.and.arrowtriangle.forward") }
                    Stepper(value: $podcasts.keepCount, in: 1...10) {
                        Label(podcasts.keepCount > 1 ? "\(podcasts.keepCount) épisodes gardés par podcast" : "1 épisode gardé par podcast", systemImage: "arrow.down.circle")
                    }
                } header: {
                    Text("Podcasts")
                } footer: {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("À la fin d'un épisode, Player lit le suivant non écouté du même podcast, puis un épisode d'un autre podcast de la même thématique.")
                        Text("Le téléchargement automatique s'active podcast par podcast, depuis son menu •••. Les épisodes écoutés sont retirés de l'iPhone. iOS vérifie les nouveautés quelques fois par jour, même quand Player est fermé.")
                        if episodeAlerts { NotificationHint() }
                    }
                }

                Section {
                    NavigationLink {
                        Form {
                            Section {
                                EqualizerView()
                            } footer: {
                                Text("S'applique aux albums, aux podcasts et à la plupart des radios. Certaines radios (flux HLS) ne laissent pas modifier leur son.")
                            }
                        }
                        .navigationTitle("Égaliseur")
                    } label: {
                        LabeledContent {
                            equalizerStatus
                        } label: {
                            Label("Égaliseur", systemImage: "slider.vertical.3")
                        }
                    }
                } header: {
                    Text("Son")
                }

                Section {
                    Toggle(isOn: Binding(get: { replayGain }, set: { replayGain = $0 })) {
                        Label("Volume harmonisé", systemImage: "speaker.wave.2")
                    }
                    Toggle(isOn: $lyricsOnline) {
                        Label("Paroles sur internet (LRCLIB)", systemImage: "quote.bubble")
                    }
                } header: {
                    Text("Albums")
                } footer: {
                    Text("Utilise les réglages ReplayGain de tes fichiers, quand ils en ont, pour que tous les albums sonnent au même volume. Les morceaux d'un album s'enchaînent sans blanc. Les paroles viennent d'abord d'un fichier .lrc du même nom que le morceau, puis du fichier lui-même, puis de LRCLIB : seuls l'artiste, l'album, le titre et la durée sont envoyés.")
                }

                Section {
                    Button(role: .destructive) { confirmStats = true } label: { Label("Remettre à zéro mon temps d'écoute", systemImage: "chart.bar.xaxis") }
                } header: {
                    Text("Ton écoute")
                } footer: {
                    Text("Le temps d'écoute de « Mes écoutes » et le journal des titres sont calculés et gardés dans l'iPhone uniquement.")
                }

                Section {
                    SkinGallery()
                } header: {
                    Text("Thème du lecteur")
                } footer: {
                    Text("Habille le grand lecteur. Le thème Baladeur a une molette : tourne-la pour avancer ou reculer dans le morceau.")
                }

                Section("Player") {
                    Button {
                        dismiss()
                        AppRouter.shared.replayWelcome()
                    } label: { Label("Revoir l'accueil", systemImage: "hand.wave") }
                    NavigationLink { CopyrightNotice() } label: {
                        // Same accent color as the other rows of this section.
                        Label("Droits d'auteur et utilisation", systemImage: "c.circle").foregroundStyle(Color.accentColor)
                    }
                    Link(destination: Links.github) { Label("Le projet sur GitHub", systemImage: "chevron.left.forwardslash.chevron.right") }
                    Link(destination: Links.issues) { Label("Signaler un bug", systemImage: "ladybug") }
                    Link(destination: Links.discord) { Label("Partager une idée sur Discord", systemImage: "bubble.left.and.bubble.right") }
                    Link(destination: Links.privacy) { Label("Politique de confidentialité", systemImage: "hand.raised") }
                }

                // CarPlay only exists on the iPhone.
                if UIDevice.current.userInterfaceIdiom == .phone {
                    Section {
                        DrivingNoticeText().font(.subheadline)
                        Link(destination: Links.drivingTerms) { Label("Lire les conditions d'utilisation", systemImage: "doc.text") }
                    } header: {
                        Label("CarPlay", systemImage: "car")
                    } footer: {
                        Text("En voiture, demande plutôt à Siri : « Dis Siri, écoute FIP dans Player », ou « Dis Siri, écoute l'album Discovery dans Player ».")
                    }
                }

                Section {
                    LabeledContent("Version", value: version)
                } footer: {
                    Text("Astuce : dis « Dis Siri, écoute FIP dans Player », ou retrouve les actions de Player dans l'app Raccourcis.\n\nPlayer est un logiciel libre sous licence GNU GPL v3, créé par Olivier avec Claude (Anthropic). Ni compte, ni publicité, ni pistage : ton journal et ton temps d'écoute restent dans ton iPhone.")
                }
            }
            .navigationTitle("Réglages")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("OK") { dismiss() } } }
            .fileImporter(isPresented: $importing, allowedContentTypes: playlistTypes, allowsMultipleSelection: true) { result in
                if case .success(let urls) = result { store.importFiles(urls) }
            }
            .sheet(isPresented: $showAlarm) { AlarmView() }
            .confirmationDialog("Remettre ton temps d'écoute à zéro ?", isPresented: $confirmStats, titleVisibility: .visible) {
                Button("Remettre à zéro", role: .destructive) { ListeningStats.shared.reset() }
            }
            .confirmationDialog("Supprimer tous les albums et épisodes téléchargés ?", isPresented: $confirmClear, titleVisibility: .visible) {
                Button("Tout supprimer", role: .destructive) { downloads.removeAll() }
            }
        }
    }
}

import SwiftUI

struct SettingsView: View {
    var body: some View {
        TabView {
            AppearanceSettings().tabItem { Label("Général", systemImage: "slider.horizontal.3") }
            LibrarySettings().tabItem { Label("Bibliothèque", systemImage: "music.note.house") }
            SoundSettings().tabItem { Label("Son", systemImage: "slider.vertical.3") }
            Form { SyncSettingsSection() }.formStyle(.grouped)
                .tabItem { Label("Synchro", systemImage: "icloud") }
            CopyrightNotice().tabItem { Label("Droits d'auteur", systemImage: "c.circle") }
        }
        .frame(width: 600, height: 560)
    }
}

struct AppearanceSettings: View {
    @EnvironmentObject private var settings: AppSettings
    @AppStorage("replaygain") private var replayGain = true
    @AppStorage("episode-alerts") private var episodeAlerts = true
    @AppStorage("lyrics-online") private var lyricsOnline = true
    @AppStorage("podcast-autoplay-next") private var autoplayNext = true
    @ViewState var confirmReset = false

    var body: some View {
        Form {
            Section("Langue") {
                LanguagePicker()
            }
            Section("Thème du lecteur") {
                SkinGallery()
                Text("Le thème habille le grand lecteur (⌘L) et le mini lecteur (⌘⇧M). Tu peux aussi en changer depuis l'icône palette du grand lecteur, ou le menu ••• du mini lecteur.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Fenêtre") {
                LabeledContent("Opacité du fond") {
                    HStack {
                        Slider(value: $settings.opacity, in: 0.3...1)
                        Text("\(Int(settings.opacity * 100)) %").monospacedDigit().frame(width: 46, alignment: .trailing)
                    }
                }
                Text("En dessous de 100 %, le bureau apparaît flouté derrière la fenêtre.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Lecture") {
                Toggle("Notification à chaque nouveau titre", isOn: $settings.notifications)
                Toggle("Spectre animé dans les lecteurs", isOn: $settings.visualizer)
                Toggle("Mini lecteur toujours au premier plan", isOn: $settings.miniOnTop)
            }
            Section("Albums et podcasts") {
                Toggle("Volume harmonisé (ReplayGain)", isOn: $replayGain)
                Toggle("Alerte à chaque nouvel épisode de podcast", isOn: $episodeAlerts)
                Toggle("Enchaîner les épisodes d'un podcast", isOn: $autoplayNext)
                Toggle("Chercher les paroles sur internet (LRCLIB)", isOn: $lyricsOnline)
                Text("Les morceaux d'un album s'enchaînent sans blanc, et les épisodes d'un podcast aussi quand l'option est activée : le suivant non écouté démarre à la fin. Les paroles (bouton bulle du grand lecteur) viennent d'abord d'un fichier .lrc du même nom que le morceau, puis du fichier lui-même, puis de LRCLIB : seuls l'artiste, l'album, le titre et la durée sont envoyés. La vitesse, les silences raccourcis et la voix renforcée se règlent depuis le bouton de vitesse du lecteur, pendant un épisode.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Ton écoute") {
                Button("Remettre à zéro mon temps d'écoute…") { confirmReset = true }
                Text("Ton temps d'écoute et le journal des titres restent sur ce Mac : Player ne les envoie nulle part.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Raccourcis") {
                LabeledContent("Lecture, pause", value: "Espace".loc)
                LabeledContent("Suivant, précédent", value: "⌘→  ⌘←")
                LabeledContent("Mini lecteur", value: "⌘⇧M")
                LabeledContent("Mode soirée", value: "⌘⇧F")
            }
            // No external payment link in the Mac App Store build (guideline 3.1.1), as on iPhone and iPad.
            #if !APP_STORE
            Section("Soutenir Player") {
                Link(destination: Links.kofi) {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Soutenir Player sur Ko-fi").fontWeight(.semibold)
                            Text("Player est gratuit, sans publicité, et le restera.").font(.caption).foregroundStyle(.secondary)
                        }
                    } icon: {
                        // Coffee mug on a coral tile, in Ko-fi's colors.
                        Image(systemName: "cup.and.saucer.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 26, height: 26)
                            .background(RoundedRectangle(cornerRadius: 7).fill(Color(red: 1, green: 0.37, blue: 0.36)))
                    }
                }
                .buttonStyle(.plain)
                Text("Player est développé avec l'aide de Claude, une IA d'Anthropic. Ça fait gagner du temps, mais ça ne rend pas le projet gratuit à faire vivre : l'IA, les comptes développeur des boutiques et le matériel de test ont un coût bien réel. Si Player te rend service, un café sur Ko-fi aide à le faire avancer. C'est entièrement libre et ne débloque rien : toutes les fonctions restent ouvertes à tout le monde.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            #endif
        }
        .formStyle(.grouped)
        .confirmationDialog("Remettre ton temps d'écoute à zéro ?", isPresented: $confirmReset) {
            Button("Remettre à zéro", role: .destructive) { ListeningStats.shared.reset() }
        }
    }
}

struct SoundSettings: View {
    var body: some View {
        Form {
            Section {
                EqualizerView()
            } header: {
                Text("Égaliseur")
            } footer: {
                Text("S'applique aux albums, aux podcasts et à la plupart des radios. Certaines radios (flux HLS) ne laissent pas modifier leur son. Le mode simple règle graves, médiums et aigus ; le mode 10 bandes, chaque fréquence.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

struct LibrarySettings: View {
    @EnvironmentObject private var local: LocalLibrary
    @EnvironmentObject private var plex: PlexLibrary
    @EnvironmentObject private var podcasts: PodcastStore
    @ViewState var usage = "…"

    var body: some View {
        Form {
            Section("Serveur de musique") {
                TextField("Adresse du partage", text: $local.serverAddress, prompt: Text("smb://mon-serveur.local/Musique"))
                Button { local.connectServer() } label: { Label("Se connecter au serveur", systemImage: "network") }
                ForEach(local.folders, id: \.self) { f in
                    HStack {
                        Image(systemName: local.isAvailable(f) ? "folder.fill" : "exclamationmark.triangle.fill")
                            .foregroundStyle(local.isAvailable(f) ? Color.accentColor : Color.orange)
                        Text(f).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        if local.needsAccess(f) {
                            Button("Autoriser…") { local.grantAccess(to: f) }
                                .help("Player a besoin de ton accord pour lire ce dossier")
                        }
                        Button(role: .destructive) { local.removeFolder(f) } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.borderless).help("Retirer ce dossier")
                    }
                }
                HStack {
                    Button { local.addFolder() } label: { Label("Ajouter un dossier…", systemImage: "folder.badge.plus") }
                    Button { Task { await local.scan() } } label: { Label("Actualiser", systemImage: "arrow.clockwise") }
                        .disabled(local.scanning || local.folders.isEmpty)
                    if local.scanning { ProgressView().controlSize(.small) }
                }
                if !local.status.isEmpty { Text(local.status).font(.caption).foregroundStyle(.secondary) }
                Button { local.retryCovers() } label: { Label("Chercher à nouveau les pochettes manquantes", systemImage: "photo.on.rectangle") }
                Text("Les pochettes absentes du serveur sont cherchées sur Apple Music puis MusicBrainz, et gardées en cache.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Hors ligne") {
                Toggle("Copier les albums de « Ma bibliothèque » pour les écouter serveur éteint", isOn: $local.offlineEnabled)
                LabeledContent("Dossier des copies") {
                    HStack {
                        Text(local.offlineFolder).lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
                        if local.offlineNeedsAccess {
                            Button("Autoriser…") { local.grantAccess(to: local.offlineFolder) }
                                .help("Player a besoin de ton accord pour lire ce dossier")
                        }
                        Button("Choisir…") { local.chooseOfflineFolder() }
                    }
                }
                LabeledContent("Place utilisée") {
                    HStack {
                        Text(usage).monospacedDigit().foregroundStyle(.secondary)
                        Button("Supprimer les copies", role: .destructive) { local.clearOffline(); usage = "0 Mo".loc }
                            .disabled(local.offline.isEmpty)
                    }
                }
                if !local.offlineMessage.isEmpty {
                    Text(local.offlineMessage).font(.caption).foregroundStyle(.orange)
                }
            }
            .task(id: local.offline.count) {
                usage = ByteCountFormatter.string(fromByteCount: await local.offlineUsage(), countStyle: .file)
            }
            Section("Plex") {
                switch plex.state {
                case .ready:
                    LabeledContent("Connecté", value: plex.serverName)
                    Button("Se déconnecter de Plex") { plex.signOut() }
                case .signedOut:
                    Button("Se connecter à Plex") { Task { await plex.signIn() } }
                default:
                    Text("Connexion en cours…").foregroundStyle(.secondary)
                }
            }
            SubsonicSettingsSection()
            Section("Fichiers") {
                Button { NSWorkspace.shared.open(Paths.radios) } label: { Label("Ouvrir le dossier des radios", systemImage: "radio") }
                Button { NSWorkspace.shared.activateFileViewerSelecting([PodcastStore.opml]) } label: {
                    Label("Afficher la liste des podcasts", systemImage: "mic")
                }
            }
        }
        .formStyle(.grouped)
    }
}

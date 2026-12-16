import SwiftUI

/// First launch welcome screens: what Player does, the permissions requested and why, the first steps.
struct WelcomeView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var local: LocalLibrary
    @EnvironmentObject private var store: StationStore
    @EnvironmentObject private var podcasts: PodcastStore
    @EnvironmentObject private var plex: PlexLibrary
    @EnvironmentObject private var cast: CastManager
    @EnvironmentObject private var ui: UIState
    @Environment(\.dismiss) private var dismiss
    @ViewState var page = 0

    var body: some View {
        VStack(spacing: 0) {
            Group {
                switch page {
                case 0: intro
                case 1: permissions
                default: start
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(.horizontal, 36).padding(.top, 32)
            .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .opacity))

            Divider()
            HStack(spacing: 10) {
                HStack(spacing: 7) {
                    ForEach(0..<3, id: \.self) { i in
                        Circle().fill(i == page ? Theme.accent : Color.secondary.opacity(0.35)).frame(width: 7, height: 7)
                    }
                }
                Spacer()
                if page > 0 {
                    Button("Retour") { withAnimation(.easeOut(duration: 0.25)) { page -= 1 } }
                }
                Button(page < 2 ? "Continuer" : "Commencer") {
                    if page < 2 { withAnimation(.easeOut(duration: 0.25)) { page += 1 } } else { finish() }
                }
                .buttonStyle(.borderedProminent).tint(Theme.accent)
                .keyboardShortcut(.defaultAction)
            }
            .controlSize(.large)
            .padding(.horizontal, 24).padding(.vertical, 16)
        }
        .frame(width: 660, height: 620)
    }

    // MARK: Pages

    private var intro: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(spacing: 18) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 84, height: 84)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Bienvenue dans Player").font(.system(size: 30, weight: .bold))
                    Text("Tes radios, tes albums et tes podcasts, dans une seule app.")
                        .font(.title3).foregroundStyle(.secondary)
                }
            }
            Feature(symbol: "radio", title: "Des radios du monde entier",
                    text: "Plus de 50 000 stations à chercher par nom, ville ou style, avec le titre en cours et sa pochette.")
            Feature(symbol: "externaldrive.connected.to.line.below", title: "Tes albums, où qu'ils soient",
                    text: "Sur ce Mac, un disque, ton serveur (NAS, Raspberry Pi) ou Plex, avec une copie hors ligne de tes préférés.")
            Feature(symbol: "heart", title: "Soutiens les artistes",
                    text: "Player lit ta musique, mais rien ne remplace un vrai soutien : achète leurs albums, en CD, en vinyle ou en téléchargement, et va les voir en concert.")
            Feature(symbol: "mic", title: "Tes podcasts",
                    text: "Abonne-toi depuis l'annuaire Apple Podcasts. Player se souvient où tu t'es arrêté.")
            Feature(symbol: "airplayaudio", title: "Partout dans la maison",
                    text: "AirPlay, Chromecast, mini lecteur flottant et mode soirée en plein écran.")
            Text("Une sélection de radios et de podcasts t'attend pour commencer : garde, change ou supprime ce que tu veux.")
                .font(.callout).foregroundStyle(.secondary).padding(.top, 4)
        }
    }

    private var permissions: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Ce que macOS va te demander, et pourquoi").font(.system(size: 22, weight: .bold))
            Text("Player ne demande un accès qu'au moment où il en a besoin. Tu peux tout refuser : seule la fonction concernée sera indisponible, et tout se change ensuite dans Réglages Système › Confidentialité et sécurité.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            PermissionRow(symbol: "network", title: "Réseau local",
                          text: "Pour trouver ton serveur de musique, Plex et tes Chromecast sur ton réseau. Rien ne sort de chez toi.",
                          when: "Demandé à la première recherche d'appareils.")
            PermissionRow(symbol: "bell.badge", title: "Notifications (facultatif)",
                          text: "Pour afficher le titre en cours quand Player est en arrière plan.",
                          when: nil) {
                Toggle("Activer", isOn: $settings.notifications).toggleStyle(.switch).labelsHidden()
            }
            PermissionRow(symbol: "folder", title: "Dossiers et disques",
                          text: "Player ne lit que les dossiers de musique que tu choisis, jamais le reste de ton Mac.",
                          when: "macOS peut demander l'accès aux volumes réseau ou aux disques externes.")
            PermissionRow(symbol: "key", title: "Trousseau",
                          text: "Si tu connectes Plex, son jeton est rangé, chiffré, dans le trousseau de macOS. Aucun mot de passe n'est enregistré.",
                          when: nil)
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "hand.raised.fill").foregroundStyle(.green).font(.system(size: 16))
                Text("Ni compte, ni publicité, ni statistiques. Player ne contacte Internet que pour ce que tu écoutes et pour tes recherches de radios (radio-browser.info), de podcasts et de pochettes (Apple, MusicBrainz).")
                    .font(.callout).fixedSize(horizontal: false, vertical: true)
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.green.opacity(0.1)))
        }
    }

    private var start: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Par où commencer ?").font(.system(size: 22, weight: .bold))
            Text("Tout reste possible plus tard, depuis le bouton + ou le menu Fichier.").foregroundStyle(.secondary)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                StartCard(symbol: "globe", title: "Chercher une radio", text: "Dans l'annuaire mondial") {
                    after { ui.sheet = .searchRadio("") }
                }
                StartCard(symbol: "square.and.arrow.down", title: "Importer des radios", text: "Playlist .m3u ou .xspf (VLC)") {
                    after { _ = store.importPlaylist() }
                }
                StartCard(symbol: "folder.badge.plus", title: "Ajouter ma musique", text: "Un dossier du Mac, d'un disque ou d'un serveur") {
                    after { local.addFolder() }
                }
                StartCard(symbol: "play.square.stack", title: "Connecter Plex", text: "Avec un code, sans mot de passe") {
                    after { Task { await plex.signIn() } }
                }
                StartCard(symbol: "mic.badge.plus", title: "S'abonner à un podcast", text: "Dans l'annuaire Apple Podcasts") {
                    after { ui.sheet = .searchPodcast("") }
                }
                StartCard(symbol: "doc.badge.plus", title: "Importer des podcasts", text: "Liste OPML d'une autre app") {
                    after { Task { await podcasts.importOPML() } }
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                Toggle("Copier les albums de « Ma bibliothèque » pour les écouter même serveur éteint", isOn: $local.offlineEnabled)
                HStack {
                    Text(local.offlineFolder).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    Button("Choisir le dossier…") { local.chooseOfflineFolder() }.controlSize(.small)
                }
                .disabled(!local.offlineEnabled)
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.05)))
        }
    }

    // MARK: Actions

    private func finish() {
        settings.onboarded = true
        cast.startDiscovery()
        if settings.notifications { Notifier.ask() }
        dismiss()
    }

    /// Closes the welcome screens, then runs the action (a sheet cannot open another one).
    private func after(_ action: @escaping @MainActor () -> Void) {
        finish()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { MainActor.assumeIsolated { action() } }
    }
}

private struct Feature: View {
    let symbol: String
    let title: String
    let text: String
    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 36, height: 36)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Theme.accent.gradient))
            VStack(alignment: .leading, spacing: 2) {
                Text(title.loc).font(.headline)
                Text(text.loc).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct PermissionRow<Accessory: View>: View {
    let symbol: String
    let title: String
    let text: String
    let when: String?
    let accessory: Accessory

    init(symbol: String, title: String, text: String, when: String?, @ViewBuilder accessory: () -> Accessory) {
        self.symbol = symbol; self.title = title; self.text = text; self.when = when; self.accessory = accessory()
    }

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.accent)
                .frame(width: 30, height: 30)
                .background(Circle().fill(Theme.accent.opacity(0.14)))
            VStack(alignment: .leading, spacing: 2) {
                Text(title.loc).font(.headline)
                Text(text.loc).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if let when { Text(when.loc).font(.caption).foregroundStyle(.tertiary) }
            }
            Spacer(minLength: 8)
            accessory
        }
    }
}

extension PermissionRow where Accessory == EmptyView {
    init(symbol: String, title: String, text: String, when: String?) {
        self.init(symbol: symbol, title: title, text: text, when: when, accessory: { EmptyView() })
    }
}

private struct StartCard: View {
    let symbol: String
    let title: String
    let text: String
    let action: () -> Void
    @ViewState var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol).font(.system(size: 18, weight: .semibold)).foregroundStyle(Theme.accent).frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title.loc).font(.system(size: 13, weight: .semibold))
                    Text(text.loc).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(hover ? 0.09 : 0.05)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

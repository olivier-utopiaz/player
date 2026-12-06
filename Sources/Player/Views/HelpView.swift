import SwiftUI

/// Page d'aide (menu Aide › Aide de Player, ou ⌘?).
struct HelpView: View {
    private struct Topic: Identifiable {
        let id = UUID()
        let symbol: String
        let title: String
        let lines: [String]
    }

    private let topics: [Topic] = [
        Topic(symbol: "radio", title: "Écouter une radio", lines: [
            "Clique sur une vignette pour lancer la radio, clique à nouveau pour l'arrêter.",
            "Les radios sont rangées par catégorie et par pays dans la barre latérale.",
            "Quand la radio transmet le titre en cours, il s'affiche avec sa pochette, et des liens ouvrent le morceau dans Spotify ou Apple Music.",
            "Les flèches précédent et suivant passent d'une radio à l'autre."
        ]),
        Topic(symbol: "star", title: "Favoris", lines: [
            "Survole une radio et clique sur l'étoile, ou utilise l'étoile de la barre de lecture.",
            "Tes favoris sont regroupés dans la rubrique « Favoris », en haut de la barre latérale."
        ]),
        Topic(symbol: "plus.circle", title: "Ajouter, modifier ou supprimer une radio", lines: [
            "Bouton + de la barre d'outils, puis « Chercher une radio dans le monde » : plus de 50 000 radios, par nom, ville ou style. Le bouton lecture permet de tester avant d'ajouter.",
            "« Ajouter une radio à la main » : colle l'adresse du flux (.mp3, .aac, .m3u8 ou .pls).",
            "Clic droit sur une radio pour la modifier, la partager ou la supprimer. Dans la fiche d'une radio, d'un podcast ou d'un album (clic sur la pochette), « Chercher sur le web » propose des images, et « Fichier » prend une image sur ton Mac.",
            "Tout est enregistré dans Musique › Radios, au format de VLC (.xspf et .m3u) : VLC voit les mêmes changements. Fichier › Importer une playlist de radios reprend une playlist existante."
        ]),
        Topic(symbol: "externaldrive.connected.to.line.below", title: "Albums du serveur de musique", lines: [
            "Rubrique « Serveur de musique » : clique sur « Se connecter au serveur » pour monter le partage de ton serveur (NAS, Raspberry Pi) dans le Finder. L'adresse est retenue toute seule et réglable dans Réglages › Bibliothèque.",
            "Ajoute ensuite le dossier de musique. Player lit les tags (artiste, album, année, style) et les pochettes, puis garde tout en cache : les analyses suivantes ne relisent que les nouveaux fichiers.",
            "Formats lus : MP3, AAC, M4A, ALAC, FLAC, WAV et AIFF.",
            "La barre en haut de chaque liste d'albums permet de chercher (album, artiste, style), de filtrer par style et de trier (artiste, titre, année, ajouts récents).",
            "Les pochettes sont copiées dans le cache du Mac : elles restent visibles serveur éteint. Les albums non copiés apparaissent alors grisés."
        ]),
        Topic(symbol: "play.square.stack", title: "Albums Plex", lines: [
            "Rubrique « Plex », puis « Se connecter à Plex » : une page Plex s'ouvre, valide la connexion. Aucun mot de passe n'est gardé, le jeton est rangé dans le trousseau macOS."
        ]),
        Topic(symbol: "bag", title: "Bandcamp et serveurs Subsonic", lines: [
            "Rubrique « Bandcamp » : sur bandcamp.com, ouvre Réglages › Fan › Subsonic et crée un identifiant (différent de ton mot de passe Bandcamp), puis colle-le dans Player. Tes albums achetés et tes playlists apparaissent.",
            "Le même écran marche avec Navidrome, Gonic ou tout serveur Subsonic : choisis « Autre serveur » et donne son adresse.",
            "Bandcamp ne permet pas d'acheter depuis une autre app : le bouton « Bandcamp » d'un album ouvre sa page sur le site, pour l'acheter ou soutenir l'artiste.",
            "Le mot de passe est rangé dans le trousseau macOS. L'accès Subsonic de Bandcamp est en bêta : une grosse collection peut être lente à charger."
        ]),
        Topic(symbol: "heart", title: "Ma bibliothèque", lines: [
            "Ouvre un album et clique sur « Ajouter à ma bibliothèque », ou utilise le cœur dans le grand lecteur.",
            "La rubrique « Ma bibliothèque » regroupe tes albums préférés, du serveur comme de Plex.",
            "Hors ligne : les albums du serveur ajoutés à la bibliothèque sont copiés dans le dossier hors ligne de ton choix (Réglages › Bibliothèque), par exemple sur un disque externe. Une pastille verte indique qu'ils s'écoutent même serveur éteint. Retirer un album de la bibliothèque supprime sa copie.",
            "Réglages › Bibliothèque : dossier des copies, place utilisée et suppression des copies."
        ]),
        Topic(symbol: "mic", title: "Podcasts", lines: [
            "« Nouveaux épisodes » montre les dernières sorties de tous tes podcasts.",
            "Bouton + › « S'abonner à un podcast » pour chercher dans l'annuaire Apple Podcasts, ou coller l'adresse d'un flux RSS.",
            "Clic droit sur un podcast pour le renommer ou te désabonner, sur un épisode pour le marquer comme écouté.",
            "Player se souvient de l'endroit où tu t'es arrêté dans chaque épisode. Les boutons 15 et 30 reculent ou avancent dans l'épisode."
        ]),
        Topic(symbol: "magnifyingglass", title: "Rechercher", lines: [
            "Le champ en haut à droite cherche partout à la fois : radios, albums, podcasts et épisodes.",
            "Les liens sous les résultats prolongent la recherche dans l'annuaire mondial des radios ou des podcasts."
        ]),
        Topic(symbol: "rectangle.inset.filled", title: "Les lecteurs", lines: [
            "Grand lecteur (⌘L, ou clic sur la pochette en bas) : pochette, liste des morceaux de l'album, ajout à la bibliothèque et suggestions d'albums du même style.",
            "Fais glisser n'importe quel endroit vide de la fenêtre pour la déplacer. En haut à droite : plein écran, retour en fenêtre, et retour à la fenêtre principale.",
            "Mini lecteur (⌘⇧M) : petite fenêtre flottante. Survole-la pour l'épingler au premier plan, l'agrandir ou la fermer.",
            "Mode soirée (⌘⇧F) : plein écran animé pour une soirée. Survole l'écran pour les commandes, Échap pour sortir."
        ]),
        Topic(symbol: "moon.zzz", title: "Arrêt programmé et réveil", lines: [
            "Icône lune de la barre de lecture (ou menu Lecture) : arrêt après 5 minutes à 2 heures, ou à la fin du morceau. Le son baisse en douceur pendant les 30 dernières secondes.",
            "Icône réveil : choisis l'heure, les jours, la radio et le volume. Le volume peut monter progressivement en 90 secondes. « Tester maintenant » fait sonner tout de suite.",
            "Le Mac doit rester allumé et Player ouvert (il peut rester dans la barre des menus). L'option « Empêcher la mise en veille automatique » l'aide à rester éveillé jusqu'au réveil."
        ]),
        Topic(symbol: "airplayaudio", title: "AirPlay et Chromecast", lines: [
            "Icône AirPlay : envoie le son vers une enceinte AirPlay, un HomePod ou une Apple TV.",
            "Icône télé : liste les Chromecast et enceintes Google Cast du réseau. Choisis-en un pour y diffuser, puis « Revenir sur ce Mac » pour reprendre ici.",
            "Les radios, les podcasts et les albums Plex se diffusent sur Chromecast. Les fichiers du serveur de musique passent par AirPlay."
        ]),
        Topic(symbol: "square.and.arrow.up", title: "Partager", lines: [
            "Le bouton de partage envoie ce que tu écoutes par Messages, Mail, WhatsApp, Slack ou Discord, avec les liens Spotify et Apple Music du titre."
        ]),
        Topic(symbol: "slider.horizontal.3", title: "Réglages (⌘,)", lines: [
            "Opacité du fond de la fenêtre, notifications à chaque nouveau titre, spectre animé, mini lecteur au premier plan.",
            "Onglet Bibliothèque : dossiers de musique, adresse du serveur, connexion Plex, accès aux fichiers des radios et des podcasts."
        ]),
        Topic(symbol: "keyboard", title: "Raccourcis clavier", lines: [
            "Espace : lecture, pause (sauf pendant une saisie)",
            "⌘→ et ⌘← : suivant, précédent",
            "⌘L : grand lecteur · ⌘⇧M : mini lecteur · ⌘⇧F : mode soirée",
            "⌘N : nouvelle radio · ⌘R : recharger radios, podcasts et albums · ⌘, : réglages",
            "Fermer la fenêtre garde Player dans la barre des menus. ⌘Q pour quitter.",
            "Fichier › Revoir l'accueil : réaffiche les explications du premier lancement sur les autorisations."
        ])
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                HStack(spacing: 16) {
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable().frame(width: 72, height: 72)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Bienvenue dans Player").font(.system(size: 28, weight: .bold))
                        Text("Tes radios, tes albums et tes podcasts, réunis dans une seule app.")
                            .font(.title3).foregroundStyle(.secondary)
                    }
                }
                ForEach(topics) { t in
                    HStack(alignment: .top, spacing: 16) {
                        Image(systemName: t.symbol)
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 38, height: 38)
                            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Theme.accent.gradient))
                        VStack(alignment: .leading, spacing: 7) {
                            Text(t.title.loc).font(.system(size: 17, weight: .semibold))
                            ForEach(t.lines, id: \.self) { line in
                                HStack(alignment: .firstTextBaseline, spacing: 8) {
                                    Circle().fill(Theme.accent).frame(width: 5, height: 5)
                                    Text(line.loc).fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                    }
                }
                Text("Les fichiers de Player : Musique › Radios (radios et logos, partagés avec VLC), Musique › Podcasts (liste des podcasts) et Bibliothèque › Application Support › Player (cache des albums).")
                    .font(.callout).foregroundStyle(.secondary).padding(.top, 6)
            }
            .padding(36)
            .frame(maxWidth: 760, alignment: .leading)
        }
        .frame(minWidth: 560, minHeight: 500)
    }
}

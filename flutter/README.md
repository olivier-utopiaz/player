# Player pour Android, Windows 11 et Linux (bêta)

Une seule application [Flutter](https://flutter.dev) pour Android, Windows et Linux, avec les mêmes fichiers
que Player Mac et iPhone : `radios.xspf` (format de VLC) et `podcasts.opml`.

## Ce que fait Player

**Radios**
* Tes radios par catégorie, en **liste ou en grille**, avec un filtre
* **Favoris** en grandes vignettes, à **réorganiser** en les faisant glisser (« Organiser »)
* Recherche parmi plus de 50 000 radios (radio-browser.info), ajout et modification d'une webradio
* Titre en cours et pochette (Radio France sur Android et Windows, la plupart des webradios sur Android)
* Import des playlists de Player Mac et de VLC (.xspf, .m3u)

**Podcasts, dans l'esprit de l'app Podcasts**
* Abonnements par l'annuaire Apple Podcasts ou un fichier OPML
* **Reprendre**, épisodes **écoutés ou non**, **temps restant**, nouveaux épisodes non écoutés, pastilles de non‑lus
* **Thématiques** lues dans les flux et traduites (Tech, Actualités, Humour…), modifiables, filtre par pastilles
* Vitesse de lecture de 0,75× à 2×, sauts de 15 et 30 secondes
* **Changer la pochette** : appui long sur un podcast, toucher sa grande pochette ou menu › *Changer la pochette*. Propositions d'Apple Podcasts (1400 px) et de Deezer, une image de l'appareil, ou retour à l'*image du flux*. Le choix est gardé quand le flux se met à jour
* **Pochettes retrouvées toutes seules** : un flux sans image, ou dont le lien ne répond plus, reçoit celle trouvée sur Apple Podcasts ou Deezer

**Albums : Mes dossiers**
* Un dossier du PC ou du téléphone, y compris un dossier synchronisé par **iCloud pour Windows, Nextcloud, OneDrive ou Google Drive**
* Parcouru dossier par dossier, **Style › Artiste › Album**, sans attente ; pochettes du dossier ou de l'annuaire Apple Music
* Sur téléphone Android, **bac à vinyles** (bouton *Vinyles*) : les pochettes se feuillettent dans une caisse, un bac par style, et le disque choisi se pose sur la platine
* Lecture d'un album, aléatoire, file d'attente

**Albums : Bandcamp et serveurs Subsonic**
* Ta **collection Bandcamp** (albums achetés et playlists), par l'API Subsonic que Bandcamp ouvre en bêta, ou ton serveur **Navidrome, Gonic** ou autre serveur Subsonic
* Albums triés par artiste, titre ou année, filtre, playlists ; bouton *Bandcamp* qui ouvre la page de l'album (l'achat se fait chez Bandcamp)
* Albums › bouton de la barre ou menu › *Bandcamp ou Subsonic*. L'identifiant à saisir se crée dans les réglages Fan de Bandcamp ; le mot de passe est rangé dans le coffre de l'appareil

**Paroles synchronisées**
* Pour les morceaux d'album (dossiers, Nextcloud, Bandcamp) : bouton *Paroles* du grand lecteur, à la place de la pochette
* La ligne chantée suit la musique ; toucher une ligne y emmène
* Sources : fichier `.lrc` du même nom à côté du morceau, puis [LRCLIB](https://lrclib.net) (gratuit, sans compte ; seuls l'artiste, l'album, le titre et la durée sont envoyés, réglage pour le couper)

**Égaliseur** (Android et Linux)
* Mode simple (graves, médiums, aigus) ou 10 bandes, 11 préréglages (Voix, Jazz, Rock, Petites enceintes…), dans Réglages › *Égaliseur*
* Android : égaliseur du système (souvent 5 bandes, réglées d'après les 10 curseurs). Linux : filtres de mpv. Pas encore sous Windows

**Grand lecteur**
* Fond aux couleurs de la pochette, barre fine avec **temps écoulé et restant**, EN DIRECT pour les radios
* **Minuteur** (jusqu'à 90 minutes ou fin de l'épisode, avec fondu) et **réveil en musique**
* Sur Android : lecture en arrière‑plan, notification et écran verrouillé. Sur Windows et Linux : volume de Player

**Langue**
* Interface en **français ou en anglais** : Player suit la langue du système (français si le système est en français, anglais sinon)
* Choix dans *Réglages › Langue* : langue du système, Français ou English. Le changement s'applique tout de suite, sans relancer

## Télécharger

Les versions compilées sont publiées automatiquement dans la version
[Player pour Android, Windows et Linux (bêta)](../../releases/tag/android-windows-beta).

* **Android** : télécharge `Player-Android.apk` sur ton téléphone et ouvre‑le ; Android demande d'autoriser
  l'installation depuis ton navigateur ou ton gestionnaire de fichiers.
* **Windows** : télécharge `Player-Windows.zip`, décompresse‑le, puis lance `player.exe`. Si SmartScreen affiche
  « Windows a protégé votre ordinateur », clique sur **Informations complémentaires**, puis **Exécuter quand même**.

* **Linux, Debian et dérivées** (Debian, Ubuntu, Linux Mint, Zorin OS, Pop!_OS, elementary…) : télécharge
  `Player-Linux-amd64.deb` et ouvre‑le d'un double‑clic, ou `sudo apt install ./Player-Linux-amd64.deb`.
  Le paquet installe aussi ce dont Player a besoin (mpv pour le son). Player rejoint le menu des applications.
* **Linux, Fedora et openSUSE** : télécharge `Player-Linux-x86_64.rpm` et ouvre‑le d'un double‑clic, ou
  `sudo dnf install ./Player-Linux-x86_64.rpm` (`sudo zypper install ./Player-Linux-x86_64.rpm` sur openSUSE).
  Les dépendances, dont libmpv pour le son, sont installées avec. Player rejoint le menu des applications.
* **Linux, Snap Store** : `sudo snap install utopiaz-player`, ou depuis [snapcraft.io/utopiaz-player](https://snapcraft.io/utopiaz-player).
  Les mises à jour arrivent toutes seules. Sur **Linux Mint**, snap n'est pas installé d'origine : après l'avoir
  ajouté, **ferme ta session et rouvre‑la** (ou redémarre) pour que Player apparaisse dans le menu, rubrique Son et vidéo.
  Sur Mint, le paquet `.deb` ci‑dessus reste le plus simple.
* **Linux, autres distributions** (Arch…) : télécharge `Player-Linux-x86_64.AppImage`, rends‑le
  exécutable (`chmod +x Player-Linux-x86_64.AppImage`, ou Propriétés › Autoriser l'exécution) et lance‑le.
  L'AppImage embarque mpv. `Player-Linux-x86_64.tar.gz` est le dossier brut (il faut alors installer `mpv`).

Sous Linux, tes radios et podcasts sont rangés dans `~/Documents/Player` (ou `~/.local/share/net.utopiaz.player/Player`
s'il n'y a pas de dossier Documents).

Le réveil sonne tant que Player est ouvert (ou en arrière‑plan sur Android, si le système ne l'a pas fermé).

## Compiler soi-même

```sh
cd flutter
flutter create --org net.utopiaz --project-name player --platforms android,windows,linux .
flutter pub get
flutter run
```

Sous Linux, il faut d'abord `sudo apt install clang cmake ninja-build pkg-config libgtk-3-dev libmpv-dev libsecret-1-dev`.
Les paquets .deb, .rpm et AppImage sont fabriqués par `packaging/linux/package.sh`.

La compilation automatique est décrite dans `.github/workflows/flutter.yml`.

### Tests

```sh
cd flutter
flutter test                          # tous les tests
flutter test test/player_test.dart    # un seul fichier
```

Les tests sont dans `test/` : logique (reprise des podcasts, file d'écoute, favoris, RSS, OPML, XSPF, M3U) et écrans
principaux (radios, podcasts, grand lecteur). Ils n'utilisent ni le réseau ni la carte son : les flux sont servis par un
`MockClient` (package `http`) et le moteur audio est remplacé par `test/support/fake_audio.dart`. `flutter create` ajoute
un exemple `test/widget_test.dart` qui ne correspond pas à Player : supprime‑le (la CI le fait aussi). Dans la CI, l'étape
« Tests » des jobs Android, Windows et Linux passe avant la compilation et arrête le job si un test échoue.

### Traduction

Les textes de l'interface sont dans `lib/l10n/app_fr.arb` (le modèle) et `lib/l10n/app_en.arb`.
Pour ajouter un texte : une clé en anglais (ex. `nextAlarm`) dans les deux fichiers, puis `flutter gen-l10n`
(fait aussi automatiquement à la compilation). Dans le code : `import 'l10n/l10n.dart';` puis `tr.nextAlarm(...)`,
qui marche partout, même hors des écrans. Les valeurs enregistrées (groupes « Mes ajouts », thématiques…) restent
en français et se traduisent à l'affichage avec `trData(valeur)`.

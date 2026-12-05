# Player pour Android et Windows 11 (bêta)

Une seule application [Flutter](https://flutter.dev) pour Android et Windows, avec les mêmes fichiers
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
* Lecture d'un album, aléatoire, file d'attente

**Grand lecteur**
* Fond aux couleurs de la pochette, barre fine avec **temps écoulé et restant**, EN DIRECT pour les radios
* **Minuteur** (jusqu'à 90 minutes ou fin de l'épisode, avec fondu) et **réveil en musique**
* Sur Android : lecture en arrière‑plan, notification et écran verrouillé. Sur Windows : volume de Player

## Télécharger

Les versions compilées sont publiées automatiquement dans la version
[Player pour Android et Windows (bêta)](../../releases/tag/android-windows-beta).

* **Android** : télécharge `Player-Android.apk` sur ton téléphone et ouvre‑le ; Android demande d'autoriser
  l'installation depuis ton navigateur ou ton gestionnaire de fichiers.
* **Windows** : télécharge `Player-Windows.zip`, décompresse‑le, puis lance `player.exe`. Si SmartScreen affiche
  « Windows a protégé votre ordinateur », clique sur **Informations complémentaires**, puis **Exécuter quand même**.

Le réveil sonne tant que Player est ouvert (ou en arrière‑plan sur Android, si le système ne l'a pas fermé).

## Compiler soi-même

```sh
cd flutter
flutter create --org net.utopiaz --project-name player --platforms android,windows .
flutter pub get
flutter run
```

La compilation automatique est décrite dans `.github/workflows/flutter.yml`.

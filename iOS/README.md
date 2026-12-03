# Player pour iPhone et iPad (bêta)

## Ce que fait Player sur iPhone

**Radios**
* Tes radios classées par catégorie, en **liste ou en grille** (logos sur trois colonnes)
* **Favoris** en grandes vignettes en tête de page, à **réorganiser** du doigt (« Organiser »)
* Recherche parmi plus de 50 000 radios (radio-browser.info), ajout et modification d'une webradio
* Titre en cours et pochette (FIP, Radio France et la plupart des webradios), liens Spotify et Apple Music
* Import des playlists de Player Mac et de VLC (.xspf, .m3u)

**Podcasts, dans l'esprit de l'app Podcasts**
* Abonnements par l'annuaire Apple Podcasts ou un fichier OPML
* **Épisodes écoutés ou non** (balayer pour changer), **temps restant** sur chaque épisode, section **Reprendre**
* **Nouveaux épisodes** non écoutés, pastilles de non‑lus sur chaque podcast, filtre « Non écoutés »
* **Thématiques** (Tech, Actualités, Humour…) lues dans les flux et traduites, modifiables à la main, filtre par pastilles
* Vitesse de lecture de 0,75× à 2×, sauts de 15 et 30 secondes, notes d'épisode, téléchargement

**Albums**
* **Mes dossiers** : ta musique dans iCloud Drive, Nextcloud, kDrive, Google Drive ou OneDrive (via l'app Fichiers), parcourue dossier par dossier, **Style › Artiste › Album**, sans attendre
* Morceaux récupérés au moment de l'écoute, **morceau suivant préparé** pendant que tu écoutes
* Index en arrière‑plan pour la recherche et la vue « Tous les albums », avec filtre par style
* **Plex** : connexion par code, « Ma bibliothèque »
* **Écoute hors ligne** d'un album ou d'un épisode

**Grand lecteur, dans l'esprit de Musique**
* Fond aux couleurs de la pochette, barre d'avancement fine avec **temps écoulé et restant**, mention EN DIRECT pour les radios
* Volume du système, AirPlay, file d'attente, menu « ••• »

**Et aussi**
* **Minuteur** : 5 à 90 minutes ou fin de l'épisode, avec fondu
* **Réveil en musique** : heure, jours, radio, volume progressif, notification de secours
* **Siri et Raccourcis** : « Dis Siri, écoute FIP dans Player »
* Lecture en arrière‑plan, écran verrouillé, Centre de contrôle

## Installer sur son iPhone avec un compte Apple gratuit

1. Installer Xcode (Mac App Store) et XcodeGen : `brew install xcodegen`
2. Générer le projet : `cd iOS && xcodegen`
3. Ouvrir `PlayeriOS.xcodeproj`
4. Cible **Player** › **Signing & Capabilities** › **Team** : choisir sa « Personal Team »
5. Brancher l'iPhone (mode développeur activé), le choisir en haut de la fenêtre, puis ▶
6. Sur l'iPhone : Réglages › Général › VPN et gestion de l'appareil › se fier à son identifiant

Avec un compte gratuit, l'app doit être réinstallée tous les 7 jours (▶ dans Xcode).

**Bon à savoir pour le réveil** : iOS ne laisse pas une app lancer une radio toute seule quand elle dort.
Tant que le réveil est réglé, Player reste éveillé en arrière‑plan ; ne le ferme pas depuis le sélecteur
d'apps et branche ton iPhone la nuit. Une notification de secours sonne si iOS l'a quand même fermé.

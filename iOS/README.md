# Player pour iPhone et iPad (en développement)

Radios (favoris, recherche parmi plus de 50 000 stations, titre en cours, import des playlists
de Player Mac et de VLC), podcasts (abonnements OPML, reprise, téléchargement), albums Plex
(Ma bibliothèque, écoute hors ligne), lecture en arrière‑plan, écran verrouillé, AirPlay,
arrêt programmé, Siri et Raccourcis.

## Installer sur son iPhone avec un compte Apple gratuit

1. Installer Xcode (Mac App Store) et XcodeGen : `brew install xcodegen`
2. Générer le projet : `cd iOS && xcodegen`
3. Ouvrir `PlayeriOS.xcodeproj`
4. Cible **Player** › **Signing & Capabilities** › **Team** : choisir sa « Personal Team »
5. Brancher l'iPhone (mode développeur activé), le choisir en haut de la fenêtre, puis ▶
6. Sur l'iPhone : Réglages › Général › VPN et gestion de l'appareil › se fier à son identifiant

Avec un compte gratuit, l'app doit être réinstallée tous les 7 jours (▶ dans Xcode).

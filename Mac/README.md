# Player pour Mac : version Mac App Store

Ce dossier décrit le projet Xcode de la version **Mac App Store** de Player. Le code est le même que
celui de `build.sh` (`Sources/Player`) : `build.sh` reste la façon de fabriquer les versions publiées
sur GitHub, ce projet sert à l'App Store.

## Ce qui change dans la version App Store

* **Bac à sable d'Apple (App Sandbox)** : Player n'accède qu'au réseau, au dossier Musique
  (Radios, Podcasts, copies hors ligne) et aux dossiers que tu choisis toi-même. Ces dossiers
  restent accessibles après un redémarrage grâce à des signets (`Core/FolderAccess.swift`).
* La version **Release** définit `APP_STORE`, comme sur iPhone : pas de lien Ko-fi (règle 3.1.1),
  pas d'enregistrement de la radio (règle 5.2.3), pas de thème Baladeur (règle 5.2.5).
* Manifeste de confidentialité : `PrivacyInfo.xcprivacy` (aucune donnée collectée, aucun suivi).
* Même identifiant que l'iPhone et l'iPad (`net.utopiaz.player`) : une seule fiche App Store,
  achat universel.

## Fabriquer et envoyer la version App Store

```sh
brew install xcodegen      # une seule fois
cd Mac && xcodegen         # crée PlayerMac.xcodeproj
open PlayerMac.xcodeproj
```

Dans Xcode : schéma **Player**, destination **Any Mac**, puis *Product › Archive*, puis
*Distribute App › App Store Connect*. Les numéros de version sont dans `../Resources/Info.plist`
(et repris dans `project.yml`).

Une version Debug lancée depuis Xcode est elle aussi dans le bac à sable : c'est la bonne façon
de vérifier que tout marche avant d'archiver. Ses réglages et ses fichiers sont rangés dans
`~/Library/Containers/net.utopiaz.player`, séparés de ceux de la version GitHub.

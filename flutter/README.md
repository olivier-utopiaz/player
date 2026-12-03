# Player pour Android et Windows (bêta)

Radios et podcasts, écrits une seule fois avec Flutter pour Android et Windows 11.
Les mêmes fichiers que Player Mac et iPhone : `radios.xspf` (format de VLC) et `podcasts.opml`.

## Télécharger

Les versions compilées sont publiées automatiquement dans la version
[Player pour Android et Windows (bêta)](../../releases/tag/android-windows-beta).

## Compiler soi-même

```sh
cd flutter
flutter create --org net.utopiaz --project-name player --platforms android,windows .
flutter pub get
flutter run
```

La compilation automatique est décrite dans `.github/workflows/flutter.yml`.

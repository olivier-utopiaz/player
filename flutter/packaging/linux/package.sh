#!/usr/bin/env bash
# Fabrique les paquets Linux de Player à partir de « flutter build linux --release » :
#   Player-Linux-amd64.deb         pour Debian, Ubuntu, Mint, Zorin, Pop!_OS, elementary…
#   Player-Linux-x86_64.AppImage   pour toutes les autres distributions
#   Player-Linux-x86_64.tar.gz     le dossier brut
# À lancer depuis le dossier flutter/, avec VERSION dans l'environnement (ex. 0.4.0).
# Les outils AppImage (linuxdeploy, appimagetool) sont fournis par la compilation GitHub
# dans $TOOLS ; sans eux, SKIP_APPIMAGE=1 ne fabrique que le .deb et l'archive.
set -euo pipefail

VERSION="${VERSION:-0.1.0}"
HERE="$(cd "$(dirname "$0")" && pwd)"
BUNDLE="build/linux/x64/release/bundle"
ICON="assets/icon-rounded.png"
APP_ID="net.utopiaz.player"
TOOLS="${TOOLS:-/tmp/appimage-tools}"
OUT="${OUT:-$PWD}"

[ -x "$BUNDLE/player" ] || { echo "Compile d'abord : flutter build linux --release"; exit 1; }

# --- Archive brute ---------------------------------------------------------
rm -rf /tmp/Player && cp -r "$BUNDLE" /tmp/Player
tar -C /tmp -czf "$OUT/Player-Linux-x86_64.tar.gz" Player

# --- Paquet .deb -----------------------------------------------------------
# libmpv est chargée au lancement (pas liée), d'où la dépendance déclarée ici.
DEB=/tmp/player-deb
rm -rf "$DEB"
mkdir -p "$DEB/DEBIAN" "$DEB/opt/player" "$DEB/usr/bin" \
         "$DEB/usr/share/applications" "$DEB/usr/share/metainfo"
cp -r "$BUNDLE"/. "$DEB/opt/player/"
ln -s /opt/player/player "$DEB/usr/bin/player"
cp "$HERE/$APP_ID.desktop" "$DEB/usr/share/applications/$APP_ID.desktop"
# Fiche pour les logithèques (Logiciels de GNOME, Discover…), la même que pour Flathub et le Snap Store.
cp "$HERE/$APP_ID.metainfo.xml" "$DEB/usr/share/metainfo/$APP_ID.metainfo.xml"
# Icône en plusieurs tailles, nommée comme l'identifiant de l'app.
for S in 64 128 256 512; do
  mkdir -p "$DEB/usr/share/icons/hicolor/${S}x${S}/apps"
  convert "$ICON" -resize ${S}x${S} "$DEB/usr/share/icons/hicolor/${S}x${S}/apps/$APP_ID.png" 2>/dev/null \
    || cp "$ICON" "$DEB/usr/share/icons/hicolor/${S}x${S}/apps/$APP_ID.png"
done
PNG="$DEB/usr/share/icons/hicolor/512x512/apps/$APP_ID.png"
SIZE=$(du -sk "$DEB/opt" | cut -f1)
cat > "$DEB/DEBIAN/control" <<CTRL
Package: player-utopiaz
Version: $VERSION
Section: sound
Priority: optional
Architecture: amd64
Maintainer: Utopiaz <developer@utopiaz.net>
Installed-Size: $SIZE
Depends: libgtk-3-0 | libgtk-3-0t64, libmpv2 | libmpv1, libsecret-1-0, zenity
Homepage: https://github.com/olivier-utopiaz/player
Description: Radios, albums et podcasts
 Player écoute plus de 50 000 radios, tes albums rangés en dossiers ou sur
 Nextcloud, et tes podcasts. Version Linux de l'app Player pour Mac.
CTRL
cat > "$DEB/DEBIAN/postinst" <<'POST'
#!/bin/sh
set -e
command -v update-desktop-database >/dev/null && update-desktop-database -q /usr/share/applications || true
command -v gtk-update-icon-cache >/dev/null && gtk-update-icon-cache -q /usr/share/icons/hicolor || true
POST
chmod 755 "$DEB/DEBIAN/postinst"
dpkg-deb --root-owner-group --build "$DEB" "$OUT/Player-Linux-amd64.deb"

[ "${SKIP_APPIMAGE:-0}" = 1 ] && { ls -la "$OUT"/Player-Linux-*; exit 0; }

# --- AppImage : embarque libmpv et ses dépendances, pour les autres distributions ---
export APPIMAGE_EXTRACT_AND_RUN=1
APP=/tmp/Player.AppDir
rm -rf "$APP"
mkdir -p "$APP/usr/share/player"
cp -r "$BUNDLE"/. "$APP/usr/share/player/"
MPV=$(ls /usr/lib/x86_64-linux-gnu/libmpv.so.[0-9] | head -1)
# linuxdeploy ne sert qu'à rassembler libmpv et ses dépendances dans usr/lib.
"$TOOLS/linuxdeploy" --appdir "$APP" --library "$MPV"
rm -f "$APP/AppRun"
cp "$HERE/$APP_ID.desktop" "$APP/$APP_ID.desktop"
cp "$PNG" "$APP/$APP_ID.png"
ln -sf "$APP_ID.png" "$APP/.DirIcon"
cat > "$APP/AppRun" <<'RUN'
#!/bin/sh
HERE="$(dirname "$(readlink -f "$0")")"
export LD_LIBRARY_PATH="$HERE/usr/share/player/lib:$HERE/usr/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
exec "$HERE/usr/share/player/player" "$@"
RUN
chmod +x "$APP/AppRun"
ARCH=x86_64 "$TOOLS/appimagetool" --no-appstream "$APP" "$OUT/Player-Linux-x86_64.AppImage"
ls -la "$OUT"/Player-Linux-*

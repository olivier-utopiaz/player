#!/usr/bin/env bash
# Builds Player's Linux packages from "flutter build linux --release":
#   Player-Linux-amd64.deb         for Debian, Ubuntu, Mint, Zorin, Pop!_OS, elementary…
#   Player-Linux-x86_64.rpm        for Fedora, openSUSE, RHEL… (only if rpmbuild is installed)
#   Player-Linux-x86_64.AppImage   for all other distributions
#   Player-Linux-x86_64.tar.gz     the raw folder
# Run from the flutter/ folder, with VERSION in the environment (e.g. 0.4.0).
# The AppImage tools (linuxdeploy, appimagetool) are provided by the GitHub build
# in $TOOLS; without them, SKIP_APPIMAGE=1 only builds the .deb and the archive.
set -euo pipefail

VERSION="${VERSION:-0.1.0}"
HERE="$(cd "$(dirname "$0")" && pwd)"
BUNDLE="build/linux/x64/release/bundle"
ICON="assets/icon-rounded.png"
APP_ID="net.utopiaz.player"
TOOLS="${TOOLS:-/tmp/appimage-tools}"
OUT="${OUT:-$PWD}"

[ -x "$BUNDLE/player" ] || { echo "Compile d'abord : flutter build linux --release"; exit 1; }

# --- Raw archive -----------------------------------------------------------
rm -rf /tmp/Player && cp -r "$BUNDLE" /tmp/Player
tar -C /tmp -czf "$OUT/Player-Linux-x86_64.tar.gz" Player

# --- .deb package ----------------------------------------------------------
# libmpv is loaded at launch (not linked), hence the dependency declared here.
DEB=/tmp/player-deb
rm -rf "$DEB"
mkdir -p "$DEB/DEBIAN" "$DEB/opt/player" "$DEB/usr/bin" \
         "$DEB/usr/share/applications" "$DEB/usr/share/metainfo"
cp -r "$BUNDLE"/. "$DEB/opt/player/"
ln -s /opt/player/player "$DEB/usr/bin/player"
cp "$HERE/$APP_ID.desktop" "$DEB/usr/share/applications/$APP_ID.desktop"
# Listing for software centers (GNOME Software, Discover…), the same as for Flathub and the Snap Store.
cp "$HERE/$APP_ID.metainfo.xml" "$DEB/usr/share/metainfo/$APP_ID.metainfo.xml"
# Icon in several sizes, named like the app ID.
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

# --- .rpm package (Fedora, openSUSE, RHEL…) -----------------------------------
# Same files as the .deb. Automatic dependency detection is turned off: it would require
# the libraries bundled in /opt/player (and libjvm, needed by an Android-only plugin that
# is never loaded on Linux). Dependencies are declared by library name instead, so that
# dnf and zypper find the right package on each distribution.
# rpm does not accept "-" in a version (1.12.0-beta.1 becomes 1.12.0~beta.1, sorted before 1.12.0).
# The C and C++ library versions the build really needs are read from the binaries and declared
# as minimums, so that an older distribution refuses the package instead of failing at launch.
if command -v rpmbuild >/dev/null; then
  RPMVER="${VERSION//-/\~}"
  NEEDS=$(objdump -T "$BUNDLE/player" "$BUNDLE"/lib/*.so 2>/dev/null | grep -o 'GLIBC_[0-9.]*\|GLIBCXX_[0-9.]*' | sort -uV)
  GLIBC=$(echo "$NEEDS" | grep '^GLIBC_' | tail -1)
  GLIBCXX=$(echo "$NEEDS" | grep '^GLIBCXX_' | tail -1)
  [ -n "$GLIBC" ] && [ -n "$GLIBCXX" ] || { echo "objdump n'a pas lu les versions de glibc et libstdc++." >&2; exit 1; }
  RPM=/tmp/player-rpm
  rm -rf "$RPM"
  mkdir -p "$RPM/root" "$RPM/build"
  cp -a "$DEB"/. "$RPM/root/"
  rm -rf "$RPM/root/DEBIAN"
  cat > "$RPM/player.spec" <<SPEC
Name:           player-utopiaz
Version:        $RPMVER
Release:        1
Summary:        Radio, podcasts and music
License:        GPL-3.0-only
URL:            https://github.com/olivier-utopiaz/player
BuildArch:      x86_64
AutoReqProv:    no
Requires:       libgtk-3.so.0()(64bit)
Requires:       libsecret-1.so.0()(64bit)
Requires:       (libmpv.so.2()(64bit) or libmpv.so.1()(64bit))
Requires:       libEGL.so.1()(64bit)
Requires:       libGL.so.1()(64bit)
Requires:       libGLESv2.so.2()(64bit)
Requires:       libc.so.6($GLIBC)(64bit)
Requires:       libstdc++.so.6($GLIBCXX)(64bit)
Requires:       zenity
%global debug_package %{nil}
%global __os_install_post %{nil}
%define _build_id_links none

%description
Player plays more than 50,000 radio stations, your albums (folders, Nextcloud,
Subsonic, Bandcamp) and your podcasts. No account, no ads, no tracking.

%install
cp -a "$RPM/root/." "%{buildroot}/"

%post
command -v update-desktop-database >/dev/null && update-desktop-database -q /usr/share/applications || :
command -v gtk-update-icon-cache >/dev/null && gtk-update-icon-cache -q /usr/share/icons/hicolor || :

%postun
command -v update-desktop-database >/dev/null && update-desktop-database -q /usr/share/applications || :
command -v gtk-update-icon-cache >/dev/null && gtk-update-icon-cache -q /usr/share/icons/hicolor || :

%files
/opt/player
/usr/bin/player
/usr/share/applications/$APP_ID.desktop
/usr/share/metainfo/$APP_ID.metainfo.xml
/usr/share/icons/hicolor/*/apps/$APP_ID.png
SPEC
  rpmbuild -bb --quiet --define "_topdir $RPM/build" "$RPM/player.spec"
  cp "$RPM"/build/RPMS/x86_64/player-utopiaz-*.rpm "$OUT/Player-Linux-x86_64.rpm"
elif [ "${REQUIRE_RPM:-0}" = 1 ]; then
  echo "rpmbuild est introuvable : le paquet .rpm ne peut pas être fabriqué." >&2
  exit 1
else
  echo "rpmbuild absent : pas de paquet .rpm." >&2
fi

[ "${SKIP_APPIMAGE:-0}" = 1 ] && { ls -la "$OUT"/Player-Linux-*; exit 0; }

# --- AppImage: bundles libmpv and its dependencies, for the other distributions ---
export APPIMAGE_EXTRACT_AND_RUN=1
APP=/tmp/Player.AppDir
rm -rf "$APP"
mkdir -p "$APP/usr/share/player"
cp -r "$BUNDLE"/. "$APP/usr/share/player/"
MPV=$(ls /usr/lib/x86_64-linux-gnu/libmpv.so.[0-9] | head -1)
# linuxdeploy is only used to gather libmpv and its dependencies in usr/lib.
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

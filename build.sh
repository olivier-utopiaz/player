#!/bin/zsh
# Fabrique Player.app à partir des sources, avec les seuls outils en ligne de commande d'Apple.
# Usage : ./build.sh          (puis l'app est dans build/Player.app)
#         ./build.sh install  (copie aussi l'app dans /Applications)
set -euo pipefail
cd "$(dirname "$0")"

# Les fichiers de compilation vont sur le SSD s'il gère les liens symboliques (APFS, Mac OS étendu),
# sinon dans le cache de l'utilisateur.
SCRATCH=".build"
if ! ln -sf . .linktest 2>/dev/null; then SCRATCH="$HOME/Library/Caches/Player-build"; fi
rm -f .linktest 2>/dev/null || true

mkdir -p build
LOG="build/compilation.log"
# Les chemins de ce Mac (dossier du projet) ne sont pas gardés dans l'app.
PRIVACY=(-Xswiftc -file-prefix-map -Xswiftc "$(pwd)=.")
echo "▶ Compilation (Apple silicon)…"
if ! swift build -c release --scratch-path "$SCRATCH" --triple arm64-apple-macosx14.0 "${PRIVACY[@]}" > "$LOG" 2>&1; then
  grep -E "error:" "$LOG" | sort -u
  echo "❌ Compilation impossible : le détail est dans $LOG"
  exit 1
fi
# Les deux compilations écrivent au même endroit : on met chaque binaire de côté aussitôt.
STAGE="$(mktemp -d)"
BIN_ARM="$(swift build -c release --scratch-path "$SCRATCH" --triple arm64-apple-macosx14.0 "${PRIVACY[@]}" --show-bin-path)/Player"
cp "$BIN_ARM" "$STAGE/Player-arm64"

INTEL=""
echo "▶ Compilation (Intel)…"
if swift build -c release --scratch-path "$SCRATCH" --triple x86_64-apple-macosx14.0 "${PRIVACY[@]}" >> "$LOG" 2>&1; then
  BIN_X86="$(swift build -c release --scratch-path "$SCRATCH" --triple x86_64-apple-macosx14.0 "${PRIVACY[@]}" --show-bin-path)/Player"
  if [[ -f "$BIN_X86" ]] && lipo -archs "$BIN_X86" | grep -q x86_64; then
    cp "$BIN_X86" "$STAGE/Player-x86_64"
    INTEL="$STAGE/Player-x86_64"
  fi
else
  echo "  (version Intel ignorée)"
fi

# L'app est assemblée et signée sur le disque interne : sur un SSD en exFAT, macOS ajoute
# des fichiers « ._ » que la signature refuse.
APP="$STAGE/Player.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
if [[ -n "$INTEL" ]] && lipo -create "$STAGE/Player-arm64" "$INTEL" -output "$APP/Contents/MacOS/Player"; then
  echo "  app universelle : $(lipo -archs "$APP/Contents/MacOS/Player")"
else
  cp "$STAGE/Player-arm64" "$APP/Contents/MacOS/Player"
  echo "  app Apple silicon : $(lipo -archs "$APP/Contents/MacOS/Player")"
fi
cp Resources/Info.plist "$APP/Contents/Info.plist"
# Traductions (français, anglais) : textes communs avec l'iPhone dans Localization/<langue>.lproj,
# textes d'Info.plist propres au Mac dans Resources/<langue>.lproj.
for LPROJ in Localization/*.lproj; do
  mkdir -p "$APP/Contents/Resources/${LPROJ:t}"
  cp "$LPROJ/Localizable.strings" "Resources/${LPROJ:t}/InfoPlist.strings" "$APP/Contents/Resources/${LPROJ:t}/"
done
# Sélection de radios et de podcasts copiée au tout premier lancement (commune avec l'iPhone et Flutter).
cp Resources/Defaults/radios.xspf Resources/Defaults/podcasts.opml "$APP/Contents/Resources/"
# Retire les symboles de débogage, qui contiennent les chemins des fichiers de compilation.
strip -S "$APP/Contents/MacOS/Player" 2>/dev/null || true

echo "▶ Icône…"
ICONSET="$STAGE/AppIcon.iconset"
rm -rf "$ICONSET"; mkdir -p "$ICONSET"
for s in 16 32 128 256 512; do
  sips -z $s $s Resources/AppIcon-1024.png --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
  d=$((s * 2))
  sips -z $d $d Resources/AppIcon-1024.png --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"

echo "▶ Signature locale…"
codesign --force --deep --sign - "$APP"
rm -rf build/Player.app build/AppIcon.iconset

if [[ "${1:-}" == "install" ]]; then
  rm -rf "/Applications/Player.app"
  ditto "$APP" "/Applications/Player.app"
  echo "✅ Installée dans /Applications/Player.app"
  ditto -c -k --norsrc --keepParent "/Applications/Player.app" "build/Player.zip"
  echo "📦 Archive à publier : build/Player.zip"
  open "/Applications/Player.app" || echo "Ouverture impossible : lance /Applications/Player.app/Contents/MacOS/Player pour voir le message."
else
  mkdir -p "$HOME/Desktop"
  rm -rf "$HOME/Desktop/Player.app"
  ditto "$APP" "$HOME/Desktop/Player.app"
  echo "✅ Prête sur le Bureau : ~/Desktop/Player.app"
fi
rm -rf "$STAGE"

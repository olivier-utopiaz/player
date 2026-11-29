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
ARM="$(swift build -c release --scratch-path "$SCRATCH" --triple arm64-apple-macosx14.0 "${PRIVACY[@]}" --show-bin-path)/Player"

UNIVERSAL=""
echo "▶ Compilation (Intel)…"
if swift build -c release --scratch-path "$SCRATCH" --triple x86_64-apple-macosx14.0 "${PRIVACY[@]}" >> "$LOG" 2>&1; then
  UNIVERSAL="$(swift build -c release --scratch-path "$SCRATCH" --triple x86_64-apple-macosx14.0 "${PRIVACY[@]}" --show-bin-path)/Player"
  [[ -f "$UNIVERSAL" ]] || UNIVERSAL=""
else
  echo "  (version Intel ignorée)"
fi

# L'app est assemblée et signée sur le disque interne : sur un SSD en exFAT, macOS ajoute
# des fichiers « ._ » que la signature refuse.
STAGE="$(mktemp -d)"
APP="$STAGE/Player.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
if [[ ! -f "$ARM" ]]; then
  ARM="$(find "$SCRATCH" -type f -perm -u+x -name Player -path '*arm64*' -path '*elease*' | head -1)"
fi
echo "  binaire : $ARM"
[[ "$UNIVERSAL" == "$ARM" ]] && UNIVERSAL=""
if [[ -n "$UNIVERSAL" ]] && lipo -create "$ARM" "$UNIVERSAL" -output "$APP/Contents/MacOS/Player" 2>/dev/null; then
  echo "  app universelle (Apple silicon et Intel)"
else
  cp "$ARM" "$APP/Contents/MacOS/Player"
fi
cp Resources/Info.plist "$APP/Contents/Info.plist"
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

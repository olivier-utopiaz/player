#!/bin/zsh
# Builds Player.app from the sources, with only Apple's command line tools.
# Usage: ./build.sh          (the app is then in build/Player.app)
#        ./build.sh install  (also copies the app to /Applications)
#        ./build.sh test     (runs the automated tests only)
set -euo pipefail
cd "$(dirname "$0")"

# Build files go on the SSD if it supports symbolic links (APFS, Mac OS Extended),
# otherwise in the user's cache.
SCRATCH=".build"
if ! ln -sf . .linktest 2>/dev/null; then SCRATCH="$HOME/Library/Caches/Player-build"; fi
rm -f .linktest 2>/dev/null || true

# ./build.sh test: runs the automated tests (Tests/PlayerTests) and stops, without building the app.
if [[ "${1:-}" == "test" ]]; then
  echo "▶ Tests…"
  swift test --scratch-path "$SCRATCH"
  echo "✅ Tests réussis"
  exit 0
fi

mkdir -p build
LOG="build/compilation.log"
# This Mac's paths (project folder) are not kept in the app.
PRIVACY=(-Xswiftc -file-prefix-map -Xswiftc "$(pwd)=.")
echo "▶ Compilation (Apple silicon)…"
if ! swift build -c release --scratch-path "$SCRATCH" --triple arm64-apple-macosx14.0 "${PRIVACY[@]}" > "$LOG" 2>&1; then
  grep -E "error:" "$LOG" | sort -u
  echo "❌ Compilation impossible : le détail est dans $LOG"
  exit 1
fi
# Both builds write to the same place: we set each binary aside right away.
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

# The app is assembled and signed on the internal disk: on an exFAT SSD, macOS adds
# "._" files that the signature rejects.
APP="$STAGE/Player.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
if [[ -n "$INTEL" ]] && lipo -create "$STAGE/Player-arm64" "$INTEL" -output "$APP/Contents/MacOS/Player"; then
  echo "  app universelle : $(lipo -archs "$APP/Contents/MacOS/Player")"
else
  cp "$STAGE/Player-arm64" "$APP/Contents/MacOS/Player"
  echo "  app Apple silicon : $(lipo -archs "$APP/Contents/MacOS/Player")"
fi
cp Resources/Info.plist "$APP/Contents/Info.plist"
# Translations (French, English): texts shared with the iPhone in Localization/<language>.lproj,
# Mac-specific Info.plist texts in Resources/<language>.lproj.
for LPROJ in Localization/*.lproj; do
  mkdir -p "$APP/Contents/Resources/${LPROJ:t}"
  cp "$LPROJ/Localizable.strings" "Resources/${LPROJ:t}/InfoPlist.strings" "$APP/Contents/Resources/${LPROJ:t}/"
done
# Selection of radio stations and podcasts copied on the very first launch (shared with the iPhone and Flutter).
cp Resources/Defaults/radios.xspf Resources/Defaults/podcasts.opml "$APP/Contents/Resources/"
# Pictures of the player themes (shared with iPhone and Flutter).
cp Resources/Skins/*.webp "$APP/Contents/Resources/"
# Strips the debug symbols, which contain the paths of the build files.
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

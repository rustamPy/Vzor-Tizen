#!/usr/bin/env bash
# Kinolet itself for a Mac, to watch on it: installer/out/Kinolet-for-mac.dmg, for Apple and Intel chips alike.
# (Kinolet-mac-*.dmg are the installer, which puts Kinolet on a TV.)
#   tool/mac-app.sh            builds the app and packs it
#   tool/mac-app.sh Some.app   packs one already built
# Signed without Apple's paid certificate: macOS asks once before the first start (see README).
set -euo pipefail
cd "$(dirname "$0")/.."
FLUTTER="${TIZEN_DEV:-$HOME/tizen-dev}/flutter-tizen/flutter/bin/flutter"
out="$PWD/installer/out/Kinolet-for-mac.dmg"
app="${1:-}"
if [ -z "$app" ]; then
  (cd app && "$FLUTTER" build macos --release)
  app="app/build/macos/Build/Products/Release/Kinolet.app"
fi

# What would not start on another Mac is not packed.
codesign --verify --deep --strict "$app"
find "$app" -type f -perm -u+x -print0 | while IFS= read -r -d '' f; do
  kinds=$(lipo -archs "$f" 2>/dev/null) || continue
  [[ $kinds = *arm64* && $kinds = *x86_64* ]] || { echo "STOP: only for $kinds: $f" >&2; exit 1; }
done

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/dmg" "$(dirname "$out")"
ditto "$app" "$work/dmg/Kinolet.app"
ln -s /Applications "$work/dmg/Applications"
hdiutil create -quiet -ov -volname Kinolet -srcfolder "$work/dmg" -format UDZO "$out"
hdiutil verify -quiet "$out"
ls -lh "$out"

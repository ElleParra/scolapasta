#!/bin/bash
# Scolapasta: builds the app for Apple Silicon + Intel, installs it on this Mac,
# and creates "Scolapasta.dmg" on your Desktop, ready to share.
set -euo pipefail
cd "$(dirname "$0")"

NAME="Scolapasta"
EXE="Scolapasta"
DMG="$HOME/Desktop/Scolapasta.dmg"

if ! xcrun --find swiftc >/dev/null 2>&1; then
  echo "Apple's command line tools are missing. Run:  xcode-select --install"
  exit 1
fi
SDK="$(xcrun --sdk macosx --show-sdk-path)"

rm -rf build && mkdir -p build
for ARCH in arm64 x86_64; do
  echo "Building for ${ARCH}…"
  xcrun swiftc -O -parse-as-library -sdk "$SDK" -target "${ARCH}-apple-macos13.0" \
    Sources/Scolapasta/*.swift -o "build/$EXE-$ARCH"
done
lipo -create -output "build/$EXE" "build/$EXE-arm64" "build/$EXE-x86_64"

APP="build/$NAME.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
mv "build/$EXE" "$APP/Contents/MacOS/$EXE"
cp Info.plist "$APP/Contents/Info.plist"
cp AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
codesign --force --deep --sign - "$APP"

echo "Making the installer…"
STAGE="build/dmg"
mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
cp "How to install.png" "$STAGE/How to install.png"
rm -f "$DMG"
hdiutil create -volname "$NAME" -srcfolder "$STAGE" -ov -format UDZO "$DMG" >/dev/null

echo "Installing on this Mac…"
pkill -x "$EXE" 2>/dev/null && sleep 2 || true
pkill -x ParraOffload 2>/dev/null && sleep 1 || true
pkill -x EllesOffloader 2>/dev/null && sleep 1 || true
rm -rf "/Applications/Parra Offload.app" "/Applications/Elle's Offloader.app" "/Applications/$NAME.app"
cp -R "$APP" /Applications/
touch "/Applications/$NAME.app"
open "/Applications/$NAME.app" || { sleep 2; open "/Applications/$NAME.app"; }

echo ""
echo "Done."
echo "  • Installed: /Applications/$NAME.app (look for the SD-card icon in your menu bar)"
echo "  • Share this file: $DMG"

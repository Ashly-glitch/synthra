#!/bin/bash
# Builds Synthra.app and Synthra-mac.dmg into mac/dist.
#   ./build.sh                          the app opens its built-in copy of the website
#   ./build.sh https://you.github.io/synthra/#chat    the app opens your online website
set -euo pipefail
cd "$(dirname "$0")"
URL="${1:-}"
VERSION="${VERSION:-1.2.0}"
OUT=dist; APP="$OUT/Synthra.app"; TMP="$(mktemp -d)"
rm -rf "$OUT"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

echo "• Compiling…"
swiftc -O -target arm64-apple-macos12 -parse-as-library Synthra.swift Browser.swift -o "$TMP/arm64"
# Intel Macs too (macOS 13 and newer).
if swiftc -O -target x86_64-apple-macos13 -parse-as-library Synthra.swift Browser.swift -o "$TMP/x86_64" 2>/dev/null; then
  lipo -create "$TMP/arm64" "$TMP/x86_64" -output "$APP/Contents/MacOS/Synthra"; echo "  (Apple silicon + Intel)"
else
  cp "$TMP/arm64" "$APP/Contents/MacOS/Synthra"; echo "  (Apple silicon Macs: M1 and newer)"
fi

echo "• Making the icon…"
ICONSET="$TMP/Synthra.iconset"; mkdir -p "$ICONSET"
swift make-icon.swift icon.svg "$TMP/icon1024.png" 1024
for s in 16 32 128 256 512; do
  sips -z $s $s "$TMP/icon1024.png" --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
  d=$((s*2)); sips -z $d $d "$TMP/icon1024.png" --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/Synthra.icns"

echo "• Adding the website…"
cp -R ../docs "$APP/Contents/Resources/site"
rm -rf "$APP/Contents/Resources/site/downloads"     # the website's installer doesn't belong inside the app

URLKEY=""
[ -n "$URL" ] && URLKEY="<key>SynthraURL</key><string>$URL</string>"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Synthra</string>
  <key>CFBundleDisplayName</key><string>Synthra</string>
  <key>CFBundleIdentifier</key><string>app.synthra.desktop</string>
  <key>CFBundleExecutable</key><string>Synthra</string>
  <key>CFBundleIconFile</key><string>Synthra</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>LSMinimumSystemVersionByArchitecture</key><dict><key>arm64</key><string>12.0</string><key>x86_64</key><string>13.0</string></dict>
  <key>LSApplicationCategoryType</key><string>public.app-category.productivity</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSAppTransportSecurity</key><dict><key>NSAllowsArbitraryLoadsInWebContent</key><true/></dict>
  <key>NSHumanReadableCopyright</key><string>© Synthra</string>
  $URLKEY
</dict></plist>
PLIST
plutil -lint "$APP/Contents/Info.plist" >/dev/null

echo "• Signing (ad-hoc)…"
codesign --force --deep --sign - "$APP"

echo "• Making Synthra-mac.dmg…"
STAGE="$TMP/dmg"; mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "Install Synthra" -srcfolder "$STAGE" -ov -format UDZO "$OUT/Synthra-mac.dmg" >/dev/null
rm -rf "$TMP"
mkdir -p ../docs/downloads && cp "$OUT/Synthra-mac.dmg" ../docs/downloads/      # what the website hands out
echo "Done: $(pwd)/$OUT"

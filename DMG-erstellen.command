#!/bin/bash
# Baut "CIF Spedition.app" und packt sie in CIF-Spedition.dmg
# Voraussetzung: Xcode ist installiert (Mac App Store) und wurde einmal gestartet.
set -euo pipefail
cd "$(dirname "$0")"

VERSION="0.1"
# Build-Nummer: bei GitHub die Nummer des Laufs (für das Selbst-Update der App)
BUILD_NR="${GITHUB_RUN_NUMBER:-1}"
APP_NAME="CIF Spedition"
APP="build/${APP_NAME}.app"

echo "▶︎ Baue die App (kann beim ersten Mal einige Minuten dauern) …"
swift build -c release --arch arm64 --arch x86_64
BIN_DIR=$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)

echo "▶︎ Erzeuge App-Paket …"
rm -rf build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/CIFSpedition" "$APP/Contents/MacOS/CIFSpedition"

echo "▶︎ Erzeuge App-Symbol (C.I.F) …"
(
    set -e
    mkdir -p build/AppIcon.iconset
    swift Resources/AppIcon.swift build/icon.png
    for s in 16 32 128 256 512; do
        sips -z $s $s build/icon.png --out "build/AppIcon.iconset/icon_${s}x${s}.png" >/dev/null
        sips -z $((s*2)) $((s*2)) build/icon.png --out "build/AppIcon.iconset/icon_${s}x${s}@2x.png" >/dev/null
    done
    iconutil -c icns build/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"
) || echo "⚠︎ App-Symbol konnte nicht erzeugt werden – App wird ohne Symbol gebaut"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>${APP_NAME}</string>
    <key>CFBundleDisplayName</key><string>${APP_NAME}</string>
    <key>CFBundleIdentifier</key><string>de.cifgmbh.spedition</string>
    <key>CFBundleExecutable</key><string>CIFSpedition</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>${VERSION}.${BUILD_NR}</string>
    <key>CFBundleVersion</key><string>${BUILD_NR}</string>
    <key>CFBundleDevelopmentRegion</key><string>de</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.business</string>
    <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

# Ad-hoc-Signatur (ohne Apple-Entwicklerkonto)
codesign --force --deep --sign - "$APP"

echo "▶︎ Erzeuge DMG …"
mkdir -p build/dmg
cp -R "$APP" build/dmg/
ln -s /Applications build/dmg/Programme
rm -f CIF-Spedition.dmg
hdiutil create -volname "${APP_NAME}" -srcfolder build/dmg -ov -format UDZO CIF-Spedition.dmg

echo "✅ Fertig: $(pwd)/CIF-Spedition.dmg"
if [ -z "${CI:-}" ]; then open -R CIF-Spedition.dmg; fi

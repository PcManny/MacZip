#!/bin/bash
# Baut MacZip.app. Mit --install wird die App nach /Applications kopiert und gestartet.
set -euo pipefail
cd "$(dirname "$0")"

# Xcodes Compiler nutzen (die Command Line Tools allein reichen für SwiftUI nicht).
[ -d /Applications/Xcode.app ] && export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
# Universal: läuft auf Apple-Chip und Intel-Macs.
swift build -c release --arch arm64 --arch x86_64
BIN="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/MacZip"
APP="build/MacZip.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/"
cp Resources/Info.plist "$APP/Contents/"
cp Resources/AppIcon.icns Resources/7-Zip-Lizenz.txt "$APP/Contents/Resources/"
# Offizielles 7-Zip (www.7-zip.org, 26.00) für verschlüsselte 7z/RAR und 7z mit Passwort
mkdir -p "$APP/Contents/Helpers"
cp Resources/Helpers/7zz "$APP/Contents/Helpers/"

# Signieren wie bei MacCleaner: --public = Developer ID (für andere Macs), sonst Apple Development.
if [[ "${1:-}" == "--public" ]]; then
    IDENTITY=$(security find-identity -v -p codesigning | awk '/Developer ID Application/ {print $2; exit}')
else
    IDENTITY=$(security find-identity -v -p codesigning | awk '/Apple Development/ {print $2; exit}')
fi
if [[ -z "${IDENTITY:-}" ]]; then
    codesign --force --options runtime --sign - "$APP/Contents/Helpers/7zz"
    codesign --force --options runtime --sign - "$APP"
else
    codesign --force --options runtime --timestamp --sign "$IDENTITY" "$APP/Contents/Helpers/7zz"
    codesign --force --options runtime --timestamp --sign "$IDENTITY" "$APP"
fi
echo "Fertig: $APP"

# --public: bei Apple beglaubigen (Notar-Profil wie bei MacCleaner), dann ZIP + DMG für GitHub in build/.
NOTARY_PROFILE="MacCleaner-Notar"   # angelegt mit: xcrun notarytool store-credentials
if [[ "${1:-}" == "--public" ]]; then
    STAGE="build/zip/MacZip"
    rm -rf build/zip build/MacZip.zip build/MacZip.dmg
    if [[ -n "${IDENTITY:-}" ]] && xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" >/dev/null 2>&1; then
        echo "Wird bei Apple beglaubigt (dauert meist 1–5 Minuten) …"
        ditto -c -k --keepParent "$APP" build/notar.zip
        xcrun notarytool submit build/notar.zip --keychain-profile "$NOTARY_PROFILE" --wait | tee build/notar.log
        rm -f build/notar.zip
        grep -q "status: Accepted" build/notar.log || { echo "Beglaubigung fehlgeschlagen – siehe build/notar.log"; exit 1; }
        xcrun stapler staple "$APP"
        spctl -a -vv -t exec "$APP"
    else
        echo "Hinweis: ohne Beglaubigung (kein Developer-ID-Zertifikat oder kein Notar-Profil)."
    fi
    mkdir -p "$STAGE"
    cp -R "$APP" "$STAGE/"
    cp Resources/BitteZuerstLesen.html "$STAGE/Bitte zuerst lesen.html"
    ditto -c -k --sequesterRsrc --keepParent "$STAGE" build/MacZip.zip
    NOTARY_PROFILE="$NOTARY_PROFILE" Tools/make_dmg.sh "$APP" build/MacZip.dmg Resources/dmg-background.png "$STAGE/Bitte zuerst lesen.html"
    rm -rf build/zip
    echo "Öffentliche Pakete: build/MacZip.zip und build/MacZip.dmg"
fi
if [[ "${1:-}" == "--install" ]]; then
    pkill -x MacZip || true
    sleep 1
    rm -rf /Applications/MacZip.app
    cp -R "$APP" /Applications/
    /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f /Applications/MacZip.app
    /System/Library/CoreServices/pbs -update || true
    open /Applications/MacZip.app
    echo "Installiert in /Applications und gestartet."
fi

#!/bin/bash
set -euo pipefail

SOURCE_DIR="$(cd "$(dirname "$0")/.." && pwd)"
PROJECT_ROOT="$(cd "$SOURCE_DIR/.." && pwd)"
APP="$PROJECT_ROOT/StatsView.app"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$SOURCE_DIR/Info.plist")"
STAGING="$SOURCE_DIR/.build/dmg-staging"
DMG="$PROJECT_ROOT/StatsView-$VERSION.dmg"

cd "$PROJECT_ROOT"

"$SOURCE_DIR/Scripts/build.sh"

echo "==> Erzeuge DMG"
rm -rf "$STAGING"
mkdir -p "$STAGING"
cp -R "$APP" "$STAGING/"
ln -s /Applications "$STAGING/Applications"

rm -f "$DMG"
hdiutil create \
    -volname "StatsView" \
    -srcfolder "$STAGING" \
    -ov \
    -format UDZO \
    "$DMG" >/dev/null
rm -rf "$STAGING"

SIGN_IDENTITY="${SIGN_IDENTITY:--}"
if [ "$SIGN_IDENTITY" != "-" ]; then
    echo "==> Signiere DMG"
    codesign --force --timestamp --sign "$SIGN_IDENTITY" "$DMG" >/dev/null

    if [ -n "${NOTARY_PROFILE:-}" ]; then
        if xcrun --find notarytool >/dev/null 2>&1; then
            echo "==> Notarisiere DMG (kann einige Minuten dauern)"
            xcrun notarytool submit "$DMG" \
                --keychain-profile "$NOTARY_PROFILE" \
                --wait
            xcrun stapler staple "$DMG"
            xcrun stapler validate "$DMG"
        else
            echo "Warnung: notarytool nicht gefunden. Für die Notarisierung wird Xcode benötigt." >&2
        fi
    else
        echo "Hinweis: NOTARY_PROFILE ist nicht gesetzt; DMG wurde nicht notarisiert." >&2
    fi
else
    echo "Hinweis: Keine Developer ID gesetzt; die App ist ad-hoc signiert und nicht notarisiert." >&2
    echo "Beim ersten Start auf anderen Macs: Rechtsklick > Öffnen oder Systemeinstellungen > Datenschutz & Sicherheit > Öffnen." >&2
fi

echo
echo "Fertig:"
echo "  $APP"
echo "  $PROJECT_ROOT/StatsView.zip"
echo "  $DMG"

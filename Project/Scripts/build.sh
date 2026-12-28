#!/bin/bash
set -euo pipefail

SOURCE_DIR="$(cd "$(dirname "$0")/.." && pwd)"
PROJECT_ROOT="$(cd "$SOURCE_DIR/.." && pwd)"
APP="$PROJECT_ROOT/StatsView.app"
ICONSET="$SOURCE_DIR/.build/AppIcon.iconset"
ICON_PNG="$SOURCE_DIR/.build/icon-1024.png"
ICON_FILE="$SOURCE_DIR/Resources/AppIcon.icns"
BUILD="$SOURCE_DIR/.build"
SDK="$(xcrun --sdk macosx --show-sdk-path)"

cd "$SOURCE_DIR"
mkdir -p "$BUILD"

echo "==> Kompiliere arm64"
xcrun --sdk macosx swiftc \
    -O -whole-module-optimization \
    -target arm64-apple-macos14.0 \
    -sdk "$SDK" \
    Sources/StatsView/*.swift \
    -o "$BUILD/StatsView-arm64" \
    -framework AppKit -framework SwiftUI -framework IOKit -framework ServiceManagement

echo "==> Kompiliere x86_64"
xcrun --sdk macosx swiftc \
    -O -whole-module-optimization \
    -target x86_64-apple-macos14.0 \
    -sdk "$SDK" \
    Sources/StatsView/*.swift \
    -o "$BUILD/StatsView-x86_64" \
    -framework AppKit -framework SwiftUI -framework IOKit -framework ServiceManagement

echo "==> Fasse zu Universal-Binary zusammen"
lipo -create "$BUILD/StatsView-arm64" "$BUILD/StatsView-x86_64" -output "$BUILD/StatsView-universal"
lipo -info "$BUILD/StatsView-universal"

if [ ! -f "$ICON_FILE" ] || [ "$SOURCE_DIR/Scripts/make-icon.swift" -nt "$ICON_FILE" ]; then
    echo "==> Erzeuge App-Icon"
    mkdir -p "$SOURCE_DIR/Resources"
    swift "$SOURCE_DIR/Scripts/make-icon.swift" "$ICON_PNG"

    rm -rf "$ICONSET"
    mkdir -p "$ICONSET"
    for icon_size in 16 32 128 256 512; do
        sips -z "$icon_size" "$icon_size" "$ICON_PNG" \
            --out "$ICONSET/icon_${icon_size}x${icon_size}.png" >/dev/null
        sips -z "$((icon_size * 2))" "$((icon_size * 2))" "$ICON_PNG" \
            --out "$ICONSET/icon_${icon_size}x${icon_size}@2x.png" >/dev/null
    done
    iconutil -c icns "$ICONSET" -o "$ICON_FILE"
fi

echo "==> Baue App-Bundle"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BUILD/StatsView-universal" "$APP/Contents/MacOS/StatsView"
cp "$SOURCE_DIR/Info.plist" "$APP/Contents/Info.plist"
cp "$ICON_FILE" "$APP/Contents/Resources/AppIcon.icns"

for localization in "$SOURCE_DIR"/Resources/*.lproj; do
    [ -d "$localization" ] || continue
    cp -R "$localization" "$APP/Contents/Resources/"
done

SIGN_IDENTITY="${SIGN_IDENTITY:--}"
if [ "$SIGN_IDENTITY" = "-" ]; then
    echo "==> Signiere ad-hoc"
    codesign --force --sign - "$APP" >/dev/null
else
    echo "==> Signiere mit: $SIGN_IDENTITY"
    codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "$APP" >/dev/null
    codesign --verify --strict --verbose=1 "$APP" >/dev/null
fi

echo "==> Erzeuge ZIP"
rm -f "$PROJECT_ROOT/StatsView.zip"
ditto -c -k --keepParent "$APP" "$PROJECT_ROOT/StatsView.zip"

echo
echo "Fertig:"
echo "  $APP"
echo "  $PROJECT_ROOT/StatsView.zip"
echo
echo "Starten mit: open \"$APP\""

#!/bin/bash
# Builds a universal ComicConverter.app and distributable DMG.
set -e
cd "$(dirname "$0")"

APP="ComicConverter.app"
DMG="ComicConverter-universal.dmg"
BUILD_DIR="$(mktemp -d)"
trap 'rm -rf "$BUILD_DIR"' EXIT

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

# --- Compile
SOURCES=(Sources/*/*.swift)
for ARCH in arm64 x86_64; do
  swiftc -parse-as-library -O \
    -target "${ARCH}-apple-macos13.0" \
    "${SOURCES[@]}" \
    -o "$BUILD_DIR/ComicConverter-$ARCH"
done
lipo -create \
  "$BUILD_DIR/ComicConverter-arm64" \
  "$BUILD_DIR/ComicConverter-x86_64" \
  -output "$APP/Contents/MacOS/ComicConverter"

# --- App icon (AppIcon.png -> AppIcon.icns)
if [ -f AppIcon.png ]; then
  ICONSET="$BUILD_DIR/AppIcon.iconset"
  mkdir -p "$ICONSET"
  for size in 16 32 128 256 512; do
    sips -z $size $size AppIcon.png --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
    double=$((size * 2))
    sips -z $double $double AppIcon.png --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
  done
  iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
fi

# --- Info.plist
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Comic Converter</string>
  <key>CFBundleDisplayName</key><string>Comic Converter</string>
  <key>CFBundleIdentifier</key><string>com.local.comicconverter</string>
  <key>CFBundleExecutable</key><string>ComicConverter</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>NSHumanReadableCopyright</key><string>© 2026 Nnamdi Chidume</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
</dict>
</plist>
PLIST

# Ad-hoc sign so macOS will launch it
codesign --force --deep --sign - "$APP"

# Refresh Finder's icon cache for this bundle
touch "$APP"

# --- Package DMG
STAGING="$BUILD_DIR/dmg"
mkdir -p "$STAGING"
cp -R "$APP" "$STAGING/"
ln -s /Applications "$STAGING/Applications"
hdiutil create \
  -volname "Comic Converter" \
  -srcfolder "$STAGING" \
  -ov \
  -format UDZO \
  "$DMG"

echo "Built universal $APP"
echo "Created $DMG"

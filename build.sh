#!/bin/bash
# Builds ComicConverter.app using only the Swift toolchain (Xcode or Command Line Tools).
set -e
cd "$(dirname "$0")"

APP="ComicConverter.app"
ARCH="$(uname -m)"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

swiftc -parse-as-library -O \
  -target "${ARCH}-apple-macos13.0" \
  ComicConverter.swift \
  -o "$APP/Contents/MacOS/ComicConverter"

cat > "$APP/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Comic Converter</string>
  <key>CFBundleDisplayName</key><string>Comic Converter</string>
  <key>CFBundleIdentifier</key><string>com.local.comicconverter</string>
  <key>CFBundleExecutable</key><string>ComicConverter</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
</dict>
</plist>
EOF

# Ad-hoc sign so macOS will launch it
codesign --force --deep --sign - "$APP"

echo "Built $APP"
echo "Run with: open $APP"

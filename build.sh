#!/bin/sh
# Builds Tokenstrip.app next to this script. Run: sh build.sh
set -e
cd "$(dirname "$0")"
APP=Tokenstrip.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
xcrun swiftc -O -swift-version 5 main.swift -o "$APP/Contents/MacOS/Tokenstrip"
cat > "$APP/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Tokenstrip</string>
  <key>CFBundleIdentifier</key><string>local.tokenstrip</string>
  <key>CFBundleExecutable</key><string>Tokenstrip</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
</dict></plist>
EOF
codesign --force --sign - "$APP"
echo "built $APP"

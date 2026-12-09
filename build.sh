#!/bin/bash
# Builds Tuck.app (menu bar item hider for macOS 27) with only Command Line Tools.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
APP="$HERE/build/Tuck.app"
MACOS="$APP/Contents/MacOS"
rm -rf "$APP"
mkdir -p "$MACOS" "$APP/Contents/Resources"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key>                <string>Tuck</string>
  <key>CFBundleDisplayName</key>         <string>Tuck</string>
  <key>CFBundleIdentifier</key>          <string>local.tuck</string>
  <key>CFBundleExecutable</key>          <string>Tuck</string>
  <key>CFBundlePackageType</key>         <string>APPL</string>
  <key>CFBundleShortVersionString</key>  <string>1.0</string>
  <key>CFBundleVersion</key>             <string>1</string>
  <key>LSMinimumSystemVersion</key>      <string>27.0</string>
  <key>LSUIElement</key>                 <true/>
  <key>NSHighResolutionCapable</key>     <true/>
  <key>CFBundleIconFile</key>            <string>AppIcon</string>
  <key>NSHumanReadableCopyright</key>    <string>Tuck</string>
</dict>
</plist>
PLIST
[ -f "$HERE/icon/AppIcon.icns" ] && cp "$HERE/icon/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
echo "compiling..."
swiftc -O -parse-as-library -swift-version 5 -target arm64-apple-macos27.0 \
  -framework SwiftUI -framework AppKit -framework Carbon \
  -o "$MACOS/Tuck" "$HERE"/Sources/*.swift
codesign --force --sign - "$APP" >/dev/null 2>&1 || true
echo "built: $APP"

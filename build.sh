#!/bin/zsh
# Builds dist/QuickBreak.app and dist/QuickBreak-<version>.dmg (Apple silicon + Intel).
# Needs only the Xcode Command Line Tools: xcode-select --install
set -e
cd "$(dirname "$0")"
VERSION=0.4.1
BUNDLE_ID=io.github.poliscinotdatasci.quickbreak
SDK="$(xcrun --show-sdk-path)"
APP=dist/QuickBreak.app
rm -rf dist
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" dist/tmp

# Apple silicon from macOS 11. Intel from macOS 13: newer Swift toolchains no longer link Intel builds for 11 and 12.
swiftc -O -target arm64-apple-macos11.0 -sdk "$SDK" Sources/*.swift -o dist/tmp/QuickBreak-arm64
swiftc -O -target x86_64-apple-macos13.0 -sdk "$SDK" Sources/*.swift -o dist/tmp/QuickBreak-x86_64
lipo -create dist/tmp/QuickBreak-arm64 dist/tmp/QuickBreak-x86_64 -output "$APP/Contents/MacOS/QuickBreak"

swiftc -sdk "$SDK" scripts/icon.swift -o dist/tmp/icon
dist/tmp/icon dist/tmp/AppIcon.iconset
iconutil -c icns dist/tmp/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"
cp -R Resources/rules.json Resources/zh-Hans.lproj Resources/zh-Hant.lproj "$APP/Contents/Resources/"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundleName</key><string>QuickBreak</string>
  <key>CFBundleExecutable</key><string>QuickBreak</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>LSMinimumSystemVersion</key><string>11.0</string>
  <key>LSUIElement</key><true/>
  <key>NSAppleEventsUsageDescription</key><string>QuickBreak reads the domain of the current browser tab to tell work sites from video sites. Only the domain is recorded, never the full address.</string>
  <key>NSCameraUsageDescription</key><string>QuickBreak uses the camera during breaks to check that you did the moves. Images are processed on this Mac and never saved.</string>
</dict></plist>
PLIST
codesign --force --sign - "$APP"

# The disk image: drag the app onto the Applications link.
mkdir dist/tmp/dmg
cp -R "$APP" dist/tmp/dmg/
ln -s /Applications dist/tmp/dmg/Applications
cp Resources/first-open.txt "dist/tmp/dmg/第一次打开请看这里.txt"
cp Resources/first-open-en.txt "dist/tmp/dmg/Read me before opening.txt"
hdiutil create -quiet -volname QuickBreak -srcfolder dist/tmp/dmg -format UDZO -ov "dist/QuickBreak-$VERSION.dmg"
rm -rf dist/tmp
echo "built dist/QuickBreak-$VERSION.dmg"

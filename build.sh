#!/bin/zsh
# Builds dist/Pulsar.app. To build and install into Applications, run ./install.sh.
set -e
cd "$(dirname "$0")"
APP=dist/Pulsar.app
rm -rf "$APP"
mkdir -p dist
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp icon/AppIcon.icns "$APP/Contents/Resources/"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Pulsar</string>
  <key>CFBundleDisplayName</key><string>Pulsar</string>
  <key>CFBundleIdentifier</key><string>local.pulsar</string>
  <key>CFBundleExecutable</key><string>Pulsar</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSPrincipalClass</key><string>NSApplication</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSMicrophoneUsageDescription</key><string>Pulsar listens to your voice to follow along with your script.</string>
  <key>NSSpeechRecognitionUsageDescription</key><string>Pulsar recognizes your speech on-device to know which word you're on.</string>
</dict></plist>
PLIST
swiftc -O -swift-version 5 main.swift Tracking.swift -o "$APP/Contents/MacOS/Pulsar"

# Sign with your Apple Development certificate if you have one. A stable
# signature lets macOS remember the microphone/speech permission across
# rebuilds; ad-hoc signing ("-") works too but may ask again after each build.
# Override with: SIGN_ID="Developer ID Application: …" ./build.sh
SIGN_ID=${SIGN_ID:-$(security find-identity -v -p codesigning 2>/dev/null | grep -m1 "Apple Development" | awk '{print $2}')}
codesign --force --sign "${SIGN_ID:--}" "$APP"
echo "Built $(pwd)/$APP"

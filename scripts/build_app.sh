#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

CONFIG="${1:-release}"
APP_NAME="Murmur"
APP_BUNDLE="$ROOT_DIR/dist/$APP_NAME.app"
CONTENTS="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS/MacOS"
RESOURCES_DIR="$CONTENTS/Resources"

echo "==> Building $APP_NAME ($CONFIG)..."
swift build -c "$CONFIG"

BIN_PATH="$(swift build -c "$CONFIG" --show-bin-path)/$APP_NAME"
if [[ ! -f "$BIN_PATH" ]]; then
  echo "Error: Binary not found at $BIN_PATH"
  exit 1
fi

echo "==> Assembling $APP_BUNDLE..."
rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

cp "$BIN_PATH" "$MACOS_DIR/$APP_NAME"
chmod +x "$MACOS_DIR/$APP_NAME"

# Generate crisp .icns app icon
ICONSET_DIR="$(mktemp -d)/Murmur.iconset"
swift "$ROOT_DIR/scripts/generate_icon.swift" "$ICONSET_DIR"
iconutil -c icns "$ICONSET_DIR" -o "$RESOURCES_DIR/Murmur.icns"
rm -rf "$(dirname "$ICONSET_DIR")"

# Write Info.plist
cat > "$CONTENTS/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>Murmur</string>
    <key>CFBundleIconFile</key>
    <string>Murmur</string>
    <key>CFBundleIdentifier</key>
    <string>com.murmur.app</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>Murmur</string>
    <key>CFBundleDisplayName</key>
    <string>Murmur</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>26.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSMicrophoneUsageDescription</key>
    <string>Murmur needs microphone access to transcribe your voice into text on-device.</string>
    <key>NSSpeechRecognitionUsageDescription</key>
    <string>Murmur uses Apple's on-device neural speech engine to transcribe your dictation with minimal latency.</string>
</dict>
</plist>
EOF

# Pick a real signing identity so macOS TCC (Accessibility/Microphone) persists across rebuilds.
SIGN_IDENTITY=""
if security find-identity -v -p codesigning | grep -q "Apple Development"; then
  SIGN_IDENTITY="$(security find-identity -v -p codesigning | grep "Apple Development" | head -n 1 | awk -F'"' '{print $2}')"
elif security find-identity -v -p codesigning | grep -q "Murmur Local Development"; then
  SIGN_IDENTITY="Murmur Local Development"
else
  SIGN_IDENTITY="-"
fi

echo "==> Code signing with identity: $SIGN_IDENTITY..."
codesign --force --deep --sign "$SIGN_IDENTITY" --identifier "com.murmur.app" "$APP_BUNDLE"
codesign -dr - "$APP_BUNDLE" 2>&1 || true

# Install into /Applications/Murmur.app so macOS Accessibility TCC persists reliably across rebuilds
if [[ -w "/Applications" ]]; then
  echo "==> Syncing to /Applications/Murmur.app..."
  rm -rf "/Applications/Murmur.app"
  ditto "$APP_BUNDLE" "/Applications/Murmur.app"
fi

echo "==> Done! Built $APP_BUNDLE (and /Applications/Murmur.app)"

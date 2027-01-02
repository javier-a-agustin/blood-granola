#!/usr/bin/env bash
# Package müsli as an ad-hoc (or local-dev) signed macOS .app bundle with
# microphone, system-audio, and screen-capture TCC usage descriptions.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "scripts/bundle-macos.sh is for macOS only." >&2
  exit 1
fi

export PATH="/Library/Developer/CommandLineTools/usr/bin:$HOME/.blood/bin:$PATH"
export BLOOD_DAEMON="${BLOOD_DAEMON:-1}"
if [[ -z "${DEVELOPER_DIR:-}" && -d "/Library/Developer/CommandLineTools" ]]; then
  export DEVELOPER_DIR="/Library/Developer/CommandLineTools"
fi
if [[ -z "${SDKROOT:-}" && -d "/Library/Developer/CommandLineTools/SDKs/MacOSX.sdk" ]]; then
  export SDKROOT="$(cd /Library/Developer/CommandLineTools/SDKs/MacOSX.sdk && pwd -P)"
fi
if [[ -z "${BLOOD_CC:-}" && -x "/Library/Developer/CommandLineTools/usr/bin/clang" ]]; then
  export BLOOD_CC="/Library/Developer/CommandLineTools/usr/bin/clang"
fi

PROFILE="${1:-release}"
BUILD_DIR="$ROOT/.blood-build/$PROFILE"
mkdir -p "$BUILD_DIR"
BIN="$BUILD_DIR/granola"

if [[ "$PROFILE" == "debug" ]]; then
  blood build --dev granola.main -o "$BIN"
else
  PROFILE=release
  blood build granola.main -o "$BIN"
fi
[[ -x "$BIN" ]]

OUTPUT_DIR="${2:-$ROOT/dist}"
mkdir -p "$OUTPUT_DIR"
STAGING="$(mktemp -d "$OUTPUT_DIR/.musli-bundle.XXXXXX")"
APP="$STAGING/müsli.app"
trap 'rm -rf "$STAGING"' EXIT

CONTENTS="$APP/Contents"
MACOS_DIR="$CONTENTS/MacOS"
mkdir -p "$MACOS_DIR"

cp "$BIN" "$MACOS_DIR/musli"
chmod +x "$MACOS_DIR/musli"

if [[ -f "$ROOT/libgranola_whisper.dylib" ]]; then
  cp "$ROOT/libgranola_whisper.dylib" "$MACOS_DIR/libgranola_whisper.dylib"
fi

mkdir -p "$CONTENTS/Resources/models" "$MACOS_DIR/models"
if [[ -f "$ROOT/models/ggml-base.bin" ]]; then
  cp "$ROOT/models/ggml-base.bin" "$CONTENTS/Resources/models/ggml-base.bin"
  cp "$ROOT/models/ggml-base.bin" "$MACOS_DIR/models/ggml-base.bin"
fi

cat > "$CONTENTS/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>en</string>
  <key>CFBundleDisplayName</key>
  <string>müsli</string>
  <key>CFBundleExecutable</key>
  <string>musli</string>
  <key>CFBundleIdentifier</key>
  <string>com.musli.app</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>müsli</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>0.0.3</string>
  <key>CFBundleVersion</key>
  <string>1</string>
  <key>LSMinimumSystemVersion</key>
  <string>15.0</string>
  <key>NSHighResolutionCapable</key>
  <true/>
  <key>NSMicrophoneUsageDescription</key>
  <string>müsli uses the microphone to capture and transcribe your side of meetings locally.</string>
  <key>NSAudioCaptureUsageDescription</key>
  <string>müsli captures system audio to transcribe meeting participants locally.</string>
  <key>NSScreenCaptureUsageDescription</key>
  <string>müsli captures system audio via ScreenCaptureKit when CoreAudio process taps are unavailable.</string>
</dict>
</plist>
EOF

plutil -lint "$CONTENTS/Info.plist" >/dev/null

SIGN_ID="${MUSLI_CODESIGN_ID:-}"
if [[ -z "$SIGN_ID" ]]; then
  if security find-identity -v -p codesigning 2>/dev/null | grep -q '"müsli Local Dev"'; then
    SIGN_ID="müsli Local Dev"
  else
    SIGN_ID="-"
  fi
fi

if [[ -f "$MACOS_DIR/libgranola_whisper.dylib" ]]; then
  codesign --force --sign "$SIGN_ID" "$MACOS_DIR/libgranola_whisper.dylib"
fi
codesign --force --deep --sign "$SIGN_ID" "$APP"
codesign --verify --strict --deep "$APP"

DEST="$OUTPUT_DIR/müsli.app"
if [[ -e "$DEST" ]]; then
  trap - EXIT
  mv "$DEST" "$STAGING/previous.app"
  if ! mv "$APP" "$DEST"; then
    mv "$STAGING/previous.app" "$DEST"
    exit 1
  fi
  trap 'rm -rf "$STAGING"' EXIT
else
  mv "$APP" "$DEST"
fi

echo "Bundled: $DEST (signed with: $SIGN_ID)"
echo "Run from repo root (reads .env and models/): ./dist/müsli.app/Contents/MacOS/musli"
echo "Finder / open also works when the bundle includes models/ggml-base.bin: open \"$DEST\""

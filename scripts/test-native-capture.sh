#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "scripts/test-native-capture.sh is for macOS only." >&2
  exit 1
fi

scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT

CC="${BLOOD_CC:-/Library/Developer/CommandLineTools/usr/bin/clang}"
if [[ ! -x "$CC" ]]; then CC="clang"; fi
SDK="${SDKROOT:-}"
if [[ -z "$SDK" && -d "/Library/Developer/CommandLineTools/SDKs/MacOSX.sdk" ]]; then
  SDK="$(cd /Library/Developer/CommandLineTools/SDKs/MacOSX.sdk && pwd -P)"
fi
SDK_ARGS=()
if [[ -n "$SDK" && -d "$SDK" ]]; then SDK_ARGS=(-isysroot "$SDK"); fi

"$CC" "${SDK_ARGS[@]}" -O2 -Wall -Wextra -Werror -fobjc-arc \
  tests/native/capture_macos_tests.m -o "$scratch/capture-test" \
  -framework AVFoundation -framework AudioToolbox -framework CoreAudio \
  -framework CoreGraphics -framework CoreMedia -framework Foundation \
  -framework ScreenCaptureKit
"$scratch/capture-test"

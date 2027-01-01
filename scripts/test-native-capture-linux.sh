#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

if [[ "$(uname -s)" != "Linux" ]]; then
  echo "scripts/test-native-capture-linux.sh is for Linux only." >&2
  exit 1
fi

scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT

CC="${BLOOD_CC:-clang}"
"$CC" -std=c11 -O2 -Wall -Wextra -Werror \
  tests/native/capture_linux_tests.c -ldl -lpthread \
  -o "$scratch/capture-test"
"$scratch/capture-test"

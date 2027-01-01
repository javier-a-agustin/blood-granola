#!/usr/bin/env bash
# Fetch the multilingual Whisper base model and build the local bridge
# from the vendored whisper.cpp tree. Safe to re-run.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

if [[ ! -f vendor/whisper.cpp/CMakeLists.txt ]]; then
  git submodule update --init --recursive vendor/whisper.cpp
fi

cmake -S vendor/whisper.cpp -B vendor/whisper.cpp/build \
  -DWHISPER_BUILD_EXAMPLES=OFF \
  -DWHISPER_BUILD_TESTS=OFF \
  -DWHISPER_BUILD_SERVER=OFF \
  -DGGML_NATIVE=ON \
  -DGGML_OPENMP=OFF \
  -DBUILD_SHARED_LIBS=OFF \
  -DCMAKE_POSITION_INDEPENDENT_CODE=ON \
  -DGGML_CUDA=OFF
cmake --build vendor/whisper.cpp/build --config Release --target whisper -j

LIBDIR="vendor/whisper.cpp/build"
EXTRA_LIBS=()
if [[ "$(uname -s)" == "Darwin" ]]; then
  OUT="libgranola_whisper.dylib"
else
  OUT="libgranola_whisper.so"
  EXTRA_LIBS=(-lm -lpthread)
fi

clang++ -shared -O2 -fPIC -x c++ -std=c++17 native/whisper_bridge.c \
  -I vendor/whisper.cpp/include \
  -I vendor/whisper.cpp/ggml/include \
  -L "$LIBDIR/src" -L "$LIBDIR/ggml/src" -L "$LIBDIR" \
  -lwhisper -lggml -lggml-base -lggml-cpu \
  "${EXTRA_LIBS[@]}" \
  -o "$OUT"

mkdir -p models
if [[ ! -s models/ggml-base.bin ]]; then
  echo "Downloading ggml-base.bin ..."
  curl -L --fail -o models/ggml-base.bin \
    "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-base.bin"
fi
echo "Ready: $OUT and models/ggml-base.bin"

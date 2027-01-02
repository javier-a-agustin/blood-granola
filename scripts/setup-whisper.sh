#!/usr/bin/env bash
# Fetch the multilingual Whisper base model and build the local bridge
# from the vendored whisper.cpp tree. Safe to re-run.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

OS="$(uname -s)"

if [[ "$OS" == "Darwin" ]]; then
  if [[ -z "${DEVELOPER_DIR:-}" && -d "/Library/Developer/CommandLineTools" ]]; then
    export DEVELOPER_DIR="/Library/Developer/CommandLineTools"
  fi
  if [[ -z "${SDKROOT:-}" && -d "/Library/Developer/CommandLineTools/SDKs/MacOSX.sdk" ]]; then
    export SDKROOT="$(cd /Library/Developer/CommandLineTools/SDKs/MacOSX.sdk && pwd -P)"
  fi
fi

if ! command -v cmake >/dev/null 2>&1; then
  if [[ "$OS" == "Darwin" ]]; then
    echo "cmake not found. Install it with: brew install cmake" >&2
  else
    echo "cmake not found. Install cmake and re-run." >&2
  fi
  exit 1
fi

if [[ ! -f vendor/whisper.cpp/CMakeLists.txt ]]; then
  git submodule update --init --recursive vendor/whisper.cpp
fi

LIBDIR="vendor/whisper.cpp/build"
# Clear stale CMake cache if the checkout directory was moved or renamed.
if [[ -f "$LIBDIR/CMakeCache.txt" ]] && ! grep -Fq "CMAKE_HOME_DIRECTORY:INTERNAL=$ROOT/vendor/whisper.cpp" "$LIBDIR/CMakeCache.txt"; then
  rm -rf "$LIBDIR"
fi
CMAKE_FLAGS=(
  -DWHISPER_BUILD_EXAMPLES=OFF
  -DWHISPER_BUILD_TESTS=OFF
  -DWHISPER_BUILD_SERVER=OFF
  -DGGML_NATIVE=ON
  -DGGML_OPENMP=OFF
  -DBUILD_SHARED_LIBS=OFF
  -DCMAKE_POSITION_INDEPENDENT_CODE=ON
  -DGGML_CUDA=OFF
)

if [[ "$OS" == "Darwin" ]]; then
  CMAKE_FLAGS+=(
    -DGGML_METAL=ON
    -DGGML_METAL_EMBED_LIBRARY=ON
    -DGGML_BLAS=ON
  )
fi

cmake -S vendor/whisper.cpp -B "$LIBDIR" "${CMAKE_FLAGS[@]}"
cmake --build "$LIBDIR" --config Release --target whisper -j

STATIC_LIBS=()
for lib in libwhisper.a libggml.a libggml-base.a libggml-cpu.a libggml-metal.a libggml-blas.a; do
  hit="$(find "$LIBDIR" -name "$lib" -type f | head -n 1 || true)"
  if [[ -n "$hit" ]]; then
    STATIC_LIBS+=("$hit")
  fi
done

if [[ "${#STATIC_LIBS[@]}" -lt 2 ]]; then
  echo "Could not find built whisper/ggml static libraries under $LIBDIR" >&2
  exit 1
fi

if [[ "$OS" == "Darwin" ]]; then
  OUT="libgranola_whisper.dylib"
  clang++ -shared -O2 -fPIC \
    -x c++ -std=c++17 native/whisper_bridge.c -x none \
    -I vendor/whisper.cpp/include \
    -I vendor/whisper.cpp/ggml/include \
    "${STATIC_LIBS[@]}" \
    -framework Accelerate -framework Foundation -framework Metal -framework MetalKit \
    -Wl,-install_name,@rpath/libgranola_whisper.dylib \
    -o "$OUT"
else
  OUT="libgranola_whisper.so"
  clang++ -shared -O2 -fPIC \
    -x c++ -std=c++17 native/whisper_bridge.c -x none \
    -I vendor/whisper.cpp/include \
    -I vendor/whisper.cpp/ggml/include \
    "${STATIC_LIBS[@]}" \
    -pthread -lm \
    -o "$OUT"
fi

mkdir -p models
if [[ ! -s models/ggml-base.bin ]]; then
  echo "Downloading ggml-base.bin ..."
  curl -L --fail -o models/ggml-base.bin \
    "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-base.bin"
fi
echo "Ready: $OUT and models/ggml-base.bin"

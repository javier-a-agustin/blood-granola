# Fetch the multilingual Whisper base model and build granola_whisper.dll
# from the vendored whisper.cpp tree. Safe to re-run.
$ErrorActionPreference = "Stop"
$Root = Split-Path -Parent $PSScriptRoot
Set-Location $Root

$Cmake = @(
  "C:\Program Files\CMake\bin\cmake.exe",
  "C:\Program Files (x86)\Microsoft Visual Studio\18\BuildTools\Common7\IDE\CommonExtensions\Microsoft\CMake\CMake\bin\cmake.exe",
  "C:\Program Files\Microsoft Visual Studio\18\BuildTools\Common7\IDE\CommonExtensions\Microsoft\CMake\CMake\bin\cmake.exe"
) | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $Cmake) {
  $found = Get-Command cmake -ErrorAction SilentlyContinue
  if ($found) { $Cmake = $found.Source }
}
if (-not $Cmake) { throw "CMake was not found. Install Visual Studio Build Tools with CMake." }

if (-not (Test-Path "vendor\whisper.cpp\CMakeLists.txt")) {
  git submodule update --init --recursive vendor/whisper.cpp
}

$BuildDir = "vendor\whisper.cpp\build"
& $Cmake -S vendor\whisper.cpp -B $BuildDir `
  -DWHISPER_BUILD_EXAMPLES=OFF `
  -DWHISPER_BUILD_TESTS=OFF `
  -DWHISPER_BUILD_SERVER=OFF `
  -DGGML_NATIVE=ON `
  -DBUILD_SHARED_LIBS=OFF `
  -DGGML_CUDA=OFF
if ($LASTEXITCODE -ne 0) { throw "CMake configure failed" }
& $Cmake --build $BuildDir --config Release --target whisper
if ($LASTEXITCODE -ne 0) { throw "whisper.cpp build failed" }

$LibDirs = @(
  "$BuildDir\Release",
  "$BuildDir\src\Release",
  "$BuildDir\ggml\src\Release",
  "$BuildDir",
  "$BuildDir\src",
  "$BuildDir\ggml\src"
) | Where-Object { Test-Path $_ }

$Libs = @()
foreach ($name in @("whisper.lib", "ggml.lib", "ggml-base.lib", "ggml-cpu.lib")) {
  $hit = $null
  foreach ($dir in $LibDirs) {
    $candidate = Join-Path $dir $name
    if (Test-Path $candidate) { $hit = $candidate; break }
  }
  if ($hit) { $Libs += $hit }
}
if ($Libs.Count -lt 2) { throw "Could not find whisper/ggml libraries under $BuildDir" }

$Clang = "C:\Program Files\LLVM\bin\clang++.exe"
if (-not (Test-Path $Clang)) {
  $found = Get-Command clang++ -ErrorAction SilentlyContinue
  if ($found) { $Clang = $found.Source } else { throw "clang++ was not found" }
}

& $Clang -c -O2 -std=c++17 -x c++ native\whisper_bridge.c `
  -I vendor\whisper.cpp\include `
  -I vendor\whisper.cpp\ggml\include `
  -o whisper_bridge.obj
if ($LASTEXITCODE -ne 0) { throw "whisper_bridge.c compile failed" }
& $Clang -shared -O2 whisper_bridge.obj @Libs -ladvapi32 -o granola_whisper.dll
if ($LASTEXITCODE -ne 0) { throw "granola_whisper.dll build failed" }

New-Item -ItemType Directory -Force -Path models | Out-Null
$Model = "models\ggml-base.bin"
if (-not (Test-Path $Model) -or ((Get-Item $Model).Length -lt 1000000)) {
  Write-Output "Downloading ggml-base.bin ..."
  Invoke-WebRequest -Uri "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-base.bin" -OutFile $Model
}
Write-Output "Ready: granola_whisper.dll and $Model"

# müsli

Desktop meeting notepad similar to Granola. Blood 0.0.26. Package name is `musli`; the window title is `müsli`.

## Platforms

- Windows 11 x86-64: WASAPI capture, Win32 UI
- Linux x86-64: PulseAudio/PipeWire capture, Wayland/X11 + Vulkan UI
- macOS 15+ Apple Silicon: CoreAudio / ScreenCaptureKit capture, AppKit UI

Capture always returns 16 kHz mono int16 through the `wasapi_*` C API:

- Windows: `native/wasapi_shim.c` + `native/mic_permission.c`
- Linux: `native/linux_capture.c`
- macOS: `native/macos_capture.m`

## Build and test

```bash
git submodule update --init --recursive
blood check
blood test
blood build
```

Local Whisper:

- Windows: `powershell -File scripts/setup-whisper.ps1` → `granola_whisper.dll`
- Linux/macOS: `bash scripts/setup-whisper.sh` → `libgranola_whisper.so` or `libgranola_whisper.dylib`

macOS bundle: `bash scripts/bundle-macos.sh`

Native capture tests:

- Linux: `bash scripts/test-native-capture-linux.sh`
- macOS: `bash scripts/test-native-capture.sh`

## Runtime notes

- OpenRouter key is saved from Settings to the data dir as `openrouter.key`. Do not read or commit `.env` secrets.
- Data dir: `%APPDATA%\musli` on Windows, `$HOME/.musli` elsewhere. Override with `MUSLI_DATA`.
- Local Enhance with Qwen currently works on Windows only (`scripts/setup-llm.ps1`, `tools/llama/llama-server.exe`). `native/llm_shim.c` returns unsupported on Linux and macOS. Use OpenRouter there.
- Do not commit `.env`, `openrouter.key`, `models/`, or `tools/llama/`.

## Code map

- `main.blood`: window, capture poll, transcription, enhance, history
- `capture.blood`: session API over the native shims
- `transcribe.blood`: local Whisper, else OpenRouter, else placeholder
- `enhance.blood`: OpenRouter or local Qwen
- `store.blood` / `secrets.blood`: JSON history and saved API key

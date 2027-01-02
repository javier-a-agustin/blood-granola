# müsli

Desktop AI meeting notepad for Windows 11, Linux, and macOS. müsli is an app similar to Granola.

**Goal:** Bot-free local audio capture (mic + system loopback), type rough notes during the meeting, then produce structured notes with action items from the transcript + LLM. Chat over your meeting history.

Written primarily in the [Blood](https://github.com/anomalyco/blood) programming language (pre-alpha). This tree was checked with Blood **0.0.26**.

## Status

- [x] GitHub repo + package manifest (`package.lock` pins Blood 0.0.26 packages)
- [x] Native window using `ui.app.run` (dark theme, Granola-like layout)
- [x] Sidebar meeting history (select to load, delete selected)
- [x] Notepad-first notes, with Transcript and Enhanced tabs
- [x] Status: recording while live, plus saved / save error
- [x] Capture source as Mic / System / Both
- [x] LLM note enhancement from notes + transcript, with a UI choice of OpenRouter or a local Qwen model (local Qwen currently on Windows)
- [x] Persistent meeting history as JSON via `std.sys.Fs`
- [x] Audio capture: Windows WASAPI (`native/wasapi_shim.c`), Linux PulseAudio/PipeWire (`native/linux_capture.c` via `dlopen("libpulse-simple.so.0")` on `@DEFAULT_SOURCE@` and `@DEFAULT_MONITOR@`), and macOS CoreAudio (`native/macos_capture.m`): mic, system loopback, or both, returned as 16 kHz mono int16
- [x] Transcription: local whisper.cpp (`base`, Auto / English / Spanish), otherwise OpenRouter `/api/v1/audio/transcriptions`, otherwise the offline placeholder
- [ ] Chat over meeting history

Blood `pkg/ui` runs natively on macOS (AppKit + Metal + CoreText) and experimentally on Windows (Win32 + Direct3D 12 + DirectWrite); Linux uses Wayland/X11 + `wgpu-native` (Vulkan) + HarfBuzz/FreeType. `pkg/audio` is processing-only; capture uses native shims over WASAPI (Windows), `libpulse-simple.so.0` (Linux), and CoreAudio (macOS).

Windows, Linux, and macOS capture paths compile. Local Whisper has been run on Windows with the multilingual `base` model for English and Spanish. `scripts/setup-whisper.sh` builds a CPU `.so` on Linux and a Metal + Accelerate `.dylib` on macOS. Local Enhance with Qwen currently runs on Windows only.

## Requirements

- Windows 11 (x86-64), Linux (x86-64, Wayland/X11 + Vulkan), or macOS 15+ (Apple Silicon)
- Blood 0.0.26 (`blood` on `PATH`)
- C compiler Blood can invoke:
  - Windows: Clang 16+, Windows SDK, and MSVC Build Tools / `lld-link`
  - Linux: Clang 19+, `wgpu-native` v29 in `/usr/local` (`include/webgpu/{webgpu.h,wgpu.h}` and `lib/libwgpu_native.so`), dev libraries for Wayland, XCB, `xkbcommon`, FreeType, HarfBuzz, and Fontconfig, plus `libpulse-simple.so.0` (`pipewire-pulse` or PulseAudio) at runtime for audio capture
  - macOS: Xcode Command Line Tools (Clang 16.3+), plus CMake (`brew install cmake`) for local Whisper
- OpenRouter API key, saved from Settings, for OpenRouter enhancement and for transcription when local Whisper is not set up
- For local Enhance on Windows: run `scripts/setup-llm.ps1` once to download llama-server and the Qwen 3B / 4B models
- Git submodules: `vendor/whisper.cpp` is pinned in this repo
- CMake (Visual Studio Build Tools on Windows, system `cmake` on Linux, or Homebrew `cmake` on macOS) to build the local Whisper bridge

All three platforms can `blood check`, `blood test`, and `blood build`. Capture needs the platform audio stack: WASAPI on Windows, `libpulse-simple.so.0` (PulseAudio or `pipewire-pulse`) on Linux, and CoreAudio / ScreenCaptureKit on macOS.

## Build and run

```bash
git submodule update --init --recursive
blood check
blood test
blood build
```

whisper.cpp is vendored as a git submodule. Blood FFI compiles the C shim; the C++ engine is built by the setup script below. After that, the app finds the platform Whisper bridge (`granola_whisper.dll`, `libgranola_whisper.so`, or `libgranola_whisper.dylib`) and `models/ggml-base.bin` on its own. Clone with `--recurse-submodules`, or run the submodule command above.

On Windows, build the local Whisper bridge and download the multilingual model:

```powershell
powershell -File scripts/setup-whisper.ps1
```

On Linux or macOS:

```bash
bash scripts/setup-whisper.sh
```

`blood build` compiles `native/wasapi_shim.c`, `native/mic_permission.c`, `native/whisper_shim.c`, and `native/llm_shim.c` (plus `native/linux_capture.c` on Linux and `native/macos_capture.m` on macOS). On Windows it links `ole32` and `user32`; on Linux it links `dl` and `pthread` and loads `libpulse-simple.so.0` at runtime; on macOS it links `CoreAudio`, `AudioToolbox`, `AVFoundation`, `CoreGraphics`, `CoreMedia`, `Foundation`, and `ScreenCaptureKit`. The Windows shim defines the WASAPI COM GUIDs itself, so `uuid.lib` is not required.

On macOS, build a signed `.app` bundle with `NSMicrophoneUsageDescription`, `NSAudioCaptureUsageDescription`, and `NSScreenCaptureUsageDescription` in `Info.plist` so macOS TCC prompts cleanly for permissions:

```bash
bash scripts/bundle-macos.sh
./dist/müsli.app/Contents/MacOS/musli
```

The bundle copies `models/ggml-base.bin` into the `.app`, so Finder launch can still find the local Whisper model. Running from the repo root also reads `.env` and `.env.local`. Set `MUSLI_CODESIGN_ID` (or create a `"müsli Local Dev"` code-signing cert) if you want macOS TCC grants to persist across rebuilds. Run native Objective-C capture tests without triggering TCC dialogs via `bash scripts/test-native-capture.sh`.

Save the OpenRouter API key from the app: open **Settings**, paste the key, and choose **Save key**. The key is stored as `openrouter.key` in the müsli data directory. It is not read from `.env`, and it is not written into `meetings.json`. After save, the field is cleared and the window shows **Key saved**. **Clear key** removes the saved file.

```bash
blood run
```

On Windows you can also use `blood run` from PowerShell. On macOS, `bash scripts/bundle-macos.sh` builds `dist/müsli.app` when you want Finder launch and the TCC usage strings.

`.env` is still used for optional machine settings. The app reads `.env`, then `.env.local`. A variable already set in the process environment wins over both files. `.env` and `.env.local` are gitignored.

Optional data directory override, in the shell or in `.env`:

```powershell
$env:MUSLI_DATA = "D:\musli-data"
```

```bash
export MUSLI_DATA="$HOME/musli-data"
```

**Mic / System / Both** chooses microphone, system loopback, or both. **Start meeting** opens the platform capture backend and polls every 200 ms. Windows asks for microphone access when the source includes the mic. macOS asks for microphone access, and for system audio it asks for System Audio Recording (or Screen & System Audio Recording on the ScreenCaptureKit fallback). Linux uses the default PulseAudio/PipeWire source and monitor. Captured audio is kept as 16 kHz mono PCM. About every 8 seconds, and again on **Stop**, that PCM is transcribed and appended to the transcript.

**Enhance** uses the backend and model chosen in the row above the action buttons. The choice is saved in the müsli data directory as `enhance.json`.

- **OpenRouter** + **GPT-4o mini** is the current paid model, `openai/gpt-4o-mini`.
- **OpenRouter** + **Gemma 4 free** uses `google/gemma-4-31b-it:free`. Free OpenRouter models still need the saved API key, and they are rate limited.
- **Local** + **Qwen 3B** runs Qwen2.5-3B-Instruct Q4_K_M on this machine. Qwen3 has no 3B instruct size, so the 3B choice is the Qwen2.5 instruct model.
- **Local** + **Qwen 4B** runs Qwen3-4B-Instruct-2507 Q4_K_M on this machine.

Local Enhance currently needs Windows and `scripts/setup-llm.ps1`. That script downloads the Windows CPU `llama-server` build and both GGUF files. The first local Enhance starts `llama-server` on `127.0.0.1:18765`. On Linux and macOS, use OpenRouter for Enhance.

The window keeps a dark theme. The sidebar lists meetings by title and date. Notes is the main writing surface. Transcript and Enhanced sit in tabs. Desktop text fields are single-line, so notes flatten line breaks to spaces. The transcript tab shows captured line breaks as wrapped read-only text, with a paste field underneath while the transcript is short enough to edit on one line. A long meeting keeps the scroll view and the action buttons; the paste field is hidden so those button labels stay visible.

The enhancement and transcription calls are synchronous, so the UI pauses while they run.

## Windows capture

Blood FFI calls the flat API in `native/wasapi_shim.c`:

- `wasapi_open(mode)` — `1` mic (`eCapture`), `2` loopback (`eRender` + `AUDCLNT_STREAMFLAGS_LOOPBACK`), `3` both
- `wasapi_read(buf, len)` — fills 16 kHz mono `int16` samples
- `wasapi_close()`

The shim initializes COM, creates `IMMDeviceEnumerator`, activates `IAudioClient` on the default console device, reads the mix format, and drains `IAudioCaptureClient`. Mix-format frames (often 48 kHz float32 stereo) are downmixed and linearly resampled to 16 kHz mono. When both sources are open, samples are averaged. If one source fails to open, capture continues with the other and the status line says so.

Manual compile of the shim, if you want to check it outside Blood:

```powershell
# MSVC, from a Developer Prompt
cl /nologo /c /O2 native\wasapi_shim.c native\mic_permission.c

# clang
clang -c -O2 native/wasapi_shim.c native/mic_permission.c

# MinGW
x86_64-w64-mingw32-gcc -c -O2 native/wasapi_shim.c native/mic_permission.c
```

Link `ole32` and `user32` when you link a standalone object. The Blood package already does that. The shim defines `CLSID_MMDeviceEnumerator`, `IID_IMMDeviceEnumerator`, `IID_IAudioClient`, and `IID_IAudioCaptureClient`, so a separate `uuid` library is unnecessary.

Start meeting requests microphone access from Windows. If a consent prompt appears, allow it there. Loopback captures the default render device (speakers or headphones) and does not use the microphone permission.

## Linux capture

On Linux, `native/linux_capture.c` implements the `wasapi_*` C API and dynamically loads `libpulse-simple.so.0` (`dlopen`) so builds do not need PulseAudio headers:

- Mode `1` (Mic): `@DEFAULT_SOURCE@` (falls back to the server default source if unrecognized)
- Mode `2` (System): `@DEFAULT_MONITOR@`
- Mode `3` (Both): opens both and mixes them by averaging; if one fails, capture continues with the other (`partial`)

Each stream requests 16 kHz mono signed 16-bit PCM and drains in a background `pthread` so `wasapi_read` remains non-blocking for the 200 ms UI poll loop. Works with both PipeWire (`pipewire-pulse`) and PulseAudio. If `libpulse-simple.so.0` is missing, Start meeting records notes only and the status line says so. Run native capture tests with `bash scripts/test-native-capture-linux.sh`.

## macOS capture

`native/macos_capture.m` implements the same `wasapi_*` C API on macOS:

- **Microphone (`mode = 1` / `3`)**: checks/requests `AVCaptureDevice` audio permission and captures 16 kHz mono `int16` directly via `AudioQueueNewInput`.
- **System audio (`mode = 2` / `3`):** uses CoreAudio Process Taps (`CATapDescription` + `AudioHardwareCreateProcessTap`, macOS 14.2+, excluding the current process) wrapped in a private aggregate device so macOS only asks for *System Audio Recording Only* without requiring a virtual audio driver. If CoreAudio Process Taps fail to initialize, on macOS 13.0–14.1, or when `MUSLI_MACOS_LOOPBACK=sck` is set, it falls back to audio-only `ScreenCaptureKit` (`SCStream` + `SCStreamOutputTypeAudio`), which reports denied Screen & System Audio Recording permission explicitly.
- **Both (`mode = 3`)**: averages samples when both streams have data; if one source fails to open or stalls, capture continues with the other.

Use `scripts/bundle-macos.sh` to run from a bundled `.app` with `NSMicrophoneUsageDescription` and `NSAudioCaptureUsageDescription` in `Info.plist`. On first use of system audio, macOS prompts under *System Settings → Privacy & Security → Screen & System Audio Recording* (System Audio Recording Only).

## Transcription

Order:

1. Local whisper.cpp, if `models/ggml-base.bin` and the native bridge (`granola_whisper.dll`, `libgranola_whisper.dylib`, or `libgranola_whisper.so`, or the `.env` overrides) are present.
2. OpenRouter speech-to-text, if a key saved from Settings is present. The chunk is uploaded as a base64 WAV to `https://openrouter.ai/api/v1/audio/transcriptions` with model `openai/whisper-1`.
3. Offline placeholder text with the sample count, used when neither backend is available.

**Auto / EN / ES** chooses the spoken language. Auto detects English or Spanish per chunk. Use the multilingual `ggml-base.bin` model for Spanish. English-only `.en` models cannot transcribe Spanish.

The OpenRouter key is saved from Settings into the müsli data directory. It is not written to the history file. Desktop text fields have no password mode, so the key is visible while you type it; after save the field is cleared.

### whisper.cpp bridge

whisper.cpp is vendored as the `vendor/whisper.cpp` submodule, pinned at `v1.9.6`. `scripts/setup-whisper.ps1` (Windows, CPU) and `scripts/setup-whisper.sh` (macOS with embedded Metal + Accelerate, or Linux CPU) build that tree, link `native/whisper_bridge.c` into the shared library, and download `models/ggml-base.bin`. `native/whisper_shim.c` loads the bridge at runtime so the default Blood build does not need whisper headers.

The app looks for `models/ggml-base.bin` and `granola_whisper.dll` / `libgranola_whisper.dylib` / `libgranola_whisper.so` in the working directory, beside the executable, and in a macOS `.app` `Resources/models` folder. `WHISPER_MODEL` and `GRANOLA_WHISPER_LIB` still override those paths. The model stays loaded for the meeting and is released on Stop.

## Architecture

```
UI (ui.app.run)
  sidebar history | notes | transcript / enhanced tabs
  ↓
State + Msg
  ↓
capture.blood          Wasapi FFI → wasapi_shim.c / linux_capture.c / macos_capture.m → 16 kHz mono PCM
pcm.blood              downmix, resample, WAV, chunking
transcribe.blood       whisper bridge, else OpenRouter STT, else placeholder
store.blood            JSON meetings.json via std.sys.Fs
  ↓
Enhance → OpenRouter or local Qwen → structured notes
```

| File | Role |
|---|---|
| `main.blood` | Window, capture polling, chunked transcription, enhance, history |
| `meeting.blood` | `Meeting` (`id`, `title`, `notes`, `transcript`, `segments`, `enhanced`, `created_at`, `updated_at`) |
| `store.blood` | Data dir, load/save, upsert, delete |
| `secrets.blood` | OpenRouter key saved from Settings |
| `enhance.blood` | Enhance backend, model choice, OpenRouter and local chat |
| `native/llm_shim.c` | Starts and stops the local `llama-server` process on Windows |
| `scripts/setup-llm.ps1` | Downloads llama-server and the Qwen 3B / 4B GGUF files |
| `capture.blood` | Capture session API over the native capture shims |
| `native/wasapi_shim.c` | COM/WASAPI on Windows; platform dispatch on Linux and macOS |
| `native/linux_capture.c` | PulseAudio/PipeWire capture via `dlopen("libpulse-simple.so.0")` |
| `native/macos_capture.m` | macOS AudioQueue mic + CoreAudio Process Tap / ScreenCaptureKit system audio capture |
| `native/mic_permission.c` | Windows microphone consent request |
| `pcm.blood` | Tested PCM, WAV, and chunk helpers |
| `transcribe.blood` | Backend selection and transcript append |
| `native/whisper_shim.c` | Runtime loader for the whisper bridge |
| `native/whisper_bridge.c` | whisper.cpp export library |
| `vendor/whisper.cpp` | Pinned whisper.cpp submodule |
| `scripts/setup-whisper.ps1` | Windows: builds `granola_whisper.dll` and downloads `ggml-base.bin` |
| `scripts/setup-whisper.sh` | macOS/Linux: builds `libgranola_whisper.{dylib,so}` and downloads `ggml-base.bin` |
| `scripts/bundle-macos.sh` | Packages and signs `dist/müsli.app` with macOS TCC `Info.plist` keys |
| `scripts/test-native-capture.sh` | Runs macOS Objective-C capture tests (`tests/native/capture_macos_tests.m`) |
| `scripts/test-native-capture-linux.sh` | Runs Linux native capture tests (`tests/native/capture_linux_tests.c`) |
| `transcription.blood` | Compatibility names over `musli.transcribe` |

### History on disk

Meetings are stored as one JSON list:

- Windows: `%APPDATA%\musli\meetings.json`
- otherwise: `$HOME/.musli/meetings.json`
- last fallback: `./data/meetings.json`
- override: `MUSLI_DATA`

The OpenRouter key saved from Settings is stored next to that history file as `openrouter.key`. The Enhance backend and model choice are stored as `enhance.json`.

Load runs at startup. A missing directory or file yields an empty list. If the new history file is absent, startup also reads `%APPDATA%\blood-granola\meetings.json` or `$HOME/.blood-granola/meetings.json`, then `./granola_history.json` (the earlier prototype format: a bare JSON array). The next save writes the new `musli` path. Corrupt JSON yields an empty list and a status error. Save runs on Save / Stop / New / Enhance / Delete.

`bsqlite` (Blood SQLite) would be a better later store: indexed lookup, chat-over-history queries, and safer concurrent updates. JSON is enough for this prototype and needs no extra package.

## Known limitations

- **Multiline notes:** Desktop `v.field` is single-line and turns line breaks into spaces. `v.editor` / `SharedDocument` still does not receive typing in `ui.app.run` ([anomalyco/blood#2249](https://github.com/anomalyco/blood/issues/2249), [#2552](https://github.com/anomalyco/blood/issues/2552)). `platform_field` is for native iOS/Android editors. Notes therefore use a fill-height field. The transcript tab keeps captured line breaks in a wrapped read-only view.
- **Capture:** Windows uses WASAPI, Linux uses PulseAudio/PipeWire, and macOS uses CoreAudio with a ScreenCaptureKit fallback. Longer meeting runs still need a real session on each platform.
- **macOS permissions:** the `.app` bundle carries the TCC usage strings. System audio needs macOS 14.2+ for CoreAudio process taps; older 13.0–14.1 systems use the ScreenCaptureKit fallback.
- **whisper.cpp:** run `scripts/setup-whisper.ps1` (Windows) or `bash scripts/setup-whisper.sh` (macOS/Linux) once after clone. Without the built bridge and `models/ggml-base.bin`, transcription uses OpenRouter or the placeholder. Auto language detection can misfire on silence or mixed-language chunks.
- **Enhance and transcribe** need network when the HTTP path is used. Local Enhance currently runs on Windows only and needs the setup script. Errors stay in the status line.
- **Local Qwen** currently uses the Windows CPU llama-server build. The first Enhance after a model change waits while the GGUF loads.
- Blood is pre-alpha; UI/HTTP APIs can still move.

## Next steps

1. Run capture on Windows 11, Linux, and macOS and confirm mic, loopback, and mixed PCM.
2. Fold the Whisper setup scripts into the future installer so a new checkout builds the bridge and downloads the model with no extra Whisper steps.
3. Add Linux and macOS local Enhance, or keep OpenRouter as the cross-platform Enhance path.
4. Move history to `bsqlite` and add chat over one or many meetings.
5. Switch notes to a multiline editor when `ui.app.run` can edit `SharedDocument` on desktop.

## License

MIT

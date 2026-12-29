# blood-granola

Windows 11 desktop AI meeting notepad inspired by Granola.

**Goal:** Bot-free local audio capture (mic + system loopback), type rough notes during the meeting, then produce structured notes with action items from the transcript + LLM. Chat over your meeting history.

Written primarily in the [Blood](https://github.com/anomalyco/blood) programming language (pre-alpha). This tree was checked with Blood **0.0.26**.

## Status

- [x] GitHub repo + package manifest (`package.lock` pins Blood 0.0.26 packages)
- [x] Native window using `ui.app.run` (dark theme, Granola-like layout)
- [x] Sidebar meeting history (select to load, delete selected)
- [x] Notes and transcript side by side, plus title and enhanced-notes panes
- [x] Status badges: recording, capturing, transcribing, enhancing, saved / save error
- [x] `v.editor` + `ui.SharedDocument` mounted for notes (see limitations)
- [x] LLM note enhancement (OpenRouter) from notes + transcript
- [x] Persistent meeting history as JSON via `std.sys.Fs`
- [x] WASAPI capture through `native/wasapi_shim.c`: mic, system loopback, or both, returned as 16 kHz mono int16
- [x] Transcription: optional local whisper.cpp bridge, otherwise OpenRouter `/api/v1/audio/transcriptions`, otherwise the offline placeholder
- [ ] Chat over meeting history

Windows support in Blood `pkg/ui` is **experimental** (Win32 + Direct3D 12 + DirectWrite). `pkg/audio` is processing-only; capture uses a C shim over WASAPI.

The WASAPI and whisper paths compile. They have not been run against real Windows audio devices or a whisper model in this environment.

## Requirements

- Windows 11 (x86-64) for capture and the desktop window
- Blood 0.0.26 (`blood` on `PATH`)
- Windows SDK and a C compiler Blood can invoke (Clang 16+, plus MSVC Build Tools / `lld-link` on Windows)
- OpenRouter API key for enhancement, and for transcription when whisper.cpp is not configured
- Optional: whisper.cpp, a `ggml-base.en.bin` (or similar) model, and the `granola_whisper` bridge

Linux can `blood check`, `blood test`, and `blood build`. On Linux the WASAPI shim returns unsupported, and Start records notes only.

## Build and run

```bash
blood check
blood test
blood build
```

`blood build` compiles `native/wasapi_shim.c` and `native/whisper_shim.c`. On Windows it links `ole32`. The shim defines the WASAPI COM GUIDs itself, so `uuid.lib` is not required.

Set the API key in the shell, or copy `.env.example` to `.env` and put the key there:

```powershell
Copy-Item .env.example .env
# edit .env and set OPENROUTER_API_KEY
blood run
```

```powershell
$env:OPENROUTER_API_KEY = "sk-or-v1-your-key-here"
blood run
```

The app reads `.env`, then `.env.local`. A variable already set in the process environment wins over both files. `.env` and `.env.local` are gitignored.

Optional data directory override, in the shell or in `.env`:

```powershell
$env:BLOOD_GRANOLA_DATA = "D:\granola-data"
```

**Cycle source** switches microphone, system loopback, or both. **Start meeting** opens WASAPI and polls every 200 ms. Captured audio is kept as 16 kHz mono PCM. About every 8 seconds, and again on **Stop**, that PCM is transcribed and appended to the transcript. **Enhance with AI** still sends notes plus the transcript to OpenRouter (`openai/gpt-4o-mini`).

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
cl /nologo /c /O2 native\wasapi_shim.c

# clang
clang -c -O2 native/wasapi_shim.c

# MinGW
x86_64-w64-mingw32-gcc -c -O2 native/wasapi_shim.c
```

Link `ole32` when you link a standalone object. The Blood package already does that. The shim defines `CLSID_MMDeviceEnumerator`, `IID_IMMDeviceEnumerator`, `IID_IAudioClient`, and `IID_IAudioCaptureClient`, so a separate `uuid` library is unnecessary.

Windows privacy settings must allow desktop apps to use the microphone. Loopback captures the default render device (speakers or headphones).

## Transcription

Order:

1. Local whisper.cpp, if `WHISPER_MODEL` is set and the bridge library loads.
2. OpenRouter speech-to-text, if `OPENROUTER_API_KEY` is set. The chunk is uploaded as a base64 WAV to `https://openrouter.ai/api/v1/audio/transcriptions` with model `openai/whisper-1`.
3. Offline placeholder text with the sample count, used when neither backend is available.

Keys stay in the environment. They are not written to the history file.

### whisper.cpp bridge

`native/whisper_shim.c` loads a small bridge at runtime so the default Blood build does not need whisper headers. Build whisper.cpp, then build the bridge.

```bash
# example after whisper.cpp is built and ggml-base.en.bin is downloaded
clang -shared -O2 -fPIC native/whisper_bridge.c \
  -I/path/to/whisper.cpp/include \
  -I/path/to/whisper.cpp/ggml/include \
  -L/path/to/whisper.cpp/build -lwhisper -lggml \
  -o libgranola_whisper.so
```

Windows:

```powershell
clang -shared -O2 native/whisper_bridge.c `
  -I C:\src\whisper.cpp\include `
  -I C:\src\whisper.cpp\ggml\include `
  -L C:\src\whisper.cpp\build -lwhisper `
  -o granola_whisper.dll
```

Then set these in the shell or in `.env`:

```powershell
$env:WHISPER_MODEL = "C:\models\ggml-base.en.bin"
$env:GRANOLA_WHISPER_LIB = "C:\src\blood-granola\granola_whisper.dll"
```

If `GRANOLA_WHISPER_LIB` is empty, the shim looks for `granola_whisper.dll` or `libgranola_whisper.so` in the current directory. Model download: [whisper.cpp models](https://github.com/ggerganov/whisper.cpp). `whisper_bridge.c` uses `whisper_init_from_file` and `whisper_full`; a whisper.cpp checkout whose API has moved may need a matching edit.

## Architecture

```
UI (ui.app.run)
  sidebar history | notes + SharedDocument editor | transcript | enhanced
  ↓
State + Msg
  ↓
capture.blood          Wasapi FFI → native/wasapi_shim.c → 16 kHz mono PCM
pcm.blood              downmix, resample, WAV, chunking
transcribe.blood       whisper bridge, else OpenRouter STT, else placeholder
store.blood            JSON meetings.json via std.sys.Fs
  ↓
OpenRouter enhance → structured notes
```

| File | Role |
|---|---|
| `main.blood` | Window, capture polling, chunked transcription, enhance, history |
| `meeting.blood` | `Meeting` (`id`, `title`, `notes`, `transcript`, `enhanced`, `created_at`, `updated_at`) |
| `store.blood` | Data dir, load/save, upsert, delete |
| `capture.blood` | Capture session API over the WASAPI shim |
| `native/wasapi_shim.c` | COM/WASAPI, mix-format conversion |
| `pcm.blood` | Tested PCM, WAV, and chunk helpers |
| `transcribe.blood` | Backend selection and transcript append |
| `native/whisper_shim.c` | Runtime loader for the whisper bridge |
| `native/whisper_bridge.c` | Optional whisper.cpp export library |
| `transcription.blood` | Compatibility names over `granola.transcribe` |

### History on disk

Meetings are stored as one JSON list:

- Windows: `%APPDATA%\blood-granola\meetings.json`
- otherwise: `$HOME/.blood-granola/meetings.json`
- last fallback: `./data/meetings.json`
- override: `BLOOD_GRANOLA_DATA`

Load runs at startup. A missing directory or file yields an empty list. If `meetings.json` is absent, startup also imports `./granola_history.json` (the earlier prototype format: a bare JSON array). Corrupt JSON yields an empty list and a status error. Save runs on Save / Stop / New / Enhance / Delete and always writes the new `meetings.json` list.

`bsqlite` (Blood SQLite) would be a better later store: indexed lookup, chat-over-history queries, and safer concurrent updates. JSON is enough for this prototype and needs no extra package.

## Known limitations

- **`v.editor` / `SharedDocument`:** the notes document is created and drawn with `v.editor_in`. Blood `ui.app.run` still does not route multi-line editor input ([anomalyco/blood#2249](https://github.com/anomalyco/blood/issues/2249)), and `SharedDocument` has no public text accessor ([#2552](https://github.com/anomalyco/blood/issues/2552)). Notes and transcript therefore stay editable through `v.field`. Single-line fields turn line breaks into spaces.
- **WASAPI:** implemented in the C shim and compiled with MinGW here, but not exercised on a Windows machine with real devices.
- **whisper.cpp:** the bridge is source-only until you build it against a local whisper.cpp tree. Without `WHISPER_MODEL` and the bridge library, transcription uses OpenRouter or the placeholder.
- **Enhance and transcribe** need network when the HTTP path is used. Errors stay in the status line.
- Blood is pre-alpha; UI/HTTP APIs can still move.

## Next steps

1. Run capture on Windows 11 and confirm mic, loopback, and mixed PCM.
2. Build the whisper bridge against a pinned whisper.cpp revision and a local model.
3. Move history to `bsqlite` and add chat over one or many meetings.
4. Drop the notes `v.field` fallback when `ui.app.run` can edit `SharedDocument`.

## License

MIT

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
- [x] Transcription placeholder (`from_text` / `from_pcm`) wired into transcript + enhance
- [x] Persistent meeting history as JSON via `std.sys.Fs`
- [x] WASAPI FFI skeleton: ole32 externs, GUIDs, `WAVEFORMATEX`, COM vtable slots, mic + loopback comments
- [ ] Working WASAPI PCM capture (COM vtable calls still TODO)
- [ ] Real speech-to-text backend
- [ ] Chat over meeting history

Windows support in Blood `pkg/ui` is **experimental** (Win32 + Direct3D 12 + DirectWrite). `pkg/audio` is processing-only; capture uses FFI to WASAPI.

## Requirements

- Windows 11 (x86-64) for the intended desktop app
- Blood 0.0.26 (`blood` on `PATH`)
- OpenRouter API key (enhancement)
- WASAPI (built into Windows) once capture vtable calls are finished

Linux can `blood check`, `blood test`, and `blood build`. Opening the GPU window needs the Linux UI deps from the Blood `pkg/ui` README.

## Build and run

```bash
blood check
blood test
blood build
```

Set the API key, then run:

```powershell
$env:OPENROUTER_API_KEY = "sk-or-v1-your-key-here"
blood run
```

Optional data directory override:

```powershell
$env:BLOOD_GRANOLA_DATA = "D:\granola-data"
```

Type a title, rough notes, and an optional transcript. **Save** / **Stop** / **New** write history. Click a sidebar row to reload a meeting. **Enhance with AI** calls OpenRouter (`openai/gpt-4o-mini`) and stores the structured notes.

The enhancement call is synchronous (the UI pauses while the model responds).

## Architecture

```
UI (ui.app.run)
  sidebar history | notes + SharedDocument editor | transcript | enhanced
  ↓
State + Msg
  ↓
store.blood     JSON meetings.json via std.sys.Fs
capture.blood   ole32 FFI + WASAPI skeleton (mic + AUDCLNT_STREAMFLAGS_LOOPBACK)
transcribe.blood  text passthrough / PCM placeholder
  ↓
OpenRouter enhance → structured notes
```

| File | Role |
|---|---|
| `main.blood` | Window, state, enhance, load/save wiring |
| `meeting.blood` | `Meeting` (`id`, `title`, `notes`, `transcript`, `enhanced`, `created_at`, `updated_at`) |
| `store.blood` | Data dir, load/save, upsert, delete |
| `capture.blood` | WASAPI/COM constants, FFI, start/stop/poll stubs |
| `transcribe.blood` | Placeholder transcription API |
| `transcription.blood` | Compatibility names (`from_text` / `from_pcm`) over `granola.transcribe` |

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
- **WASAPI:** `CoInitializeEx`, `CoCreateInstance`, `CoUninitialize`, and `CoTaskMemFree` are declared. Device Activate, `IAudioClient::Initialize` (including loopback), and `IAudioCaptureClient` reads need COM vtable calls (`std.Unsafe` + `@indirect`) or a small C shim. `poll_pcm` returns an empty buffer. Untested on Windows in this environment.
- **Transcription:** `from_text` trims pasted text. `from_pcm` returns a duration placeholder, not words.
- **Enhance** needs network + `OPENROUTER_API_KEY`. Errors stay in the status line.
- Blood is pre-alpha; UI/HTTP APIs can still move.

## Next steps

1. Finish WASAPI vtable calls (or add `granola_wasapi.c`) and feed PCM into `pkg/audio` ring buffers.
2. Replace the transcription placeholder with Whisper.cpp or an audio API.
3. Move history to `bsqlite` and add chat over one or many meetings.
4. Drop the notes `v.field` fallback when `ui.app.run` can edit `SharedDocument`.

## License

MIT

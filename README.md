# blood-granola

Windows 11 desktop AI meeting notepad inspired by Granola.

**Goal:** Bot-free local audio capture (mic + system loopback), type rough notes during the meeting, then produce structured notes with action items from the transcript + LLM. Chat over your meeting history.

Written primarily in the [Blood](https://github.com/anomalyco/blood) programming language (pre-alpha systems language from Anomaly).

## Status

- [x] GitHub repo + basic package manifest
- [x] Minimal native window skeleton using `pkg/ui` (dark theme, status, buttons)
- [x] **LLM note enhancement prototype** (OpenRouter) — accepts notes + transcript
- [x] Meeting model + **persistent JSON history** (`granola_history.json` via `std.sys.Fs`, load on start, save on Stop/New)
- [ ] Proper multi-line notes editor (`v.editor` + `SharedDocument`)
- [ ] WASAPI mic + loopback audio capture (Windows)
- [ ] Local or API transcription
- [ ] Sidebar history list + chat over meetings

Windows support in Blood `pkg/ui` is **experimental** (Win32 + Direct3D 12 + DirectWrite). Audio device I/O is not in `pkg/audio` yet (it is processing-only); capture will use FFI to WASAPI.

## Requirements

- Windows 11 (x86-64)
- Blood compiler (see [anomalyco/blood](https://github.com/anomalyco/blood) Windows guide / experimental backend)
- OpenRouter API key (for the enhancement prototype)
- For audio (future): WASAPI (built into Windows)

## Quick start (test the LLM prototype)

1. Install Blood and make sure `blood` is on your PATH.
2. Clone this repo and `cd` into it.
3. Set your API key:

   ```powershell
   $env:OPENROUTER_API_KEY = "sk-or-v1-your-key-here"
   ```

4. Run:

   ```bash
   blood check
   blood run
   ```

5. Type rough notes (and optionally paste a transcript) in the fields, click **Enhance with AI**.

The app calls OpenRouter (`openai/gpt-4o-mini` by default) and displays the structured notes. Stopping a meeting with content (or starting a new one) saves it to `granola_history.json` in the current directory. History is loaded automatically on startup.

> Blood is pre-alpha. If the HTTP or UI APIs have shifted, minor fixes may be needed. The enhancement call is synchronous (UI pauses briefly while waiting for the model).

## Architecture sketch

```
UI (pkg/ui)
  ↓
State + Msg (Start/Stop, notes/transcript edits, Enhance, NewMeeting, …)
  ↓
AudioCapture (FFI → WASAPI mic + loopback)   ← next major piece
  ↓
pkg/audio RingBuffer + VAD + resample
  ↓
Transcription (local model or API)
  ↓
LLM enhancement (OpenRouter) → structured notes + action items
  ↓
Meeting history (JSON via std.sys.Fs)
```

## Next implementation steps

1. Switch notes field to `v.editor` + `ui.SharedDocument` for real multi-line editing.
2. Flesh out `capture.blood` with WASAPI FFI (enumerate devices, loopback + mic, PCM ring buffer).
3. Add a transcription path (Whisper.cpp style local or OpenRouter/audio API).
4. Add sidebar to list and load past meetings from history.
5. Chat over one or many meetings.

## License

MIT

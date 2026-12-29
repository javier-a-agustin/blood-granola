# blood-granola

Windows 11 desktop AI meeting notepad inspired by Granola.

**Goal:** Bot-free local audio capture (mic + system loopback), type rough notes during the meeting, then produce structured notes with action items and resolved dates from the transcript + LLM. Chat over your meeting history.

Written primarily in the [Blood](https://github.com/anomalyco/blood) programming language (pre-alpha systems language from Anomaly).

## Status

- [x] GitHub repo + basic package manifest
- [x] Minimal native window skeleton using `pkg/ui` (dark theme, status, buttons)
- [x] **LLM note enhancement prototype** (OpenRouter)
- [ ] Proper multi-line notes editor
- [ ] WASAPI mic + loopback audio capture (Windows)
- [ ] Local transcription
- [ ] Meeting history & chat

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

5. Type some rough notes in the field, click **Enhance with AI**.

The app will call OpenRouter (`openai/gpt-4o-mini` by default) and display the structured notes.

> Blood is pre-alpha. If the HTTP or UI APIs have shifted, minor fixes may be needed. The enhancement call is synchronous (UI pauses briefly while waiting for the model).

## Architecture sketch

```
UI (pkg/ui)
  ↓
State + Msg (Start/Stop, notes edits, Enhance, …)
  ↓
AudioCapture (FFI → WASAPI mic + loopback)   ← future
  ↓
pkg/audio RingBuffer + VAD + resample
  ↓
Transcription (local model or API)
  ↓
LLM enhancement (OpenRouter) → structured notes + action items
```

## License

MIT

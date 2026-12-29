# blood-granola

Windows 11 desktop AI meeting notepad inspired by Granola.

**Goal:** Bot-free local audio capture (mic + system loopback), type rough notes during the meeting, then produce structured notes with action items and resolved dates from the transcript + LLM. Chat over your meeting history.

Written primarily in the [Blood](https://github.com/anomalyco/blood) programming language (pre-alpha systems language from Anomaly).

## Status

- [x] GitHub repo + basic package manifest
- [x] Minimal native window skeleton using `pkg/ui` (dark theme, status, buttons)
- [ ] Proper multi-line notes editor
- [ ] WASAPI mic + loopback audio capture (Windows)
- [ ] Local transcription
- [ ] LLM note enhancement
- [ ] Meeting history & chat

Windows support in Blood `pkg/ui` is **experimental** (Win32 + Direct3D 12 + DirectWrite). Audio device I/O is not in `pkg/audio` yet (it is processing-only); capture will use FFI to WASAPI.

## Requirements

- Windows 11 (x86-64)
- Blood compiler (see [anomalyco/blood](https://github.com/anomalyco/blood) Windows guide)
- For audio: WASAPI (built into Windows)

## Quick start

```bash
# After installing Blood and cloning this repo
blood check
blood run granola.main
```

## Architecture sketch

```
UI (pkg/ui)
  ↓
State + Msg (Start/Stop, notes edits, …)
  ↓
AudioCapture (FFI → WASAPI mic + loopback)
  ↓
pkg/audio RingBuffer + VAD + resample
  ↓
Transcription (local model or API)
  ↓
LLM enhancement → structured notes + action items
```

## License

MIT

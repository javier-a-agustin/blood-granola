# Alternatives to whisper.cpp for lightweight local English meeting transcription

Research date: 2026-12-29. Scope: Windows 11 desktop, English meetings, Blood/C FFI app that already chunks 16 kHz mono PCM about every 8 seconds. Current fallback cloud path is OpenRouter `POST https://openrouter.ai/api/v1/audio/transcriptions` with model `openai/whisper-1`.

App context used for integration-cost notes (from this repo, not web sources):
- Capture already delivers 16 kHz mono int16 (`native/wasapi_shim.c`, README).
- `native/whisper_shim.c` loads `granola_whisper.dll` at runtime and exposes `granola_whisper_open` / `granola_whisper_transcribe` / `granola_whisper_close`.
- `native/whisper_bridge.c` is a stub against whisper.cpp (`whisper_init_from_file`, `whisper_full`, greedy sampling, `language = "en"`, `n_threads = 4`).
- `transcribe.blood` tries local whisper first, then OpenRouter, then a placeholder. It currently opens and closes the whisper library on every chunk.

---

## How do faster-whisper, Distil-Whisper, whisper.cpp, WhisperKit, and Windows built-in speech recognition compare on CPU/RAM and English accuracy?

### Takeaway
For a CPU-only Windows C app, whisper.cpp with a small English ggml model is the lightest Whisper-family option with measured RAM numbers; Distil-Whisper is a model family that can ride on whisper.cpp or faster-whisper, not a separate Windows runtime. faster-whisper is competitive on speed with int8 but is Python/CTranslate2 and used more RAM than whisper.cpp in the published CPU small-model test. WhisperKit is Apple-only. Windows built-in options split into an experimental Windows AI Whisper-based API, a Foundry Local Whisper path, and an older SDK recognizer whose default dictation grammar is online.

### Cited Findings

**whisper.cpp (runtime, Windows, CPU)**
- whisper.cpp is a plain C/C++ Whisper implementation with a C-style API, CPU-only inference, integer quantization, Windows MSVC and MinGW support, and 16 kHz WAV as the CLI sample format. — [whisper.cpp README](https://github.com/ggml-org/whisper.cpp)
- Published memory table: tiny 75 MiB disk / ~273 MB RAM; base 142 MiB / ~388 MB; small 466 MiB / ~852 MB; medium 1.5 GiB / ~2.1 GB; large 2.9 GiB / ~3.9 GB. — [whisper.cpp README](https://github.com/ggml-org/whisper.cpp)
- ggml model files: `tiny.en` 75 MiB, `base.en` 142 MiB, `small.en` 466 MiB, `large-v3-turbo` 1.5 GiB, `large-v3-turbo-q5_0` 547 MiB. `.en` models are English-only. — [whisper.cpp models README](https://github.com/ggml-org/whisper.cpp/blob/master/models/README.md)
- Quantized models need less disk and memory and can run more efficiently depending on hardware. — [whisper.cpp README](https://github.com/ggml-org/whisper.cpp)
- On Intel, OpenVINO can run the encoder on x86 CPU or Intel GPU; Windows setup is documented. — [whisper.cpp README](https://github.com/ggml-org/whisper.cpp)
- AMD Ryzen AI 300/400 NPUs can offload the Whisper encoder on Windows 11. — [whisper.cpp README](https://github.com/ggml-org/whisper.cpp)
- whisper.cpp states Distil-Whisper support is initial: the chunk-based Distil transcription strategy is not implemented, so quality can be sub-optimal. — [whisper.cpp models README](https://github.com/ggml-org/whisper.cpp/blob/master/models/README.md)

**faster-whisper (runtime)**
- faster-whisper reimplements Whisper with CTranslate2; claimed up to 4x faster than openai/whisper at the same accuracy with less memory; 8-bit quantization on CPU and GPU. Requires Python 3.9+. — [faster-whisper README](https://github.com/SYSTRAN/faster-whisper)
- CPU benchmark, Whisper **small**, 13 minutes of audio, 8 threads, Intel Core i7-12700K, beam size 5:
  - openai/whisper fp32: 6m58s, 2335 MB RAM
  - whisper.cpp fp32: 2m05s, 1049 MB RAM
  - whisper.cpp OpenVINO fp32: 1m45s, 1642 MB RAM
  - faster-whisper fp32: 2m37s, 2257 MB RAM
  - faster-whisper int8: 1m42s, 1477 MB RAM
  - faster-whisper int8 batch 8: 51s, 3608 MB RAM
  — [faster-whisper README](https://github.com/SYSTRAN/faster-whisper)
- Same README GPU table (RTX 3070 Ti) is not the target constraint here; it shows faster-whisper and whisper.cpp both much faster than openai/whisper on GPU, which is out of scope for “prefer CPU, small model.” — [faster-whisper README](https://github.com/SYSTRAN/faster-whisper)
- Distil-Whisper checkpoints, including `distil-large-v3`, are compatible with faster-whisper. — [faster-whisper README](https://github.com/SYSTRAN/faster-whisper)
- Community Windows standalone CLIs exist (`whisper-standalone-win`), still not a C FFI library. — [faster-whisper README](https://github.com/SYSTRAN/faster-whisper)

**Distil-Whisper (model family, English)**
- Distil-Whisper is English-only. `distil-small.en` is the smallest checkpoint at 166M parameters, described as the choice for memory-constrained on-device use. — [distil-small.en model card](https://huggingface.co/distil-whisper/distil-small.en)
- Card table (short-form / long-form WER): large-v3 8.4 / 11.0; distil-large-v3 9.7 / 10.8; distil-medium.en 11.1 / 12.4; distil-small.en 12.1 / 12.8. Relative latency vs large-v3: distil-small.en 5.6x, distil-large-v3 6.3x. — [distil-small.en model card](https://huggingface.co/distil-whisper/distil-small.en)
- `distil-large-v3` has 756M params, is 6.3x faster than large-v3, and is claimed within 1% WER of large-v3 on long-form audio. Sequential long-form WER 10.8 vs large-v3 10.0. — [distil-large-v3 model card](https://huggingface.co/distil-whisper/distil-large-v3)
- Open ASR leaderboard numbers on the distil-large-v3 Hub page: mean WER 7.52, AMI 15.16, Earnings22 11.79, LibriSpeech clean 2.54, LibriSpeech other 5.19, RTFx 214.4. — [distil-large-v3 Hub page](https://huggingface.co/distil-whisper/distil-large-v3)
- Open ASR leaderboard numbers on the distil-small.en Hub page: mean WER 8.57, AMI 16.16, Earnings22 13.15, LibriSpeech clean 3.48, LibriSpeech other 7.73, RTFx 331.9. Parameters F16: 166,132,224. — [distil-small.en Hub API](https://huggingface.co/api/models/distil-whisper/distil-small.en)
- ggml weights exist for whisper.cpp: `ggml-distil-small.en.bin` linked size 336,191,657 bytes; `ggml-distil-large-v3.bin` linked size 1,519,521,155 bytes. — Hugging Face resolve headers for [distil-small.en ggml](https://huggingface.co/distil-whisper/distil-small.en/resolve/main/ggml-distil-small.en.bin) and [distil-large-v3-ggml](https://huggingface.co/distil-whisper/distil-large-v3-ggml/resolve/main/ggml-distil-large-v3.bin)
- Distil-small.en card: provisional Mac M1 whisper.cpp benchmark, over 4x faster than large-v2, within 1.4% WER on long-form audio. — [distil-small.en model card](https://huggingface.co/distil-whisper/distil-small.en)
- Distil-large-v3 card: provisional Mac M1 whisper.cpp benchmark, over 5x faster than large-v3, within 0.8% WER on long-form audio. — [distil-large-v3 model card](https://huggingface.co/distil-whisper/distil-large-v3)
- Distil-small.en uses a chunked long-form algorithm; 15-second chunks are described as optimal for Distil-Whisper in Transformers. — [distil-small.en model card](https://huggingface.co/distil-whisper/distil-small.en)

**OpenAI Whisper model sizes (accuracy/resource context)**
- Parameter counts: tiny 39M, base 74M, small 244M, medium 769M, large 1550M, turbo 809M. English-only `.en` models “tend to perform better, especially for tiny.en and base.en.” — [openai/whisper README](https://github.com/openai/whisper)
- OpenAI’s own table lists required VRAM for the PyTorch models (~1 GB tiny/base, ~2 GB small), which is not the same as whisper.cpp CPU RAM. — [openai/whisper README](https://github.com/openai/whisper)
- Whisper `transcribe()` uses a sliding 30-second window. — [openai/whisper README](https://github.com/openai/whisper)
- Model card: weakly supervised training can hallucinate text that was not spoken; repetition is a known seq2seq failure mode. — [Whisper model card](https://github.com/openai/whisper/blob/main/model-card.md)

**WhisperKit**
- The public Argmax repo is now “Argmax Open-Source SDK”: WhisperKit for speech-to-text with OpenAI Whisper, implemented as Swift, Core ML, Apple silicon. Prerequisites listed include macOS 14.0 or later. — [argmax-oss-swift README](https://github.com/argmaxinc/WhisperKit)
- GitHub about text: “On-device Speech AI for Apple Silicon.” Windows is not listed. — [argmaxinc/WhisperKit GitHub](https://github.com/argmaxinc/WhisperKit)
- Recommended WhisperKit models on Apple are large-v3 turbo variants, not tiny/base CPU models. — [argmax-oss-swift README](https://github.com/argmaxinc/WhisperKit)

**Windows built-in speech recognition**
- Windows AI Speech Recognition API is experimental and not supported for production; Store publication is discouraged while experimental. On-device, batch or streaming. Requires Windows 11 24H2 (build 26100)+ and Windows App SDK 2.2.2-experimental9 or later. MSIX + `systemAIModels` capability required. — [Speech Recognition with Windows AI APIs](https://learn.microsoft.com/en-us/windows/ai/apis/speech-recognition) (page last updated 2026-12-15)
- Hardware: NPU on Copilot+ PC available, model preinstalled; CPU available as optional removable model downloaded via Windows Update on first `EnsureReadyAsync`; GPU not supported. Recommended CPU: 4+ physical cores, 3 GHz+ base clock, 32 MB+ L3. — [Speech Recognition with Windows AI APIs](https://learn.microsoft.com/en-us/windows/ai/apis/speech-recognition)
- Cross-API table: Speech Recognition is experimental on NPU and experimental optional CPU; GPU not supported. — [What are Windows AI APIs?](https://learn.microsoft.com/en-us/windows/ai/apis/)
- The Windows AI Speech page includes an MIT notice that the API uses components from the OpenAI Whisper model. — [Speech Recognition with Windows AI APIs](https://learn.microsoft.com/en-us/windows/ai/apis/speech-recognition)
- Same page “See also”: Whisper via Foundry Local (Windows 10+, new model, performance varies, not available on all devices); Speech Recognition via Windows SDK (Windows 10+, older model, available on all devices). — [Speech Recognition with Windows AI APIs](https://learn.microsoft.com/en-us/windows/ai/apis/speech-recognition)
- Foundry Local sample downloads `whisper-tiny`, selects a CPU variant, and transcribes a local audio file. Sample is C# / .NET 8. — [Transcribe audio files with Foundry Local](https://learn.microsoft.com/en-us/azure/ai-foundry/foundry-local/how-to/how-to-transcribe-audio)
- Windows SDK `Windows.Media.SpeechRecognition` requires MSIX package identity; unpackaged apps cannot use these APIs. Predefined dictation and web-search grammars are performed by a remote web service, require a network connection, and recognize up to 10 seconds of speech. — [Speech recognition in Windows apps](https://learn.microsoft.com/en-us/windows/apps/develop/input/speech-recognition)
- `SpeechRecognizer` was introduced in Windows 10; `CompileConstraintsAsync` is required before recognition. — [SpeechRecognizer class](https://learn.microsoft.com/en-us/uwp/api/windows.media.speechrecognition.speechrecognizer)

### Inferences
- On the only published apples-to-apples CPU test found (small model, 13 min, i7-12700K), whisper.cpp fp32 used about 1049 MB and finished in 2m05s; faster-whisper int8 was faster (1m42s) but used 1477 MB. That favors whisper.cpp for RAM, faster-whisper int8 for CPU time, neither for a tiny-RAM budget.
- The app’s 8-second chunks sit inside Whisper’s 30-second window, so Distil-Whisper’s long-form chunking advantage is less relevant than short-chunk English accuracy and per-call overhead.
- `distil-small.en` ggml (~336 MB disk) is larger than `base.en` (142 MiB) and smaller than `small.en` (466 MiB). Its card WER is closer to small/medium than to tiny, but whisper.cpp itself warns Distil quality can be sub-optimal without the Distil chunked strategy.
- WhisperKit cannot be the Windows default.
- Windows SDK default dictation is a poor fit for offline meeting notes: unpackaged Blood builds cannot call it, and the default grammar is cloud dictation with a 10-second cap.
- Windows AI Speech is Whisper-based and can run on CPU, but it is experimental, packaging-constrained, and has no published WER/RAM numbers on the docs pages retrieved.

### Gaps
- No retrieved source published English WER for whisper.cpp `tiny.en` / `base.en` / `small.en` on AMI or Earnings22, the meeting-like sets.
- No retrieved Windows 11 CPU/RAM measurements for faster-whisper, Distil-Whisper, or Windows AI Speech on this class of 8-second chunks.
- Windows AI Speech docs did not name the exact Whisper checkpoint, RAM, or WER.
- Foundry Local docs retrieved did not list RAM, WER, or a C API.
- faster-whisper CPU numbers are for the small model only; tiny/base CPU RAM for faster-whisper was not in the README table.
- Distil Mac M1 speed claims are provisional and not Windows CPU measurements.

---

## Is there a lighter non-Whisper local option that is still good enough for meeting notes (e.g. Vosk, Windows Speech, NVIDIA Canary/Parakeet) without heavy GPU use?

### Takeaway
Vosk is the only clearly lighter, CPU-first, C-callable local option found. Its small English model is ~40 MB and ~300 MB RAM, with LibriSpeech/Tedlium WER around 10, which is usable for rough notes and weaker than modern Whisper-family meeting scores. NVIDIA Parakeet/Canary report stronger English WER, including AMI meetings, but official inference is NeMo/PyTorch and NVIDIA describes the models as GPU-oriented. Windows SDK speech is not a reliable offline meeting engine.

### Cited Findings

**Vosk**
- Vosk is an offline toolkit; models described as small (50 MB) with continuous large-vocabulary transcription and a streaming API. Bindings include C++. — [vosk-api README](https://github.com/alphacep/vosk-api)
- Small models are recommended for desktop, typically ~50 MB and ~300 MB runtime memory. Big models need up to 16 GB and high-end CPUs. — [Vosk models](https://alphacephei.com/vosk/models)
- `vosk-model-small-en-us-0.15`: 40M, WER 9.85 LibriSpeech test-clean and 10.38 Tedlium; “Lightweight wideband model for Android and RPi”; Apache 2.0. — [Vosk models](https://alphacephei.com/vosk/models)
- `vosk-model-en-us-0.22-lgraph`: 128M, WER 7.82 LibriSpeech and 8.20 Tedlium; dynamic graph. — [Vosk models](https://alphacephei.com/vosk/models)
- `vosk-model-en-us-0.22`: 1.8G, WER 5.69 LibriSpeech test-clean, 6.05 Tedlium, 29.78 callcenter. — [Vosk models](https://alphacephei.com/vosk/models)
- `vosk-model-en-us-0.42-gigaspeech`: 2.3G, WER 5.64 LibriSpeech, 6.24 Tedlium; “Mostly for podcasts, not for telephony.” — [Vosk models](https://alphacephei.com/vosk/models)
- C API: `vosk_model_new`, `vosk_recognizer_new(model, sample_rate)`, `vosk_recognizer_accept_waveform_s` for 16-bit PCM. Results are JSON. — [vosk_api.h](https://github.com/alphacep/vosk-api/blob/master/src/vosk_api.h)
- Vosk accuracy notes: quality varies with audio, vocabulary, accent, and capture bugs; small models still use a vocabulary. — [Vosk accuracy](https://alphacephei.com/vosk/accuracy)

**NVIDIA Parakeet**
- `parakeet-tdt-0.6b-v2` is a 600M-parameter English ASR model with punctuation, capitalization, and timestamps; 16 kHz mono input; CC-BY-4.0. Card WER: AMI meetings 11.16, Earnings-22 11.15, GigaSpeech 9.74, LibriSpeech clean 1.69, LibriSpeech other 3.19. RTFx 3380 quoted at batch size 128. — [parakeet-tdt-0.6b-v2 model card](https://huggingface.co/nvidia/parakeet-tdt-0.6b-v2)
- NVIDIA: models are “designed and/or optimized to run on NVIDIA GPU-accelerated systems”; official use is NeMo + PyTorch. A newer multilingual v3 exists. — [parakeet-tdt-0.6b-v2 model card](https://huggingface.co/nvidia/parakeet-tdt-0.6b-v2)

**NVIDIA Canary**
- Canary-1B is a 1B-parameter multilingual ASR/AST model (En, De, Es, Fr). License CC-BY-NC-4.0, which blocks commercial use. Official path is NeMo. Card WER includes LibriSpeech other 2.89. Trained on A100 GPUs. — [canary-1b model card](https://huggingface.co/nvidia/canary-1b)
- Card points to Canary-1B-Flash as a newer variant; that newer card was not fetched in this pass. — [canary-1b model card](https://huggingface.co/nvidia/canary-1b)

**Windows Speech as a “lighter non-Whisper” option**
- Windows AI Speech is Whisper-derived, so it is not a non-Whisper alternative. — [Speech Recognition with Windows AI APIs](https://learn.microsoft.com/en-us/windows/ai/apis/speech-recognition)
- Older Windows SDK dictation uses a remote web service for the default grammar. — [Speech recognition in Windows apps](https://learn.microsoft.com/en-us/windows/apps/develop/input/speech-recognition)

**Other local C-friendly runtimes (adjacent, not requested as primary)**
- sherpa-onnx documents a C API, Windows support, ONNX Runtime, and pretrained Whisper, Moonshine, NeMo, and Vosk models, without requiring internet at decode time. — [sherpa-onnx GitHub](https://github.com/k2-fsa/sherpa-onnx); [sherpa-onnx C API](https://k2-fsa.github.io/sherpa/onnx/c-api/index.html)
- This pass did not retrieve sherpa-onnx CPU RAM or meeting WER for a specific small model.

### Inferences
- For “lighter than whisper.cpp tiny/base and still local,” Vosk small English is the only option with published size, RAM, C API, and WER. 9.85–10.38 WER on clean read/talk speech is likely enough for searchable meeting notes after later LLM cleanup, and weaker on names, overlap, and far-field loopback than Whisper-family models. AMI WER for Vosk was not published on the models page.
- Vosk large English models are not “lightweight”: 1.8–2.3 GB downloads, and Vosk says big models can need up to 16 GB RAM.
- Parakeet 0.6B is attractive on paper for meetings (AMI 11.16) and is smaller than Whisper large, but 0.6B params plus NeMo/PyTorch is not a low-resource CPU default, and the official card steers to NVIDIA GPUs.
- Canary-1B is heavier still, GPU-trained, and non-commercial.
- Windows built-in speech does not currently replace a local Whisper/Vosk engine for this unpackaged C desktop app.

### Gaps
- No independent head-to-head of Vosk small vs whisper.cpp `tiny.en`/`base.en` on the same English meeting audio.
- No Vosk AMI/Earnings22 WER on the official models page.
- No official NVIDIA CPU latency/RAM numbers for Parakeet or Canary.
- sherpa-onnx CPU resource numbers for a small English model were not collected.
- Moonshine and other tiny ASR models appear in sherpa-onnx docs but were not evaluated here.

---

## What are the integration costs for a C FFI app that already has a whisper.cpp bridge stub?

### Takeaway
Keeping whisper.cpp is the lowest integration cost: the Blood app already has a runtime-loaded C bridge shaped as open / transcribe float PCM / close. Distil-Whisper ggml can reuse that same bridge if the checkpoint loads in the pinned whisper.cpp revision. Vosk is the next-cheapest C swap. faster-whisper, NVIDIA NeMo, WhisperKit, Foundry Local, and Windows AI Speech all require a different runtime, language, or packaging model.

### Cited Findings
- Current Blood design already isolates native ASR behind a flat C ABI so the default build does not need whisper headers. README documents building `granola_whisper.dll` against a local whisper.cpp tree and loading `ggml-base.en.bin`. — project `README.md`, `native/whisper_shim.c`, `native/whisper_bridge.c`
- whisper.cpp advertises a C-style API in `whisper.h` and Windows builds. — [whisper.cpp README](https://github.com/ggml-org/whisper.cpp)
- Distil-Whisper publishes ggml files loadable by whisper.cpp; distil-large-v3 even has a dedicated ggml repo. — [distil-large-v3 model card](https://huggingface.co/distil-whisper/distil-large-v3); [distil-small.en model card](https://huggingface.co/distil-whisper/distil-small.en)
- whisper.cpp Distil support is incomplete (no Distil chunked strategy). — [whisper.cpp models README](https://github.com/ggml-org/whisper.cpp/blob/master/models/README.md)
- faster-whisper is a Python package on CTranslate2, not a C library. GPU needs CUDA 12 / cuDNN 9. — [faster-whisper README](https://github.com/SYSTRAN/faster-whisper)
- Vosk exposes a C header with model load, 16 kHz-capable recognizer, and short PCM input, which matches the app’s 16 kHz mono capture. — [vosk_api.h](https://github.com/alphacep/vosk-api/blob/master/src/vosk_api.h)
- WhisperKit is a Swift package for Apple platforms. — [argmax-oss-swift README](https://github.com/argmaxinc/WhisperKit)
- Windows AI Speech samples are C# WinRT, require MSIX and Windows App SDK experimental packages. — [Speech Recognition with Windows AI APIs](https://learn.microsoft.com/en-us/windows/ai/apis/speech-recognition)
- Windows SDK speech requires package identity. — [Speech recognition in Windows apps](https://learn.microsoft.com/en-us/windows/apps/develop/input/speech-recognition)
- Foundry Local transcription sample is C# with `Microsoft.AI.Foundry.Local`. — [Foundry Local transcription](https://learn.microsoft.com/en-us/azure/ai-foundry/foundry-local/how-to/how-to-transcribe-audio)
- Parakeet/Canary official inference is Python NeMo. — [parakeet-tdt-0.6b-v2](https://huggingface.co/nvidia/parakeet-tdt-0.6b-v2); [canary-1b](https://huggingface.co/nvidia/canary-1b)
- sherpa-onnx documents a C API and shared-library build, which could wrap Whisper/Vosk/NeMo ONNX models, but that is a new native dependency, not the existing stub. — [sherpa-onnx C API](https://k2-fsa.github.io/sherpa/onnx/c-api/index.html)

### Inferences
- Lowest cost path: finish the existing whisper.cpp DLL, pin a whisper.cpp revision, ship `ggml-base.en` or `tiny.en`, keep the current Blood FFI. Cost is build/packaging, not API redesign.
- Medium cost: same DLL, swap model file to `ggml-distil-small.en.bin` (~336 MB). Need to verify the pinned whisper.cpp loads that checkpoint and that 8-second chunks are acceptable without Distil’s 15-second chunker.
- Medium cost, different engine: replace the bridge internals with Vosk (`vosk-model-small-en-us-0.15`). The Blood ABI can stay; PCM is already 16 kHz mono. Output is JSON, so the bridge must extract the `text` field. Streaming API fits 8-second chunks well.
- High cost: faster-whisper means embedding Python or a separate local HTTP process, plus CTranslate2 DLLs. That fights the current “optional DLL, no Python” design.
- High cost: Windows AI Speech or SDK speech means MSIX packaging, WinRT, and for AI Speech an experimental SDK. Foundry Local means shipping/installing Foundry Local plus a C# or C wrapper.
- High cost: Parakeet/Canary means NeMo/PyTorch or an ONNX conversion path such as sherpa-onnx, plus GPU assumptions on the official cards.
- Not viable: WhisperKit on Windows 11.
- Separate implementation cost already in the app: `try_whisper` opens and closes the model every chunk. whisper.cpp model load is the expensive part of the published memory table; keeping the context alive across 8-second chunks would matter more than switching runtimes.

### Gaps
- No measurement of whisper.cpp DLL size or cold-load time on this Windows machine.
- No confirmation that the user’s local whisper.cpp revision loads current Distil ggml files.
- No C sample from Microsoft for Windows AI Speech was retrieved; docs showed C#.
- Vosk Windows DLL packaging steps were not fetched beyond the C header.

---

## Should local transcription replace OpenRouter openai/whisper-1, or sit in front of it as fallback?

### Takeaway
Local transcription should stay in front of OpenRouter, which is the order the app already uses. Full replacement is reasonable only after a local English model is measured on real meeting audio; until then, OpenRouter remains the quality and availability backstop. `openai/whisper-1` is a paid cloud Whisper endpoint, not a local model.

### Cited Findings
- App order today: local whisper.cpp if `WHISPER_MODEL` and the bridge load; else OpenRouter STT; else placeholder. — project `README.md`, `transcribe.blood`
- OpenRouter transcription API accepts base64 JSON audio, multipart upload, or a URL, and returns text. The app already posts JSON with `input_audio` base64 WAV. — [Create transcription](https://openrouter.ai/docs/api/api-reference/stt/create-transcription.md)
- OpenRouter lists `openai/whisper-1` among speech-to-text models, served by OpenAI. Description: Whisper via API, 50+ languages, files up to 25 MB, formats including wav. Price shown as $0.0001/second. Page reports P50 latency 1.54 s and 6.5x speed, 3-day uptime 100%, availability 99.94%. — [OpenRouter whisper-1](https://openrouter.ai/openai/whisper-1); [OpenRouter models API](https://openrouter.ai/api/v1/models?output_modalities=transcription)
- OpenRouter also lists newer OpenAI STT models (`openai/whisper-large-v3`, `openai/whisper-large-v3-turbo`, `openai/gpt-4o-transcribe`, `openai/gpt-4o-mini-transcribe`, `openai/gpt-transcribe`). — [OpenRouter models API](https://openrouter.ai/api/v1/models?output_modalities=transcription)
- Cloud path needs network; local whisper.cpp does not. README already notes enhance/transcribe need network on the HTTP path. — project `README.md`
- Whisper can hallucinate or repeat, including local and, by the same model family, cloud Whisper. — [Whisper model card](https://github.com/openai/whisper/blob/main/model-card.md)
- 8-second 16 kHz mono WAV chunks are far below the 25 MB OpenRouter/OpenAI file cap. — inferred from capture format in project README plus [OpenRouter whisper-1](https://openrouter.ai/openai/whisper-1)

### Inferences
- Keep local-first, cloud-second. Local avoids per-minute cost, network loss, and sending meeting audio off-device. OpenRouter covers missing DLL/model, weak CPU, and cases where tiny/base local WER is not good enough.
- Do not replace OpenRouter until a local default is validated on this app’s mic + loopback mix. The repo README says the whisper path has not been run against a real model in the current environment.
- If local `tiny.en`/`base.en` is the resource default, cloud fallback is more important, because those small models trade accuracy for RAM.
- If the user wants higher cloud quality later, OpenRouter now lists `whisper-large-v3` / turbo and GPT transcribe models; that is a cloud-model choice, not a local-runtime choice.
- Privacy: local-first keeps audio on device when the bridge works; fallback still uploads WAV to OpenRouter.

### Gaps
- OpenRouter’s whisper-1 page does not say which OpenAI Whisper checkpoint `whisper-1` currently maps to, or publish WER.
- No measurement of OpenRouter quality on this app’s 8-second chunks versus local `base.en`.
- No retrieved OpenRouter data-retention statement in this pass.
- Whether empty local transcripts currently fall through to OpenRouter: `transcribe.blood` returns local text only if non-empty; empty local output can fall through. Behavior on local hallucination vs empty output was not tested.

---

## For low resource use, what is the recommended default?

### Takeaway
Default to the existing whisper.cpp bridge with an English ggml model on CPU: `tiny.en` when RAM is the priority, `base.en` as the practical meeting-notes default already named in the README. Keep OpenRouter `openai/whisper-1` as fallback. Do not default to faster-whisper, WhisperKit, NVIDIA NeMo models, or Windows AI Speech for this Blood/C Windows app.

### Cited Findings
- User constraint: prefer CPU, small model, low resource use, Windows 11, English meetings.
- whisper.cpp tiny ~273 MB RAM / 75 MiB disk; base ~388 MB / 142 MiB. — [whisper.cpp README](https://github.com/ggml-org/whisper.cpp); [models README](https://github.com/ggml-org/whisper.cpp/blob/master/models/README.md)
- OpenAI: `.en` models tend to perform better, especially tiny.en and base.en. — [openai/whisper README](https://github.com/openai/whisper)
- Project README already suggests `ggml-base.en.bin` with the optional bridge. — project `README.md`
- faster-whisper small int8 used 1477 MB in the published CPU test; whisper.cpp small fp32 used 1049 MB. — [faster-whisper README](https://github.com/SYSTRAN/faster-whisper)
- Vosk small English: 40 MB, ~300 MB RAM, WER ~10 on LibriSpeech/Tedlium. — [Vosk models](https://alphacephei.com/vosk/models)
- Distil-small.en: 166M params, ggml ~336 MB, long-form WER 12.8 on the Distil card table; whisper.cpp Distil support incomplete. — [distil-small.en](https://huggingface.co/distil-whisper/distil-small.en); [whisper.cpp models README](https://github.com/ggml-org/whisper.cpp/blob/master/models/README.md)
- Windows AI Speech CPU path is experimental, optional download, recommended 4 cores / 3 GHz / 32 MB L3. — [Windows AI Speech](https://learn.microsoft.com/en-us/windows/ai/apis/speech-recognition)
- App already prefers local whisper, then OpenRouter. — `transcribe.blood`

### Inferences
- Recommended default stack:
  1. Local whisper.cpp, CPU, 4 threads as the stub already sets, English.
  2. Model: `ggml-base.en.bin` as the default quality/RAM compromise; `ggml-tiny.en.bin` if the machine is tight on RAM or the UI hitch from synchronous transcribe is too large.
  3. Keep the model loaded for the meeting instead of open/close every 8 seconds.
  4. OpenRouter `openai/whisper-1` if the DLL or model is missing, load fails, or local output is empty.
- Optional later quality step, still on the same bridge: try `ggml-small.en` (~852 MB) or quantized small if `base.en` is not good enough on real meetings.
- Optional lighter non-Whisper experiment: Vosk `small-en-us-0.15` behind the same C ABI, only if whisper.cpp RAM or CPU is still too high and ~10 WER is acceptable.
- Not recommended as default: faster-whisper (Python, higher RAM in the published small-model CPU test), Distil-large-v3 (~1.5 GB ggml), WhisperKit (Apple), Parakeet/Canary (NeMo/GPU orientation), Windows SDK dictation (online, packaged), Windows AI Speech (experimental, MSIX).
- `small.en` is the accuracy upgrade if the user can spare ~0.85 GB RAM; it is no longer the “low resource” default.

### Gaps
- No on-device timing of `tiny.en` vs `base.en` vs `small.en` for 8-second chunks on the target Windows 11 CPU.
- No user study of whether Vosk small or whisper tiny.en is “good enough” after the existing OpenRouter enhance step (`openai/gpt-4o-mini`).
- Quantized `tiny.en`/`base.en` RAM numbers are not in the whisper.cpp memory table retrieved.
- Synchronous UI pause during transcribe is a known app limitation; recommended defaults assume that hitch is acceptable or will be moved off the UI thread later.

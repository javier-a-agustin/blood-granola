# Lightweight local Whisper: whisper.cpp tiny/base/small models

Research date: 29 December 2026. Primary sources fetched live that day: ggml-org/whisper.cpp README and models README, Hugging Face `ggerganov/whisper.cpp` file listing (repo last modified 2024-10-29), OpenAI Whisper README/model card/paper, and whisper.cpp issue #89 benchmark comments through December 2026.

Scope: English meeting transcription on Windows 11 with a Ryzen 7 5700X, 64 GB RAM, and an RTX 5060 Ti. User priority is low resource use. Large-v3 is mentioned only as contrast.

Format note: official whisper.cpp models are custom `ggml` `.bin` files. The official Hugging Face listing contains no `.gguf` files.

---

## What are the official whisper.cpp model files and sizes for tiny, tiny.en, base, base.en, small, small.en, and their quantized q5/q8 variants?

### Takeaway
Official preconverted files are `ggml-<name>.bin` on Hugging Face. Unquantized tiny/base/small are about 75 / 142 / 466 MiB. For these three sizes the published quantized variants are **q5_1** and **q8_0**, not q5_0. English-only `.en` files are essentially the same size as the multilingual twins.

### Cited Findings
- The project currently lives at `https://github.com/ggml-org/whisper.cpp` (moved from `ggerganov/whisper.cpp`). Models remain in custom `ggml` format. — [whisper.cpp models README](https://github.com/ggml-org/whisper.cpp/blob/master/models/README.md); [whisper.cpp README](https://github.com/ggml-org/whisper.cpp)
- Official disk sizes from the models README / Hugging Face card: tiny 75 MiB; tiny.en 75 MiB; base 142 MiB; base.en 142 MiB; small 466 MiB; small.en 466 MiB. — [models README](https://github.com/ggml-org/whisper.cpp/blob/master/models/README.md); [Hugging Face ggerganov/whisper.cpp](https://huggingface.co/ggerganov/whisper.cpp)
- Hugging Face card quantized disk sizes: tiny-q5_1 31 MiB; tiny-q8_0 42 MiB; tiny.en-q5_1 31 MiB; tiny.en-q8_0 42 MiB; base-q5_1 57 MiB; base-q8_0 78 MiB; base.en-q5_1 57 MiB; base.en-q8_0 78 MiB; small-q5_1 181 MiB; small-q8_0 252 MiB; small.en-q5_1 181 MiB; small.en-q8_0 252 MiB. — [Hugging Face ggerganov/whisper.cpp README](https://huggingface.co/ggerganov/whisper.cpp)
- Exact Hugging Face file sizes (bytes / MiB), fetched 29 Dec 2026 from the repo tree API:
  - `ggml-tiny.bin` 77,691,713 (74.09 MiB); `ggml-tiny.en.bin` 77,704,715 (74.10 MiB)
  - `ggml-tiny-q5_1.bin` 32,152,673 (30.66 MiB); `ggml-tiny.en-q5_1.bin` 32,166,155 (30.68 MiB)
  - `ggml-tiny-q8_0.bin` 43,537,433 (41.52 MiB); `ggml-tiny.en-q8_0.bin` 43,550,795 (41.53 MiB)
  - `ggml-base.bin` 147,951,465 (141.10 MiB); `ggml-base.en.bin` 147,964,211 (141.11 MiB)
  - `ggml-base-q5_1.bin` 59,707,625 (56.94 MiB); `ggml-base.en-q5_1.bin` 59,721,011 (56.95 MiB)
  - `ggml-base-q8_0.bin` 81,768,585 (77.98 MiB); `ggml-base.en-q8_0.bin` 81,781,811 (77.99 MiB)
  - `ggml-small.bin` 487,601,967 (465.01 MiB); `ggml-small.en.bin` 487,614,201 (465.03 MiB)
  - `ggml-small-q5_1.bin` 190,085,487 (181.28 MiB); `ggml-small.en-q5_1.bin` 190,098,681 (181.29 MiB)
  - `ggml-small-q8_0.bin` 264,464,607 (252.21 MiB); `ggml-small.en-q8_0.bin` 264,477,561 (252.23 MiB)
  — [Hugging Face tree API](https://huggingface.co/api/models/ggerganov/whisper.cpp/tree/main)
- The Windows download script `download-ggml-model.cmd` lists these quantized names for the small models: `tiny-q5_1`, `tiny-q8_0`, `tiny.en-q5_1`, `tiny.en-q8_0`, `base-q5_1`, `base-q8_0`, `base.en-q5_1`, `base.en-q8_0`, `small-q5_1`, `small-q8_0`, `small.en-q5_1`, `small.en-q8_0`. There is no official `tiny-q5_0`, `base-q5_0`, or `small-q5_0` download name. — [download-ggml-model.cmd](https://github.com/ggml-org/whisper.cpp/blob/master/models/download-ggml-model.cmd)
- The Linux/macOS script `download-ggml-model.sh` lists q5_1 for tiny/base/small and q8_0 for `tiny`, `base`, and `small`, but its published model list omits `tiny.en-q8_0`, `base.en-q8_0`, and `small.en-q8_0` even though those files exist on Hugging Face and in the Windows script. — [download-ggml-model.sh](https://github.com/ggml-org/whisper.cpp/blob/master/models/download-ggml-model.sh); [Hugging Face tree](https://huggingface.co/ggerganov/whisper.cpp/tree/main)
- The main README quantization example still shows creating a local `q5_0` file: `quantize models/ggml-base.en.bin models/ggml-base.en-q5_0.bin q5_0`. That is a local conversion example, not the published Hugging Face filename for base.en. — [whisper.cpp README, Quantization](https://github.com/ggml-org/whisper.cpp#quantization)
- Models README: “Models ending in `-q5_0` are quantized.” That sentence matches the short table, which only lists quantized large models. The Hugging Face card is the complete quantized list for tiny/base/small. — [models README](https://github.com/ggml-org/whisper.cpp/blob/master/models/README.md)
- Hugging Face repo `ggerganov/whisper.cpp` lastModified is 2024-10-29; SHA `5359861c739e955e79d9a303bcbc70fb988958b1`. File inventory on 29 Dec 2026 still uses `ggml-*.bin` names. No `.gguf` files appear in the official listing. — [Hugging Face model API](https://huggingface.co/api/models/ggerganov/whisper.cpp)
- OpenAI parameter counts: tiny 39 M, base 74 M, small 244 M. English-only checkpoints exist for tiny.en, base.en, and small.en. — [OpenAI Whisper README](https://github.com/openai/whisper#available-models-and-languages)
- SHA-1 checksums from the models README: tiny `bd577a113a864445d4c299885e0cb97d4ba92b5f`; tiny.en `c78c86eb1a8faa21b369bcd33207cc90d64ae9df`; base `465707469ff3a37a2b9b8d8f89f2f99de7299dac`; base.en `137c40403d78fd54d454da0f9bd998f78703390c`; small `55356645c2b361a969dfd0ef2c5a50d530afd8d5`; small.en `db8a495a91d927739e50b3fc1cc4c6b8f6c2d022`. Hugging Face card also lists quantized SHAs, including tiny.en-q5_1 `3fb92ec865cbbc769f08137f22470d6b66e071b6`, tiny.en-q8_0 `802d6668e7d411123e672abe4cb6c18f12306abb`, base.en-q5_1 `d26d7ce5a1b6e57bea5d0431b9c20ae49423c94a`, base.en-q8_0 `bb1574182e9b924452bf0cd1510ac034d323e948`, small.en-q5_1 `20f54878d608f94e4a8ee3ae56016571d47cba34`, small.en-q8_0 `9d75ff4ccfa0a8217870d7405cf8cef0a5579852`. — [models README](https://github.com/ggml-org/whisper.cpp/blob/master/models/README.md); [Hugging Face card](https://huggingface.co/ggerganov/whisper.cpp)

### Inferences
- For English meetings, the relevant official files are the `.en` family: `tiny.en`, `base.en`, `small.en`, plus `-q5_1` and `-q8_0`. Multilingual tiny/base/small cost the same disk and are the wrong default if the audio is English-only.
- q5_1 cuts disk to roughly 40% of f16; q8_0 to roughly 55%. That is a storage/RAM lever, not a quality upgrade.
- Anyone following only the short models README table will miss the quantized tiny/base/small files; the Hugging Face card and Windows download script are the complete official lists.

### Gaps
- Official docs do not publish a q5_0 file for tiny/base/small. A locally quantized q5_0 file can be produced with the `quantize` tool, but no official hosted q5_0 artifact was found for those sizes.
- No official GGUF conversion of these Whisper checkpoints was found in the recommended whisper.cpp download locations.

---

## What RAM and disk does each typically need at inference?

### Takeaway
Official whisper.cpp RAM figures exist only for unquantized tiny/base/small: about 273 / 388 / 852 MB. Disk is the model file size. Quantized RAM is not published as a table; runtime logs show weights plus KV cache and compute buffers on top of the file size. On a 64 GB machine, even unquantized small.en is a small working set.

### Cited Findings
- Official whisper.cpp memory table (unquantized): tiny Disk 75 MiB / Mem ~273 MB; base 142 MiB / ~388 MB; small 466 MiB / ~852 MB. Medium and large are listed as ~2.1 GB and ~3.9 GB for contrast. — [whisper.cpp README, Memory usage](https://github.com/ggml-org/whisper.cpp#memory-usage)
- README: “Quantized models require less memory and disk space and depending on the hardware can be processed more efficiently.” No per-model quantized RAM numbers are given. — [whisper.cpp README, Quantization](https://github.com/ggml-org/whisper.cpp#quantization)
- README also claims “Zero memory allocations at runtime.” — [whisper.cpp README](https://github.com/ggml-org/whisper.cpp)
- OpenAI’s original implementation lists Required VRAM ~1 GB for tiny and base and ~2 GB for small. Those figures are for the PyTorch/GPU path, not whisper.cpp CPU inference. Relative speed vs large on an A100: tiny ~10x, base ~7x, small ~4x. — [OpenAI Whisper README](https://github.com/openai/whisper#available-models-and-languages)
- A 3 Dec 2025 Windows 11 / Ryzen 7 5700X / 64 GB DDR4 `whisper-bench` log for `ggml-base.en.bin` reported: model size 147.37 MB; kv self 6.29 MB; kv cross 18.87 MB; kv pad 3.15 MB; compute buffer conv 15.87 MB; encode 22.68 MB; cross 4.25 MB; decode 95.96 MB. Sum of those logged buffers is about 314 MB, in the same range as the README’s ~388 MB base figure. The same log showed `use gpu = 1` but `no GPU found`. — [issue #89 comment, 3 Dec 2025](https://github.com/ggml-org/whisper.cpp/issues/89#issuecomment-3609125146)
- Older `whisper-bench` sample output in the bench README for small.en reported `mem_required = 1048.00 MB`, `ggml ctx size = 533.05 MB`, `memory size = 68.48 MB`, `model size = 464.44 MB`. That sample is from an older log format (NEON flags) and is higher than the current README ~852 MB small figure. — [examples/bench README](https://github.com/ggml-org/whisper.cpp/blob/master/examples/bench/README.md)
- Disk sizes for quantized files are in the previous section (q5_1/q8_0). Those file sizes are the on-disk cost; they are not a complete RAM measurement.

### Inferences
- Unquantized tiny.en / base.en / small.en should be planned at roughly 0.3 / 0.4 / 0.9 GB RAM using the official table, plus the host app. That is far below 64 GB.
- Because quantized weights are smaller, quantized RAM should be lower than the unquantized table, but the exact working-set numbers were not published. KV cache and compute buffers do not shrink in lockstep with weight quantization.
- OpenAI’s 1–2 GB VRAM numbers should not be used as whisper.cpp CPU RAM estimates.
- The 5700X bench log is useful as a buffer breakdown for unquantized base.en on the target CPU class, even though its encode timing looks anomalous (see speed section).

### Gaps
- No official RAM table for tiny/base/small q5_1 or q8_0 was found.
- No measured peak RSS for these models on Windows 11 + Ryzen 7 5700X was found, other than the buffer log above.
- The README memory table does not state whether the numbers are peak RSS, ggml context, or an older measurement method. The older bench sample’s 1048 MB `mem_required` for small.en conflicts with the README’s ~852 MB; the docs do not reconcile the two.

---

## How fast are tiny.en and base.en on a modern 8-core CPU for ~8 second audio chunks? Look for whisper.cpp benchmarks.

### Takeaway
No published whisper.cpp timing was found for 8-second chunks specifically. Official `whisper-bench` measures encoder time on a 30-second context (`n_audio_ctx = 1500`). On recent 8-core-class CPUs, unquantized base.en encoder time is about 0.3–0.7 s per 30 s window when the build uses AVX2. A December 2025 Windows 11 5700X log exists but reports 7.8 s encode and only AVX, so it should not be treated as the expected 5700X speed.

### Cited Findings
- `whisper-bench` “simply runs the Encoder part of the transformer on some random audio data and records the execution time.” Sample log shows `n_audio_ctx = 1500`. — [examples/bench README](https://github.com/ggml-org/whisper.cpp/blob/master/examples/bench/README.md); [whisper.cpp README, Benchmarks](https://github.com/ggml-org/whisper.cpp#benchmarks)
- Community results are collected in [issue #89](https://github.com/ggml-org/whisper.cpp/issues/89). The issue was still receiving results in 2026.
- OpenAI: Whisper models “are trained on 30-second audio chunks and cannot consume longer audio inputs at once.” Long audio is handled by consecutive 30-second windows. — [Whisper paper, ar5iv HTML](https://ar5iv.labs.arxiv.org/html/2212.04356)
- whisper.cpp stream example uses `base.en` with `-t 8 --step 500 --length 5000` (5-second windows). That is a streaming demo, not an 8-second meeting-chunk benchmark. — [whisper.cpp README, Real-time audio input example](https://github.com/ggml-org/whisper.cpp#real-time-audio-input-example)
- 12 Aug 2026, AMD Ryzen 7 6800H, Kubuntu 26.04, AVX2, `base.en`, 8 threads: load 146.01 ms, encode 661.18 ms / 1 run. — [issue #89 comment](https://github.com/ggml-org/whisper.cpp/issues/89#issuecomment-5268394185)
- 26 Dec 2026, Intel Core i5-12400, Linux Mint 22.3, CPU-only, multilingual `ggml-base.bin` (not `base.en`), 6 threads, flash attention on: mean encoder time 316.21 ms over 3 runs. Decode times in the same comment were about 853 ms for the synthetic bench workload. — [issue #89 comment](https://github.com/ggml-org/whisper.cpp/issues/89#issuecomment-8096953414)
- 29 Dec 2025, Ryzen AI 9 HX 375 (12 cores / 24 threads), WSL, `base.en`: CPU `--no-gpu` encoder about 389–442 ms; `whisper-cli` on `samples/jfk.wav` (11.0 s in README examples) about 816 ms total at 16 threads. Commenter noted encoder-only bench is not the full pipeline. — [issue #89 comment](https://github.com/ggml-org/whisper.cpp/issues/89#issuecomment-3697031893)
- 3 Dec 2025, Windows 11 Pro 26100, Ryzen 7 5700X 4.6 GHz, 64 GB DDR4, `.\whisper-bench.exe -t 16`, `ggml-base.en.bin`: load 151.05 ms; encode 7786.09 ms; decode 3755.00 ms / 256 runs; total 48863.66 ms. `system_info` listed AVX but not AVX2. GPU was requested and not found. — [issue #89 comment](https://github.com/ggml-org/whisper.cpp/issues/89#issuecomment-3609125146)
- Older 8-core-class CPU encoder numbers from issue #89 (2022–2024; treat as historical):
  - i7-4790K, Debian, 8 threads: tiny.en encode 783 ms; base.en encode 1746 ms (25 Oct 2022). — [issue #89](https://github.com/ggml-org/whisper.cpp/issues/89#issuecomment-1290998966)
  - Ryzen 5 4500U 6C/6T, 6 threads: tiny.en encode 671.74 ms; base.en 1495.61 ms; small.en 6370.83 ms (26 Oct 2022). — [issue #89](https://github.com/ggml-org/whisper.cpp/issues/89#issuecomment-1291980346)
  - i7-11700F, Ubuntu 20.04, 8 threads: tiny.en encode 2981.43 ms; small.en 29662.80 ms. These are much slower than other 8-thread results and look like a weak build or old code. — [issue #89, quoted 7 Jun 2024](https://github.com/ggml-org/whisper.cpp/issues/89#issuecomment-2154356946)
- CUDA contrast only, not a CPU result: 1 Oct 2024 RTX 4090 encoder times tiny 2.67 ms, base 5.36 ms, small 16.15 ms. — [issue #89](https://github.com/ggml-org/whisper.cpp/issues/89#issuecomment-2386681899)
- README NVIDIA note: newer RTX 5000 series builds may need `-DCMAKE_CUDA_ARCHITECTURES="86"`. The user’s RTX 5060 Ti is in that generation, but the stated goal is low resource use, so CPU tiny/base/small remains in scope. — [whisper.cpp README, NVIDIA GPU support](https://github.com/ggml-org/whisper.cpp#nvidia-gpu-support)

### Inferences
- An 8-second meeting chunk is shorter than Whisper’s 30-second training/inference window. Unless the app reduces `audio_ctx` or otherwise shortens the encoder context, each 8-second chunk can still pay close to a full 30-second encoder pass. No source measured that 8-second case directly.
- If a well-built AVX2 CPU path on a 5700X is in the same band as the 2026 Ryzen 7 6800H / i5-12400 results, base.en encoder time around 0.3–0.7 s per window would be faster than realtime for 8-second chunks. That is an inference from nearby CPUs, not a measured 5700X result.
- tiny.en should be faster than base.en; small.en slower. Historical tables show that ordering. A current 8-core tiny.en CPU number was not found.
- Full transcription time is encoder plus decode. Decode cost grows with output tokens, so meeting speech with many words can be slower than the encoder-only bench.
- The 5700X 7.8 s encode result is an outlier versus 2025–2026 AVX2/AVX512 CPU results on similar or weaker cores. The missing AVX2 flag in that log is a plausible explanation. A local re-bench with an AVX2 build is needed before using that 7.8 s figure for product planning.
- Using all 16 threads on an 8-core/16-thread 5700X is not automatically faster; the HX 375 comment found 16 threads better than 24 for real CLI transcription, and older comments warned that threads above physical cores can hurt.

### Gaps
- No whisper.cpp benchmark was found for tiny.en or base.en on Ryzen 7 5700X with a confirmed AVX2 CPU build.
- No published timings for 8-second audio chunks, meeting audio, or quantized tiny.en/base.en on a modern 8-core CPU.
- `whisper-bench` encoder times are not end-to-end transcription times and are not realtime factors for 8-second chunks.
- No CPU realtime-factor table for tiny.en vs base.en on Windows 11 was found.

---

## What quality tradeoff exists between tiny.en, base.en, and small.en for English meeting speech?

### Takeaway
OpenAI’s English numbers, including meeting-like AMI scores, rank small.en > base.en > tiny.en. The gap is modest on clean read speech and large on far-field meeting audio. `.en` models beat the multilingual twins, especially at tiny and base. These WER tables are from the 2022 paper; they remain the official quality reference.

### Cited Findings
- OpenAI: “The `.en` models for English-only applications tend to perform better, especially for the `tiny.en` and `base.en` models. We observed that the difference becomes less significant for the `small.en` and `medium.en` models.” — [OpenAI Whisper README](https://github.com/openai/whisper#available-models-and-languages)
- Paper Table 8, English WER (%) with greedy decoding. Columns most relevant to meetings: LibriSpeech test-clean / test-other; AMI-IHM (headset meeting); AMI-SDM1 (far-field meeting):
  - tiny.en: 5.6 / 14.6; AMI-IHM 23.7; AMI-SDM1 50.3
  - tiny: 7.6 / 16.9; AMI-IHM 27.6; AMI-SDM1 58.1
  - base.en: 4.2 / 10.2; AMI-IHM 20.5; AMI-SDM1 46.7
  - base: 5.0 / 12.4; AMI-IHM 22.0; AMI-SDM1 49.9
  - small.en: 3.1 / 7.4; AMI-IHM 17.5; AMI-SDM1 38.0
  - small: 3.4 / 7.6; AMI-IHM 19.0; AMI-SDM1 39.6
  — [Whisper paper Appendix D.1, Table 8](https://ar5iv.labs.arxiv.org/html/2212.04356)
- Paper Table 9, same datasets with beam search and temperature fallback:
  - tiny.en: 5.4 / 12.8; AMI-IHM 22.7; AMI-SDM1 54.2
  - base.en: 4.1 / 9.6; AMI-IHM 21.1; AMI-SDM1 49.0
  - small.en: 3.2 / 6.7; AMI-IHM 17.9; AMI-SDM1 42.5
  — [Whisper paper Appendix D.1, Table 9](https://ar5iv.labs.arxiv.org/html/2212.04356)
- Other greedy English WERs from Table 8 that are closer to conversational/noisy speech than LibriSpeech: CallHome tiny.en 24.1, base.en 20.9, small.en 18.2; Switchboard tiny.en 17.8, base.en 15.2, small.en 15.7; CHiME6 tiny.en 41.3, base.en 36.4, small.en 27.6. — [Whisper paper Table 8](https://ar5iv.labs.arxiv.org/html/2212.04356)
- Hugging Face `openai/whisper-tiny.en` card reports LibriSpeech test-clean WER 8.44 and test-other 14.86. That clean number disagrees with the paper’s 5.6 greedy / 5.4 beam tiny.en figures, likely because of a different evaluation stack. — [Hugging Face openai/whisper-tiny.en](https://huggingface.co/openai/whisper-tiny.en); [Whisper paper Tables 8–9](https://ar5iv.labs.arxiv.org/html/2212.04356)
- Hugging Face `openai/whisper-base.en` card lists LibriSpeech test-other WER 12.80 and leaves test-clean blank. Paper base.en test-other is 10.2 greedy / 9.6 beam. — [Hugging Face openai/whisper-base.en](https://huggingface.co/openai/whisper-base.en)
- Paper limitations: weakly supervised models can hallucinate text that was not spoken; they can also generate repetitive text. — [OpenAI Whisper model card](https://github.com/openai/whisper/blob/main/model-card.md)
- AMI-IHM and AMI-SDM1 are meeting-corpus evaluations described in the paper appendix. AMI-SDM1 is the harder far-field condition. — [Whisper paper](https://ar5iv.labs.arxiv.org/html/2212.04356)

### Inferences
- For English meetings, small.en is the accuracy step-up: about 3 WER points better than base.en on AMI-IHM greedy (17.5 vs 20.5) and about 9 points better on AMI-SDM1 (38.0 vs 46.7). tiny.en is worse again (23.7 / 50.3).
- Close-talk / headset meeting audio (AMI-IHM) is much more usable with these small models than far-field room mics (AMI-SDM1), where even small.en is around 38–43% WER in the paper.
- If the notepad captures a nearby headset or a decent USB mic, base.en is the middle ground: better than tiny.en on every cited English set, cheaper than small.en.
- tiny.en is the lowest-resource option and is officially preferred over multilingual tiny for English, but AMI-SDM1 WER above 50% means distant meeting audio will drop a lot of words.
- Beam search did not uniformly beat greedy on AMI in the paper tables; AMI-SDM1 WER was higher with beam+fallback than with greedy for tiny.en, base.en, and small.en. Decode settings matter.
- Quantization quality for q5_1/q8_0 of these three models was not in the official WER tables. q8_0 is generally treated as closer to f16 than q5, but that was not measured here.

### Gaps
- No 2025–2026 official WER update for tiny.en / base.en / small.en was found. The quality numbers above are from the 2022 Whisper paper, with Hugging Face cards that only partially match.
- No whisper.cpp-specific WER for quantized q5_1/q8_0 tiny/base/small was found.
- No evaluation on this user’s actual meeting-notepad audio path (Windows capture, chunking, punctuation, speaker overlap) was found.
- AMI scores are not a substitute for the product’s real rooms, accents, and crosstalk.

---

## What download URLs does whisper.cpp currently recommend?

### Takeaway
Current docs still recommend Hugging Face `ggerganov/whisper.cpp` and the repo download scripts. Direct file URLs are `https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-<model>.bin`. On Windows, `models\download-ggml-model.cmd` is the documented downloader and includes the English q8_0 files.

### Cited Findings
- models README: three ways to obtain ggml models: run `download-ggml-model.sh`; manually download from `https://huggingface.co/ggerganov/whisper.cpp/tree/main`; or convert OpenAI PyTorch files. Example download of `base.en` saved `models/ggml-base.en.bin` at 141.11M. — [models README](https://github.com/ggml-org/whisper.cpp/blob/master/models/README.md)
- Main README: download converted models with `models/download-ggml-model.sh` or manually from `https://huggingface.co/ggerganov/whisper.cpp`. — [whisper.cpp README, ggml format](https://github.com/ggml-org/whisper.cpp#ggml-format)
- `download-ggml-model.sh` sets `src="https://huggingface.co/ggerganov/whisper.cpp"` and downloads `$src/resolve/main/ggml-<model>.bin`. — [download-ggml-model.sh](https://github.com/ggml-org/whisper.cpp/blob/master/models/download-ggml-model.sh)
- Windows script uses the same URL pattern via BITS: `https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-%model%.bin`. README also shows `.\models\download-ggml-model.cmd base`. — [download-ggml-model.cmd](https://github.com/ggml-org/whisper.cpp/blob/master/models/download-ggml-model.cmd); [whisper.cpp README](https://github.com/ggml-org/whisper.cpp)
- Direct URLs for the English lightweight set:
  - https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-tiny.en.bin
  - https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-tiny.en-q5_1.bin
  - https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-tiny.en-q8_0.bin
  - https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-base.en.bin
  - https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-base.en-q5_1.bin
  - https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-base.en-q8_0.bin
  - https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-small.en.bin
  - https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-small.en-q5_1.bin
  - https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-small.en-q8_0.bin
  Pattern confirmed by the download scripts and a live 302 from the tiny.en URL on 29 Dec 2026. — [download-ggml-model.cmd](https://github.com/ggml-org/whisper.cpp/blob/master/models/download-ggml-model.cmd)
- `small.en-tdrz` is downloaded from a different repo: `https://huggingface.co/akashmjn/tinydiarize-whisper.cpp`. It is a speaker-turn variant of small.en, not a lighter model. — [download-ggml-model.cmd](https://github.com/ggml-org/whisper.cpp/blob/master/models/download-ggml-model.cmd); [models README](https://github.com/ggml-org/whisper.cpp/blob/master/models/README.md)
- GitHub repo URLs `ggerganov/whisper.cpp` now refer to `ggml-org/whisper.cpp`. A 2026 commit note says the project moved and the old URL still redirects. Hugging Face model hosting remains under `ggerganov/whisper.cpp`. — [whisper.cpp README](https://github.com/ggml-org/whisper.cpp); [issue #89 commit note, PR #3769](https://github.com/ggml-org/whisper.cpp/pull/3769)

### Inferences
- For this Windows notepad, the practical download path is `download-ggml-model.cmd` with names such as `base.en`, `base.en-q5_1`, or `base.en-q8_0`.
- Do not look for official `.gguf` Whisper files at the recommended URLs; the hosted artifacts are `ggml-*.bin`.
- Hugging Face `resolve/main` URLs currently redirect to the HF CDN; they are live as of 29 Dec 2026.

### Gaps
- No separate ggml-org Hugging Face mirror was listed in the current README; docs still point at `ggerganov/whisper.cpp`.
- The Linux download script’s incomplete q8_0 `.en` list could confuse cross-platform docs; Windows users should follow the `.cmd` list or the Hugging Face card.

---

## Machine-context notes for the report writer

These are sourced constraints, not a product recommendation.

- Target machine: Windows 11, Ryzen 7 5700X 8c/16t, 64 GB RAM, RTX 5060 Ti. Official unquantized tiny/base/small RAM (~273–852 MB) is negligible against 64 GB. — [whisper.cpp README memory table](https://github.com/ggml-org/whisper.cpp#memory-usage)
- Low-resource CPU path: tiny.en or base.en, optionally q5_1/q8_0. small.en is still under 1 GB RAM unquantized but is slower and larger on disk (466 MiB). — same README table; [Hugging Face card](https://huggingface.co/ggerganov/whisper.cpp)
- Quality vs cost for English meetings is the AMI tradeoff in the paper: tiny.en lowest cost / highest meeting WER; small.en best of the three / ~3x disk of base.en. — [Whisper paper Tables 8–9](https://ar5iv.labs.arxiv.org/html/2212.04356)
- GPU is available, and whisper.cpp supports CUDA, but the user asked for low resource use. CPU tiny/base/small already fit that goal if AVX2 builds are used. RTX 5000-series CUDA builds may need an explicit architecture flag. — [whisper.cpp README NVIDIA section](https://github.com/ggml-org/whisper.cpp#nvidia-gpu-support)
- The only 5700X whisper.cpp bench found (Dec 2025, Windows 11, 64 GB) should be treated cautiously because encode time was 7.8 s for base.en and the log lacked AVX2. — [issue #89](https://github.com/ggml-org/whisper.cpp/issues/89#issuecomment-3609125146)

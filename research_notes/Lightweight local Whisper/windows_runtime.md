# Windows local Whisper runtime (CPU vs GPU)

Research date: 2026-12-29. Target machine: Windows 11 Home, Ryzen 7 5700X, 64 GB RAM, RTX 5060 Ti. Existing integration: `native/whisper_bridge.c` using `whisper_init_from_file` and `whisper_full`. Preference: modest CPU/RAM even though a GPU is present.

Current upstream snapshot used: whisper.cpp `master` CMakeLists reports version `1.9.6-dev`; latest tagged release is `v1.9.6` (2026-11-23). Nightly binary release inspected: `b5907`.

## Does whisper.cpp support CPU, CUDA, Vulkan, OpenBLAS, and DirectML/OpenVINO on Windows in 2025-2026?

### Takeaway
whisper.cpp on Windows in 2025–2026 supports CPU, CUDA, Vulkan, OpenBLAS, and OpenVINO. DirectML is not a supported backend. OpenVINO accelerates the encoder on x86 CPUs and Intel GPUs, not NVIDIA GPUs.

### Cited Findings
- The project README lists Windows as a supported platform (MSVC and MinGW), CPU-only inference, NVIDIA GPU support via CUDA/cuBLAS, Vulkan GPU support, OpenBLAS CPU BLAS, and OpenVINO encoder support. — [whisper.cpp README](https://github.com/ggml-org/whisper.cpp)
- Default CMake build is CPU: `GGML_CPU` defaults ON; `GGML_CUDA`, `GGML_VULKAN`, `GGML_BLAS`, and `GGML_OPENVINO` default OFF on non-Apple platforms. — [ggml/CMakeLists.txt](https://github.com/ggml-org/whisper.cpp/blob/master/ggml/CMakeLists.txt)
- CUDA is enabled with `cmake -B build -DGGML_CUDA=1`. Vulkan is enabled with `-DGGML_VULKAN=1`. OpenBLAS is enabled with `-DGGML_BLAS=1`. — [whisper.cpp README](https://github.com/ggml-org/whisper.cpp)
- OpenVINO is a whisper-level option `WHISPER_OPENVINO=1`. It runs encoder inference on OpenVINO devices including x86 CPUs and Intel GPUs (integrated and discrete). Windows build instructions exist. Recommended OpenVINO version in the README is 2026.3.0. — [whisper.cpp README](https://github.com/ggml-org/whisper.cpp)
- ggml CMake has no DirectML option. Documented GPU/accelerator backends include CUDA, Vulkan, HIP, SYCL, OpenVINO, OpenCL, WebGPU, and others, not DirectML. — [ggml/CMakeLists.txt](https://github.com/ggml-org/whisper.cpp/blob/master/ggml/CMakeLists.txt)
- Issue “Add OneDNN or DirectML support” (#2303) was closed as not planned. Commenters noted Vulkan already works on Windows and that Vulkan is a different API from DirectML. — [whisper.cpp issue #2303](https://github.com/ggml-org/whisper.cpp/issues/2303)
- Windows CI builds CPU with MSYS2 UCRT64/CLANG64 and optionally OpenBLAS (`-DGGML_BLAS=ON -DGGML_BLAS_VENDOR=OpenBLAS`). — [build-windows.yml](https://github.com/ggml-org/whisper.cpp/blob/master/.github/workflows/build-windows.yml)
- Official Windows release jobs produce CPU (`windows`), OpenBLAS (`windows-blas`), and CUDA (`windows-cuda`) artifacts. The inspected `release.yml` has no Vulkan Windows job. — [release.yml](https://github.com/ggml-org/whisper.cpp/blob/master/.github/workflows/release.yml)
- AMD Ryzen AI NPU offload exists for Ryzen AI 300/400 on Windows 11 via VitisAI; this machine is a Ryzen 7 5700X, which is not in that supported NPU list. — [whisper.cpp README](https://github.com/ggml-org/whisper.cpp)

### Inferences
- For this NVIDIA desktop, the practical Windows backends are CPU, OpenBLAS, CUDA, and Vulkan. OpenVINO is available but aimed at Intel GPUs / x86 CPU encoder, so it is a poor fit for an RTX 5060 Ti.
- DirectML should be treated as unavailable in whisper.cpp; Vulkan is the vendor-neutral GPU path.

### Gaps
- No official whisper.cpp Windows Vulkan prebuilt was found in `b5907`; whether a later nightly added one was not exhaustively checked beyond `b5907` and tagged `v1.9.6`.
- OpenVINO speedup numbers on this exact Ryzen 7 5700X were not found.

## For short 8-second chunks, is CPU tiny.en/base.en enough, or does GPU help without much extra RAM?

### Takeaway
For 8-second English meeting chunks, CPU `tiny.en` or `base.en` with 4 threads is the lightest practical path and should stay well under real time on a Ryzen 7 5700X. GPU is faster but is not required for this chunk size, and it adds VRAM plus driver/runtime cost.

### Cited Findings
- Official memory table: tiny disk 75 MiB / ~273 MB RAM; base 142 MiB / ~388 MB; small 466 MiB / ~852 MB. — [whisper.cpp README](https://github.com/ggml-org/whisper.cpp)
- Hugging Face ggml files: `ggml-tiny.en.bin` 77,704,715 bytes; `ggml-base.en.bin` 147,964,211 bytes; `ggml-tiny.en-q5_1.bin` 32,166,155 bytes; `ggml-base.en-q5_1.bin` 59,721,011 bytes. — [ggerganov/whisper.cpp Hugging Face API](https://huggingface.co/api/models/ggerganov/whisper.cpp/tree/main)
- Quantized models use less memory and disk and can run more efficiently depending on hardware. — [whisper.cpp README](https://github.com/ggml-org/whisper.cpp)
- Default `whisper_full` thread count is `min(4, hardware_concurrency)`. The existing bridge also sets `params.n_threads = 4`. — [src/whisper.cpp](https://github.com/ggml-org/whisper.cpp/blob/master/src/whisper.cpp); local file `native/whisper_bridge.c`
- Community encoder-only bench (issue #89): Ryzen 9 5950X, Ubuntu 22.04, AVX2, 8 threads: tiny encode 197 ms, base encode 421 ms. Ryzen 9 3900X, 8 threads: tiny encode 422 ms, base encode 880 ms. These numbers are encoder time, not full transcription. — [whisper.cpp issue #89](https://github.com/ggml-org/whisper.cpp/issues/89)
- `whisper-bench` “simply runs the Encoder part of the model”. Full `whisper_full` also runs the decoder. — [whisper.cpp README](https://github.com/ggml-org/whisper.cpp)
- Whisper’s default audio context is `n_audio_ctx = 1500`, corresponding to a 30-second window. `whisper_full_params.audio_ctx` can overwrite that size; the header warns experimental speed-ups can significantly reduce quality. — [src/whisper.cpp](https://github.com/ggml-org/whisper.cpp/blob/master/src/whisper.cpp); [include/whisper.h](https://github.com/ggml-org/whisper.cpp/blob/master/include/whisper.h)
- The stream example samples every 500 ms and transcribes a 5000 ms window with `base.en` and 8 threads, showing CPU real-time use is an intended mode. — [whisper.cpp README](https://github.com/ggml-org/whisper.cpp)
- A 2024 DirectML request claimed Windows OpenBLAS could be “maybe 2 times of the duration of the audio”; that is an old user report, not a 5700X measurement. — [whisper.cpp issue #2303](https://github.com/ggml-org/whisper.cpp/issues/2303)

### Inferences
- An 8-second chunk is shorter than Whisper’s 30-second window, so encoder work is still largely a padded 30-second encode unless `audio_ctx` is reduced. Even then, published encoder times of a few hundred milliseconds on Zen 3 desktop CPUs imply tiny/base can finish an 8-second chunk in well under 8 seconds on a 5700X, leaving CPU idle between chunks.
- `tiny.en` is the lightest RAM/CPU choice (~273 MB class). `base.en` is still modest (~388 MB) and usually more accurate for meetings. `small` jumps to ~852 MB and is harder to justify if the goal is low resource use.
- GPU helps latency, but for 8-second chunks the CPU path already meets real-time meeting transcription without occupying the RTX 5060 Ti. Extra GPU RAM is not “almost free”: weights and KV/compute buffers move to VRAM, and CUDA/Vulkan runtimes stay loaded.
- Keeping `n_threads = 4` on a 5700X (8 cores / 16 threads) matches whisper.cpp’s default cap and leaves CPU headroom for the rest of the meeting app.

### Gaps
- No published full-transcription timings were found for Ryzen 7 5700X + `tiny.en`/`base.en` + 8-second audio on Windows.
- No measured idle vs busy CPU utilization for this exact workload was found.
- Quality of `tiny.en` vs `base.en` on meeting speech was not re-benchmarked here.

## What extra cost does CUDA/Vulkan add (VRAM, driver, binary size)?

### Takeaway
CPU Windows binaries are about 9 MB. CUDA Windows zips are about 700 MB because they bundle CUDA runtime libraries. Vulkan needs a Vulkan-capable GPU driver and, to build, the Vulkan SDK; official Windows Vulkan zips were not in the inspected nightly. GPU inference also keeps model weights and caches in VRAM.

### Cited Findings
- Nightly `b5907` Windows assets: `whisper-bin-x64.zip` 8.74 MB; `whisper-blas-bin-x64.zip` 20.9 MB; `whisper-bin-win-cuda-12.4.0-x64.zip` 701 MB; `whisper-bin-win-cuda-11.8.0-x64.zip` 731 MB. — [b5907 expanded assets](https://github.com/ggml-org/whisper.cpp/releases/expanded_assets/b5907)
- CUDA Windows release builds download and ship CUDA redistributables including cudart and cuBLAS. — [release.yml](https://github.com/ggml-org/whisper.cpp/blob/master/.github/workflows/release.yml)
- CUDA builds require the CUDA Toolkit to compile: README points to https://developer.nvidia.com/cuda-downloads. — [whisper.cpp README](https://github.com/ggml-org/whisper.cpp)
- Vulkan builds require a GPU driver with Vulkan support. ggml Vulkan CMake requires `find_package(Vulkan COMPONENTS glslc REQUIRED)` and SPIRV-Headers; `VULKAN_SDK` is used if set. — [whisper.cpp README](https://github.com/ggml-org/whisper.cpp); [ggml-vulkan/CMakeLists.txt](https://github.com/ggml-org/whisper.cpp/blob/master/ggml/src/ggml-vulkan/CMakeLists.txt)
- NVIDIA documents Vulkan 1.4 driver support for current GeForce cards. RTX 50-series is described as supporting Vulkan 1.4. — [NVIDIA Vulkan driver support](https://developer.nvidia.com/vulkan-driver); [Wikipedia GeForce RTX 50 series](https://en.wikipedia.org/wiki/GeForce_RTX_50_series)
- CUDA 12.4 GA requires Windows driver >= 551.61. CUDA 12.8 GA requires Windows driver >= 570.65. CUDA 12.9 GA requires Windows driver >= 576.02. — [CUDA Toolkit Release Notes](https://docs.nvidia.com/cuda/cuda-toolkit-release-notes/index.html)
- Starting with CUDA 13.1, the NVIDIA GPU driver on Windows is no longer bundled with the CUDA Toolkit and must be installed separately. Windows 11 22H2 through 25H2 are listed as supported. — [CUDA Installation Guide for Microsoft Windows](https://docs.nvidia.com/cuda/cuda-installation-guide-microsoft-windows/index.html)
- Default context params set `use_gpu = true` and `flash_attn = true`. If a GPU backend is present, whisper.cpp selects a GPU/iGPU device. — [src/whisper.cpp](https://github.com/ggml-org/whisper.cpp/blob/master/src/whisper.cpp)
- Official RAM figures (tiny ~273 MB, base ~388 MB) describe loaded-model memory, not a separate CPU-vs-GPU split. — [whisper.cpp README](https://github.com/ggml-org/whisper.cpp)
- RTX 5060 Ti is sold as 8 GB and 16 GB Blackwell cards. — [NVIDIA RTX 5060 family](https://www.nvidia.com/en-us/geforce/graphics-cards/50-series/rtx-5060-family/); [Wikipedia GeForce RTX 50 series](https://en.wikipedia.org/wiki/GeForce_RTX_50_series)

### Inferences
- CUDA’s extra disk/runtime cost is dominated by bundled NVIDIA libraries (~700 MB zip vs ~9 MB CPU zip), not by whisper.cpp itself.
- Vulkan avoids the CUDA Toolkit and the ~700 MB CUDA redistributable bundle, but still needs a working NVIDIA Vulkan driver and a custom Windows build, because official Windows Vulkan binaries were not found.
- For tiny/base, VRAM use should be in the same few-hundred-MB class as the published RAM table, which fits easily in 8 GB or 16 GB, but that still occupies the GPU and its driver stacks while the meeting app runs.
- A CPU-only DLL avoids CUDA/Vulkan driver coupling and keeps the GPU free for the rest of the desktop.

### Gaps
- Exact idle VRAM for whisper.cpp tiny/base on RTX 5060 Ti was not published.
- Unpacked sizes of the CUDA zips (DLL set after extract) were not measured.
- Vulkan Windows binary size could not be measured because no official Windows Vulkan zip was found in `b5907`.

## Can the model stay loaded between chunks, and what idle RAM does that keep?

### Takeaway
Yes. `whisper_init_from_file` allocates the model, KV caches, and compute buffers once; later `whisper_full` calls reuse that context until `whisper_free`. Idle RAM is essentially the loaded-model footprint: about 273 MB for tiny and 388 MB for base, plus process overhead.

### Cited Findings
- Header comment: init functions “Allocate (almost) all memory needed for the model.” `whisper_free` “Frees all allocated memory.” — [include/whisper.h](https://github.com/ggml-org/whisper.cpp/blob/master/include/whisper.h)
- README usage example loads a context once, calls `whisper_full`, then `whisper_free`. The stream example keeps one model loaded while repeatedly transcribing microphone windows. — [include/whisper.h](https://github.com/ggml-org/whisper.cpp/blob/master/include/whisper.h); [whisper.cpp README](https://github.com/ggml-org/whisper.cpp)
- On state init, whisper.cpp allocates KV self, KV cross, KV pad, and compute buffers for conv/encode/cross/decode, and logs those sizes. — [src/whisper.cpp](https://github.com/ggml-org/whisper.cpp/blob/master/src/whisper.cpp)
- Official loaded-memory figures: tiny ~273 MB, base ~388 MB. — [whisper.cpp README](https://github.com/ggml-org/whisper.cpp)
- The existing bridge already keeps a process-global `g_ctx`, opens with `whisper_init_from_file`, transcribes many chunks with `whisper_full`, and frees only in `granola_whisper_close`. — local file `native/whisper_bridge.c`
- `whisper_init_from_file` is deprecated in current headers in favor of `whisper_init_from_file_with_params`, but it still exists and uses default context params (`use_gpu = true`). — [include/whisper.h](https://github.com/ggml-org/whisper.cpp/blob/master/include/whisper.h); [src/whisper.cpp](https://github.com/ggml-org/whisper.cpp/blob/master/src/whisper.cpp)
- README also states “Zero memory allocations at runtime,” meaning inference reuses the allocated context rather than allocating per chunk. — [whisper.cpp README](https://github.com/ggml-org/whisper.cpp)

### Inferences
- Reloading the model every 8 seconds would add disk I/O and the documented load times (hundreds of ms on older benches) and is unnecessary.
- Idle RAM with the model kept loaded is modest on a 64 GB machine: roughly 0.3–0.4 GB for tiny/base, far below small/medium.
- Because current defaults enable GPU, a CUDA/Vulkan-enabled `granola_whisper.dll` would keep the model on GPU between chunks unless the bridge is changed to `whisper_init_from_file_with_params` with `use_gpu = false`.
- CPU-only idle cost is mostly host RAM. GPU idle cost is host RAM plus VRAM for weights/caches.

### Gaps
- Exact Windows working-set numbers for a loaded tiny.en/base.en context were not measured on this machine.
- Whether compute buffers remain fully committed while idle, versus reserved, was not documented beyond the init-time allocation logs.

## Are there prebuilt Windows whisper.cpp binaries, or must it be compiled?

### Takeaway
Prebuilt Windows binaries exist on nightly/build releases such as `b5907` (CPU, OpenBLAS, CUDA). Tagged releases `v1.9.6` and `v1.9.5` currently ship source archives only. Linking the existing C bridge still requires whisper/ggml libraries and headers, so a source build of the library is the reliable path for this app.

### Cited Findings
- Tagged release `v1.9.6` expanded assets contain only source zip and tar.gz, dated 2026-11-23. `v1.9.5` likewise lists only source archives. — [v1.9.6 assets](https://github.com/ggml-org/whisper.cpp/releases/expanded_assets/v1.9.6); [v1.9.5 assets](https://github.com/ggml-org/whisper.cpp/releases/expanded_assets/v1.9.5)
- Nightly `b5907` publishes Windows binaries: `whisper-bin-x64.zip`, `whisper-bin-Win32.zip`, `whisper-blas-bin-x64.zip`, `whisper-blas-bin-Win32.zip`, `whisper-bin-win-cpu-arm64.zip`, `whisper-bin-win-cuda-11.8.0-x64.zip`, `whisper-bin-win-cuda-12.4.0-x64.zip`, plus ARM CUDA/OpenCL packages. — [b5907 assets](https://github.com/ggml-org/whisper.cpp/releases/expanded_assets/b5907)
- `whisper-bin-x64.zip` from `b5907` is a live download (HTTP 302 to GitHub release assets). — download URL `https://github.com/ggml-org/whisper.cpp/releases/download/b5907/whisper-bin-x64.zip`
- Official Windows CPU release builds use MSVC, shared libs, `GGML_NATIVE=OFF`, and on x64 `GGML_BACKEND_DL=ON` plus `GGML_CPU_ALL_VARIANTS=ON`. BLAS builds vendor OpenBLAS and copy `libopenblas.dll`. — [release.yml](https://github.com/ggml-org/whisper.cpp/blob/master/.github/workflows/release.yml)
- README also documents Conan: `conan install --requires="whisper-cpp/[*]" --build=missing`. — [whisper.cpp README](https://github.com/ggml-org/whisper.cpp)
- The app bridge is written to compile against a local whisper.cpp checkout and produce `granola_whisper.dll`. Prebuilt CLI zips are executables, not a documented drop-in SDK for this C bridge. — local file `native/whisper_bridge.c`

### Inferences
- For running `whisper-cli` quickly, download a nightly Windows CPU zip. For this app, compile whisper.cpp (CPU) and link `whisper_bridge.c` against `whisper`/`ggml`.
- Nightly CUDA zips exist, but they are CLI/runtime packages and, as of `b5907`, are built with CUDA 11.8 and 12.4, which is a problem for RTX 50-series native kernels (see next section).
- Compiling CPU-only on Windows with MSVC or MinGW/clang is supported and matches the existing bridge comments.

### Gaps
- Contents of `whisper-bin-x64.zip` (whether `whisper.lib` / import libs are included, or only EXEs/DLLs) were not unpacked.
- Whether Conan currently publishes a Windows CPU package matching v1.9.6 was not verified.

## Any Windows-specific issues with RTX 50-series / recent NVIDIA drivers?

### Takeaway
RTX 50-series is Blackwell and needs a CUDA 12.8+ toolchain for native sm_120/sm_120a builds. Official whisper.cpp Windows CUDA nightlies inspected here are CUDA 11.8/12.4. An open CUDA flash-attention bug on RTX 50-class GPUs can return empty transcripts unless PDL is disabled or a post-v1.9.6 ggml fix is used. CPU-only inference avoids these GPU issues.

### Cited Findings
- NVIDIA’s RTX 5060 Ti product page states the card is powered by NVIDIA Blackwell. — [NVIDIA RTX 5060 family](https://www.nvidia.com/en-us/geforce/graphics-cards/50-series/rtx-5060-family/)
- ggml CUDA CMake: architecture `120 == Blackwell, needs CUDA v12.8`. CUDA 12.8+ default arch list adds `120a-real`. Plain `12X` is rewritten to `12Xa`. — [ggml-cuda/CMakeLists.txt](https://github.com/ggml-org/whisper.cpp/blob/master/ggml/src/ggml-cuda/CMakeLists.txt)
- NVIDIA compute-capability docs list `compute_120f` as covering 12.0 and 12.1. — [CUDA compute capabilities](https://docs.nvidia.com/cuda/cuda-programming-guide/05-appendices/compute-capabilities.html)
- whisper.cpp README currently says: “or for newer NVIDIA GPU's (RTX 5000 series): `cmake -B build -DGGML_CUDA=1 -DCMAKE_CUDA_ARCHITECTURES="86"`”. Architecture 86 is documented in ggml CUDA CMake as RTX 3000 / Ampere, while 120 is Blackwell. These two official sources conflict. — [whisper.cpp README](https://github.com/ggml-org/whisper.cpp); [ggml-cuda/CMakeLists.txt](https://github.com/ggml-org/whisper.cpp/blob/master/ggml/src/ggml-cuda/CMakeLists.txt)
- Official Windows CUDA release matrix is `cuda-toolkit: [12.4.0, 11.8.0]`, not 12.8 or 12.9. — [release.yml](https://github.com/ggml-org/whisper.cpp/blob/master/.github/workflows/release.yml)
- CUDA 12.4 default ggml arch list includes virtual 75/80 and real 86/89, but not 120, because 120 is added only when toolkit version >= 12.8. — [ggml-cuda/CMakeLists.txt](https://github.com/ggml-org/whisper.cpp/blob/master/ggml/src/ggml-cuda/CMakeLists.txt)
- Issue #4175 (open as of 2026-12-28): on RTX 5080, compute capability 12.0, greedy decoding with flash attention returned empty/garbage text due to a PDL race in `flash_attn_ext_vec`. Reproduced on whisper.cpp v1.9.5/master at the time. Workarounds: `GGML_CUDA_PDL=0`, disable flash attention (`-nfa`), or beam search. A later comment says llama.cpp#33384 landed in whisper.cpp master with the 7 December ggml sync and is still missing from v1.9.6. A second reporter reproduced similar truncated output on RTX 5070 Ti (also sm_120). — [whisper.cpp issue #4175](https://github.com/ggml-org/whisper.cpp/issues/4175)
- Default whisper context enables flash attention (`flash_attn = true`). The existing bridge uses `whisper_init_from_file`, which uses those defaults. — [src/whisper.cpp](https://github.com/ggml-org/whisper.cpp/blob/master/src/whisper.cpp); local file `native/whisper_bridge.c`
- CUDA 12.8 GA Windows driver minimum is 570.65; CUDA 12.9 GA Windows minimum is 576.02. Issue #4175 reporter used driver 580.126.09 on RTX 5080. — [CUDA Toolkit Release Notes](https://docs.nvidia.com/cuda/cuda-toolkit-release-notes/index.html); [issue #4175](https://github.com/ggml-org/whisper.cpp/issues/4175)
- v1.9.6 changelog includes CUDA/Blackwell-related ggml syncs, but issue #4175’s follow-up says the PDL flash-attention fix was still missing from v1.9.6. — [v1.9.6 release](https://github.com/ggml-org/whisper.cpp/releases/tag/v1.9.6); [issue #4175](https://github.com/ggml-org/whisper.cpp/issues/4175)

### Inferences
- RTX 5060 Ti should be treated as Blackwell / compute capability 12.0, same family as the RTX 5080/5070 Ti reports. Native CUDA therefore wants CUDA Toolkit 12.8+ and `-DCMAKE_CUDA_ARCHITECTURES=120` or `120a`, not the README’s `"86"` line.
- Shipping the official `whisper-bin-win-cuda-12.4.0-x64.zip` on this GPU is risky: that toolkit cannot emit native sm_120 code. PTX JIT from older virtual archs might run, but that is not a supported Blackwell configuration and would still be exposed to recent driver/PDL issues.
- Vulkan is the more plausible GPU fallback on RTX 50 because it uses the installed NVIDIA Vulkan driver rather than a CUDA 12.4 binary, but it still needs a custom Windows build and was not validated here on 5060 Ti.
- For low resource use, CPU-only is also the safer RTX 50 path: it avoids CUDA toolkit mismatch, flash-attention PDL bugs, and GPU occupancy during meetings.
- If GPU is used later, pin a post-2025-12-07 master build, disable flash attention or set `GGML_CUDA_PDL=0` until the fix is in a tagged release, and compile with CUDA 12.8+.

### Gaps
- No whisper.cpp issue specifically naming RTX 5060 Ti was found; RTX 50 evidence is from 5080 and 5070 Ti reports.
- Whether current NVIDIA Windows drivers on this machine meet CUDA 12.8+ was not checked locally.
- Native Windows (not WSL/Docker) reproduction of issue #4175 was not found; the 5070 Ti follow-up was Docker under WSL2.
- Vulkan correctness/performance on RTX 5060 Ti + whisper.cpp was not documented in the sources reviewed.

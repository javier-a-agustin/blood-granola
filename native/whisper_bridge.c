// Optional whisper.cpp bridge. Built by scripts/setup-whisper.ps1 (Windows)
// or scripts/setup-whisper.sh (macOS/Linux) against vendor/whisper.cpp.
//
// Language is "auto", "en", or "es". Uses Metal on macOS when available (with
// CPU fallback) and CPU elsewhere. The model stays loaded until
// granola_whisper_close.

#include "whisper.h"

#include <stdlib.h>
#include <string.h>

#ifdef _WIN32
#define GRANOLA_EXPORT __declspec(dllexport)
#else
#define GRANOLA_EXPORT __attribute__((visibility("default")))
#endif

#ifdef __cplusplus
extern "C" {
#endif

static struct whisper_context *g_ctx = NULL;
static char g_model[1024];

GRANOLA_EXPORT int granola_whisper_open(const char *model_path) {
    if (!model_path || !model_path[0]) return -1;
    if (g_ctx && strcmp(g_model, model_path) == 0) return 0;
    if (g_ctx) {
        whisper_free(g_ctx);
        g_ctx = NULL;
    }
    struct whisper_context_params cparams = whisper_context_default_params();
#ifdef __APPLE__
    cparams.use_gpu = true;
    g_ctx = whisper_init_from_file_with_params(model_path, cparams);
    if (!g_ctx) {
        cparams.use_gpu = false;
        g_ctx = whisper_init_from_file_with_params(model_path, cparams);
    }
#else
    cparams.use_gpu = false;
    g_ctx = whisper_init_from_file_with_params(model_path, cparams);
#endif
    if (!g_ctx) {
        g_model[0] = 0;
        return -1;
    }
    size_t n = strlen(model_path);
    if (n >= sizeof(g_model)) n = sizeof(g_model) - 1;
    memcpy(g_model, model_path, n);
    g_model[n] = 0;
    return 0;
}

GRANOLA_EXPORT int granola_whisper_transcribe(const float *pcm, int n_samples, const char *language, char *out, int out_cap) {
    if (!g_ctx || !pcm || n_samples <= 0 || !out || out_cap <= 1) return -1;
    struct whisper_full_params params = whisper_full_default_params(WHISPER_SAMPLING_GREEDY);
    params.print_progress = 0;
    params.print_special = 0;
    params.print_realtime = 0;
    params.print_timestamps = 0;
    params.translate = false;
    params.n_threads = 4;
    if (!language || !language[0] || strcmp(language, "auto") == 0) {
        params.language = "auto";
        params.detect_language = false;
    } else {
        params.language = language;
        params.detect_language = false;
    }
    if (whisper_full(g_ctx, params, pcm, n_samples) != 0) return -1;
    int used = 0;
    out[0] = 0;
    int segments = whisper_full_n_segments(g_ctx);
    for (int i = 0; i < segments; i++) {
        const char *text = whisper_full_get_segment_text(g_ctx, i);
        if (!text) continue;
        int n = (int)strlen(text);
        if (used + n >= out_cap) n = out_cap - 1 - used;
        if (n <= 0) break;
        memcpy(out + used, text, (size_t)n);
        used += n;
        out[used] = 0;
    }
    return used;
}

GRANOLA_EXPORT void granola_whisper_close(void) {
    if (g_ctx) {
        whisper_free(g_ctx);
        g_ctx = NULL;
    }
    g_model[0] = 0;
}

#ifdef __cplusplus
}
#endif

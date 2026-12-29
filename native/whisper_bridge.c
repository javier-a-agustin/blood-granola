// Optional whisper.cpp bridge. Not compiled by the default Blood build.
// Build this into granola_whisper.dll / libgranola_whisper.so against a local
// whisper.cpp checkout, then set GRANOLA_WHISPER_LIB and WHISPER_MODEL.
//
// Example (after building whisper.cpp):
//   clang -shared -O2 -fPIC native/whisper_bridge.c \
//     -I/path/to/whisper.cpp/include -I/path/to/whisper.cpp/ggml/include \
//     -L/path/to/whisper.cpp/build -lwhisper -lggml -o libgranola_whisper.so
//
// Windows (clang or MinGW), producing granola_whisper.dll next to the app:
//   clang -shared -O2 native/whisper_bridge.c -I... -lwhisper -o granola_whisper.dll

#include "whisper.h"

#include <stdlib.h>
#include <string.h>

#ifdef _WIN32
#define GRANOLA_EXPORT __declspec(dllexport)
#else
#define GRANOLA_EXPORT
#endif

static struct whisper_context *g_ctx = NULL;

GRANOLA_EXPORT int granola_whisper_open(const char *model_path) {
    if (g_ctx) {
        whisper_free(g_ctx);
        g_ctx = NULL;
    }
    if (!model_path || !model_path[0]) return -1;
    g_ctx = whisper_init_from_file(model_path);
    return g_ctx ? 0 : -1;
}

GRANOLA_EXPORT int granola_whisper_transcribe(const float *pcm, int n_samples, char *out, int out_cap) {
    if (!g_ctx || !pcm || n_samples <= 0 || !out || out_cap <= 1) return -1;
    struct whisper_full_params params = whisper_full_default_params(WHISPER_SAMPLING_GREEDY);
    params.print_progress = 0;
    params.print_special = 0;
    params.print_realtime = 0;
    params.print_timestamps = 0;
    params.language = "en";
    params.n_threads = 4;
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
}

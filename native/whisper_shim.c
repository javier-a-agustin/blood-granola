// Loads the optional granola_whisper bridge at runtime.
// The bridge exports a flat C API so this file does not depend on whisper.h.
//
// Search order:
//   1. library path passed from Blood (GRANOLA_WHISPER_LIB)
//   2. granola_whisper.dll / libgranola_whisper.so / libgranola_whisper.dylib
//      in the current directory
//
// Returns 0 on success, negative on failure. whisper_transcribe writes UTF-8
// into `out` and returns the byte length, or a negative error.
// whisper_open keeps the model loaded until whisper_close.

#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
typedef HMODULE LibHandle;
#else
#include <dlfcn.h>
typedef void *LibHandle;
#endif

typedef int (*OpenFn)(const char *model_path);
typedef int (*TranscribeFn)(const float *pcm, int n_samples, const char *language, char *out, int out_cap);
typedef void (*CloseFn)(void);

static LibHandle g_lib = NULL;
static OpenFn g_open = NULL;
static TranscribeFn g_transcribe = NULL;
static CloseFn g_close = NULL;
static int g_ready = 0;
static char g_model[1024];
static char g_lib_path[1024];

static void copy_z(char *dst, size_t cap, const uint8_t *src, size_t len) {
    if (cap == 0) return;
    if (len >= cap) len = cap - 1;
    if (src && len) memcpy(dst, src, len);
    dst[len] = 0;
}

static LibHandle open_lib(const char *path) {
#ifdef _WIN32
    return LoadLibraryA(path);
#else
    return dlopen(path, RTLD_NOW);
#endif
}

static void *sym(LibHandle lib, const char *name) {
#ifdef _WIN32
    return (void *)GetProcAddress(lib, name);
#else
    return dlsym(lib, name);
#endif
}

static void close_lib(LibHandle lib) {
    if (!lib) return;
#ifdef _WIN32
    FreeLibrary(lib);
#else
    dlclose(lib);
#endif
}

int32_t whisper_close(void) {
    // Free the model, but keep the bridge loaded. Unloading granola_whisper
    // after inference crashes on Windows because ggml worker threads outlive
    // the context.
    if (g_close) g_close();
    g_ready = 0;
    g_model[0] = 0;
    return 0;
}

int32_t whisper_available(void) {
    return g_ready;
}

int32_t whisper_open(const uint8_t *model, size_t model_len, const uint8_t *lib, size_t lib_len) {
    char model_path[1024];
    char lib_path[1024];
    copy_z(model_path, sizeof(model_path), model, model_len);
    copy_z(lib_path, sizeof(lib_path), lib, lib_len);
    if (!model_path[0]) return -1;
    if (g_ready && strcmp(g_model, model_path) == 0 && strcmp(g_lib_path, lib_path) == 0) return 0;

    whisper_close();

    if (!g_lib) {
        const char *candidates[6];
        int n = 0;
        if (lib_path[0]) candidates[n++] = lib_path;
#ifdef _WIN32
        candidates[n++] = "granola_whisper.dll";
#elif defined(__APPLE__)
        candidates[n++] = "./libgranola_whisper.dylib";
        candidates[n++] = "@executable_path/libgranola_whisper.dylib";
        candidates[n++] = "libgranola_whisper.dylib";
#else
        candidates[n++] = "./libgranola_whisper.so";
        candidates[n++] = "libgranola_whisper.so";
#endif
        for (int i = 0; i < n; i++) {
            g_lib = open_lib(candidates[i]);
            if (g_lib) break;
        }
        if (!g_lib) return -2;
        g_open = (OpenFn)sym(g_lib, "granola_whisper_open");
        g_transcribe = (TranscribeFn)sym(g_lib, "granola_whisper_transcribe");
        g_close = (CloseFn)sym(g_lib, "granola_whisper_close");
        if (!g_open || !g_transcribe || !g_close) {
            close_lib(g_lib);
            g_lib = NULL;
            g_open = NULL;
            g_transcribe = NULL;
            g_close = NULL;
            return -3;
        }
    }
    if (g_open(model_path) != 0) {
        whisper_close();
        return -4;
    }
    size_t model_n = strlen(model_path);
    if (model_n >= sizeof(g_model)) model_n = sizeof(g_model) - 1;
    memcpy(g_model, model_path, model_n);
    g_model[model_n] = 0;
    size_t lib_n = strlen(lib_path);
    if (lib_n >= sizeof(g_lib_path)) lib_n = sizeof(g_lib_path) - 1;
    memcpy(g_lib_path, lib_path, lib_n);
    g_lib_path[lib_n] = 0;
    g_ready = 1;
    return 0;
}

int32_t whisper_transcribe(const float *pcm, size_t n, const uint8_t *language, size_t language_len, uint8_t *out, size_t out_len) {
    if (!g_ready || !g_transcribe || !pcm || !out || out_len < 2) return -1;
    if (n > 2147483647u) return -1;
    char lang[16];
    copy_z(lang, sizeof(lang), language, language_len);
    if (!lang[0]) {
        lang[0] = 'a'; lang[1] = 'u'; lang[2] = 't'; lang[3] = 'o'; lang[4] = 0;
    }
    int wrote = g_transcribe(pcm, (int)n, lang, (char *)out, (int)out_len);
    if (wrote < 0) return wrote;
    if ((size_t)wrote >= out_len) wrote = (int)out_len - 1;
    out[wrote] = 0;
    return wrote;
}

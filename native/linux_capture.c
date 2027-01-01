// Linux audio capture shim for müsli via PulseAudio / PipeWire (pipewire-pulse).
//
// Loads libpulse-simple.so.0 dynamically with dlopen so builds do not require
// PulseAudio development headers or link-time dependencies. Output is always
// 16 kHz mono signed 16-bit PCM (matching native/wasapi_shim.c).
//
// mode: 1 = microphone (@DEFAULT_SOURCE@),
//       2 = system monitor (@DEFAULT_MONITOR@),
//       3 = both, mixed by averaging when both streams have samples.
//
// Each open stream runs a small background reader thread because
// pa_simple_read() is blocking while Blood polls wasapi_read() from the
// UI loop every 200 ms.

#define _POSIX_C_SOURCE 200809L

#include <stddef.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

enum {
    CAP_OK = 0,
    CAP_PARTIAL = 1,
    CAP_ERR_ARG = -1,
    CAP_ERR_UNSUPPORTED = -2,
    CAP_ERR_COM = -3,
    CAP_ERR_DEVICE = -4,
    CAP_ERR_INIT = -5,
    CAP_ERR_NOT_OPEN = -6,
    CAP_ERR_DENIED = -7
};

#ifndef __linux__
// Non-Linux platforms use native/wasapi_shim.c (Windows) or native/macos_capture.m (macOS).
typedef int linux_capture_unused_tu;
#else

#include <dlfcn.h>
#include <errno.h>
#include <pthread.h>
#include <time.h>

#define OUT_RATE 16000
#define RING_CAP (OUT_RATE * 30)
// 20 ms chunks (320 samples = 640 bytes) keep latency low and shutdown quick.
#define CHUNK_SAMPLES 320
#define CHUNK_BYTES (CHUNK_SAMPLES * (int)sizeof(int16_t))

// PulseAudio Simple ABI definitions (from pulse/sample.h, pulse/def.h, pulse/simple.h).
typedef struct pa_simple pa_simple;

enum {
    PA_SAMPLE_S16LE_VAL = 3,
    PA_SAMPLE_S16BE_VAL = 4,
    PA_STREAM_RECORD_VAL = 2,
    PA_ERR_ACCESS_VAL = 1,
    PA_ERR_NOENTITY_VAL = 5,
    PA_ERR_CONNECTIONREFUSED_VAL = 6
};

#if defined(__BYTE_ORDER__) && defined(__ORDER_BIG_ENDIAN__) && __BYTE_ORDER__ == __ORDER_BIG_ENDIAN__
#define PA_SAMPLE_S16NE_VAL PA_SAMPLE_S16BE_VAL
#else
#define PA_SAMPLE_S16NE_VAL PA_SAMPLE_S16LE_VAL
#endif

typedef struct {
    int format;
    uint32_t rate;
    uint8_t channels;
} PaSampleSpec;

typedef struct {
    uint32_t maxlength;
    uint32_t tlength;
    uint32_t prebuf;
    uint32_t minreq;
    uint32_t fragsize;
} PaBufferAttr;

typedef pa_simple *(*PaSimpleNewFn)(
    const char *server,
    const char *name,
    int dir,
    const char *dev,
    const char *stream_name,
    const PaSampleSpec *ss,
    const void *map,
    const PaBufferAttr *attr,
    int *error
);
typedef int (*PaSimpleReadFn)(pa_simple *s, void *data, size_t bytes, int *error);
typedef void (*PaSimpleFreeFn)(pa_simple *s);

typedef struct {
    int16_t *data;
    int len;
    int cap;
} Ring;

static void ring_init(Ring *r) {
    r->data = NULL;
    r->len = 0;
    r->cap = 0;
}

static void ring_free(Ring *r) {
    free(r->data);
    ring_init(r);
}

static int ring_push(Ring *r, const int16_t *src, int count) {
    if (count <= 0) return 0;
    if (count > RING_CAP) {
        src += (count - RING_CAP);
        count = RING_CAP;
    }
    if (r->len + count > r->cap) {
        int cap = r->cap == 0 ? 4096 : r->cap;
        while (cap < r->len + count) cap *= 2;
        if (cap > RING_CAP) cap = RING_CAP;
        if (r->len + count > cap) {
            // Drop oldest samples so a stalled reader cannot grow without bound.
            int drop = (r->len + count) - cap;
            if (drop > r->len) drop = r->len;
            memmove(r->data, r->data + drop, (size_t)(r->len - drop) * sizeof(int16_t));
            r->len -= drop;
        }
        if (cap > r->cap) {
            int16_t *next = (int16_t *)realloc(r->data, (size_t)cap * sizeof(int16_t));
            if (!next) return -1;
            r->data = next;
            r->cap = cap;
        }
    }
    memcpy(r->data + r->len, src, (size_t)count * sizeof(int16_t));
    r->len += count;
    return 0;
}

static int ring_take(Ring *r, int16_t *dst, int n) {
    if (n > r->len) n = r->len;
    if (n <= 0) return 0;
    memcpy(dst, r->data, (size_t)n * sizeof(int16_t));
    memmove(r->data, r->data + n, (size_t)(r->len - n) * sizeof(int16_t));
    r->len -= n;
    return n;
}

static int16_t clamp_i16(int v) {
    if (v > 32767) return 32767;
    if (v < -32768) return -32768;
    return (int16_t)v;
}

static void *g_pa_lib = NULL;
static PaSimpleNewFn g_pa_new = NULL;
static PaSimpleReadFn g_pa_read = NULL;
static PaSimpleFreeFn g_pa_free = NULL;

static int load_pulse_simple(void) {
    if (g_pa_new && g_pa_read && g_pa_free) return 0;
    g_pa_lib = dlopen("libpulse-simple.so.0", RTLD_LAZY | RTLD_LOCAL);
    if (!g_pa_lib) return -1;
    g_pa_new = (PaSimpleNewFn)dlsym(g_pa_lib, "pa_simple_new");
    g_pa_read = (PaSimpleReadFn)dlsym(g_pa_lib, "pa_simple_read");
    g_pa_free = (PaSimpleFreeFn)dlsym(g_pa_lib, "pa_simple_free");
    if (!g_pa_new || !g_pa_read || !g_pa_free) {
        dlclose(g_pa_lib);
        g_pa_lib = NULL;
        g_pa_new = NULL;
        g_pa_read = NULL;
        g_pa_free = NULL;
        return -1;
    }
    return 0;
}

typedef struct {
    pa_simple *pa;
    pthread_t thread;
    pthread_mutex_t mu;
    pthread_cond_t done_cv;
    Ring ring;
    int stop;
    int exited;
    int detached;
    int failed;
} LinuxStream;

static LinuxStream *g_mic = NULL;
static LinuxStream *g_mon = NULL;
static int g_open = 0;
static int g_last = CAP_OK;

static void stream_destroy(LinuxStream *s) {
    if (!s) return;
    if (s->pa && g_pa_free) {
        g_pa_free(s->pa);
        s->pa = NULL;
    }
    ring_free(&s->ring);
    pthread_cond_destroy(&s->done_cv);
    pthread_mutex_destroy(&s->mu);
    free(s);
}

static void *reader_main(void *arg) {
    LinuxStream *s = (LinuxStream *)arg;
    int16_t chunk[CHUNK_SAMPLES];

    for (;;) {
        pthread_mutex_lock(&s->mu);
        int should_stop = s->stop;
        pthread_mutex_unlock(&s->mu);
        if (should_stop) break;

        int pa_err = 0;
        int rc = g_pa_read(s->pa, chunk, sizeof(chunk), &pa_err);
        if (rc < 0) {
            pthread_mutex_lock(&s->mu);
            s->failed = 1;
            pthread_mutex_unlock(&s->mu);
            break;
        }

        pthread_mutex_lock(&s->mu);
        if (!s->stop) {
            if (ring_push(&s->ring, chunk, CHUNK_SAMPLES) != 0) {
                s->failed = 1;
                pthread_mutex_unlock(&s->mu);
                break;
            }
        }
        pthread_mutex_unlock(&s->mu);
    }

    if (s->pa && g_pa_free) {
        g_pa_free(s->pa);
        s->pa = NULL;
    }

    pthread_mutex_lock(&s->mu);
    s->exited = 1;
    int detached = s->detached;
    pthread_cond_signal(&s->done_cv);
    pthread_mutex_unlock(&s->mu);

    if (detached) {
        stream_destroy(s);
    }
    return NULL;
}

static int map_pa_open_error(int pa_err) {
    if (pa_err == PA_ERR_ACCESS_VAL) return CAP_ERR_DENIED;
    if (pa_err == PA_ERR_NOENTITY_VAL || pa_err == PA_ERR_CONNECTIONREFUSED_VAL) {
        return CAP_ERR_DEVICE;
    }
    return CAP_ERR_INIT;
}

static int open_stream(LinuxStream **out, const char *device, const char *fallback_dev, const char *stream_name) {
    *out = NULL;

    PaSampleSpec ss;
    ss.format = PA_SAMPLE_S16NE_VAL;
    ss.rate = OUT_RATE;
    ss.channels = 1;

    PaBufferAttr attr;
    attr.maxlength = (uint32_t)-1;
    attr.tlength = (uint32_t)-1;
    attr.prebuf = (uint32_t)-1;
    attr.minreq = (uint32_t)-1;
    attr.fragsize = (uint32_t)CHUNK_BYTES;

    int pa_err = 0;
    pa_simple *pa = g_pa_new(
        NULL,
        "musli",
        PA_STREAM_RECORD_VAL,
        device,
        stream_name,
        &ss,
        NULL,
        &attr,
        &pa_err
    );
    if (!pa && fallback_dev != device) {
        pa_err = 0;
        pa = g_pa_new(
            NULL,
            "musli",
            PA_STREAM_RECORD_VAL,
            fallback_dev,
            stream_name,
            &ss,
            NULL,
            &attr,
            &pa_err
        );
    }
    if (!pa) return map_pa_open_error(pa_err);

    LinuxStream *s = (LinuxStream *)calloc(1, sizeof(*s));
    if (!s) {
        g_pa_free(pa);
        return CAP_ERR_INIT;
    }
    s->pa = pa;
    ring_init(&s->ring);
    if (pthread_mutex_init(&s->mu, NULL) != 0) {
        g_pa_free(pa);
        free(s);
        return CAP_ERR_INIT;
    }
    if (pthread_cond_init(&s->done_cv, NULL) != 0) {
        pthread_mutex_destroy(&s->mu);
        g_pa_free(pa);
        free(s);
        return CAP_ERR_INIT;
    }
    if (pthread_create(&s->thread, NULL, reader_main, s) != 0) {
        stream_destroy(s);
        return CAP_ERR_INIT;
    }
    *out = s;
    return CAP_OK;
}

static void close_stream(LinuxStream **slot) {
    LinuxStream *s = *slot;
    *slot = NULL;
    if (!s) return;

    struct timespec ts;
    clock_gettime(CLOCK_REALTIME, &ts);
    ts.tv_nsec += 250000000L; // 250 ms grace period for clean join
    if (ts.tv_nsec >= 1000000000L) {
        ts.tv_sec += 1;
        ts.tv_nsec -= 1000000000L;
    }

    pthread_mutex_lock(&s->mu);
    s->stop = 1;
    while (!s->exited) {
        int rc = pthread_cond_timedwait(&s->done_cv, &s->mu, &ts);
        if (rc == ETIMEDOUT) break;
    }
    int exited = s->exited;
    if (!exited) {
        // Stream is blocked on a suspended source; let the thread clean itself up on wakeup.
        s->detached = 1;
        pthread_detach(s->thread);
    }
    pthread_mutex_unlock(&s->mu);

    if (exited) {
        pthread_join(s->thread, NULL);
        stream_destroy(s);
    }
}

int32_t wasapi_close(void) {
    close_stream(&g_mic);
    close_stream(&g_mon);
    g_open = 0;
    return CAP_OK;
}

int32_t wasapi_open(int32_t mode) {
    wasapi_close();
    if (mode < 1 || mode > 3) {
        g_last = CAP_ERR_ARG;
        return g_last;
    }
    if (load_pulse_simple() != 0) {
        g_last = CAP_ERR_UNSUPPORTED;
        return g_last;
    }

    int want_mic = (mode == 1 || mode == 3);
    int want_mon = (mode == 2 || mode == 3);
    int mic_rc = CAP_OK;
    int mon_rc = CAP_OK;

    if (want_mic) {
        // Fall back to NULL (server default source) if @DEFAULT_SOURCE@ is unrecognized.
        mic_rc = open_stream(&g_mic, "@DEFAULT_SOURCE@", NULL, "Microphone");
    }
    if (want_mon) {
        mon_rc = open_stream(&g_mon, "@DEFAULT_MONITOR@", "@DEFAULT_MONITOR@", "System Audio");
    }

    int mic_ok = !want_mic || mic_rc == CAP_OK;
    int mon_ok = !want_mon || mon_rc == CAP_OK;
    if (!mic_ok && !mon_ok) {
        g_last = mic_rc != CAP_OK ? mic_rc : mon_rc;
        wasapi_close();
        return g_last;
    }

    g_open = 1;
    g_last = (mic_ok && mon_ok) ? CAP_OK : CAP_PARTIAL;
    return g_last;
}

int32_t wasapi_read(int16_t *buf, size_t len) {
    if (!g_open) {
        g_last = CAP_ERR_NOT_OPEN;
        return g_last;
    }
    if (!buf || len == 0) return 0;

    int want = len > 2147483647u ? 2147483647 : (int)len;
    int wrote = 0;

    if (g_mic && g_mon) {
        pthread_mutex_lock(&g_mic->mu);
        pthread_mutex_lock(&g_mon->mu);

        int mic_len = g_mic->ring.len;
        int mon_len = g_mon->ring.len;
        int both_failed = g_mic->failed && g_mon->failed && mic_len == 0 && mon_len == 0;

        if (!both_failed) {
            int n = mic_len < mon_len ? mic_len : mon_len;
            if (n > want) n = want;
            for (int i = 0; i < n; i++) {
                int mixed = ((int)g_mic->ring.data[i] + (int)g_mon->ring.data[i]) / 2;
                buf[i] = clamp_i16(mixed);
            }
            if (n > 0) {
                memmove(g_mic->ring.data, g_mic->ring.data + n, (size_t)(g_mic->ring.len - n) * sizeof(int16_t));
                g_mic->ring.len -= n;
                memmove(g_mon->ring.data, g_mon->ring.data + n, (size_t)(g_mon->ring.len - n) * sizeof(int16_t));
                g_mon->ring.len -= n;
                wrote = n;
            } else if (mic_len > 0) {
                // One side stalled or suspended; emit the other so capture does not freeze.
                wrote = ring_take(&g_mic->ring, buf, want);
            } else if (mon_len > 0) {
                wrote = ring_take(&g_mon->ring, buf, want);
            }
        }

        pthread_mutex_unlock(&g_mon->mu);
        pthread_mutex_unlock(&g_mic->mu);

        if (both_failed) {
            g_last = CAP_ERR_INIT;
            return g_last;
        }
    } else {
        LinuxStream *s = g_mic ? g_mic : g_mon;
        if (!s) {
            g_last = CAP_ERR_NOT_OPEN;
            return g_last;
        }
        pthread_mutex_lock(&s->mu);
        int failed = s->failed && s->ring.len == 0;
        if (!failed) {
            wrote = ring_take(&s->ring, buf, want);
        }
        pthread_mutex_unlock(&s->mu);

        if (failed) {
            g_last = CAP_ERR_INIT;
            return g_last;
        }
    }

    g_last = CAP_OK;
    return wrote;
}

int32_t wasapi_is_open(void) {
    return g_open;
}

int32_t wasapi_last_error(void) {
    return g_last;
}

#endif

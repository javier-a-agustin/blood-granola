// WASAPI capture shim for müsli.
//
// Blood FFI can call flat C functions. COM vtable calls stay in this file.
// Output is always 16 kHz mono int16, after downmix and linear resample.
//
// mode: 1 = microphone (eCapture), 2 = system loopback (eRender + LOOPBACK),
//       3 = both, mixed by averaging when both sides have samples.
//
// Build (Windows), from the repo root, or let `blood build` compile this file:
//   MSVC:   cl /nologo /c /O2 native\wasapi_shim.c native\mic_permission.c
//   clang:  clang -c -O2 native/wasapi_shim.c native/mic_permission.c
//   MinGW:  x86_64-w64-mingw32-gcc -c -O2 native/wasapi_shim.c native/mic_permission.c
// Link ole32 and user32. The Blood manifest lists these sources under
// ffi.common.c_sources and links ole32 plus user32 on Windows.
// Opening the microphone first calls wasapi_request_mic so Windows can show
// the consent prompt.
//
// On Linux, capture is implemented in native/linux_capture.c (PulseAudio/PipeWire).
// On macOS, capture is implemented in native/macos_capture.m (CoreAudio).
// Other non-Windows builds compile the stub below so check/build still work.

#include <stdint.h>
#include <stdlib.h>
#include <string.h>

enum {
    WASAPI_OK = 0,
    WASAPI_PARTIAL = 1,
    WASAPI_ERR_ARG = -1,
    WASAPI_ERR_UNSUPPORTED = -2,
    WASAPI_ERR_COM = -3,
    WASAPI_ERR_DEVICE = -4,
    WASAPI_ERR_INIT = -5,
    WASAPI_ERR_NOT_OPEN = -6,
    WASAPI_ERR_DENIED = -7
};

#ifdef __APPLE__
// macOS capture is implemented in native/macos_capture.m (CoreAudio + AudioToolbox).
#elif defined(__linux__)
// Linux capture is implemented in native/linux_capture.c (PulseAudio/PipeWire).
#elif !defined(_WIN32)

int32_t wasapi_open(int32_t mode) {
    (void)mode;
    return WASAPI_ERR_UNSUPPORTED;
}

int32_t wasapi_read(int16_t *buf, size_t len) {
    (void)buf;
    (void)len;
    return WASAPI_ERR_UNSUPPORTED;
}

int32_t wasapi_close(void) {
    return WASAPI_OK;
}

int32_t wasapi_is_open(void) {
    return 0;
}

int32_t wasapi_last_error(void) {
    return WASAPI_ERR_UNSUPPORTED;
}

#else

#define OUT_RATE 16000
#define RING_CAP (OUT_RATE * 30)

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

static int ring_reserve(Ring *r, int extra) {
    if (r->len + extra <= r->cap) return 0;
    int cap = r->cap == 0 ? 4096 : r->cap;
    while (cap < r->len + extra) cap *= 2;
    if (cap > RING_CAP) cap = RING_CAP;
    if (r->len + extra > cap) {
        // Drop oldest samples so a stalled reader cannot grow without bound.
        int drop = (r->len + extra) - cap;
        if (drop > r->len) drop = r->len;
        memmove(r->data, r->data + drop, (size_t)(r->len - drop) * sizeof(int16_t));
        r->len -= drop;
    }
    int16_t *next = (int16_t *)realloc(r->data, (size_t)cap * sizeof(int16_t));
    if (!next) return -1;
    r->data = next;
    r->cap = cap;
    return 0;
}

static int16_t clamp_i16(int v) {
    if (v > 32767) return 32767;
    if (v < -32768) return -32768;
    return (int16_t)v;
}

#define WIN32_LEAN_AND_MEAN
#define COBJMACROS
#include <windows.h>
#include <mmdeviceapi.h>
#include <audioclient.h>
#include <mmreg.h>

// Windows SDK headers only declare these GUIDs. The definitions normally come
// from uuid.lib / libuuid. Define them here so lld-link can resolve the shim
// with ole32 alone.
const CLSID CLSID_MMDeviceEnumerator = {
    0xBCDE0395, 0xE52F, 0x467C, {0x8E, 0x3D, 0xC4, 0x57, 0x92, 0x91, 0x69, 0x2E}
};
const IID IID_IMMDeviceEnumerator = {
    0xA95664D2, 0x9614, 0x4F35, {0xA7, 0x46, 0xDE, 0x8D, 0xB6, 0x36, 0x17, 0xE6}
};
const IID IID_IAudioClient = {
    0x1CB9AD4C, 0xDBFA, 0x4C32, {0xB1, 0x78, 0xC2, 0xF5, 0x68, 0xA7, 0x03, 0xB2}
};
const IID IID_IAudioCaptureClient = {
    0xC8ADBD64, 0xE71E, 0x48A0, {0xA4, 0xDE, 0x18, 0x5C, 0x39, 0x5C, 0xD3, 0x17}
};

#ifndef WAVE_FORMAT_IEEE_FLOAT
#define WAVE_FORMAT_IEEE_FLOAT 0x0003
#endif
#ifndef WAVE_FORMAT_EXTENSIBLE
#define WAVE_FORMAT_EXTENSIBLE 0xFFFE
#endif

// KSDATAFORMAT_SUBTYPE_IEEE_FLOAT {00000003-0000-0010-8000-00AA00389B71}
static const GUID SUBTYPE_IEEE_FLOAT = {
    0x00000003, 0x0000, 0x0010, {0x80, 0x00, 0x00, 0xAA, 0x00, 0x38, 0x9B, 0x71}
};

typedef struct {
    IMMDevice *device;
    IAudioClient *client;
    IAudioCaptureClient *capture;
    WAVEFORMATEX *mix;
    int rate;
    int channels;
    int bits;
    int is_float;
    int block_align;
    int open;
    // Resampler state: previous mono sample and fractional position.
    float prev;
    double pos;
    int have_prev;
    Ring ring;
} Stream;

static Stream g_mic;
static Stream g_loop;
static int g_mode = 0;
static int g_open = 0;
static int g_com = 0;
static int g_last = WASAPI_OK;
static IMMDeviceEnumerator *g_enum = NULL;

static void stream_reset(Stream *s) {
    memset(s, 0, sizeof(*s));
    ring_init(&s->ring);
}

static void stream_close(Stream *s) {
    if (s->client) {
        IAudioClient_Stop(s->client);
    }
    if (s->capture) {
        IAudioCaptureClient_Release(s->capture);
        s->capture = NULL;
    }
    if (s->client) {
        IAudioClient_Release(s->client);
        s->client = NULL;
    }
    if (s->device) {
        IMMDevice_Release(s->device);
        s->device = NULL;
    }
    if (s->mix) {
        CoTaskMemFree(s->mix);
        s->mix = NULL;
    }
    ring_free(&s->ring);
    s->open = 0;
}

static int parse_format(Stream *s, WAVEFORMATEX *mix) {
    s->rate = (int)mix->nSamplesPerSec;
    s->channels = (int)mix->nChannels;
    s->bits = (int)mix->wBitsPerSample;
    s->block_align = (int)mix->nBlockAlign;
    s->is_float = 0;
    if (mix->wFormatTag == WAVE_FORMAT_IEEE_FLOAT) {
        s->is_float = 1;
    } else if (mix->wFormatTag == WAVE_FORMAT_EXTENSIBLE && mix->cbSize >= 22) {
        WAVEFORMATEXTENSIBLE *ext = (WAVEFORMATEXTENSIBLE *)mix;
        if (IsEqualGUID(&ext->SubFormat, &SUBTYPE_IEEE_FLOAT)) s->is_float = 1;
    } else if (mix->wFormatTag != WAVE_FORMAT_PCM) {
        return -1;
    }
    if (s->rate <= 0 || s->channels <= 0 || s->block_align <= 0) return -1;
    if (!s->is_float && s->bits != 16 && s->bits != 32) return -1;
    if (s->is_float && s->bits != 32) return -1;
    return 0;
}

static float sample_at(const Stream *s, const BYTE *frame, int ch) {
    const BYTE *p = frame + ch * (s->bits / 8);
    if (s->is_float) {
        float v;
        memcpy(&v, p, sizeof(float));
        return v;
    }
    if (s->bits == 16) {
        int16_t v;
        memcpy(&v, p, sizeof(int16_t));
        return (float)v / 32768.0f;
    }
    int32_t v;
    memcpy(&v, p, sizeof(int32_t));
    return (float)v / 2147483648.0f;
}

static int16_t f32_to_i16(float x) {
    if (x > 1.0f) x = 1.0f;
    if (x < -1.0f) x = -1.0f;
    float scaled = x * 32767.0f;
    if (scaled >= 0.0f) return (int16_t)(scaled + 0.5f);
    return (int16_t)(scaled - 0.5f);
}

// Downmix one device frame to mono, then emit 16 kHz samples by linear interpolation.
static int push_frames(Stream *s, const BYTE *data, UINT32 frames, int silent) {
    if (frames == 0) return 0;
    double step = (double)s->rate / (double)OUT_RATE;
    for (UINT32 i = 0; i < frames; i++) {
        float mono = 0.0f;
        if (!silent && data) {
            const BYTE *frame = data + (size_t)i * (size_t)s->block_align;
            for (int ch = 0; ch < s->channels; ch++) mono += sample_at(s, frame, ch);
            mono /= (float)s->channels;
        }
        if (!s->have_prev) {
            s->prev = mono;
            s->have_prev = 1;
            s->pos = 0.0;
        }
        // Emit output samples whose source position falls in (prev, mono].
        while (s->pos <= 1.0) {
            float t = (float)s->pos;
            float y = s->prev + (mono - s->prev) * t;
            if (ring_reserve(&s->ring, 1) != 0) return -1;
            s->ring.data[s->ring.len++] = f32_to_i16(y);
            s->pos += step;
        }
        s->pos -= 1.0;
        s->prev = mono;
    }
    return 0;
}

static int drain_stream(Stream *s) {
    if (!s->open || !s->capture) return 0;
    for (;;) {
        UINT32 packet = 0;
        HRESULT hr = IAudioCaptureClient_GetNextPacketSize(s->capture, &packet);
        if (FAILED(hr)) return WASAPI_ERR_INIT;
        if (packet == 0) break;
        BYTE *data = NULL;
        UINT32 frames = 0;
        DWORD flags = 0;
        hr = IAudioCaptureClient_GetBuffer(s->capture, &data, &frames, &flags, NULL, NULL);
        if (FAILED(hr)) return WASAPI_ERR_INIT;
        int silent = (flags & AUDCLNT_BUFFERFLAGS_SILENT) ? 1 : 0;
        int rc = push_frames(s, data, frames, silent);
        IAudioCaptureClient_ReleaseBuffer(s->capture, frames);
        if (rc != 0) return WASAPI_ERR_INIT;
    }
    return 0;
}

static int open_stream(Stream *s, EDataFlow flow, int loopback) {
    stream_reset(s);
    HRESULT hr = IMMDeviceEnumerator_GetDefaultAudioEndpoint(g_enum, flow, eConsole, &s->device);
    if (FAILED(hr) || !s->device) return WASAPI_ERR_DEVICE;
    hr = IMMDevice_Activate(s->device, &IID_IAudioClient, CLSCTX_ALL, NULL, (void **)&s->client);
    if (FAILED(hr) || !s->client) return WASAPI_ERR_DEVICE;
    hr = IAudioClient_GetMixFormat(s->client, &s->mix);
    if (FAILED(hr) || !s->mix) return WASAPI_ERR_INIT;
    if (parse_format(s, s->mix) != 0) return WASAPI_ERR_INIT;
    DWORD flags = loopback ? AUDCLNT_STREAMFLAGS_LOOPBACK : 0;
    // 1 second buffer, shared mode. Mix format is the device format.
    hr = IAudioClient_Initialize(
        s->client,
        AUDCLNT_SHAREMODE_SHARED,
        flags,
        10000000,
        0,
        s->mix,
        NULL
    );
    if (FAILED(hr)) return hr == E_ACCESSDENIED ? WASAPI_ERR_DENIED : WASAPI_ERR_INIT;
    hr = IAudioClient_GetService(s->client, &IID_IAudioCaptureClient, (void **)&s->capture);
    if (FAILED(hr) || !s->capture) return WASAPI_ERR_INIT;
    hr = IAudioClient_Start(s->client);
    if (FAILED(hr)) return hr == E_ACCESSDENIED ? WASAPI_ERR_DENIED : WASAPI_ERR_INIT;
    s->open = 1;
    return WASAPI_OK;
}

int32_t wasapi_close(void);
int32_t wasapi_request_mic(void);

int32_t wasapi_open(int32_t mode) {
    wasapi_close();
    if (mode < 1 || mode > 3) {
        g_last = WASAPI_ERR_ARG;
        return g_last;
    }
    int want_mic = (mode == 1 || mode == 3);
    int want_loop = (mode == 2 || mode == 3);
    int mic_denied = 0;
    if (want_mic) {
        int perm = wasapi_request_mic();
        if (perm == WASAPI_ERR_DENIED) mic_denied = 1;
    }
    HRESULT hr = CoInitializeEx(NULL, COINIT_MULTITHREADED);
    if (FAILED(hr) && hr != RPC_E_CHANGED_MODE && hr != S_FALSE) {
        g_last = WASAPI_ERR_COM;
        return g_last;
    }
    g_com = (hr == S_OK || hr == S_FALSE) ? 1 : 0;
    hr = CoCreateInstance(
        &CLSID_MMDeviceEnumerator,
        NULL,
        CLSCTX_ALL,
        &IID_IMMDeviceEnumerator,
        (void **)&g_enum
    );
    if (FAILED(hr) || !g_enum) {
        g_last = WASAPI_ERR_COM;
        wasapi_close();
        return g_last;
    }
    g_mode = mode;
    int mic_rc = WASAPI_OK;
    int loop_rc = WASAPI_OK;
    if (want_mic && !mic_denied) mic_rc = open_stream(&g_mic, eCapture, 0);
    if (want_mic && mic_denied) mic_rc = WASAPI_ERR_DENIED;
    if (want_loop) loop_rc = open_stream(&g_loop, eRender, 1);
    int mic_ok = !want_mic || mic_rc == WASAPI_OK;
    int loop_ok = !want_loop || loop_rc == WASAPI_OK;
    if (!mic_ok && !loop_ok) {
        g_last = mic_rc != WASAPI_OK ? mic_rc : loop_rc;
        wasapi_close();
        return g_last;
    }
    g_open = 1;
    g_last = (mic_ok && loop_ok) ? WASAPI_OK : WASAPI_PARTIAL;
    return g_last;
}

static int take_ring(Ring *r, int16_t *dst, int n) {
    if (n > r->len) n = r->len;
    if (n <= 0) return 0;
    memcpy(dst, r->data, (size_t)n * sizeof(int16_t));
    memmove(r->data, r->data + n, (size_t)(r->len - n) * sizeof(int16_t));
    r->len -= n;
    return n;
}

int32_t wasapi_read(int16_t *buf, size_t len) {
    if (!g_open) {
        g_last = WASAPI_ERR_NOT_OPEN;
        return g_last;
    }
    if (!buf || len == 0) return 0;
    int rc = 0;
    if (g_mic.open) rc = drain_stream(&g_mic);
    if (rc == 0 && g_loop.open) rc = drain_stream(&g_loop);
    if (rc != 0) {
        g_last = rc;
        return rc;
    }
    int want = (int)len;
    int wrote = 0;
    if (g_mic.open && g_loop.open) {
        int n = g_mic.ring.len < g_loop.ring.len ? g_mic.ring.len : g_loop.ring.len;
        if (n > want) n = want;
        for (int i = 0; i < n; i++) {
            int mixed = ((int)g_mic.ring.data[i] + (int)g_loop.ring.data[i]) / 2;
            buf[i] = clamp_i16(mixed);
        }
        if (n > 0) {
            memmove(g_mic.ring.data, g_mic.ring.data + n, (size_t)(g_mic.ring.len - n) * sizeof(int16_t));
            g_mic.ring.len -= n;
            memmove(g_loop.ring.data, g_loop.ring.data + n, (size_t)(g_loop.ring.len - n) * sizeof(int16_t));
            g_loop.ring.len -= n;
        }
        wrote = n;
        // If one side stalled, emit the other so capture does not freeze.
        if (wrote == 0) {
            if (g_mic.ring.len > 0) wrote = take_ring(&g_mic.ring, buf, want);
            else if (g_loop.ring.len > 0) wrote = take_ring(&g_loop.ring, buf, want);
        }
    } else if (g_mic.open) {
        wrote = take_ring(&g_mic.ring, buf, want);
    } else if (g_loop.open) {
        wrote = take_ring(&g_loop.ring, buf, want);
    }
    g_last = WASAPI_OK;
    return wrote;
}

int32_t wasapi_close(void) {
    stream_close(&g_mic);
    stream_close(&g_loop);
    if (g_enum) {
        IMMDeviceEnumerator_Release(g_enum);
        g_enum = NULL;
    }
    if (g_com) {
        CoUninitialize();
        g_com = 0;
    }
    g_open = 0;
    g_mode = 0;
    return WASAPI_OK;
}

int32_t wasapi_is_open(void) {
    return g_open;
}

int32_t wasapi_last_error(void) {
    return g_last;
}

#endif

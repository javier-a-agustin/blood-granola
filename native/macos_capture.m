// macOS audio capture shim for müsli.
//
// Implements the same flat C API as `native/wasapi_shim.c` so Blood FFI
// (`granola.capture`) works identically on Windows and macOS:
//   - mode 1: default microphone via AudioQueue (16 kHz mono int16)
//   - mode 2: system audio loopback:
//       * default on macOS 14.2+: CoreAudio Process Tap (audio-only permission,
//         excludes current process)
//       * fallback / macOS 13.0–14.1 / MUSLI_MACOS_LOOPBACK=sck:
//         ScreenCaptureKit SCStream audio-only capture (explicit TCC errors)
//   - mode 3: both sources, averaged when both have samples
//
// Output is always 16 kHz mono int16. Callbacks write into pre-allocated
// circular ring buffers with no heap allocations on the CoreAudio RT path.

#ifdef __APPLE__

#import <AVFoundation/AVFoundation.h>
#import <AudioToolbox/AudioToolbox.h>
#import <CoreAudio/AudioHardware.h>
#import <CoreAudio/AudioHardwareTapping.h>
#import <CoreAudio/CATapDescription.h>
#import <CoreGraphics/CoreGraphics.h>
#import <CoreMedia/CoreMedia.h>
#import <Foundation/Foundation.h>
#import <ScreenCaptureKit/ScreenCaptureKit.h>

#include <os/lock.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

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

#define OUT_RATE 16000
#define RING_CAP (OUT_RATE * 30)
#define MIC_NUM_BUFFERS 3
#define MIC_BUFFER_FRAMES 1600

typedef struct {
    int16_t *data;
    int head;
    int len;
    os_unfair_lock lock;
} AudioRing;

static int ring_alloc(AudioRing *r) {
    r->data = (int16_t *)malloc((size_t)RING_CAP * sizeof(int16_t));
    r->head = 0;
    r->len = 0;
    r->lock = OS_UNFAIR_LOCK_INIT;
    return r->data ? 0 : -1;
}

static void ring_free(AudioRing *r) {
    os_unfair_lock_lock(&r->lock);
    int16_t *p = r->data;
    r->data = NULL;
    r->head = 0;
    r->len = 0;
    os_unfair_lock_unlock(&r->lock);
    free(p);
}

static void ring_push(AudioRing *r, const int16_t *src, int n) {
    if (!src || n <= 0) return;
    os_unfair_lock_lock(&r->lock);
    if (!r->data) {
        os_unfair_lock_unlock(&r->lock);
        return;
    }
    if (n >= RING_CAP) {
        src += (n - RING_CAP);
        n = RING_CAP;
        r->head = 0;
        r->len = 0;
    } else if (r->len + n > RING_CAP) {
        int drop = (r->len + n) - RING_CAP;
        r->head = (r->head + drop) % RING_CAP;
        r->len -= drop;
    }
    int tail = (r->head + r->len) % RING_CAP;
    int first = RING_CAP - tail;
    if (first > n) first = n;
    memcpy(r->data + tail, src, (size_t)first * sizeof(int16_t));
    if (n > first) {
        memcpy(r->data, src + first, (size_t)(n - first) * sizeof(int16_t));
    }
    r->len += n;
    os_unfair_lock_unlock(&r->lock);
}

static int ring_len(AudioRing *r) {
    os_unfair_lock_lock(&r->lock);
    int len = r->data ? r->len : 0;
    os_unfair_lock_unlock(&r->lock);
    return len;
}

static int ring_pop(AudioRing *r, int16_t *dst, int max_n) {
    if (!dst || max_n <= 0) return 0;
    os_unfair_lock_lock(&r->lock);
    if (!r->data || r->len <= 0) {
        os_unfair_lock_unlock(&r->lock);
        return 0;
    }
    int n = r->len < max_n ? r->len : max_n;
    int first = RING_CAP - r->head;
    if (first > n) first = n;
    memcpy(dst, r->data + r->head, (size_t)first * sizeof(int16_t));
    if (n > first) {
        memcpy(dst + first, r->data, (size_t)(n - first) * sizeof(int16_t));
    }
    r->head = (r->head + n) % RING_CAP;
    r->len -= n;
    os_unfair_lock_unlock(&r->lock);
    return n;
}

static int16_t clamp_i16(int v) {
    if (v > 32767) return 32767;
    if (v < -32768) return -32768;
    return (int16_t)v;
}

static int16_t f32_to_i16(float x) {
    if (x > 1.0f) x = 1.0f;
    if (x < -1.0f) x = -1.0f;
    float scaled = x * 32767.0f;
    if (scaled >= 0.0f) return (int16_t)(scaled + 0.5f);
    return (int16_t)(scaled - 0.5f);
}

// Wait up to `timeout_sec` for an atomic flag while keeping AppKit responsive on main thread.
static int wait_atomic_flag(atomic_int *flag, double timeout_sec) {
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:timeout_sec];
    BOOL on_main = [NSThread isMainThread];
    while (atomic_load_explicit(flag, memory_order_acquire) == 0) {
        if ([deadline timeIntervalSinceNow] <= 0.0) return 0;
        if (on_main) {
            CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.01, true);
        } else {
            usleep(10000);
        }
    }
    return 1;
}

// Heap wait state so an async completion handler can finish after the caller times out.
typedef struct {
    atomic_int done;
} HeapFlag;

static HeapFlag *heap_flag_new(void) {
    return (HeapFlag *)calloc(1, sizeof(HeapFlag));
}

static void heap_flag_release_when_done(HeapFlag *flag) {
    if (!flag) return;
    if (atomic_load_explicit(&flag->done, memory_order_acquire) != 0) {
        free(flag);
        return;
    }
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        while (atomic_load_explicit(&flag->done, memory_order_acquire) == 0) {
            usleep(10000);
        }
        free(flag);
    });
}

static void pump_run_loop_slice(void) {
    if ([NSThread isMainThread]) {
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.01, true);
    } else {
        usleep(10000);
    }
}

typedef struct {
    double rate;
    int channels;
    int bits;
    int is_float;
    int non_interleaved;
    // Continuous linear resampler state (callback thread only).
    float prev;
    double pos;
    int have_prev;
} ResampleState;

static int parse_asbd(ResampleState *rs, const AudioStreamBasicDescription *asbd) {
    if (!rs || !asbd) return -1;
    if (asbd->mFormatID != kAudioFormatLinearPCM) return -1;
    if (asbd->mSampleRate <= 0.0 || asbd->mChannelsPerFrame == 0) return -1;
    int is_float = (asbd->mFormatFlags & kAudioFormatFlagIsFloat) ? 1 : 0;
    int bits = (int)asbd->mBitsPerChannel;
    if (is_float && bits != 32) return -1;
    if (!is_float && bits != 16 && bits != 32) return -1;
    rs->rate = asbd->mSampleRate;
    rs->channels = (int)asbd->mChannelsPerFrame;
    rs->bits = bits;
    rs->is_float = is_float;
    rs->non_interleaved = (asbd->mFormatFlags & kAudioFormatFlagIsNonInterleaved) ? 1 : 0;
    return 0;
}

static float read_sample(const uint8_t *p, int bits, int is_float) {
    if (is_float) {
        float v;
        memcpy(&v, p, sizeof(float));
        return v;
    }
    if (bits == 16) {
        int16_t v;
        memcpy(&v, p, sizeof(int16_t));
        return (float)v / 32768.0f;
    }
    int32_t v;
    memcpy(&v, p, sizeof(int32_t));
    return (float)v / 2147483648.0f;
}

static void resample_push_mono(
    ResampleState *rs,
    AudioRing *ring,
    float mono,
    double step,
    int16_t *scratch,
    int *scratch_len,
    int scratch_cap
) {
    if (!rs->have_prev) {
        rs->prev = mono;
        rs->have_prev = 1;
        rs->pos = 0.0;
    }
    while (rs->pos <= 1.0) {
        float t = (float)rs->pos;
        float y = rs->prev + (mono - rs->prev) * t;
        scratch[(*scratch_len)++] = f32_to_i16(y);
        if (*scratch_len >= scratch_cap) {
            ring_push(ring, scratch, *scratch_len);
            *scratch_len = 0;
        }
        rs->pos += step;
    }
    rs->pos -= 1.0;
    rs->prev = mono;
}

// Downmix an AudioBufferList (interleaved or planar) to mono and resample to 16 kHz int16.
static void push_audio_buffer_list(
    ResampleState *rs,
    AudioRing *ring,
    const AudioBufferList *abl
) {
    if (!rs || !ring || !abl || abl->mNumberBuffers == 0) return;
    int bps = rs->bits / 8;
    if (bps <= 0 || rs->rate <= 0.0) return;
    double step = rs->rate / (double)OUT_RATE;
    int16_t scratch[256];
    int scratch_len = 0;

    if (rs->non_interleaved) {
        UInt32 nbufs = abl->mNumberBuffers;
        UInt32 frames = 0;
        int total_ch = 0;
        for (UInt32 b = 0; b < nbufs; b++) {
            const AudioBuffer *ab = &abl->mBuffers[b];
            if (!ab->mData || ab->mDataByteSize == 0) continue;
            int ch = ab->mNumberChannels > 0 ? (int)ab->mNumberChannels : 1;
            UInt32 bf = ab->mDataByteSize / (UInt32)(bps * ch);
            if (frames == 0 || bf < frames) frames = bf;
            total_ch += ch;
        }
        if (frames == 0 || total_ch == 0) return;
        for (UInt32 i = 0; i < frames; i++) {
            float sum = 0.0f;
            for (UInt32 b = 0; b < nbufs; b++) {
                const AudioBuffer *ab = &abl->mBuffers[b];
                if (!ab->mData || ab->mDataByteSize == 0) continue;
                int ch = ab->mNumberChannels > 0 ? (int)ab->mNumberChannels : 1;
                const uint8_t *base = (const uint8_t *)ab->mData + (size_t)i * (size_t)(bps * ch);
                for (int c = 0; c < ch; c++) {
                    sum += read_sample(base + (size_t)c * (size_t)bps, rs->bits, rs->is_float);
                }
            }
            resample_push_mono(rs, ring, sum / (float)total_ch, step, scratch, &scratch_len, 256);
        }
    } else {
        const AudioBuffer *ab = &abl->mBuffers[0];
        if (!ab->mData || ab->mDataByteSize == 0) return;
        int ch = ab->mNumberChannels > 0 ? (int)ab->mNumberChannels : rs->channels;
        if (ch <= 0) return;
        size_t frame_bytes = (size_t)ch * (size_t)bps;
        UInt32 frames = (UInt32)(ab->mDataByteSize / frame_bytes);
        const uint8_t *data = (const uint8_t *)ab->mData;
        for (UInt32 i = 0; i < frames; i++) {
            const uint8_t *frame = data + (size_t)i * frame_bytes;
            float sum = 0.0f;
            for (int c = 0; c < ch; c++) {
                sum += read_sample(frame + (size_t)c * (size_t)bps, rs->bits, rs->is_float);
            }
            resample_push_mono(rs, ring, sum / (float)ch, step, scratch, &scratch_len, 256);
        }
    }

    if (scratch_len > 0) {
        ring_push(ring, scratch, scratch_len);
    }
}

// ---------------------------------------------------------------------------
// Microphone capture (AVFoundation TCC + AudioQueue 16 kHz mono int16)
// ---------------------------------------------------------------------------

typedef struct {
    AudioQueueRef queue;
    AudioQueueBufferRef buffers[MIC_NUM_BUFFERS];
    atomic_int stopping;
    int open;
    AudioRing ring;
} MicStream;

static MicStream g_mic;

static int request_mic_permission(void) {
    @autoreleasepool {
        AVAuthorizationStatus status =
            [AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeAudio];
        if (status == AVAuthorizationStatusAuthorized) return WASAPI_OK;
        if (status == AVAuthorizationStatusDenied ||
            status == AVAuthorizationStatusRestricted) {
            return WASAPI_ERR_DENIED;
        }
        HeapFlag *done = heap_flag_new();
        atomic_int *granted_val = (atomic_int *)calloc(1, sizeof(atomic_int));
        if (!done || !granted_val) {
            free(done);
            free(granted_val);
            return WASAPI_ERR_INIT;
        }
        [AVCaptureDevice requestAccessForMediaType:AVMediaTypeAudio
                                 completionHandler:^(BOOL granted) {
            atomic_store_explicit(granted_val, granted ? 1 : 0, memory_order_release);
            atomic_store_explicit(&done->done, 1, memory_order_release);
        }];
        if (!wait_atomic_flag(&done->done, 120.0)) {
            HeapFlag *grant_done = done;
            atomic_int *grant_val = granted_val;
            dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
                while (atomic_load_explicit(&grant_done->done, memory_order_acquire) == 0) {
                    usleep(10000);
                }
                free(grant_val);
                free(grant_done);
            });
            return WASAPI_ERR_INIT;
        }
        int granted = atomic_load_explicit(granted_val, memory_order_acquire);
        heap_flag_release_when_done(done);
        free(granted_val);
        return granted ? WASAPI_OK : WASAPI_ERR_DENIED;
    }
}

static void mic_input_cb(
    void *user_data,
    AudioQueueRef in_aq,
    AudioQueueBufferRef in_buf,
    const AudioTimeStamp *in_start_time,
    UInt32 in_num_packets,
    const AudioStreamPacketDescription *in_packet_desc
) {
    (void)in_start_time;
    (void)in_num_packets;
    (void)in_packet_desc;
    MicStream *m = (MicStream *)user_data;
    if (!m || atomic_load_explicit(&m->stopping, memory_order_acquire)) return;
    if (in_buf && in_buf->mAudioData && in_buf->mAudioDataByteSize >= sizeof(int16_t)) {
        int n = (int)(in_buf->mAudioDataByteSize / sizeof(int16_t));
        ring_push(&m->ring, (const int16_t *)in_buf->mAudioData, n);
    }
    if (!atomic_load_explicit(&m->stopping, memory_order_acquire)) {
        AudioQueueEnqueueBuffer(in_aq, in_buf, 0, NULL);
    }
}

static void close_mic(void) {
    atomic_store_explicit(&g_mic.stopping, 1, memory_order_release);
    if (g_mic.queue) {
        AudioQueueStop(g_mic.queue, true);
        AudioQueueDispose(g_mic.queue, true);
        g_mic.queue = NULL;
    }
    memset(g_mic.buffers, 0, sizeof(g_mic.buffers));
    ring_free(&g_mic.ring);
    g_mic.open = 0;
}

static int open_mic(void) {
    close_mic();
    int perm = request_mic_permission();
    if (perm != WASAPI_OK) return perm;

    AudioDeviceID dev = kAudioObjectUnknown;
    UInt32 sz = sizeof(dev);
    AudioObjectPropertyAddress addr = {
        kAudioHardwarePropertyDefaultInputDevice,
        kAudioObjectPropertyScopeGlobal,
        kAudioObjectPropertyElementMain
    };
    OSStatus st = AudioObjectGetPropertyData(
        kAudioObjectSystemObject, &addr, 0, NULL, &sz, &dev
    );
    if (st != noErr || dev == kAudioObjectUnknown) return WASAPI_ERR_DEVICE;

    if (ring_alloc(&g_mic.ring) != 0) return WASAPI_ERR_INIT;
    atomic_store_explicit(&g_mic.stopping, 0, memory_order_release);

    AudioStreamBasicDescription fmt;
    memset(&fmt, 0, sizeof(fmt));
    fmt.mSampleRate = (Float64)OUT_RATE;
    fmt.mFormatID = kAudioFormatLinearPCM;
    fmt.mFormatFlags = kLinearPCMFormatFlagIsSignedInteger | kLinearPCMFormatFlagIsPacked;
    fmt.mFramesPerPacket = 1;
    fmt.mChannelsPerFrame = 1;
    fmt.mBitsPerChannel = 16;
    fmt.mBytesPerFrame = 2;
    fmt.mBytesPerPacket = 2;

    st = AudioQueueNewInput(&fmt, mic_input_cb, &g_mic, NULL, NULL, 0, &g_mic.queue);
    if (st != noErr || !g_mic.queue) {
        close_mic();
        return WASAPI_ERR_INIT;
    }

    UInt32 buf_bytes = MIC_BUFFER_FRAMES * sizeof(int16_t);
    for (int i = 0; i < MIC_NUM_BUFFERS; i++) {
        st = AudioQueueAllocateBuffer(g_mic.queue, buf_bytes, &g_mic.buffers[i]);
        if (st != noErr || !g_mic.buffers[i]) {
            close_mic();
            return WASAPI_ERR_INIT;
        }
        st = AudioQueueEnqueueBuffer(g_mic.queue, g_mic.buffers[i], 0, NULL);
        if (st != noErr) {
            close_mic();
            return WASAPI_ERR_INIT;
        }
    }

    st = AudioQueueStart(g_mic.queue, NULL);
    if (st != noErr) {
        close_mic();
        return WASAPI_ERR_INIT;
    }
    g_mic.open = 1;
    return WASAPI_OK;
}

// ---------------------------------------------------------------------------
// System audio loopback #1: CoreAudio Process Tap (macOS 14.2+, audio-only TCC)
// ---------------------------------------------------------------------------

typedef struct {
    AudioObjectID tap_id;
    AudioObjectID agg_id;
    AudioDeviceIOProcID io_proc_id;
    ResampleState rs;
    atomic_int stopping;
    // 0 = starting on tap_queue, 1 = started, -1 = start failed.
    atomic_int started;
    atomic_int start_status;
    AudioRing ring;
} TapSession;

static TapSession *g_tap = NULL;

static dispatch_queue_t tap_queue(void) {
    static dispatch_queue_t q = NULL;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        q = dispatch_queue_create("com.musli.tap-lifecycle", DISPATCH_QUEUE_SERIAL);
    });
    return q;
}

static OSStatus tap_io_proc(
    AudioObjectID in_device,
    const AudioTimeStamp *in_now,
    const AudioBufferList *in_input_data,
    const AudioTimeStamp *in_input_time,
    AudioBufferList *out_output_data,
    const AudioTimeStamp *in_output_time,
    void *in_client_data
) {
    (void)in_device;
    (void)in_now;
    (void)in_input_time;
    (void)out_output_data;
    (void)in_output_time;
    TapSession *s = (TapSession *)in_client_data;
    if (!s || atomic_load_explicit(&s->stopping, memory_order_acquire)) return noErr;
    push_audio_buffer_list(&s->rs, &s->ring, in_input_data);
    return noErr;
}

static void destroy_tap_session(TapSession *s) {
    if (!s) return;
    atomic_store_explicit(&s->stopping, 1, memory_order_release);
    if (s->io_proc_id && s->agg_id != kAudioObjectUnknown) {
        AudioDeviceStop(s->agg_id, s->io_proc_id);
        AudioDeviceDestroyIOProcID(s->agg_id, s->io_proc_id);
        s->io_proc_id = NULL;
    }
    if (s->agg_id != kAudioObjectUnknown) {
        AudioHardwareDestroyAggregateDevice(s->agg_id);
        s->agg_id = kAudioObjectUnknown;
    }
    if (s->tap_id != kAudioObjectUnknown) {
        if (@available(macOS 14.2, *)) {
            AudioHardwareDestroyProcessTap(s->tap_id);
        }
        s->tap_id = kAudioObjectUnknown;
    }
    ring_free(&s->ring);
    free(s);
}

static void close_tap_loopback(void) {
    TapSession *s = g_tap;
    g_tap = NULL;
    if (!s) return;
    atomic_store_explicit(&s->stopping, 1, memory_order_release);
    if (atomic_load_explicit(&s->started, memory_order_acquire) != 0) {
        dispatch_sync(tap_queue(), ^{
            destroy_tap_session(s);
        });
    } else {
        // AudioDeviceStart may be waiting on a TCC dialog; tear down once it returns.
        dispatch_async(tap_queue(), ^{
            destroy_tap_session(s);
        });
    }
}

static int map_tap_status(OSStatus st) {
    if (st == kAudioHardwareIllegalOperationError ||
        st == kAudioHardwareUnsupportedOperationError) {
        return WASAPI_ERR_DENIED;
    }
    return WASAPI_ERR_INIT;
}

static int query_tap_format(AudioObjectID agg_id, AudioObjectID tap_id, ResampleState *rs) {
    AudioStreamBasicDescription asbd;
    AudioObjectPropertyAddress agg_fmt_addr = {
        kAudioDevicePropertyStreamFormat,
        kAudioObjectPropertyScopeInput,
        kAudioObjectPropertyElementMain
    };
    // macOS 15+ coreaudiod can briefly race aggregate publication right after creation.
    for (int attempt = 0; attempt < 3; attempt++) {
        memset(&asbd, 0, sizeof(asbd));
        UInt32 fmt_sz = sizeof(asbd);
        OSStatus st = AudioObjectGetPropertyData(agg_id, &agg_fmt_addr, 0, NULL, &fmt_sz, &asbd);
        if (st == noErr && parse_asbd(rs, &asbd) == 0) return 0;
        if (attempt < 2) usleep(20000);
    }
    memset(&asbd, 0, sizeof(asbd));
    UInt32 fmt_sz = sizeof(asbd);
    AudioObjectPropertyAddress tap_fmt_addr = {
        kAudioTapPropertyFormat,
        kAudioObjectPropertyScopeGlobal,
        kAudioObjectPropertyElementMain
    };
    OSStatus st = AudioObjectGetPropertyData(tap_id, &tap_fmt_addr, 0, NULL, &fmt_sz, &asbd);
    return (st == noErr && parse_asbd(rs, &asbd) == 0) ? 0 : -1;
}

static int open_tap_loopback(void) {
    close_tap_loopback();
    if (@available(macOS 14.2, *)) {
        @autoreleasepool {
            TapSession *s = (TapSession *)calloc(1, sizeof(TapSession));
            if (!s) return WASAPI_ERR_INIT;
            s->tap_id = kAudioObjectUnknown;
            s->agg_id = kAudioObjectUnknown;

            // Exclude our own process when registered with CoreAudio.
            NSArray<NSNumber *> *excluded = @[];
            pid_t self_pid = getpid();
            AudioObjectID self_proc = kAudioObjectUnknown;
            UInt32 proc_sz = sizeof(self_proc);
            AudioObjectPropertyAddress proc_addr = {
                kAudioHardwarePropertyTranslatePIDToProcessObject,
                kAudioObjectPropertyScopeGlobal,
                kAudioObjectPropertyElementMain
            };
            if (AudioObjectGetPropertyData(
                    kAudioObjectSystemObject, &proc_addr, sizeof(self_pid), &self_pid,
                    &proc_sz, &self_proc
                ) == noErr && self_proc != kAudioObjectUnknown) {
                excluded = @[@(self_proc)];
            }

            CATapDescription *tap_desc =
                [[CATapDescription alloc] initStereoGlobalTapButExcludeProcesses:excluded];
            if (!tap_desc) {
                destroy_tap_session(s);
                return WASAPI_ERR_INIT;
            }
            tap_desc.name = @"musli-system-audio";
            tap_desc.privateTap = YES;
            tap_desc.muteBehavior = CATapUnmuted;

            AudioObjectID tap_id = kAudioObjectUnknown;
            OSStatus st = AudioHardwareCreateProcessTap(tap_desc, &tap_id);
            if (st != noErr || tap_id == kAudioObjectUnknown) {
                destroy_tap_session(s);
                return map_tap_status(st);
            }
            s->tap_id = tap_id;

            NSString *tap_uid = nil;
            CFStringRef raw_uid = NULL;
            UInt32 uid_sz = sizeof(raw_uid);
            AudioObjectPropertyAddress uid_addr = {
                kAudioTapPropertyUID,
                kAudioObjectPropertyScopeGlobal,
                kAudioObjectPropertyElementMain
            };
            if (AudioObjectGetPropertyData(tap_id, &uid_addr, 0, NULL, &uid_sz, &raw_uid) == noErr &&
                raw_uid != NULL) {
                tap_uid = CFBridgingRelease(raw_uid);
            } else {
                tap_uid = tap_desc.UUID.UUIDString;
            }
            if (!tap_uid || tap_uid.length == 0) {
                destroy_tap_session(s);
                return WASAPI_ERR_INIT;
            }

            NSString *agg_uid = [NSString stringWithFormat:@"com.musli.tap.%@",
                                 [[NSUUID UUID] UUIDString]];
            NSDictionary *tap_entry = @{
                @(kAudioSubTapUIDKey): tap_uid,
                @(kAudioSubTapDriftCompensationKey): @(1),
            };
            NSDictionary *agg_desc = @{
                @(kAudioAggregateDeviceNameKey): @"musli-system-tap",
                @(kAudioAggregateDeviceUIDKey): agg_uid,
                @(kAudioAggregateDeviceIsPrivateKey): @(1),
                @(kAudioAggregateDeviceIsStackedKey): @(0),
                @(kAudioAggregateDeviceTapAutoStartKey): @(1),
                @(kAudioAggregateDeviceTapListKey): @[tap_entry],
            };

            AudioObjectID agg_id = kAudioObjectUnknown;
            st = AudioHardwareCreateAggregateDevice(
                (__bridge CFDictionaryRef)agg_desc, &agg_id
            );
            if (st != noErr || agg_id == kAudioObjectUnknown) {
                destroy_tap_session(s);
                return WASAPI_ERR_INIT;
            }
            s->agg_id = agg_id;

            if (query_tap_format(agg_id, tap_id, &s->rs) != 0) {
                destroy_tap_session(s);
                return WASAPI_ERR_INIT;
            }

            if (ring_alloc(&s->ring) != 0) {
                destroy_tap_session(s);
                return WASAPI_ERR_INIT;
            }

            st = AudioDeviceCreateIOProcID(agg_id, tap_io_proc, s, &s->io_proc_id);
            if (st != noErr || !s->io_proc_id) {
                destroy_tap_session(s);
                return WASAPI_ERR_INIT;
            }

            g_tap = s;
            dispatch_async(tap_queue(), ^{
                if (atomic_load_explicit(&s->stopping, memory_order_acquire)) {
                    atomic_store_explicit(&s->started, -1, memory_order_release);
                    return;
                }
                OSStatus start_st = AudioDeviceStart(s->agg_id, s->io_proc_id);
                atomic_store_explicit(&s->start_status, (int)start_st, memory_order_release);
                atomic_store_explicit(&s->started, start_st == noErr ? 1 : -1, memory_order_release);
            });

            // Permission dialogs can outlast a short wait. Do not report capture
            // as open until AudioDeviceStart has actually succeeded.
            if (!wait_atomic_flag(&s->started, 120.0) ||
                atomic_load_explicit(&s->started, memory_order_acquire) != 1) {
                int started = atomic_load_explicit(&s->started, memory_order_acquire);
                OSStatus err_st = (OSStatus)atomic_load_explicit(&s->start_status, memory_order_acquire);
                close_tap_loopback();
                if (started == -1) return map_tap_status(err_st);
                return WASAPI_ERR_INIT;
            }
            return WASAPI_OK;
        }
    }
    return WASAPI_ERR_UNSUPPORTED;
}

// ---------------------------------------------------------------------------
// System audio loopback #2: ScreenCaptureKit audio-only (macOS 13.0+ fallback
// or opt-in via MUSLI_MACOS_LOOPBACK=sck; explicit TCC error reporting)
// ---------------------------------------------------------------------------

@class MusliSckDelegate;

typedef struct {
    void *stream_ref;      // retained SCStream *
    void *delegate_ref;    // retained MusliSckDelegate *
    void *audio_queue_ref; // retained dispatch_queue_t
    ResampleState rs;
    atomic_int stopping;
    atomic_int failed;
    AudioRing ring;
} SckSession;

static SckSession *g_sck = NULL;

@interface MusliSckDelegate : NSObject <SCStreamOutput, SCStreamDelegate>
@property (nonatomic, assign) SckSession *owner;
@end

static void sck_handle_audio_sample(SckSession *s, CMSampleBufferRef sample) {
    if (!s || !sample || !CMSampleBufferIsValid(sample)) return;
    if (atomic_load_explicit(&s->stopping, memory_order_acquire)) return;

    CMFormatDescriptionRef fmt_desc = CMSampleBufferGetFormatDescription(sample);
    const AudioStreamBasicDescription *asbd =
        fmt_desc ? CMAudioFormatDescriptionGetStreamBasicDescription(fmt_desc) : NULL;
    if (!asbd) return;

    // Reset interpolator if stream format changed.
    int is_float = (asbd->mFormatFlags & kAudioFormatFlagIsFloat) ? 1 : 0;
    int non_interleaved = (asbd->mFormatFlags & kAudioFormatFlagIsNonInterleaved) ? 1 : 0;
    if (s->rs.rate != asbd->mSampleRate ||
        s->rs.channels != (int)asbd->mChannelsPerFrame ||
        s->rs.bits != (int)asbd->mBitsPerChannel ||
        s->rs.is_float != is_float ||
        s->rs.non_interleaved != non_interleaved) {
        ResampleState next;
        memset(&next, 0, sizeof(next));
        if (parse_asbd(&next, asbd) != 0) return;
        s->rs = next;
    }

    size_t needed = 0;
    OSStatus sz_st = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
        sample,
        &needed,
        NULL,
        0,
        kCFAllocatorDefault,
        kCFAllocatorDefault,
        0,
        NULL
    );
    if (sz_st != noErr || needed < sizeof(AudioBufferList)) return;

    uint8_t stack_buf[256];
    void *heap_buf = NULL;
    AudioBufferList *list_ptr = (AudioBufferList *)stack_buf;
    if (needed > sizeof(stack_buf)) {
        heap_buf = malloc(needed);
        if (!heap_buf) return;
        list_ptr = (AudioBufferList *)heap_buf;
    }

    CMBlockBufferRef retained_block = NULL;
    OSStatus st = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
        sample,
        NULL,
        list_ptr,
        needed,
        kCFAllocatorDefault,
        kCFAllocatorDefault,
        kCMSampleBufferFlag_AudioBufferList_Assure16ByteAlignment,
        &retained_block
    );
    if (st == noErr && !atomic_load_explicit(&s->stopping, memory_order_acquire)) {
        push_audio_buffer_list(&s->rs, &s->ring, list_ptr);
    }
    if (retained_block) CFRelease(retained_block);
    free(heap_buf);
}

@implementation MusliSckDelegate

- (void)stream:(SCStream *)stream
didOutputSampleBuffer:(CMSampleBufferRef)sampleBuffer
        ofType:(SCStreamOutputType)type {
    (void)stream;
    if (type != SCStreamOutputTypeAudio) return;
    SckSession *s = self.owner;
    if (!s || atomic_load_explicit(&s->stopping, memory_order_acquire)) return;
    sck_handle_audio_sample(s, sampleBuffer);
}

- (void)stream:(SCStream *)stream didStopWithError:(NSError *)error {
    (void)stream;
    (void)error;
    SckSession *s = self.owner;
    if (s) {
        atomic_store_explicit(&s->failed, 1, memory_order_release);
    }
}

@end

static void close_sck_loopback(void) {
    SckSession *s = g_sck;
    g_sck = NULL;
    if (!s) return;
    @autoreleasepool {
        atomic_store_explicit(&s->stopping, 1, memory_order_release);
        MusliSckDelegate *del = s->delegate_ref ? CFBridgingRelease(s->delegate_ref) : nil;
        s->delegate_ref = NULL;
        SCStream *stream = s->stream_ref ? CFBridgingRelease(s->stream_ref) : nil;
        s->stream_ref = NULL;
        dispatch_queue_t audio_q = s->audio_queue_ref ? CFBridgingRelease(s->audio_queue_ref) : nil;
        s->audio_queue_ref = NULL;

        if (del) del.owner = NULL;
        if (stream) {
            HeapFlag *stop_done = heap_flag_new();
            if (stop_done) {
                [stream stopCaptureWithCompletionHandler:^(NSError *err) {
                    (void)err;
                    atomic_store_explicit(&stop_done->done, 1, memory_order_release);
                }];
                wait_atomic_flag(&stop_done->done, 2.0);
                heap_flag_release_when_done(stop_done);
            }
        }
        if (audio_q) {
            // Drain any callback already queued before freeing the ring.
            dispatch_sync(audio_q, ^{});
        }
        ring_free(&s->ring);
        free(s);
    }
}

static int open_sck_loopback(void) {
    close_sck_loopback();
    if (@available(macOS 13.0, *)) {
        @autoreleasepool {
            if (!CGPreflightScreenCaptureAccess()) {
                CGRequestScreenCaptureAccess();
                NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:120.0];
                while (!CGPreflightScreenCaptureAccess()) {
                    if ([deadline timeIntervalSinceNow] <= 0.0) return WASAPI_ERR_DENIED;
                    pump_run_loop_slice();
                }
            }

            typedef struct {
                atomic_int done;
                atomic_int denied;
                void *display_ref;
            } SckContentWait;
            SckContentWait *content_wait = (SckContentWait *)calloc(1, sizeof(SckContentWait));
            if (!content_wait) return WASAPI_ERR_INIT;
            [SCShareableContent getShareableContentExcludingDesktopWindows:YES
                                                       onScreenWindowsOnly:YES
                                                         completionHandler:^(SCShareableContent *content, NSError *error) {
                if (content && !error && content.displays.count > 0) {
                    SCDisplay *found = content.displays.firstObject;
                    content_wait->display_ref = (__bridge_retained void *)found;
                } else if (error) {
                    atomic_store_explicit(&content_wait->denied, 1, memory_order_release);
                }
                atomic_store_explicit(&content_wait->done, 1, memory_order_release);
            }];
            if (!wait_atomic_flag(&content_wait->done, 5.0)) {
                SckContentWait *abandoned = content_wait;
                dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
                    while (atomic_load_explicit(&abandoned->done, memory_order_acquire) == 0) {
                        usleep(10000);
                    }
                    if (abandoned->display_ref) {
                        CFBridgingRelease(abandoned->display_ref);
                    }
                    free(abandoned);
                });
                return WASAPI_ERR_INIT;
            }
            SCDisplay *display = content_wait->display_ref ? CFBridgingRelease(content_wait->display_ref) : nil;
            int denied = atomic_load_explicit(&content_wait->denied, memory_order_acquire);
            free(content_wait);
            if (!display) return denied ? WASAPI_ERR_DENIED : WASAPI_ERR_DEVICE;

            SckSession *s = (SckSession *)calloc(1, sizeof(SckSession));
            if (!s) return WASAPI_ERR_INIT;
            if (ring_alloc(&s->ring) != 0) {
                free(s);
                return WASAPI_ERR_INIT;
            }
            dispatch_queue_t audio_q =
                dispatch_queue_create("com.musli.sck-audio", DISPATCH_QUEUE_SERIAL);

            SCContentFilter *filter =
                [[SCContentFilter alloc] initWithDisplay:display excludingWindows:@[]];
            SCStreamConfiguration *cfg = [[SCStreamConfiguration alloc] init];
            // SCStream requires a visual filter; keep video minimal since we only attach audio.
            cfg.width = 2;
            cfg.height = 2;
            cfg.minimumFrameInterval = CMTimeMake(1, 1);
            cfg.showsCursor = NO;
            cfg.queueDepth = 3;
            cfg.capturesAudio = YES;
            cfg.excludesCurrentProcessAudio = YES;
            cfg.sampleRate = 48000;
            cfg.channelCount = 2;

            MusliSckDelegate *del = [[MusliSckDelegate alloc] init];
            del.owner = s;
            SCStream *stream = [[SCStream alloc] initWithFilter:filter configuration:cfg delegate:del];

            NSError *add_err = nil;
            if (![stream addStreamOutput:del
                                    type:SCStreamOutputTypeAudio
                      sampleHandlerQueue:audio_q
                                   error:&add_err]) {
                del.owner = NULL;
                ring_free(&s->ring);
                free(s);
                return WASAPI_ERR_INIT;
            }

            s->audio_queue_ref = (__bridge_retained void *)audio_q;
            s->delegate_ref = (__bridge_retained void *)del;
            s->stream_ref = (__bridge_retained void *)stream;
            g_sck = s;

            typedef struct {
                atomic_int done;
                void *error_ref;
            } SckStartWait;
            SckStartWait *start_wait = (SckStartWait *)calloc(1, sizeof(SckStartWait));
            if (!start_wait) {
                close_sck_loopback();
                return WASAPI_ERR_INIT;
            }
            [stream startCaptureWithCompletionHandler:^(NSError *error) {
                if (error) start_wait->error_ref = (__bridge_retained void *)error;
                atomic_store_explicit(&start_wait->done, 1, memory_order_release);
            }];
            if (!wait_atomic_flag(&start_wait->done, 5.0)) {
                SckStartWait *abandoned = start_wait;
                dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
                    while (atomic_load_explicit(&abandoned->done, memory_order_acquire) == 0) {
                        usleep(10000);
                    }
                    if (abandoned->error_ref) CFBridgingRelease(abandoned->error_ref);
                    free(abandoned);
                });
                close_sck_loopback();
                return WASAPI_ERR_INIT;
            }
            NSError *start_err = start_wait->error_ref ? CFBridgingRelease(start_wait->error_ref) : nil;
            free(start_wait);
            if (start_err != nil) {
                BOOL is_denied = ([start_err.domain isEqualToString:SCStreamErrorDomain] &&
                                  start_err.code == SCStreamErrorUserDeclined);
                close_sck_loopback();
                return is_denied ? WASAPI_ERR_DENIED : WASAPI_ERR_INIT;
            }
            return WASAPI_OK;
        }
    }
    return WASAPI_ERR_UNSUPPORTED;
}

static void close_loopback(void) {
    close_tap_loopback();
    close_sck_loopback();
}

static int open_loopback(void) {
    close_loopback();
    const char *pref = getenv("MUSLI_MACOS_LOOPBACK");
    if (pref && (strcmp(pref, "sck") == 0 || strcmp(pref, "screencapturekit") == 0)) {
        return open_sck_loopback();
    }
    if (pref && strcmp(pref, "tap") == 0) {
        return open_tap_loopback();
    }
    int rc = open_tap_loopback();
    if (rc == WASAPI_OK || rc == WASAPI_ERR_DENIED) return rc;
    return open_sck_loopback();
}

// ---------------------------------------------------------------------------
// Public flat C API (matches native/wasapi_shim.c)
// ---------------------------------------------------------------------------

static int g_open = 0;
static int g_last = WASAPI_OK;

int32_t wasapi_close(void) {
    close_mic();
    close_loopback();
    g_open = 0;
    return WASAPI_OK;
}

int32_t wasapi_open(int32_t mode) {
    wasapi_close();
    if (mode < 1 || mode > 3) {
        g_last = WASAPI_ERR_ARG;
        return g_last;
    }
    int want_mic = (mode == 1 || mode == 3);
    int want_loop = (mode == 2 || mode == 3);
    int mic_rc = want_mic ? open_mic() : WASAPI_OK;
    int loop_rc = want_loop ? open_loopback() : WASAPI_OK;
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

static AudioRing *active_loop_ring(int *out_failed) {
    *out_failed = 0;
    if (g_tap != NULL) {
        if (atomic_load_explicit(&g_tap->started, memory_order_acquire) < 0) {
            *out_failed = 1;
            return NULL;
        }
        return &g_tap->ring;
    }
    if (g_sck != NULL) {
        if (atomic_load_explicit(&g_sck->failed, memory_order_acquire) != 0) {
            *out_failed = 1;
            return NULL;
        }
        return &g_sck->ring;
    }
    return NULL;
}

int32_t wasapi_read(int16_t *buf, size_t len) {
    if (!g_open) {
        g_last = WASAPI_ERR_NOT_OPEN;
        return g_last;
    }
    if (!buf || len == 0) return 0;
    int want = len > 2147483647u ? 2147483647 : (int)len;
    int wrote = 0;
    int loop_failed = 0;
    AudioRing *loop_ring = active_loop_ring(&loop_failed);

    if (g_mic.open && loop_ring != NULL) {
        int mic_avail = ring_len(&g_mic.ring);
        int loop_avail = ring_len(loop_ring);
        int pair = mic_avail < loop_avail ? mic_avail : loop_avail;
        if (pair > want) pair = want;
        int16_t tmp_mic[1024];
        int16_t tmp_loop[1024];
        while (wrote < pair) {
            int chunk = pair - wrote;
            if (chunk > 1024) chunk = 1024;
            int nm = ring_pop(&g_mic.ring, tmp_mic, chunk);
            int nl = ring_pop(loop_ring, tmp_loop, chunk);
            int common = nm < nl ? nm : nl;
            for (int i = 0; i < common; i++) {
                int mixed = ((int)tmp_mic[i] + (int)tmp_loop[i]) / 2;
                buf[wrote + i] = clamp_i16(mixed);
            }
            wrote += common;
            if (common < chunk) break;
        }
        // If one side stalled (e.g. silent system tap), emit the other so capture continues.
        if (wrote == 0) {
            if (mic_avail > 0) wrote = ring_pop(&g_mic.ring, buf, want);
            else if (loop_avail > 0) wrote = ring_pop(loop_ring, buf, want);
        }
    } else if (g_mic.open) {
        wrote = ring_pop(&g_mic.ring, buf, want);
    } else if (loop_ring != NULL) {
        wrote = ring_pop(loop_ring, buf, want);
    } else if (loop_failed) {
        g_last = WASAPI_ERR_INIT;
        return g_last;
    }
    g_last = WASAPI_OK;
    return wrote;
}

int32_t wasapi_is_open(void) {
    return g_open;
}

int32_t wasapi_last_error(void) {
    return g_last;
}

#endif

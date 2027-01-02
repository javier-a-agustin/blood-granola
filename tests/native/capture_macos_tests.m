// Exercise native/macos_capture.m (ring buffer, ASBD parsing, CoreAudio tap
// callback, ScreenCaptureKit SCStream audio delegate, and dual-stream mixing)
// without triggering macOS TCC dialogs.
#import "../../native/macos_capture.m"
#include <assert.h>
#include <math.h>
#include <stdio.h>

static void test_ring_wrap_and_overflow(void) {
    AudioRing r;
    assert(ring_alloc(&r) == 0);
    assert(ring_len(&r) == 0);

    int16_t chunk[1000];
    for (int i = 0; i < 1000; i++) chunk[i] = (int16_t)(i % 30000);
    for (int k = 0; k < 400; k++) ring_push(&r, chunk, 1000);
    assert(ring_len(&r) == 400000);

    int16_t out[200000];
    assert(ring_pop(&r, out, 200000) == 200000);
    assert(out[0] == 0 && out[999] == 999 && out[1000] == 0);
    assert(ring_len(&r) == 200000);

    // Push 300,000 more -> total 500,000 > RING_CAP (480,000), drops oldest 20,000.
    int16_t marker[1000];
    for (int i = 0; i < 1000; i++) marker[i] = 777;
    for (int k = 0; k < 300; k++) ring_push(&r, marker, 1000);
    assert(ring_len(&r) == RING_CAP);

    int16_t check[1000];
    assert(ring_pop(&r, check, 1000) == 1000);
    assert(check[0] == 0 && check[999] == 999);
    for (int k = 1; k < 180; k++) assert(ring_pop(&r, check, 1000) == 1000);
    assert(ring_pop(&r, check, 1000) == 1000);
    assert(check[0] == 777 && check[999] == 777);

    // Single push larger than RING_CAP keeps only the tail.
    int16_t *huge = (int16_t *)malloc((size_t)(RING_CAP + 50) * sizeof(int16_t));
    assert(huge != NULL);
    for (int i = 0; i < RING_CAP + 50; i++) huge[i] = (int16_t)(i >= RING_CAP + 40 ? 42 : 1);
    ring_push(&r, huge, RING_CAP + 50);
    assert(ring_len(&r) == RING_CAP);
    free(huge);
    ring_free(&r);
}

static void test_parse_asbd(void) {
    ResampleState rs;
    memset(&rs, 0, sizeof(rs));
    AudioStreamBasicDescription d;
    memset(&d, 0, sizeof(d));
    d.mFormatID = kAudioFormatLinearPCM;
    d.mSampleRate = 48000.0;
    d.mChannelsPerFrame = 2;
    d.mBitsPerChannel = 32;
    d.mFormatFlags = kAudioFormatFlagIsFloat | kAudioFormatFlagIsNonInterleaved;
    assert(parse_asbd(&rs, &d) == 0);
    assert(rs.rate == 48000.0 && rs.channels == 2 && rs.bits == 32 && rs.is_float == 1 && rs.non_interleaved == 1);

    d.mFormatID = kAudioFormatMPEG4AAC;
    assert(parse_asbd(&rs, &d) != 0);

    d.mFormatID = kAudioFormatLinearPCM;
    d.mBitsPerChannel = 24;
    assert(parse_asbd(&rs, &d) != 0);
}

static void test_tap_io_proc(void) {
    // 48 kHz interleaved stereo float32 -> 16 kHz mono int16
    TapSession s;
    memset(&s, 0, sizeof(s));
    s.rs.rate = 48000.0;
    s.rs.channels = 2;
    s.rs.bits = 32;
    s.rs.is_float = 1;
    s.rs.non_interleaved = 0;
    assert(ring_alloc(&s.ring) == 0);

    float interleaved[480 * 2];
    for (int i = 0; i < 480; i++) {
        interleaved[i * 2] = 0.5f;
        interleaved[i * 2 + 1] = 0.5f;
    }
    AudioBufferList abl;
    abl.mNumberBuffers = 1;
    abl.mBuffers[0].mNumberChannels = 2;
    abl.mBuffers[0].mDataByteSize = sizeof(interleaved);
    abl.mBuffers[0].mData = interleaved;
    assert(tap_io_proc(0, NULL, &abl, NULL, NULL, NULL, &s) == noErr);

    int16_t out[512];
    int got = ring_pop(&s.ring, out, 512);
    assert(got >= 159 && got <= 161);
    for (int i = 0; i < got; i++) assert(abs((int)out[i] - 16384) <= 2);
    ring_free(&s.ring);

    // 48 kHz planar stereo float32 (L=1.0, R=0.0 -> mono=0.5)
    memset(&s, 0, sizeof(s));
    s.rs.rate = 48000.0;
    s.rs.channels = 2;
    s.rs.bits = 32;
    s.rs.is_float = 1;
    s.rs.non_interleaved = 1;
    assert(ring_alloc(&s.ring) == 0);

    float left[480], right[480];
    for (int i = 0; i < 480; i++) { left[i] = 1.0f; right[i] = 0.0f; }
    struct { UInt32 mNumberBuffers; AudioBuffer mBuffers[2]; } abl2;
    abl2.mNumberBuffers = 2;
    abl2.mBuffers[0].mNumberChannels = 1;
    abl2.mBuffers[0].mDataByteSize = sizeof(left);
    abl2.mBuffers[0].mData = left;
    abl2.mBuffers[1].mNumberChannels = 1;
    abl2.mBuffers[1].mDataByteSize = sizeof(right);
    abl2.mBuffers[1].mData = right;
    assert(tap_io_proc(0, NULL, (const AudioBufferList *)&abl2, NULL, NULL, NULL, &s) == noErr);
    got = ring_pop(&s.ring, out, 512);
    assert(got >= 159 && got <= 161);
    for (int i = 0; i < got; i++) assert(abs((int)out[i] - 16384) <= 2);

    // Stopping flag drops subsequent buffers cleanly.
    atomic_store(&s.stopping, 1);
    assert(tap_io_proc(0, NULL, (const AudioBufferList *)&abl2, NULL, NULL, NULL, &s) == noErr);
    assert(ring_len(&s.ring) == 0);
    ring_free(&s.ring);
}

static CMSampleBufferRef make_audio_sample(
    const AudioStreamBasicDescription *asbd,
    const void *bytes,
    size_t byte_len,
    CMItemCount frames
) {
    CMAudioFormatDescriptionRef fmt = NULL;
    assert(CMAudioFormatDescriptionCreate(kCFAllocatorDefault, asbd, 0, NULL, 0, NULL, NULL, &fmt) == noErr);

    CMBlockBufferRef block = NULL;
    assert(CMBlockBufferCreateWithMemoryBlock(
        kCFAllocatorDefault, NULL, byte_len, kCFAllocatorDefault, NULL, 0, byte_len, 0, &block
    ) == noErr);
    assert(CMBlockBufferReplaceDataBytes(bytes, block, 0, byte_len) == noErr);

    CMSampleBufferRef sample = NULL;
    assert(CMAudioSampleBufferCreateReadyWithPacketDescriptions(
        kCFAllocatorDefault,
        block,
        fmt,
        frames,
        CMTimeMake(0, (int32_t)asbd->mSampleRate),
        NULL,
        &sample
    ) == noErr);
    CFRelease(block);
    CFRelease(fmt);
    return sample;
}

static void test_sck_delegate_and_mixing(void) {
    @autoreleasepool {
        SckSession s;
        memset(&s, 0, sizeof(s));
        assert(ring_alloc(&s.ring) == 0);

        MusliSckDelegate *del = [[MusliSckDelegate alloc] init];
        del.owner = &s;

        // 48 kHz interleaved stereo float32 through real SCStreamOutput delegate.
        AudioStreamBasicDescription asbd;
        memset(&asbd, 0, sizeof(asbd));
        asbd.mSampleRate = 48000.0;
        asbd.mFormatID = kAudioFormatLinearPCM;
        asbd.mFormatFlags = kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked;
        asbd.mFramesPerPacket = 1;
        asbd.mChannelsPerFrame = 2;
        asbd.mBitsPerChannel = 32;
        asbd.mBytesPerFrame = 8;
        asbd.mBytesPerPacket = 8;

        float interleaved[480 * 2];
        for (int i = 0; i < 480; i++) {
            interleaved[i * 2] = 0.5f;
            interleaved[i * 2 + 1] = 0.5f;
        }
        CMSampleBufferRef sample = make_audio_sample(&asbd, interleaved, sizeof(interleaved), 480);
        // Non-audio sample types must be ignored.
        [del stream:(SCStream *)[NSObject new] didOutputSampleBuffer:sample ofType:SCStreamOutputTypeScreen];
        assert(ring_len(&s.ring) == 0);

        [del stream:(SCStream *)[NSObject new] didOutputSampleBuffer:sample ofType:SCStreamOutputTypeAudio];
        CFRelease(sample);

        // Verify wasapi_read mixes mic + SCK loopback evenly.
        assert(ring_alloc(&g_mic.ring) == 0);
        int16_t mic_samples[200];
        for (int i = 0; i < 200; i++) mic_samples[i] = 3616; // avg(3616, 16384) = 10000
        ring_push(&g_mic.ring, mic_samples, 200);
        g_mic.open = 1;
        g_sck = &s;
        g_open = 1;

        int16_t mixed[512];
        int32_t got = wasapi_read(mixed, 512);
        assert(got >= 159 && got <= 161);
        for (int i = 0; i < got; i++) assert(abs((int)mixed[i] - 10000) <= 2);

        // Stream error marks SCK failed, while mic continues delivering remaining samples.
        NSError *err = [NSError errorWithDomain:SCStreamErrorDomain code:SCStreamErrorUserDeclined userInfo:nil];
        [del stream:(SCStream *)[NSObject new] didStopWithError:err];
        assert(atomic_load(&s.failed) == 1);
        int32_t rem = wasapi_read(mixed, 512);
        assert(rem == 200 - got);

        // When only SCK is open and failed, wasapi_read surfaces an error.
        g_mic.open = 0;
        assert(wasapi_read(mixed, 512) == WASAPI_ERR_INIT);

        // Clean up test globals without invoking real CoreAudio teardown.
        g_sck = NULL;
        g_open = 0;
        ring_free(&g_mic.ring);
        ring_free(&s.ring);
    }
}

static void test_contract_errors(void) {
    assert(wasapi_is_open() == 0);
    assert(wasapi_open(0) == WASAPI_ERR_ARG);
    assert(wasapi_open(4) == WASAPI_ERR_ARG);
    assert(wasapi_last_error() == WASAPI_ERR_ARG);
    int16_t buf[16];
    assert(wasapi_read(buf, 16) == WASAPI_ERR_NOT_OPEN);
    assert(wasapi_close() == WASAPI_OK);
    assert(wasapi_close() == WASAPI_OK);
}

int main(void) {
    test_ring_wrap_and_overflow();
    test_parse_asbd();
    test_tap_io_proc();
    test_sck_delegate_and_mixing();
    test_contract_errors();
    puts("Native macOS capture tests passed.");
    return 0;
}

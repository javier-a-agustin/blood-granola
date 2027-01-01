// Native Linux capture tests (safe in both headless CI and desktop PipeWire/PulseAudio).
// Includes native/linux_capture.c directly to test ring buffering, clamping, error mapping,
// ABI error paths, and (when a live PulseAudio/PipeWire daemon is reachable) live capture.

#include "../../native/linux_capture.c"

#include <assert.h>
#include <stdio.h>

static void test_ring_and_clamp(void) {
    assert(clamp_i16(0) == 0);
    assert(clamp_i16(32767) == 32767);
    assert(clamp_i16(40000) == 32767);
    assert(clamp_i16(-32768) == -32768);
    assert(clamp_i16(-40000) == -32768);

    Ring r;
    ring_init(&r);
    int16_t in[4] = {10, -20, 30, -40};
    assert(ring_push(&r, in, 4) == 0);
    assert(r.len == 4);

    int16_t out[4] = {0};
    assert(ring_take(&r, out, 2) == 2);
    assert(out[0] == 10 && out[1] == -20);
    assert(r.len == 2);
    assert(ring_take(&r, out, 4) == 2);
    assert(out[0] == 30 && out[1] == -40);
    assert(r.len == 0);

    // Overflow drops oldest samples without exceeding RING_CAP.
    int16_t block[1024];
    for (int i = 0; i < 1024; i++) block[i] = (int16_t)i;
    for (int n = 0; n < (RING_CAP / 1024) + 5; n++) {
        assert(ring_push(&r, block, 1024) == 0);
    }
    assert(r.len == RING_CAP);
    ring_free(&r);
}

static void test_error_mapping_and_api_guards(void) {
    assert(map_pa_open_error(PA_ERR_ACCESS_VAL) == CAP_ERR_DENIED);
    assert(map_pa_open_error(PA_ERR_NOENTITY_VAL) == CAP_ERR_DEVICE);
    assert(map_pa_open_error(PA_ERR_CONNECTIONREFUSED_VAL) == CAP_ERR_DEVICE);
    assert(map_pa_open_error(999) == CAP_ERR_INIT);

    int16_t buf[16];
    assert(wasapi_is_open() == 0);
    assert(wasapi_read(buf, 16) == CAP_ERR_NOT_OPEN);
    assert(wasapi_open(0) == CAP_ERR_ARG);
    assert(wasapi_open(4) == CAP_ERR_ARG);
    assert(wasapi_close() == CAP_OK);
}

static void test_live_capture_if_available(void) {
    int32_t rc = wasapi_open(3);
    if (rc < 0) {
        printf("  live capture skipped (no active PulseAudio/PipeWire daemon: rc=%d)\n", rc);
        return;
    }
    assert(wasapi_is_open() == 1);
    int16_t buf[4096];
    struct timespec ts = {0, 80000000L}; // 80 ms
    int total = 0;
    for (int i = 0; i < 3; i++) {
        nanosleep(&ts, NULL);
        int32_t n = wasapi_read(buf, 4096);
        assert(n >= 0);
        total += n;
    }
    assert(wasapi_close() == CAP_OK);
    assert(wasapi_is_open() == 0);
    printf("  live capture ok (mode=3, rc=%d, samples=%d)\n", rc, total);
}

int main(void) {
    test_ring_and_clamp();
    test_error_mapping_and_api_guards();
    test_live_capture_if_available();
    printf("linux native capture tests: ok\n");
    return 0;
}

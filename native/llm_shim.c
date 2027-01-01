// Starts and stops a local llama-server process for Enhance.
// Windows uses CreateProcess. Other platforms return unsupported.

#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
static PROCESS_INFORMATION g_pi;
static int g_running = 0;
static char g_model[1024];
static int g_port = 0;
#else
static int g_running = 0;
#endif

static void copy_z(char *dst, size_t cap, const uint8_t *src, size_t len) {
    if (cap == 0) return;
    if (len >= cap) len = cap - 1;
    if (src && len) memcpy(dst, src, len);
    dst[len] = 0;
}

#ifdef _WIN32
static void close_handles(void) {
    if (g_pi.hThread) {
        CloseHandle(g_pi.hThread);
        g_pi.hThread = NULL;
    }
    if (g_pi.hProcess) {
        CloseHandle(g_pi.hProcess);
        g_pi.hProcess = NULL;
    }
    g_pi.dwProcessId = 0;
    g_pi.dwThreadId = 0;
}

static int process_alive(void) {
    if (!g_running || !g_pi.hProcess) return 0;
    DWORD code = 0;
    if (!GetExitCodeProcess(g_pi.hProcess, &code)) return 0;
    return code == STILL_ACTIVE;
}

#endif

int32_t llm_stop(void) {
#ifdef _WIN32
    if (g_running && g_pi.hProcess) {
        TerminateProcess(g_pi.hProcess, 0);
        WaitForSingleObject(g_pi.hProcess, 5000);
    }
    close_handles();
    g_running = 0;
    g_model[0] = 0;
    g_port = 0;
    return 0;
#else
    g_running = 0;
    return 0;
#endif
}

int32_t llm_alive(void) {
#ifdef _WIN32
    if (!process_alive()) {
        if (g_running) llm_stop();
        return 0;
    }
    return 1;
#else
    return 0;
#endif
}

int32_t llm_start(const uint8_t *exe, size_t exe_len, const uint8_t *model, size_t model_len, int32_t port) {
#ifdef _WIN32
    char exe_path[1024];
    char model_path[1024];
    char cmd[4096];
    STARTUPINFOA si;

    copy_z(exe_path, sizeof(exe_path), exe, exe_len);
    copy_z(model_path, sizeof(model_path), model, model_len);
    if (!exe_path[0] || !model_path[0] || port <= 0) return -1;
    if (GetFileAttributesA(exe_path) == INVALID_FILE_ATTRIBUTES) return -2;
    if (GetFileAttributesA(model_path) == INVALID_FILE_ATTRIBUTES) return -3;

    if (llm_alive() && strcmp(g_model, model_path) == 0 && g_port == port) return 0;
    llm_stop();

    if (snprintf(cmd, sizeof(cmd),
            "\"%s\" -m \"%s\" -c 8192 --host 127.0.0.1 --port %d --jinja",
            exe_path, model_path, (int)port) < 0) {
        return -4;
    }

    memset(&si, 0, sizeof(si));
    si.cb = sizeof(si);
    memset(&g_pi, 0, sizeof(g_pi));
    if (!CreateProcessA(
            exe_path,
            cmd,
            NULL,
            NULL,
            FALSE,
            CREATE_NO_WINDOW,
            NULL,
            NULL,
            &si,
            &g_pi)) {
        close_handles();
        return -5;
    }
    size_t n = strlen(model_path);
    if (n >= sizeof(g_model)) n = sizeof(g_model) - 1;
    memcpy(g_model, model_path, n);
    g_model[n] = 0;
    g_port = port;
    g_running = 1;
    return 0;
#else
    (void)exe;
    (void)exe_len;
    (void)model;
    (void)model_len;
    (void)port;
    return -10;
#endif
}

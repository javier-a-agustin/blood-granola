// Asks Windows for microphone access before WASAPI capture.
//
// MediaCapture.InitializeAsync is the call that launches the system consent
// prompt for desktop apps. The request runs on a dedicated STA thread so the
// Blood UI apartment is left alone. Loopback capture does not use this path.
//
// Returns 0 when access is allowed, -7 when Windows denies the microphone,
// and other WASAPI-style negatives when the request itself cannot run.

#include <stdint.h>

enum {
    MIC_OK = 0,
    MIC_ERR_COM = -3,
    MIC_ERR_INIT = -5,
    MIC_ERR_DENIED = -7
};

#ifndef _WIN32

int32_t wasapi_request_mic(void) {
    return MIC_OK;
}

#else

#define WIN32_LEAN_AND_MEAN
#include <windows.h>

typedef struct HSTRING__ *HSTRING;
typedef int RO_INIT_TYPE;
typedef struct IInspectable IInspectable;

typedef HRESULT(WINAPI *RoInitializeFn)(RO_INIT_TYPE);
typedef void(WINAPI *RoUninitializeFn)(void);
typedef HRESULT(WINAPI *RoActivateInstanceFn)(HSTRING, IInspectable **);
typedef HRESULT(WINAPI *WindowsCreateStringFn)(const wchar_t *, UINT32, HSTRING *);
typedef HRESULT(WINAPI *WindowsDeleteStringFn)(HSTRING);

static const GUID IID_IMediaCapture = {
    0xc61afbb4, 0xfb10, 0x4a34, {0xac, 0x18, 0xca, 0x80, 0xd9, 0xc8, 0xe7, 0xee}
};
static const GUID IID_IMediaCaptureInitializationSettings = {
    0x9782ba70, 0xea65, 0x4900, {0x93, 0x56, 0x8c, 0xa8, 0x87, 0x72, 0x68, 0x84}
};
static const GUID IID_IAsyncInfo = {
    0x00000036, 0x0000, 0x0000, {0xc0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46}
};
static const GUID IID_IClosable = {
    0x30d5a829, 0x7fa4, 0x4026, {0x83, 0xbb, 0xd7, 0x5b, 0xae, 0x4e, 0xa9, 0x9e}
};

typedef struct Unknown {
    struct UnknownVtbl {
        HRESULT(STDMETHODCALLTYPE *QueryInterface)(void *, REFIID, void **);
        ULONG(STDMETHODCALLTYPE *AddRef)(void *);
        ULONG(STDMETHODCALLTYPE *Release)(void *);
    } *lpVtbl;
} Unknown;

typedef struct Settings {
    struct SettingsVtbl {
        HRESULT(STDMETHODCALLTYPE *QueryInterface)(void *, REFIID, void **);
        ULONG(STDMETHODCALLTYPE *AddRef)(void *);
        ULONG(STDMETHODCALLTYPE *Release)(void *);
        HRESULT(STDMETHODCALLTYPE *GetIids)(void *, ULONG *, IID **);
        HRESULT(STDMETHODCALLTYPE *GetRuntimeClassName)(void *, HSTRING *);
        HRESULT(STDMETHODCALLTYPE *GetTrustLevel)(void *, int *);
        HRESULT(STDMETHODCALLTYPE *put_AudioDeviceId)(void *, HSTRING);
        HRESULT(STDMETHODCALLTYPE *get_AudioDeviceId)(void *, HSTRING *);
        HRESULT(STDMETHODCALLTYPE *put_VideoDeviceId)(void *, HSTRING);
        HRESULT(STDMETHODCALLTYPE *get_VideoDeviceId)(void *, HSTRING *);
        HRESULT(STDMETHODCALLTYPE *put_StreamingCaptureMode)(void *, int);
        HRESULT(STDMETHODCALLTYPE *get_StreamingCaptureMode)(void *, int *);
    } *lpVtbl;
} Settings;

typedef struct Capture {
    struct CaptureVtbl {
        HRESULT(STDMETHODCALLTYPE *QueryInterface)(void *, REFIID, void **);
        ULONG(STDMETHODCALLTYPE *AddRef)(void *);
        ULONG(STDMETHODCALLTYPE *Release)(void *);
        HRESULT(STDMETHODCALLTYPE *GetIids)(void *, ULONG *, IID **);
        HRESULT(STDMETHODCALLTYPE *GetRuntimeClassName)(void *, HSTRING *);
        HRESULT(STDMETHODCALLTYPE *GetTrustLevel)(void *, int *);
        HRESULT(STDMETHODCALLTYPE *InitializeAsync)(void *, void **);
        HRESULT(STDMETHODCALLTYPE *InitializeWithSettingsAsync)(void *, void *, void **);
    } *lpVtbl;
} Capture;

typedef struct AsyncAction {
    struct AsyncActionVtbl {
        HRESULT(STDMETHODCALLTYPE *QueryInterface)(void *, REFIID, void **);
        ULONG(STDMETHODCALLTYPE *AddRef)(void *);
        ULONG(STDMETHODCALLTYPE *Release)(void *);
        HRESULT(STDMETHODCALLTYPE *GetIids)(void *, ULONG *, IID **);
        HRESULT(STDMETHODCALLTYPE *GetRuntimeClassName)(void *, HSTRING *);
        HRESULT(STDMETHODCALLTYPE *GetTrustLevel)(void *, int *);
        HRESULT(STDMETHODCALLTYPE *put_Completed)(void *, void *);
        HRESULT(STDMETHODCALLTYPE *get_Completed)(void *, void **);
        HRESULT(STDMETHODCALLTYPE *GetResults)(void *);
    } *lpVtbl;
} AsyncAction;

typedef struct AsyncInfo {
    struct AsyncInfoVtbl {
        HRESULT(STDMETHODCALLTYPE *QueryInterface)(void *, REFIID, void **);
        ULONG(STDMETHODCALLTYPE *AddRef)(void *);
        ULONG(STDMETHODCALLTYPE *Release)(void *);
        HRESULT(STDMETHODCALLTYPE *GetIids)(void *, ULONG *, IID **);
        HRESULT(STDMETHODCALLTYPE *GetRuntimeClassName)(void *, HSTRING *);
        HRESULT(STDMETHODCALLTYPE *GetTrustLevel)(void *, int *);
        HRESULT(STDMETHODCALLTYPE *get_Id)(void *, UINT32 *);
        HRESULT(STDMETHODCALLTYPE *get_Status)(void *, int *);
        HRESULT(STDMETHODCALLTYPE *get_ErrorCode)(void *, HRESULT *);
        HRESULT(STDMETHODCALLTYPE *Cancel)(void *);
        HRESULT(STDMETHODCALLTYPE *Close)(void *);
    } *lpVtbl;
} AsyncInfo;

typedef struct Closable {
    struct ClosableVtbl {
        HRESULT(STDMETHODCALLTYPE *QueryInterface)(void *, REFIID, void **);
        ULONG(STDMETHODCALLTYPE *AddRef)(void *);
        ULONG(STDMETHODCALLTYPE *Release)(void *);
        HRESULT(STDMETHODCALLTYPE *GetIids)(void *, ULONG *, IID **);
        HRESULT(STDMETHODCALLTYPE *GetRuntimeClassName)(void *, HSTRING *);
        HRESULT(STDMETHODCALLTYPE *GetTrustLevel)(void *, int *);
        HRESULT(STDMETHODCALLTYPE *Close)(void *);
    } *lpVtbl;
} Closable;

static void release_obj(void *obj) {
    if (obj) ((Unknown *)obj)->lpVtbl->Release(obj);
}

static int denied_hr(HRESULT hr) {
    return hr == E_ACCESSDENIED || hr == HRESULT_FROM_WIN32(ERROR_ACCESS_DENIED);
}

static HRESULT wait_action(AsyncAction *action) {
    AsyncInfo *info = NULL;
    HRESULT hr = action->lpVtbl->QueryInterface(action, &IID_IAsyncInfo, (void **)&info);
    if (FAILED(hr) || !info) return FAILED(hr) ? hr : E_FAIL;
    DWORD start = GetTickCount();
    for (;;) {
        int status = 0;
        hr = info->lpVtbl->get_Status(info, &status);
        if (FAILED(hr)) break;
        if (status != 0) {
            if (status == 1) {
                hr = action->lpVtbl->GetResults(action);
            } else {
                HRESULT err = E_FAIL;
                info->lpVtbl->get_ErrorCode(info, &err);
                hr = FAILED(err) ? err : E_FAIL;
            }
            break;
        }
        if (GetTickCount() - start > 120000) {
            info->lpVtbl->Cancel(info);
            hr = HRESULT_FROM_WIN32(ERROR_TIMEOUT);
            break;
        }
        MSG msg;
        while (PeekMessageW(&msg, NULL, 0, 0, PM_REMOVE)) {
            TranslateMessage(&msg);
            DispatchMessageW(&msg);
        }
        Sleep(10);
    }
    info->lpVtbl->Close(info);
    release_obj(info);
    return hr;
}

static int32_t request_on_sta(void) {
    HMODULE combase = LoadLibraryW(L"combase.dll");
    if (!combase) return MIC_ERR_COM;
    RoInitializeFn RoInitialize = (RoInitializeFn)GetProcAddress(combase, "RoInitialize");
    RoUninitializeFn RoUninitialize = (RoUninitializeFn)GetProcAddress(combase, "RoUninitialize");
    RoActivateInstanceFn RoActivateInstance =
        (RoActivateInstanceFn)GetProcAddress(combase, "RoActivateInstance");
    WindowsCreateStringFn WindowsCreateString =
        (WindowsCreateStringFn)GetProcAddress(combase, "WindowsCreateString");
    WindowsDeleteStringFn WindowsDeleteString =
        (WindowsDeleteStringFn)GetProcAddress(combase, "WindowsDeleteString");
    if (!RoInitialize || !RoUninitialize || !RoActivateInstance || !WindowsCreateString ||
        !WindowsDeleteString) {
        return MIC_ERR_COM;
    }

    HRESULT hr = RoInitialize(0); // STA: MediaCapture consent prompt
    int ro_ok = SUCCEEDED(hr) || hr == S_FALSE;
    if (FAILED(hr) && hr != RPC_E_CHANGED_MODE) return MIC_ERR_COM;

    static const wchar_t *settings_id =
        L"Windows.Media.Capture.MediaCaptureInitializationSettings";
    static const wchar_t *capture_id = L"Windows.Media.Capture.MediaCapture";
    HSTRING settings_name = NULL;
    HSTRING capture_name = NULL;
    IInspectable *settings_insp = NULL;
    IInspectable *capture_insp = NULL;
    Settings *settings = NULL;
    Capture *capture = NULL;
    AsyncAction *action = NULL;
    Closable *closable = NULL;
    int32_t rc = MIC_ERR_INIT;

    if (FAILED(WindowsCreateString(settings_id, 56, &settings_name)) ||
        FAILED(WindowsCreateString(capture_id, 34, &capture_name))) {
        rc = MIC_ERR_COM;
        goto done;
    }
    hr = RoActivateInstance(settings_name, &settings_insp);
    if (FAILED(hr) || !settings_insp) goto done;
    hr = ((Unknown *)settings_insp)
             ->lpVtbl->QueryInterface(settings_insp, &IID_IMediaCaptureInitializationSettings,
                                      (void **)&settings);
    if (FAILED(hr) || !settings) goto done;
    // Audio only. The default MediaCapture mode also asks for the camera.
    hr = settings->lpVtbl->put_StreamingCaptureMode(settings, 1);
    if (FAILED(hr)) goto done;

    hr = RoActivateInstance(capture_name, &capture_insp);
    if (FAILED(hr) || !capture_insp) goto done;
    hr = ((Unknown *)capture_insp)
             ->lpVtbl->QueryInterface(capture_insp, &IID_IMediaCapture, (void **)&capture);
    if (FAILED(hr) || !capture) goto done;

    hr = capture->lpVtbl->InitializeWithSettingsAsync(capture, settings, (void **)&action);
    if (FAILED(hr) || !action) {
        rc = denied_hr(hr) ? MIC_ERR_DENIED : MIC_ERR_INIT;
        goto done;
    }
    hr = wait_action(action);
    if (SUCCEEDED(hr)) {
        rc = MIC_OK;
    } else if (denied_hr(hr)) {
        rc = MIC_ERR_DENIED;
    } else {
        rc = MIC_ERR_INIT;
    }

done:
    if (capture &&
        SUCCEEDED(((Unknown *)capture)
                      ->lpVtbl->QueryInterface(capture, &IID_IClosable, (void **)&closable)) &&
        closable) {
        closable->lpVtbl->Close(closable);
        release_obj(closable);
    }
    release_obj(action);
    release_obj(capture);
    release_obj(capture_insp);
    release_obj(settings);
    release_obj(settings_insp);
    if (WindowsDeleteString) {
        WindowsDeleteString(settings_name);
        WindowsDeleteString(capture_name);
    }
    if (ro_ok) RoUninitialize();
    return rc;
}

static DWORD WINAPI request_thread(LPVOID param) {
    int32_t *rc = (int32_t *)param;
    *rc = request_on_sta();
    return 0;
}

int32_t wasapi_request_mic(void) {
    int32_t rc = MIC_ERR_INIT;
    HANDLE thread = CreateThread(NULL, 0, request_thread, &rc, 0, NULL);
    if (!thread) return request_on_sta();
    DWORD wait = WaitForSingleObject(thread, 130000);
    CloseHandle(thread);
    if (wait != WAIT_OBJECT_0) return MIC_ERR_INIT;
    return rc;
}

#endif

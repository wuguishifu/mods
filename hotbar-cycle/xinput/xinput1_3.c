// HotbarCycle XInput wrapper.
//
// Grounded imports XINPUT1_3.dll; this DLL sits next to the game exe, so it loads instead
// of the system one and forwards every call to it. For the configured "next" / "previous"
// buttons it splits taps from holds while the Lua mod says the player is in gameplay:
//
//   press           -> hidden from the game
//   release < TapMax -> a tap: the game never sees it; the tap counter in the
//                       HOTBARCYCLE_TAPS environment variable goes up and the Lua mod
//                       switches the hotbar slot
//   held  >= TapMax -> the game starts seeing the button as pressed, so its own hold
//                       actions (throw, hot pouch) run as normal until release
//
// Steam's overlay detours this DLL's XInputGetState export, so filtering runs from the game's
// import table instead (see PatchImport).
//
// The Lua mod creates ue4ss/Mods/HotbarCycle/gameplay.flag while the player is in
// gameplay. Without that file (menus, build mode, Lua mod not running) every button
// passes straight through.

#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <xinput.h>

typedef DWORD(WINAPI *GetStateFn)(DWORD, XINPUT_STATE *);
typedef DWORD(WINAPI *SetStateFn)(DWORD, XINPUT_VIBRATION *);
typedef DWORD(WINAPI *GetCapabilitiesFn)(DWORD, DWORD, XINPUT_CAPABILITIES *);
typedef void(WINAPI *EnableFn)(BOOL);
typedef DWORD(WINAPI *GetDSoundAudioDeviceGuidsFn)(DWORD, GUID *, GUID *);
typedef DWORD(WINAPI *GetBatteryInformationFn)(DWORD, BYTE, XINPUT_BATTERY_INFORMATION *);
typedef DWORD(WINAPI *GetKeystrokeFn)(DWORD, DWORD, PXINPUT_KEYSTROKE);
typedef DWORD(WINAPI *WaitForGuideButtonFn)(DWORD, DWORD, void *);
typedef DWORD(WINAPI *DwordFn)(DWORD);

static HMODULE g_real;
static GetStateFn p_GetState, p_GetStateEx;
static SetStateFn p_SetState;
static GetCapabilitiesFn p_GetCapabilities;
static EnableFn p_Enable;
static GetDSoundAudioDeviceGuidsFn p_GetDSoundAudioDeviceGuids;
static GetBatteryInformationFn p_GetBatteryInformation;
static GetKeystrokeFn p_GetKeystroke;
static WaitForGuideButtonFn p_WaitForGuideButton;
static DwordFn p_CancelGuideButtonWait, p_PowerOffController;

enum { BTN_NEXT = 0, BTN_PREV = 1, BTN_COUNT = 2 };
enum { ST_IDLE = 0, ST_PENDING, ST_PASSTHROUGH };

static WORD g_mask[BTN_COUNT];
static ULONGLONG g_tapMaxMs = 200;
static int g_state[XUSER_MAX_COUNT][BTN_COUNT];
static ULONGLONG g_pressedAt[XUSER_MAX_COUNT][BTN_COUNT];
static unsigned g_taps[BTN_COUNT];
static SRWLOCK g_lock = SRWLOCK_INIT;
static wchar_t g_flagPath[MAX_PATH];
static wchar_t g_logPath[MAX_PATH];
static BOOL g_debug;
static BOOL g_iatPatched;

// Optional log (Debug=1 in config.ini): ue4ss/Mods/HotbarCycle/hotbarcycle.log
static void Log(const char *fmt, ...)
{
    if (!g_debug) return;
    FILE *f = _wfopen(g_logPath, L"a");
    if (!f) return;
    va_list args;
    va_start(args, fmt);
    fprintf(f, "[%llu] ", GetTickCount64());
    vfprintf(f, fmt, args);
    fputc('\n', f);
    va_end(args);
    fclose(f);
}

static WORD ParseButton(const wchar_t *name)
{
    static const struct { const wchar_t *name; WORD mask; } table[] = {
        {L"RB", XINPUT_GAMEPAD_RIGHT_SHOULDER}, {L"LB", XINPUT_GAMEPAD_LEFT_SHOULDER},
        {L"A", XINPUT_GAMEPAD_A}, {L"B", XINPUT_GAMEPAD_B},
        {L"X", XINPUT_GAMEPAD_X}, {L"Y", XINPUT_GAMEPAD_Y},
        {L"DPadUp", XINPUT_GAMEPAD_DPAD_UP}, {L"DPadDown", XINPUT_GAMEPAD_DPAD_DOWN},
        {L"DPadLeft", XINPUT_GAMEPAD_DPAD_LEFT}, {L"DPadRight", XINPUT_GAMEPAD_DPAD_RIGHT},
        {L"LS", XINPUT_GAMEPAD_LEFT_THUMB}, {L"RS", XINPUT_GAMEPAD_RIGHT_THUMB},
        {L"Start", XINPUT_GAMEPAD_START}, {L"Back", XINPUT_GAMEPAD_BACK},
    };
    for (size_t i = 0; i < sizeof(table) / sizeof(table[0]); i++)
        if (_wcsicmp(name, table[i].name) == 0) return table[i].mask;
    return 0;
}

static void LoadConfig(HMODULE self)
{
    wchar_t dir[MAX_PATH], ini[MAX_PATH], value[64];
    DWORD n = GetModuleFileNameW(self, dir, MAX_PATH);
    if (n == 0 || n >= MAX_PATH) return;
    wchar_t *slash = wcsrchr(dir, L'\\');
    if (slash) *slash = 0;

    swprintf(ini, MAX_PATH, L"%s\\ue4ss\\Mods\\HotbarCycle\\config.ini", dir);
    swprintf(g_flagPath, MAX_PATH, L"%s\\ue4ss\\Mods\\HotbarCycle\\gameplay.flag", dir);
    swprintf(g_logPath, MAX_PATH, L"%s\\ue4ss\\Mods\\HotbarCycle\\hotbarcycle.log", dir);
    DeleteFileW(g_flagPath); // stale from a previous session

    g_debug = GetPrivateProfileIntW(L"HotbarCycle", L"Debug", 0, ini) != 0;
    if (g_debug) DeleteFileW(g_logPath);

    GetPrivateProfileStringW(L"HotbarCycle", L"NextButton", L"RB", value, 64, ini);
    g_mask[BTN_NEXT] = ParseButton(value);
    GetPrivateProfileStringW(L"HotbarCycle", L"PreviousButton", L"LB", value, 64, ini);
    g_mask[BTN_PREV] = ParseButton(value);
    g_tapMaxMs = GetPrivateProfileIntW(L"HotbarCycle", L"TapMaxMs", 200, ini);
}

static void PublishTaps(void)
{
    char buf[32];
    snprintf(buf, sizeof(buf), "%u,%u", g_taps[BTN_NEXT], g_taps[BTN_PREV]);
    _putenv_s("HOTBARCYCLE_TAPS", buf);
}

static void Filter(DWORD user, XINPUT_STATE *s)
{
    if (user >= XUSER_MAX_COUNT) return;
    ULONGLONG now = GetTickCount64();

    AcquireSRWLockExclusive(&g_lock);
    for (int b = 0; b < BTN_COUNT; b++) {
        WORD mask = g_mask[b];
        if (!mask) continue;
        BOOL down = (s->Gamepad.wButtons & mask) != 0;
        int *st = &g_state[user][b];

        switch (*st) {
        case ST_IDLE:
            if (down) {
                BOOL gameplay = GetFileAttributesW(g_flagPath) != INVALID_FILE_ATTRIBUTES;
                *st = gameplay ? ST_PENDING : ST_PASSTHROUGH;
                g_pressedAt[user][b] = now;
                Log("pad %lu button %d down (%s)", user, b, gameplay ? "held back" : "not in gameplay, passed through");
            }
            break;
        case ST_PENDING:
            if (!down) {
                g_taps[b]++;
                PublishTaps();
                *st = ST_IDLE;
                Log("pad %lu button %d tap #%u", user, b, g_taps[b]);
            } else if (now - g_pressedAt[user][b] >= g_tapMaxMs) {
                *st = ST_PASSTHROUGH;
                Log("pad %lu button %d hold, passing to game", user, b);
            }
            break;
        case ST_PASSTHROUGH:
            if (!down) *st = ST_IDLE;
            break;
        }

        if (*st == ST_PENDING) s->Gamepad.wButtons &= (WORD)~mask;
    }
    ReleaseSRWLockExclusive(&g_lock);
}

static BOOL LoadReal(void)
{
    wchar_t path[MAX_PATH];
    UINT n = GetSystemDirectoryW(path, MAX_PATH);
    if (n == 0 || n > MAX_PATH - 20) return FALSE;
    wcscat_s(path, MAX_PATH, L"\\xinput1_3.dll");
    g_real = LoadLibraryW(path);
    if (!g_real) return FALSE;

    p_GetState = (GetStateFn)GetProcAddress(g_real, "XInputGetState");
    p_SetState = (SetStateFn)GetProcAddress(g_real, "XInputSetState");
    p_GetCapabilities = (GetCapabilitiesFn)GetProcAddress(g_real, "XInputGetCapabilities");
    p_Enable = (EnableFn)GetProcAddress(g_real, "XInputEnable");
    p_GetDSoundAudioDeviceGuids = (GetDSoundAudioDeviceGuidsFn)GetProcAddress(g_real, "XInputGetDSoundAudioDeviceGuids");
    p_GetBatteryInformation = (GetBatteryInformationFn)GetProcAddress(g_real, "XInputGetBatteryInformation");
    p_GetKeystroke = (GetKeystrokeFn)GetProcAddress(g_real, "XInputGetKeystroke");
    p_GetStateEx = (GetStateFn)GetProcAddress(g_real, (LPCSTR)100);
    p_WaitForGuideButton = (WaitForGuideButtonFn)GetProcAddress(g_real, (LPCSTR)101);
    p_CancelGuideButtonWait = (DwordFn)GetProcAddress(g_real, (LPCSTR)102);
    p_PowerOffController = (DwordFn)GetProcAddress(g_real, (LPCSTR)103);
    return TRUE;
}

DWORD WINAPI HC_XInputGetState(DWORD user, XINPUT_STATE *state);

// The game calls XInputGetState through its import table. Steam's overlay detours the
// XInputGetState export of whichever xinput module the game loaded (this one), and with that
// detour in place the game would get unfiltered input. So the game's import entry is pointed
// at this function instead: it calls the export (keeping Steam's detour and Steam Input
// working) and then filters the result. Filtering happens only here once patched.
static DWORD WINAPI Filtered_XInputGetState(DWORD user, XINPUT_STATE *state)
{
    GetStateFn exported = (GetStateFn)(void *volatile)HC_XInputGetState;
    DWORD r = exported(user, state);
    if (r == ERROR_SUCCESS && state) Filter(user, state);
    return r;
}

static BOOL PatchImport(HMODULE exe)
{
    BYTE *base = (BYTE *)exe;
    IMAGE_NT_HEADERS *nt = (IMAGE_NT_HEADERS *)(base + ((IMAGE_DOS_HEADER *)base)->e_lfanew);
    IMAGE_DATA_DIRECTORY dir = nt->OptionalHeader.DataDirectory[IMAGE_DIRECTORY_ENTRY_IMPORT];
    if (!dir.VirtualAddress) return FALSE;

    BOOL patched = FALSE;
    for (IMAGE_IMPORT_DESCRIPTOR *d = (IMAGE_IMPORT_DESCRIPTOR *)(base + dir.VirtualAddress); d->Name; d++) {
        if (_stricmp((const char *)(base + d->Name), "xinput1_3.dll") != 0) continue;
        for (IMAGE_THUNK_DATA *t = (IMAGE_THUNK_DATA *)(base + d->FirstThunk); t->u1.Function; t++) {
            if (t->u1.Function != (ULONG_PTR)HC_XInputGetState) continue;
            DWORD old;
            if (!VirtualProtect(&t->u1.Function, sizeof(ULONG_PTR), PAGE_READWRITE, &old)) continue;
            t->u1.Function = (ULONG_PTR)Filtered_XInputGetState;
            VirtualProtect(&t->u1.Function, sizeof(ULONG_PTR), old, &old);
            patched = TRUE;
        }
    }
    return patched;
}

BOOL WINAPI DllMain(HINSTANCE inst, DWORD reason, LPVOID reserved)
{
    (void)reserved;
    if (reason == DLL_PROCESS_ATTACH) {
        DisableThreadLibraryCalls(inst);
        if (!LoadReal()) return FALSE;
        LoadConfig(inst);
        PublishTaps();
        g_iatPatched = PatchImport(GetModuleHandleW(NULL));
        Log("loaded: next=0x%04x prev=0x%04x tapMax=%llums importPatched=%d",
            g_mask[BTN_NEXT], g_mask[BTN_PREV], g_tapMaxMs, g_iatPatched);
    }
    return TRUE;
}

// ---- Exports (ordinals match the system xinput1_3.dll, see xinput1_3.def) ----

__declspec(noinline) DWORD WINAPI HC_XInputGetState(DWORD user, XINPUT_STATE *state)
{
    static volatile LONG retried = 0;
    if (!g_iatPatched && InterlockedExchange(&retried, 1) == 0) {
        g_iatPatched = PatchImport(GetModuleHandleW(NULL));
        Log("import patch retry on first call: %d", g_iatPatched);
    }

    DWORD r = p_GetState ? p_GetState(user, state) : ERROR_DEVICE_NOT_CONNECTED;
    // Fallback if the import table couldn't be patched: filter here instead.
    if (!g_iatPatched && r == ERROR_SUCCESS && state) Filter(user, state);
    return r;
}

DWORD WINAPI HC_XInputGetStateEx(DWORD user, XINPUT_STATE *state)
{
    // Never filtered: Steam's detour may call this while serving XInputGetState, and filtering
    // twice would turn every held-back press into a fake release.
    return p_GetStateEx ? p_GetStateEx(user, state) : (p_GetState ? p_GetState(user, state) : ERROR_DEVICE_NOT_CONNECTED);
}

DWORD WINAPI HC_XInputSetState(DWORD user, XINPUT_VIBRATION *vib)
{
    return p_SetState ? p_SetState(user, vib) : ERROR_DEVICE_NOT_CONNECTED;
}

DWORD WINAPI HC_XInputGetCapabilities(DWORD user, DWORD flags, XINPUT_CAPABILITIES *caps)
{
    return p_GetCapabilities ? p_GetCapabilities(user, flags, caps) : ERROR_DEVICE_NOT_CONNECTED;
}

void WINAPI HC_XInputEnable(BOOL enable)
{
    if (p_Enable) p_Enable(enable);
}

DWORD WINAPI HC_XInputGetDSoundAudioDeviceGuids(DWORD user, GUID *render, GUID *capture)
{
    return p_GetDSoundAudioDeviceGuids ? p_GetDSoundAudioDeviceGuids(user, render, capture) : ERROR_DEVICE_NOT_CONNECTED;
}

DWORD WINAPI HC_XInputGetBatteryInformation(DWORD user, BYTE type, XINPUT_BATTERY_INFORMATION *info)
{
    return p_GetBatteryInformation ? p_GetBatteryInformation(user, type, info) : ERROR_DEVICE_NOT_CONNECTED;
}

DWORD WINAPI HC_XInputGetKeystroke(DWORD user, DWORD reserved, PXINPUT_KEYSTROKE ks)
{
    return p_GetKeystroke ? p_GetKeystroke(user, reserved, ks) : ERROR_DEVICE_NOT_CONNECTED;
}

DWORD WINAPI HC_XInputWaitForGuideButton(DWORD user, DWORD flags, void *overlapped)
{
    return p_WaitForGuideButton ? p_WaitForGuideButton(user, flags, overlapped) : ERROR_DEVICE_NOT_CONNECTED;
}

DWORD WINAPI HC_XInputCancelGuideButtonWait(DWORD user)
{
    return p_CancelGuideButtonWait ? p_CancelGuideButtonWait(user) : ERROR_DEVICE_NOT_CONNECTED;
}

DWORD WINAPI HC_XInputPowerOffController(DWORD user)
{
    return p_PowerOffController ? p_PowerOffController(user) : ERROR_DEVICE_NOT_CONNECTED;
}

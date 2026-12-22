// Complemento x64 de FrostFramework. Ultimate ASI Loader llama a InitializeASI
// fuera de DllMain y antes de que Liquid Engine abra los contenedores.
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <wchar.h>

#include "ModAPI.h"

static wchar_t directory[MAX_PATH];
static FFWindowsHostV1 hosts[16];

static void native_log(const char *text) {
    wchar_t file[MAX_PATH];
    if (!text || swprintf(file, MAX_PATH, L"%ls\\FrostFramework.log", directory)<0) return;
    HANDLE log = CreateFileW(file, FILE_APPEND_DATA, FILE_SHARE_READ | FILE_SHARE_WRITE,
                             NULL, OPEN_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL);
    if (log == INVALID_HANDLE_VALUE) return;
    DWORD size;
    WriteFile(log, text, (DWORD)strnlen(text, 2048), &size, NULL);
    WriteFile(log, "\r\n", 2, &size, NULL);
    CloseHandle(log);
}

// Solo copias privadas autorizadas por nombre y huella en el preparador.
// La DLL puede registrar su interfaz propia. No se suponen offsets del motor.
static BOOL load_mods(const wchar_t *home, DWORD count) {
    wcscpy(directory, home);
    for (DWORD i=0; i<count; i++) {
        wchar_t file[MAX_PATH];
        if (swprintf(file, MAX_PATH, L"%ls\\Active\\Mod-%lu.dll", home, i)<0) return FALSE;
        DWORD attr=GetFileAttributesW(file);
        if (attr==INVALID_FILE_ATTRIBUTES || (attr & (FILE_ATTRIBUTE_DIRECTORY|FILE_ATTRIBUTE_REPARSE_POINT)))
            return FALSE;
        HMODULE mod=LoadLibraryExW(file, NULL, LOAD_LIBRARY_SEARCH_SYSTEM32);
        if (!mod) return FALSE;
        FFWindowsCreateV1 create=(FFWindowsCreateV1)GetProcAddress(mod,"FrostCreateModV1");
        hosts[i]=(FFWindowsHostV1){1,sizeof(FFWindowsHostV1),GetCurrentProcessId(),i,directory,native_log};
        if (!create || !create(&hosts[i])) return FALSE;
        native_log("NATIVE OK");
    }
    return TRUE;
}

static LONG started;

static DWORD prepare(const wchar_t *home) {
    wchar_t python[MAX_PATH], args[160];
    if (swprintf(python, MAX_PATH, L"%ls\\Runtime\\python.exe", home) < 0 ||
        swprintf(args, 160, L"python.exe -I -B -X utf8 Runtime\\runtime.py auto %lu",
                 GetCurrentProcessId()) < 0) return ERROR_BUFFER_OVERFLOW;

    STARTUPINFOW si = {0};
    PROCESS_INFORMATION process = {0};
    si.cb = sizeof(si);
    if (!CreateProcessW(python, args, NULL, NULL, FALSE, CREATE_NO_WINDOW,
                        NULL, home, &si, &process)) return GetLastError();
    CloseHandle(process.hThread);
    DWORD result = WaitForSingleObject(process.hProcess, 90000);
    DWORD code;
    if (result != WAIT_OBJECT_0) {
        code = result == WAIT_TIMEOUT ? ERROR_TIMEOUT : GetLastError();
        // Solo el preparador de este arranque. Active permite recuperar un corte.
        TerminateProcess(process.hProcess, code);
        WaitForSingleObject(process.hProcess, 5000);
    } else if (!GetExitCodeProcess(process.hProcess, &code)) {
        code = GetLastError();
    } else if (code > 100 && code <= 116) {
        code = load_mods(home, code-100) ? 0 : ERROR_DLL_INIT_FAILED;
        if (code) native_log("NATIVE ERROR");
    }
    CloseHandle(process.hProcess);
    return code;
}

__declspec(dllexport) void InitializeASI(void) {
    if (InterlockedExchange(&started, 1)) return;
    wchar_t path[MAX_PATH], home[MAX_PATH], active[MAX_PATH], message[512];
    DWORD n = GetModuleFileNameW(NULL, path, MAX_PATH);
    if (!n || n >= MAX_PATH) return;
    wchar_t *name = wcsrchr(path, L'\\');
    if (!name || _wcsicmp(name + 1, L"Frostpunk.exe")) return;
    *name = 0;
    if (wcslen(path) + 52 >= MAX_PATH) {
        MessageBoxW(NULL, L"Ruta demasiado larga para preparar los mods.", L"FrostFramework", MB_ICONERROR);
        return;
    }
    swprintf(home, MAX_PATH, L"%ls\\FrostFramework", path);
    DWORD code = prepare(home);
    if (!code) return;

    swprintf(active, MAX_PATH, L"%ls\\Active", home);
    DWORD attributes = GetFileAttributesW(active);
    BOOL unsafe = attributes != INVALID_FILE_ATTRIBUTES || GetLastError() != ERROR_FILE_NOT_FOUND;
    swprintf(message, 512, L"Error de preparaci\u00f3n (%lu). Consulta FrostFramework\\FrostFramework.log.\n%ls",
             code, unsafe ? L"Inicio cancelado para proteger la sesi\u00f3n pendiente."
                          : L"Frostpunk continuar\u00e1 sin FrostFramework.");
    MessageBoxW(NULL, message, L"FrostFramework", MB_ICONWARNING | MB_OK);
    if (unsafe) ExitProcess(code);
}

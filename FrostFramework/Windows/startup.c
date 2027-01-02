// Complemento x64 de FrostFramework. Ultimate ASI Loader llama a InitializeASI
// fuera de DllMain y antes de que Liquid Engine abra los contenedores.
#define WIN32_LEAN_AND_MEAN
#include <Python.h>
#include <windows.h>
#include <wchar.h>

#include "ModAPI.h"

static wchar_t directory[MAX_PATH];
static FFWindowsHostV1 hosts[16];
static volatile LONG active_hosts[16];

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
        if (!create) return FALSE;
        InterlockedExchange(&active_hosts[i], 1);
        if (!create(&hosts[i])) {
            InterlockedExchange(&active_hosts[i], 0);
            return FALSE;
        }
        native_log("NATIVE OK");
    }
    return TRUE;
}

static LONG started;
static PyObject *runtime;

// ABI x64 normal de CPython 3.13.12. Las firmas vienen de sus cabeceras.
// Ningún símbolo de Python se resuelve al cargar el ASI.
#define PY_API(X) \
    X(PyPreConfig_InitIsolatedConfig) X(Py_PreInitialize) X(Py_IsInitialized) \
    X(PyConfig_InitIsolatedConfig) X(PyConfig_SetString) X(PyWideStringList_Append) \
    X(Py_InitializeFromConfig) X(PyConfig_Clear) X(PyStatus_Exception) \
    X(PyImport_ImportModule) X(PyObject_CallMethod) X(PyLong_AsLong) X(PyArg_ParseTuple) \
    X(PyErr_GetRaisedException) X(PyObject_Repr) X(PyUnicode_AsUTF8) \
    X(Py_DecRef) X(PyErr_Clear) X(PyEval_SaveThread) X(PyGILState_Ensure) X(PyGILState_Release)
#define DECLARE(name) __typeof__(&name) name;
static struct { PY_API(DECLARE) } py;
#undef DECLARE

static void python_error(const char *where) {
    native_log(where);
    PyObject *error = py.PyErr_GetRaisedException();
    if (error) {
        PyObject *message = py.PyObject_Repr(error);
        if (message) {
            native_log(py.PyUnicode_AsUTF8(message));
            py.Py_DecRef(message);
        }
        py.Py_DecRef(error);
    }
    py.PyErr_Clear();
}

static BOOL failed(PyStatus status) {
    if (!py.PyStatus_Exception(status)) return FALSE;
    native_log("PYTHON ERROR de inicializacion");
    native_log(status.func);
    native_log(status.err_msg);
    return TRUE;
}

static BOOL initialize_python(void) {
    wchar_t root[MAX_PATH], lib[MAX_PATH], dll[MAX_PATH];
    if (swprintf(root, MAX_PATH, L"%ls\\Runtime", directory)<0 ||
        swprintf(lib, MAX_PATH, L"%ls\\Lib", root)<0 ||
        swprintf(dll, MAX_PATH, L"%ls\\python313.dll", root)<0) return FALSE;
    if (GetModuleHandleW(L"python313.dll")) {
        native_log("PYTHON ERROR python313.dll ya cargada por otro componente");
        return FALSE;
    }
    HMODULE module = LoadLibraryExW(dll, NULL, LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR | LOAD_LIBRARY_SEARCH_SYSTEM32);
    if (!module) {
        char message[128];
        snprintf(message, sizeof(message), "PYTHON ERROR python313.dll Win32 %lu", GetLastError());
        native_log(message);
        return FALSE;
    }
#define RESOLVE(name) py.name = (__typeof__(py.name))GetProcAddress(module, #name); \
    if (!py.name) { native_log("PYTHON ERROR falta " #name); return FALSE; }
    PY_API(RESOLVE)
#undef RESOLVE
    if (py.Py_IsInitialized()) return FALSE;
    PyPreConfig pre;
    py.PyPreConfig_InitIsolatedConfig(&pre);
    pre.utf8_mode = 1;
    pre.configure_locale = 0;
    if (failed(py.Py_PreInitialize(&pre))) return FALSE;

    PyConfig config;
    py.PyConfig_InitIsolatedConfig(&config);
    config.write_bytecode = 0;
    config.site_import = 0;
    config.install_signal_handlers = 0;
    config.configure_c_stdio = 0;
    config.module_search_paths_set = 1;
    BOOL ok = !failed(py.PyConfig_SetString(&config, &config.home, root)) &&
              !failed(py.PyWideStringList_Append(&config.module_search_paths, lib)) &&
              !failed(py.PyWideStringList_Append(&config.module_search_paths, root)) &&
              !failed(py.Py_InitializeFromConfig(&config));
    py.PyConfig_Clear(&config);
    return ok;
}

// La tabla global del UCRT del ejecutable se ejecuta en exit(), antes de
// ExitProcess. El atexit local de una DLL MinGW se ejecutaría bajo loader lock.
// Conservar el ASI y el intérprete hasta que Windows desmonte el proceso.
static void __cdecl finish_session(void) {
    if (!runtime) return;
    for (DWORD i=0; i<16; i++) InterlockedExchange(&active_hosts[i], 0);
    PyGILState_STATE state = py.PyGILState_Ensure();
    PyObject *result = py.PyObject_CallMethod(runtime, "on_exit", NULL);
    if (result) py.Py_DecRef(result);
    else python_error("EXIT DEFERRED - se reintentara en el proximo inicio");
    py.PyGILState_Release(state);
}

// Extensión opcional. V1 conserva el tamaño y la disposición de FFWindowsHostV1.
// La ventana llama desde su propio hilo. Solo se usa el contenido ya autorizado.
__declspec(dllexport) BOOL FrostOpenPanelV1(DWORD slot) {
    if (!runtime || slot >= 16) return FALSE;
    PyGILState_STATE state = py.PyGILState_Ensure();
    PyObject *result = py.PyObject_CallMethod(runtime, "open_panel", "k", slot);
    if (result) py.Py_DecRef(result);
    else python_error("PANEL ERROR");
    py.PyGILState_Release(state);
    return result != NULL;
}

// Solo un host ya entregado a una DLL de la sesión puede usar el puente.
// La identidad del emisor evita mezclar respuestas de dos mods cooperantes.
// Los mods nativos son código de confianza en el mismo espacio de direcciones.
__declspec(dllexport) BOOL FrostBridgeV1(const FFWindowsHostV1 *host, DWORD operation,
                                        const char *session, const char *request,
                                        const char *code, FFWindowsBridgeReplyV1 *reply) {
    DWORD slot=0;
    while (slot<16 && host!=&hosts[slot]) slot++;
    if (!runtime || slot==16 || !InterlockedCompareExchange(&active_hosts[slot], 1, 1) ||
        !reply || reply->size!=sizeof(*reply) ||
        operation<FF_BRIDGE_STATUS || operation>FF_BRIDGE_STOP ||
        (session && strnlen(session,37)>36) || (request && strnlen(request,37)>36) ||
        (code && strnlen(code,65537)>65536)) return FALSE;
    PyGILState_STATE state=py.PyGILState_Ensure();
    PyObject *bridge=py.PyImport_ImportModule("bridge_windows");
    PyObject *result=bridge ? py.PyObject_CallMethod(bridge, "dispatch", "kksss", slot, operation,
                                 session ? session : "", request ? request : "", code ? code : "") : NULL;
    const char *status, *sid, *rid, *output, *error;
    BOOL ok=result && py.PyArg_ParseTuple(result, "sssss", &status, &sid, &rid, &output, &error) &&
            strlen(status)<sizeof(reply->status) && strlen(sid)<sizeof(reply->session) &&
            strlen(rid)<sizeof(reply->request) && strlen(output)<sizeof(reply->output) &&
            strlen(error)<sizeof(reply->error);
    if (ok) {
        memcpy(reply->status, status, strlen(status)+1);
        memcpy(reply->session, sid, strlen(sid)+1);
        memcpy(reply->request, rid, strlen(rid)+1);
        memcpy(reply->output, output, strlen(output)+1);
        memcpy(reply->error, error, strlen(error)+1);
    } else {
        // Evitar volcar el código y la salida privada de una orden en el registro.
        py.PyErr_Clear();
        native_log("BRIDGE API FAILED");
    }
    if (result) py.Py_DecRef(result);
    if (bridge) py.Py_DecRef(bridge);
    py.PyGILState_Release(state);
    return ok;
}

static BOOL register_exit(void) {
    typedef int (__cdecl *RegisterExit)(void (__cdecl *)(void));
    HMODULE crt = GetModuleHandleW(L"ucrtbase.dll"), self;
    RegisterExit add = crt ? (RegisterExit)GetProcAddress(crt, "_crt_atexit") : NULL;
    return add && GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_PIN,
                                    (LPCWSTR)&finish_session, &self) && add(finish_session)==0;
}

__declspec(dllexport) void InitializeASI(void) {
    if (InterlockedExchange(&started, 1)) return;
    wchar_t path[MAX_PATH];
    DWORD n = GetModuleFileNameW(NULL, path, MAX_PATH);
    if (!n || n >= MAX_PATH) return;
    wchar_t *name = wcsrchr(path, L'\\');
    if (!name || _wcsicmp(name + 1, L"Frostpunk.exe")) return;
    *name = 0;
    if (swprintf(directory, MAX_PATH, L"%ls\\FrostFramework", path)<0) return;
    if (wcslen(directory)+64 >= MAX_PATH) {
        native_log("AUTO ERROR ruta demasiado larga");
        return;
    }
    if (!initialize_python()) {
        native_log("AUTO ERROR no se pudo iniciar CPython");
        return;
    }
    long count = -1;
    runtime = py.PyImport_ImportModule("runtime");
    if (!runtime) python_error("AUTO ERROR import runtime");
    else {
        PyObject *result = py.PyObject_CallMethod(runtime, "auto", "k", GetCurrentProcessId());
        if (result) {
            count = py.PyLong_AsLong(result);
            py.Py_DecRef(result);
        }
        if (count < 0 || count > 16) python_error("AUTO ERROR runtime.auto");
        else if (!register_exit()) native_log("EXIT DEFERRED - sin callback UCRT, recuperar al proximo inicio");
    }
    py.PyEval_SaveThread();
    if (count > 0 && count <= 16 && !load_mods(directory, (DWORD)count))
        native_log("NATIVE ERROR no se pudo iniciar un complemento");
}

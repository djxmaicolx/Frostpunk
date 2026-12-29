// Banco aislado. Usa el mismo nombre de proceso y la misma dependencia de entrada.
// Nunca se distribuye. El lector comprueba la huella de este banco por separado.
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <stdio.h>
#include <dinput.h>
int main(void) {
    FILETIME now;
    GetSystemTimeAsFileTime(&now);
    IDirectInput8W *device = NULL;
    HRESULT hr = DirectInput8Create(GetModuleHandleW(NULL), DIRECTINPUT_VERSION,
                                   &IID_IDirectInput8W, (void **)&device, NULL);
    if (device) device->lpVtbl->Release(device);
    if (GetFileAttributesW(L"FrostFramework\\Active\\Session.json")==INVALID_FILE_ATTRIBUTES)
        return 3;
    // Esperar al verificador de enlaces antes de cerrar.
    for (unsigned i=0; i<600; ++i) {
        if (GetFileAttributesW(L"verified.flag")!=INVALID_FILE_ATTRIBUTES) break;
        Sleep(50);
    }
    printf("DirectInput 0x%08lx, pid %lu\n", (unsigned long)hr, GetCurrentProcessId());
    // The Steam host uses UCRT. The MinGW test has a separate CRT.
    fflush(stdout);
    HMODULE crt=GetModuleHandleW(L"ucrtbase.dll");
    void (__cdecl *finish)(int) = (void (__cdecl *)(int))GetProcAddress(crt,"exit");
    if (!finish) return 4;
    finish(FAILED(hr) ? 2 : 0);
    return 5;
}

#ifndef FROST_WINDOWS_HOST_H
#define FROST_WINDOWS_HOST_H
#include <windows.h>
#include <stdint.h>
/* DLL x64 de confianza. Inicialización antes de crear la ventana del juego.
   El host vive hasta el fin del proceso. No hay punteros de Liquid Engine. */
typedef struct {
    uint32_t version, size, pid, slot;
    const wchar_t *framework;
    void (*log)(const char *utf8);
} FFWindowsHostV1;
typedef BOOL (*FFWindowsCreateV1)(const FFWindowsHostV1 *host);
#ifdef FROST_MOD_EXPORTS
__declspec(dllexport) BOOL FrostCreateModV1(const FFWindowsHostV1 *host);
#endif
#endif

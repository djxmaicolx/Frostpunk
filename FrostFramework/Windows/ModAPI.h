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
/* Exportación opcional del ASI. Bloquea el hilo de llamada hasta cerrar el panel. */
typedef BOOL (*FFWindowsOpenPanelV1)(DWORD slot);
/* Exportación opcional FrostBridgeV1 del ASI. Usar desde el hilo del mod,
   fuera de DllMain. Pasar el puntero recibido en FrostCreateModV1, sin copiarlo.
   Solo para código de confianza. Ninguna función espera a OnTick.
   STATUS devuelve waiting, ready, connected, pending o stopped.
   PROBE exige la sesión ready. SEND y STOP exigen el ACK de PROBE de este mod.
   POLL exige la sesión y el ID devueltos al enviar. Timeout conserva la petición.
   Poner NULL en campos no aplicables. SEND recibe UTF-8 de hasta 65536 bytes.
   Inicializar size antes de llamar. FALSE indica fallo de interfaz.
   TRUE indica una respuesta válida. Solo status="ack" confirma la operación.
   "error" es un error de la petición. "refused" descarta la llamada.
   "pending" y "timeout" permiten consultar de nuevo sin repetir la orden.
   STOP restaura el callback y cierra el puente para todos los mods. */
enum {
    FF_BRIDGE_STATUS = 1, FF_BRIDGE_PROBE, FF_BRIDGE_SEND, FF_BRIDGE_POLL, FF_BRIDGE_STOP
};
typedef struct {
    uint32_t size;
    char status[16], session[37], request[37];
    char output[65537], error[2049];
} FFWindowsBridgeReplyV1;
typedef BOOL (*FFWindowsBridgeV1)(const FFWindowsHostV1 *host, DWORD operation,
                                  const char *session, const char *request,
                                  const char *code, FFWindowsBridgeReplyV1 *reply);
#ifdef FROST_MOD_EXPORTS
__declspec(dllexport) BOOL FrostCreateModV1(const FFWindowsHostV1 *host);
#endif
#endif

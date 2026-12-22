#define WIN32_LEAN_AND_MEAN
#define FROST_MOD_EXPORTS
#include "ModAPI.h"

BOOL FrostCreateModV1(const FFWindowsHostV1 *host) {
    if (!host || host->version!=1 || host->size!=sizeof(*host) ||
        host->pid!=GetCurrentProcessId() || host->slot || !host->framework) return FALSE;
    host->log("BENCH DLL OK");
    return TRUE;
}

#pragma once
#include <stdint.h>
#include <stddef.h>
#include <string.h>
#include <stdbool.h>

typedef bool (*FFMenuReader)(void *, uintptr_t, void *, size_t);
static uintptr_t FFMenuAddress(uintptr_t address, intptr_t slide)
{
    if (slide >= 0) return address <= UINTPTR_MAX - (uintptr_t)slide ? address + (uintptr_t)slide : 0;
    uintptr_t offset = (uintptr_t)(-(slide + 1)) + 1;
    return address >= offset ? address - offset : 0;
}

static bool FFMenuType(FFMenuReader read, void *ctx, uintptr_t object, intptr_t slide,
                       uintptr_t static_vptr, uintptr_t static_typeinfo)
{
    uintptr_t vptr = 0, header[2] = {0, 0};
    uintptr_t expected = FFMenuAddress(static_vptr, slide);
    return object && expected >= 16 && read(ctx, object, &vptr, sizeof(vptr)) &&
        vptr == expected && read(ctx, vptr - 16, header, sizeof(header)) &&
        header[0] == 0 && header[1] == FFMenuAddress(static_typeinfo, slide);
}


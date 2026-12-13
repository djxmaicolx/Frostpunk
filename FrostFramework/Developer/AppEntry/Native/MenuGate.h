 

#ifndef FF_MENU_GATE_H
#define FF_MENU_GATE_H
#include "ObjectReader.h"
typedef struct {
    uintptr_t game, state, controller, panel, stack;
    int32_t state_index, stack_count;
} FFMenuSnapshot;

static const char *FFMenuReadSnapshot(FFMenuReader read, void *ctx, intptr_t slide, FFMenuSnapshot *out)
{
    memset(out, 0, sizeof(*out));
    uintptr_t game = FFMenuAddress(UINT64_C(0x102dbcc60), slide);
    uintptr_t slot = FFMenuAddress(UINT64_C(0x10174fbc8), slide), pointer = 0;
    if (!game || !slot || !read(ctx, slot, &pointer, 8) || pointer != game) return "GAME_SLOT_NOT_READY";
    if (!FFMenuType(read, ctx, game, slide, 0x101808b28, 0x101808ae0)) return "GAME_TYPE_NOT_READY";
    unsigned char states[0x2c];
    if (!read(ctx, game + 0x410, states, sizeof(states))) return "STATE_ARRAY_UNREADABLE";
    int32_t index = -1; memcpy(&index, states + 0x28, 4);
    if (index < 0 || index >= 5) return "CURRENT_STATE_NOT_READY";
    uintptr_t state = 0; memcpy(&state, states + index * 8, 8);
    if (!FFMenuType(read, ctx, state, slide, 0x10178bc90, 0x10178bd28)) return "CURRENT_STATE_NOT_MAIN_MENU";
    uintptr_t controller = 0;
    if (!read(ctx, state + 0x18, &controller, 8) ||
        !FFMenuType(read, ctx, controller, slide, 0x1017d1308, 0x1017d14a8)) return "MENU_CONTROLLER_NOT_READY";
    uintptr_t panel = 0, stack = 0;
    int32_t count = 0, top = 0, panel_id = 0;
    unsigned char opened = 0;
    if (!read(ctx, controller + 0x70 + 8 * 0x58, &panel, 8) ||
        !FFMenuType(read, ctx, panel, slide, 0x1017f2020, 0x1017f21a8)) return "MAIN_PANEL_NOT_READY";
    if (!read(ctx, panel + 0xc8, &panel_id, 4) || panel_id != 0x58 ||
        !read(ctx, panel + 0x30, &opened, 1) || opened != 1) return "MAIN_PANEL_NOT_OPEN";
    if (!read(ctx, controller + 0x3c8, &stack, 8) ||
        !read(ctx, controller + 0x3d0, &count, 4) || !stack || count < 1 || count > 128)
        return "PANEL_STACK_NOT_READY";
    if (stack > UINTPTR_MAX - (uintptr_t)(count - 1) * 4 ||
        !read(ctx, stack + (uintptr_t)(count - 1) * 4, &top, 4) || top != 0x58)
        return "MAIN_PANEL_NOT_TOP";
     
    unsigned char again[sizeof(states)]; uintptr_t check = 0; int32_t count_again = 0;
    if (!read(ctx, slot, &check, 8) || check != game ||
        !read(ctx, game + 0x410, again, sizeof(again)) || memcmp(states, again, sizeof(states)) ||
        !read(ctx, state + 0x18, &check, 8) || check != controller ||
        !read(ctx, controller + 0x70 + 8 * 0x58, &check, 8) || check != panel ||
        !read(ctx, controller + 0x3c8, &check, 8) || check != stack ||
        !read(ctx, controller + 0x3d0, &count_again, 4) || count_again != count ||
        !read(ctx, stack + (uintptr_t)(count - 1) * 4, &top, 4) || top != 0x58 ||
        !read(ctx, panel + 0x30, &opened, 1) || opened != 1) return "MENU_CHANGED_DURING_READ";
    out->game = game; out->state = state; out->controller = controller;
    out->panel = panel; out->stack = stack; out->state_index = index; out->stack_count = count;
    return NULL;
}
#endif

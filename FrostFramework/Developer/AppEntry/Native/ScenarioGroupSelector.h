 


#ifndef FF_SCENARIO_GROUP_SELECTOR_H
#define FF_SCENARIO_GROUP_SELECTOR_H

#import <Cocoa/Cocoa.h>
#include <CommonCrypto/CommonDigest.h>
#include <libkern/OSCacheControl.h>
#include <mach/mach.h>
#include <mach/mach_vm.h>
#include <pthread.h>
#include <stdarg.h>
#include <stdint.h>
#include <string.h>
#include "ModAPI.h"
#include "ObjectReader.h"

#define FFSG_WIDGET_BOX         "FF_SCENARIO_GROUP_SELECTOR"
#define FFSG_WIDGET_ARROW_LEFT  "FF_GROUP_ARROW_LEFT"
#define FFSG_WIDGET_ARROW_RIGHT "FF_GROUP_ARROW_RIGHT"
#define FFSG_WIDGET_TITLE       "FF_GROUP_TITLE"

#define FFSG_SELECTION_STATE 0
#define FFSG_DETAILS_STATE   1
#define FFSG_USERDATA_LEFT   0x4646474CULL  
#define FFSG_USERDATA_RIGHT  0x46464752ULL  

 


#define FFSG_MENU_CONTROLLER        0x102dbb4a0ULL
#define FFSG_SCENARIOS_CONFIG_PTR   0x10174fbf8ULL
#define FFSG_SCENARIOS_CONFIG_OBJ   0x102dc8878ULL
#define FFSG_SCENARIOS_CONFIG_VPTR  0x1018d8a80ULL
#define FFSG_SCENARIOS_CONFIG_TI    0x1018d8bc0ULL
#define FFSG_MENU_CTRL_VPTR         0x1017d1308ULL
#define FFSG_MENU_CTRL_TI           0x1017d14a8ULL
#define FFSG_SCENARIOS_PANEL_VPTR   0x101882490ULL
#define FFSG_SCENARIOS_PANEL_TI     0x101882618ULL
#define FFSG_UI_TEXT_PARAMS_DEFAULT 0x1015b3264ULL

#define FFSG_PANEL_OPENED_OFFSET    0x30ULL
#define FFSG_PANEL_ROOT_SAFEPTR     0xa8ULL
#define FFSG_PANEL_STATE_OFFSET     0x1a0ULL

#ifndef FFSG_TEST_CONST
#define FFSG_TEST_CONST const
#endif

typedef struct {
    uintptr_t va;
    size_t size;
    const char *sha;
} FFSGCode;

typedef struct {
    char ident[48];
    char label[64];
} FFSGGroup;

typedef struct {
    uint8_t guid[16];
    int groupIndex;
} FFSGScenarioMap;

enum { FFSG_HOOK_GOTO = 0, FFSG_HOOK_CLICK = 1, FFSG_HOOK_COUNT = 2 };

#define FFSG_ARGS uintptr_t a, uintptr_t b, uintptr_t c, uintptr_t d, uintptr_t e, uintptr_t f
#define FFSG_PASS a, b, c, d, e, f
typedef unsigned __int128 FFSGRet;
typedef FFSGRet (*FFSGFn)(FFSG_ARGS);
typedef void (*FFSGClickFn)(uintptr_t, uintptr_t);

typedef enum {
    FFSG_IDLE, FFSG_PREPARED, FFSG_BYTES_WRITTEN, FFSG_RX_RESTORED, FFSG_LIVE,
    FFSG_REMOVING, FFSG_ORIGINAL_WRITTEN, FFSG_ORIGINAL_RX_RESTORED
} FFSGHookState;

typedef struct {
    const char *name;
    uintptr_t va;
    size_t size;
    const char *sha;
    void *repl;
    uint8_t *page;
    void *orig;
    uintptr_t target;
    vm_prot_t originalProtection;
    bool protectionPending;
    uint8_t saved[8];
    uint8_t jump[8];
    FFSGHookState state;
    bool refused;
} FFSGHook;

@interface FFScenarioGroupView : NSView <FFCityMod>
@end

 

static bool ffSGTicking, ffSGLeavePending;
static const FFModHostV1 *ffSGHost;
static NSMutableData *ffSGGroupData, *ffSGMapData, *ffSGFilterData;
static FFSGGroup *ffSGGroups;
static int ffSGGroupCount;
static FFSGScenarioMap *ffSGScenarios;
static int ffSGScenarioCount;

static uintptr_t ffSGMenuPanel, ffSGBoundLeft, ffSGBoundRight;
static int ffSGActiveGroup;
static int32_t ffSGPanelState = -1;
static bool ffSGSyncedOpenPanel;

static __thread unsigned ffSGDepth[FFSG_HOOK_COUNT];

static FFSG_TEST_CONST FFSGCode FFSG_FIND_CHILD = {
    0x100e0f3a0ULL, 112, "c3995ef2b8c738d64cd1a6833ca4b9a922a0e0b3c04c76fcd8ae0b69217a7400"
};
static FFSG_TEST_CONST FFSGCode FFSG_SET_TEXT = {
    0x10101ce30ULL, 96, "13fb457b3c6094afdb190ebd78b68efd9a2a010dc2da4184d6fbf5eba7717920"
};
static FFSG_TEST_CONST FFSGCode FFSG_REGISTER_EVENT = {
    0x100c35fb0ULL, 416, "9661e3a314e01812553b64c76951f9e05e4637b63c87dda4131440b10e556c6b"
};

static FFSGRet ffSGGoTo(FFSG_ARGS);
static void ffSGClick(uintptr_t panel, uintptr_t info);

static FFSGHook ffSGHooks[FFSG_HOOK_COUNT] = {
    [FFSG_HOOK_GOTO] = {
        .name = "FrostpunkUIMainMenuScenariosPanel::GoToState",
        .va = 0x10086caa8ULL,
        .size = 1882,
        .sha = "8c40a70193a261ce4cfaeccd3388adcb25a66cb49c639af22651a5babcb23283",
        .repl = (void *)ffSGGoTo,
    },
    [FFSG_HOOK_CLICK] = {
        .name = "FrostpunkUIMainMenuScenariosPanel::OnScenariosArrowClicked",
        .va = 0x10086c3d0ULL,
        .size = 52,
        .sha = "8c854e6ae7340770bbe5a407cfa1c760d9dfc86534d12368add8ace3473454e4",
        .repl = (void *)ffSGClick,
    },
};

static void ffSGSay(const char *format, ...)
{
    va_list list;
    va_start(list, format);
    fputs("[FFScenarioGroups] ", stderr);
    vfprintf(stderr, format, list);
    fputc('\n', stderr);
    va_end(list);
}

static bool ffSGReadMenu(void *ctx, uintptr_t addr, void *dst, size_t size)
{
    (void)ctx;
    return ffSGHost && ffSGHost->read(addr, dst, size);
}

static bool ffSGPtr(uintptr_t slot, uintptr_t *out)
{
    return ffSGHost && ffSGHost->read(slot, out, 8) && *out && *out < UINTPTR_MAX - 0x1000;
}

static bool ffSGSafePtr(uintptr_t slot, uintptr_t *out)
{
    uintptr_t node = 0;
    return ffSGPtr(slot, &node) && ffSGPtr(node, out);
}

static uintptr_t ffSGAddress(uintptr_t va)
{
    return ffSGHost ? FFMenuAddress(va, ffSGHost->slide) : 0;
}

static bool ffSGRegion(uintptr_t addr, size_t size, vm_prot_t *protection)
{
    uintptr_t cur = addr, end = addr + size;
    if (!addr || !size || end < addr) return false;
    while (cur < end) {
        mach_vm_address_t start = (mach_vm_address_t)cur;
        mach_vm_size_t len = 0;
        vm_region_basic_info_data_64_t info;
        mach_msg_type_number_t count = VM_REGION_BASIC_INFO_COUNT_64;
        mach_port_t obj = MACH_PORT_NULL;
        kern_return_t kr = mach_vm_region(
            mach_task_self(), &start, &len, VM_REGION_BASIC_INFO_64, (vm_region_info_t)&info, &count, &obj
        );
        if (obj != MACH_PORT_NULL) mach_port_deallocate(mach_task_self(), obj);
        if (kr != KERN_SUCCESS || start > cur || !len) return false;
        if (protection) {
            if (end - start > len) return false;
            *protection = info.protection;
            return true;
        }
        if ((info.protection & (VM_PROT_READ | VM_PROT_EXECUTE)) != (VM_PROT_READ | VM_PROT_EXECUTE))
            return false;
        uintptr_t next = (uintptr_t)(start + len);
        if (next <= cur) return false;
        cur = next;
    }
    return true;
}

static bool ffSGVerifyCodeBytes(uintptr_t va, size_t size, const char *sha)
{
    if (!ffSGHost || !va || !size || !sha || size > 4096) return false;
    if (ffSGHost->verifyCode(va, size, sha)) return true;
     
    unsigned char bytes[4096], digest[CC_SHA256_DIGEST_LENGTH];
    char hex[65];
    uintptr_t runtime = ffSGAddress(va);
    if (!runtime || !ffSGRegion(runtime, size, NULL) || !ffSGHost->read(runtime, bytes, size))
        return false;
    CC_SHA256(bytes, (CC_LONG)size, digest);
    for (unsigned j = 0; j < CC_SHA256_DIGEST_LENGTH; j++) snprintf(hex + j * 2, 3, "%02x", digest[j]);
    return !strcmp(hex, sha);
}

static bool ffSGVerifyHelper(const FFSGCode *code)
{
    return ffSGVerifyCodeBytes(code->va, code->size, code->sha);
}

 
static size_t ffSGModrmLength(const uint8_t *p, bool *rip)
{
    uint8_t mod = p[0] >> 6, rm = p[0] & 7;
    size_t n = 1;
    if (mod == 3) return 1;
    if (mod == 0 && rm == 5) { *rip = true; return 5; }
    if (rm == 4) { n++; if (mod == 0 && (p[1] & 7) == 5) n += 4; }
    return n + (mod == 1 ? 1 : mod == 2 ? 4 : 0);
}

static size_t ffSGInstructionLength(const uint8_t *p, size_t *disp)
{
    size_t i = 0, imm = 0;
    bool wide = false, rip = false;
    *disp = 0;
    if ((p[i] & 0xf0) == 0x40) { wide = (p[i] & 8) != 0; i++; }
    uint8_t op = p[i++];
    if ((op >= 0x50 && op <= 0x57) || op == 0x90) return i;
    if (op >= 0xb8 && op <= 0xbf) return i + (wide ? 8 : 4);
    if (op == 0x0f) {
        uint8_t op2 = p[i++];
        if (op2 != 0xaf && op2 != 0xb6 && op2 != 0xb7 && op2 != 0xbe && op2 != 0xbf) return 0;
    } else switch (op) {
        case 0x01: case 0x03: case 0x09: case 0x0b: case 0x21: case 0x23: case 0x29: case 0x2b:
        case 0x31: case 0x33: case 0x38: case 0x39: case 0x3a: case 0x3b: case 0x84: case 0x85:
        case 0x88: case 0x89: case 0x8a: case 0x8b: case 0x8d: break;
        case 0x80: case 0x83: imm = 1; break;
        case 0x81: imm = 4; break;
        case 0xc7:
            if (p[i] & 0x38) return 0;
            imm = 4;
            break;
        default: return 0;
    }
    size_t m = ffSGModrmLength(p + i, &rip);
    if (rip) *disp = i + 1;
    return i + m + imm;
}

#if defined(__x86_64__)
static int32_t ffSGLoad32(const uint8_t *p) { int32_t v; memcpy(&v, p, 4); return v; }
static bool ffSGFits32(int64_t v) { return v >= INT32_MIN && v <= INT32_MAX; }

static bool ffSGProtect(uintptr_t at, size_t n, vm_prot_t prot, kern_return_t *errOut)
{
    uintptr_t mask = (uintptr_t)vm_page_size - 1, page = at & ~mask, end = (at + n + mask) & ~mask;
    kern_return_t kr = mach_vm_protect(mach_task_self(), page, end - page, FALSE, prot);
    if (errOut) *errOut = kr;
    return kr == KERN_SUCCESS;
}

 

static bool ffSGMatches(FFSGHook *h, const uint8_t *expected)
{
    uint8_t actual[8];
    return ffSGHost->read(h->target, actual, sizeof(actual)) &&
        !memcmp(actual, expected, sizeof(actual));
}

static bool ffSGRestoreProtection(FFSGHook *h)
{
    vm_prot_t current;
    if (ffSGRegion(h->target, 8, &current) && current == h->originalProtection) {
        h->protectionPending = false;
        return true;
    }
     
    if (h->protectionPending && ffSGProtect(h->target, 8, h->originalProtection, NULL) &&
        ffSGRegion(h->target, 8, &current) && current == h->originalProtection) {
        h->protectionPending = false;
        return true;
    }
    ffSGSay("%s: restauracion RX pendiente", h->name);
    return false;
}

static bool ffSGWriteCode(FFSGHook *h, bool installing)
{
    const uint8_t *before = installing ? h->saved : h->jump;
    const uint8_t *after = installing ? h->jump : h->saved;
    vm_prot_t writable = h->originalProtection | VM_PROT_WRITE, current;
    if (!ffSGRegion(h->target, 8, &current) ||
        (current != h->originalProtection && (installing || !h->protectionPending || current != writable)) ||
        !ffSGMatches(h, before)) return false;
    if (current != writable) {
        if (!ffSGProtect(h->target, 8, writable, NULL) &&
            !ffSGProtect(h->target, 8, writable | VM_PROT_COPY, NULL)) return false;
        h->protectionPending = true;
    }

    uint64_t expected, desired;
    memcpy(&expected, before, sizeof(expected));
    memcpy(&desired, after, sizeof(desired));
    bool wrote = ffSGRegion(h->target, 8, &current) && current == writable &&
        __atomic_compare_exchange_n((uint64_t *)h->target, &expected, desired, false,
                                    __ATOMIC_SEQ_CST, __ATOMIC_SEQ_CST);
    if (wrote) {
        h->state = installing ? FFSG_BYTES_WRITTEN : FFSG_ORIGINAL_WRITTEN;
        sys_icache_invalidate((void *)h->target, 8);
    }
    if (!ffSGRestoreProtection(h) || !wrote) return false;
    h->state = installing ? FFSG_RX_RESTORED : FFSG_ORIGINAL_RX_RESTORED;
    return ffSGMatches(h, after);
}

static bool ffSGVerifyInstalled(void)
{
    for (int i = 0; i < FFSG_HOOK_COUNT; i++) {
        FFSGHook *h = &ffSGHooks[i];
        vm_prot_t current;
        if (h->state != FFSG_LIVE || !ffSGRegion(h->target, 8, &current) ||
            current != h->originalProtection || !ffSGMatches(h, h->jump)) return false;
    }
    return true;
}

static bool ffSGRefuse(FFSGHook *h, const char *reason, bool permanent)
{
    if (permanent) h->refused = true;
    ffSGSay("%s no instalado: %s", h->name, reason);
    return false;
}

static bool ffSGNearPage(FFSGHook *h, uintptr_t target)
{
    uintptr_t aligned = target & ~(uintptr_t)0xffff;
    for (uintptr_t distance = 0x10000; !h->page && distance < 0x7fe00000; distance += 0x10000)
        for (int side = 0; side < 2 && !h->page; side++) {
            if (side && aligned < distance + 0x100000000ULL) continue;
            mach_vm_address_t at = side ? aligned - distance : aligned + distance;
            if (mach_vm_allocate(mach_task_self(), &at, vm_page_size, VM_FLAGS_FIXED) == KERN_SUCCESS)
                h->page = (uint8_t *)at;
        }
    return h->page != NULL;
}

static void ffSGAbsoluteJump(uint8_t *at, uintptr_t to)
{
    at[0] = 0xff; at[1] = 0x25; memset(at + 2, 0, 4); memcpy(at + 6, &to, 8);
}

static bool ffSGInstallHook(int index)
{
    FFSGHook *h = &ffSGHooks[index];
    if (h->state != FFSG_IDLE) return false;
    if (h->refused || !h->va || !h->size || !h->sha) return false;
    uintptr_t target = ffSGAddress(h->va);
    vm_prot_t protection;
    uint8_t code[16] = {0};
    if (!target || (target & 7) || !__atomic_always_lock_free(8, 0) || h->size < 8 ||
        !ffSGRegion(target, 8, &protection) || protection != (VM_PROT_READ | VM_PROT_EXECUTE) ||
        !ffSGHost->read(target, code, 8))
        return ffSGRefuse(h, "destino no atomico o sin RX", true);
     
    if (!ffSGVerifyCodeBytes(h->va, h->size, h->sha)) return ffSGRefuse(h, "verifyCode", true);
    if (h->orig && (target != h->target || memcmp(code, h->saved, 8)))
        return ffSGRefuse(h, "cambio de destino", true);
    size_t n = 0, count = 0, starts[4], disps[4];
    while (n < 5) {
        size_t disp = 0, length = ffSGInstructionLength(code + n, &disp);
        if (!length || count == 4 || n + length > sizeof(h->saved) || n + length > h->size)
            return ffSGRefuse(h, "prologo no reubicable", true);
        starts[count] = n; disps[count++] = disp; n += length;
    }
    if (!h->orig) {
        if (!ffSGNearPage(h, target)) return ffSGRefuse(h, "sin pagina cercana", false);
        uint8_t *relay = h->page, *trampoline = h->page + 16;
        ffSGAbsoluteJump(relay, (uintptr_t)h->repl);
        memcpy(trampoline, code, n);
        for (size_t k = 0; k < count; k++) if (disps[k]) {
            uint8_t *field = trampoline + starts[k] + disps[k];
            int64_t moved = (int64_t)ffSGLoad32(field) + (int64_t)target - (int64_t)(uintptr_t)trampoline;
            if (!ffSGFits32(moved)) return ffSGRefuse(h, "RIP fuera de rango", true);
            int32_t value = (int32_t)moved;
            memcpy(field, &value, 4);
        }
        ffSGAbsoluteJump(trampoline + n, target + n);
        sys_icache_invalidate(h->page, vm_page_size);
        if (!ffSGProtect((uintptr_t)h->page, vm_page_size, VM_PROT_READ | VM_PROT_EXECUTE, NULL))
            return ffSGRefuse(h, "proteccion", false);
        h->target = target;
        memcpy(h->saved, code, 8);
        __atomic_store_n(&h->orig, trampoline, __ATOMIC_RELEASE);
    }
    int64_t relative = (int64_t)(uintptr_t)h->page - (int64_t)(target + 5);
    if (!ffSGFits32(relative)) return ffSGRefuse(h, "rele fuera de rango", true);
    int32_t rel = (int32_t)relative;
    memcpy(h->jump, h->saved, 8);
    h->jump[0] = 0xe9; memcpy(h->jump + 1, &rel, 4); memset(h->jump + 5, 0x90, n - 5);
    h->originalProtection = protection;
    h->state = FFSG_PREPARED;
    if (!ffSGWriteCode(h, true)) return ffSGRefuse(h, "escritura o verificacion RX", false);
    h->state = FFSG_LIVE;
    ffSGSay("%s instalado (%zu B)", h->name, n);
    return true;
}

static bool ffSGRemoveHook(int index)
{
    FFSGHook *h = &ffSGHooks[index];
    if (h->state == FFSG_IDLE) return true;

     

    if (h->state == FFSG_BYTES_WRITTEN || h->state == FFSG_RX_RESTORED ||
        h->state == FFSG_LIVE || h->state == FFSG_REMOVING) {
        h->state = FFSG_REMOVING;
        if (ffSGMatches(h, h->saved)) {
            h->state = FFSG_ORIGINAL_WRITTEN;
        } else if (!ffSGWriteCode(h, false)) {
            ffSGRestoreProtection(h);
            ffSGSay("%s: retirada pendiente; comprobar bytes y permisos", h->name);
            return false;
        }
    }
    if (!ffSGRestoreProtection(h)) return false;
    h->state = FFSG_ORIGINAL_RX_RESTORED;
    if (!ffSGMatches(h, h->saved)) {
        ffSGSay("%s: original sin verificar; no se marca retirado", h->name);
        return false;
    }
    h->state = FFSG_IDLE;
    ffSGSay("%s restaurado", h->name);
    return true;
}
#else
static bool ffSGVerifyInstalled(void) { return false; }
static bool ffSGInstallHook(int index) { (void)index; (void)ffSGInstructionLength; return false; }
static bool ffSGRemoveHook(int index) { (void)index; return true; }
#endif

static bool ffSGHasExtraCampaignsConfigured(void)
{
    return ffSGGroupCount >= 2 && ffSGScenarioCount >= 1;
}

static bool ffSGConfigArray(uintptr_t *config, uintptr_t *entries, int32_t *count)
{
    return ffSGPtr(ffSGAddress(FFSG_SCENARIOS_CONFIG_PTR), config) &&
        *config == ffSGAddress(FFSG_SCENARIOS_CONFIG_OBJ) &&
        FFMenuType(ffSGReadMenu, NULL, *config, ffSGHost->slide, FFSG_SCENARIOS_CONFIG_VPTR, FFSG_SCENARIOS_CONFIG_TI) &&
        ffSGPtr(*config + 0x88, entries) &&
        ffSGHost->read(*config + 0x90, count, 4) &&
        *count > 0 && (size_t)*count <= NSProcessInfo.processInfo.physicalMemory / (512 * sizeof(uintptr_t));
}

static int ffSGEntryGroup(uintptr_t entry)
{
    uint8_t guid[16];
    if (!entry || !ffSGHost->read(entry + 0x08, guid, 16)) return -1;
    for (int i = 0; i < ffSGScenarioCount; i++) {
        if (!memcmp(guid, ffSGScenarios[i].guid, 16))
            return ffSGScenarios[i].groupIndex;
    }
    return 0;
}

static bool ffSGGroupCounts(int *countsOut, int32_t *totalOut, int *extraTotalOut)
{
    uintptr_t config = 0, entries = 0;
    int32_t count = 0;
    int extraTotal = 0;
    if (!countsOut) return false;
    memset(countsOut, 0, sizeof(int) * (size_t)ffSGGroupCount);
    if (totalOut) *totalOut = 0;
    if (extraTotalOut) *extraTotalOut = 0;
    if (!ffSGHasExtraCampaignsConfigured() || !ffSGConfigArray(&config, &entries, &count))
        return false;
    for (int32_t i = 0; i < count; i++) {
        uintptr_t entry = 0;
        if (!ffSGPtr(entries + 8 * (size_t)i, &entry)) return false;
        int g = ffSGEntryGroup(entry);
        if (g < 0 || g >= ffSGGroupCount) return false;
        countsOut[g]++;
        if (g > 0) extraTotal++;
    }
    if (totalOut) *totalOut = count;
    if (extraTotalOut) *extraTotalOut = extraTotal;
    return extraTotal > 0;
}

static bool ffSGSelectorReady(void)
{
    static bool verified, reportedFail;
    if (verified) return true;
    bool okFind = ffSGVerifyHelper(&FFSG_FIND_CHILD);
    bool okText = ffSGVerifyHelper(&FFSG_SET_TEXT);
    bool okReg = ffSGVerifyHelper(&FFSG_REGISTER_EVENT);
    verified = okFind && okText && okReg;
    if (!verified && !reportedFail) {
        ffSGSay("selectorReady=0 (find=%d text=%d reg=%d)", okFind, okText, okReg);
        reportedFail = true;
    }
    return verified;
}

static uintptr_t ffSGChildWidget(uintptr_t root, const char *name)
{
    uintptr_t (*findFn)(uintptr_t, const char *const *) = (void *)ffSGAddress(FFSG_FIND_CHILD.va);
    return root ? findFn(root, &name) : 0;
}

static bool ffSGIsScenariosPanel(uintptr_t candidate);

static uintptr_t ffSGSelectorWidget(uintptr_t panel, const char *name)
{
    uintptr_t root = 0;
    if (!ffSGIsScenariosPanel(panel) || !ffSGSafePtr(panel + FFSG_PANEL_ROOT_SAFEPTR, &root)) return 0;
    uintptr_t box = ffSGChildWidget(root, FFSG_WIDGET_BOX);
    return name ? ffSGChildWidget(box, name) : box;
}

static void ffSGBindArrows(uintptr_t panel)
{
    typedef void (*FFRegisterEventFn)(uintptr_t, uintptr_t, uintptr_t, uintptr_t, int32_t, uint64_t, uint32_t);
    FFRegisterEventFn reg = (FFRegisterEventFn)ffSGAddress(FFSG_REGISTER_EVENT.va);
    uintptr_t handler = ffSGAddress(ffSGHooks[FFSG_HOOK_CLICK].va);
    uintptr_t box = ffSGSelectorWidget(panel, NULL);
    uintptr_t left = box ? ffSGChildWidget(box, FFSG_WIDGET_ARROW_LEFT) : 0;
    uintptr_t right = box ? ffSGChildWidget(box, FFSG_WIDGET_ARROW_RIGHT) : 0;
    if (!ffSGIsScenariosPanel(panel) || !box || !left || !right) return;
    if (left != ffSGBoundLeft) {
        reg(left, panel, handler, 0, 0, FFSG_USERDATA_LEFT, 1);
        if (!ffSGIsScenariosPanel(panel)) return;
        ffSGBoundLeft = left;
    }
    if (right != ffSGBoundRight) {
        reg(right, panel, handler, 0, 0, FFSG_USERDATA_RIGHT, 1);
        if (ffSGIsScenariosPanel(panel)) ffSGBoundRight = right;
    }
}

static void ffSGUpdateTitle(uintptr_t panel)
{
    if (ffSGActiveGroup < 0 || ffSGActiveGroup >= ffSGGroupCount) return;
    void (*setText)(uintptr_t, const char *, const void *) = (void *)ffSGAddress(FFSG_SET_TEXT.va);
    uintptr_t title = ffSGSelectorWidget(panel, FFSG_WIDGET_TITLE);
    if (title && ffSGIsScenariosPanel(panel))
        setText(title, ffSGGroups[ffSGActiveGroup].label, (const void *)ffSGAddress(FFSG_UI_TEXT_PARAMS_DEFAULT));
}

static bool ffSGMenuPanelLookup(uintptr_t *panel)
{
    uintptr_t weak = 0, controller = 0;
    return ffSGPtr(ffSGAddress(FFSG_MENU_CONTROLLER), &weak) &&
        ffSGPtr(weak, &controller) &&
        FFMenuType(ffSGReadMenu, NULL, controller, ffSGHost->slide, FFSG_MENU_CTRL_VPTR, FFSG_MENU_CTRL_TI) &&
        ffSGPtr(controller + 0x70 + 8 * 0x5b, panel);
}

static void ffSGSetPanel(uintptr_t panel)
{
    if (!panel || panel != ffSGMenuPanel) {
        ffSGMenuPanel = panel;
        ffSGBoundLeft = ffSGBoundRight = 0;
        ffSGSyncedOpenPanel = false;
        ffSGPanelState = -1;
    }
}

static uintptr_t ffSGCurrentPanel(void)
{
    uintptr_t panel = 0, root = 0;
    uint8_t opened = 0;
    if (!ffSGMenuPanelLookup(&panel) ||
        !FFMenuType(ffSGReadMenu, NULL, panel, ffSGHost->slide, FFSG_SCENARIOS_PANEL_VPTR, FFSG_SCENARIOS_PANEL_TI) ||
        !ffSGHost->read(panel + FFSG_PANEL_OPENED_OFFSET, &opened, 1) || opened != 1 ||
        !ffSGSafePtr(panel + FFSG_PANEL_ROOT_SAFEPTR, &root)) panel = 0;
    ffSGSetPanel(panel);
    return panel;
}

static bool ffSGIsScenariosPanel(uintptr_t candidate)
{
    return ffSGCurrentPanel() == candidate && candidate != 0;
}

 

typedef unsigned __int128 FFSGPair;
static bool ffSGReplacePair(uintptr_t config, uintptr_t entries, int32_t count,
                            uintptr_t replacement, int32_t length, bool restoring)
{
    FFSGPair *slot = (FFSGPair *)(config + 0x88);
    if (((uintptr_t)slot & 15) || !__atomic_always_lock_free(16, 0)) return false;
    if (!restoring) {
        vm_prot_t prot;
        if (!ffSGRegion((uintptr_t)slot, sizeof(*slot), &prot) ||
            (prot & (VM_PROT_READ | VM_PROT_WRITE)) != (VM_PROT_READ | VM_PROT_WRITE)) return false;
    }
    FFSGPair old = __atomic_load_n(slot, __ATOMIC_SEQ_CST);
    const FFSGPair mask = ((FFSGPair)1 << 96) - 1;
    do {
        if (!restoring && ((uintptr_t)old != entries || (int32_t)(old >> 64) != count)) return false;
        FFSGPair next = (old & ~mask) | replacement | ((FFSGPair)(uint32_t)length << 64);
        if (__atomic_compare_exchange_n(slot, &old, next, false, __ATOMIC_SEQ_CST, __ATOMIC_SEQ_CST))
            return true;
    } while (true);
}

static bool ffSGSwapConfig(uintptr_t *config, uintptr_t *entries, int32_t *count,
                           int32_t *keptOut, int32_t *enabledOut)
{
    __attribute__((objc_precise_lifetime)) NSMutableData *storage = [NSMutableData dataWithLength:(NSUInteger)ffSGGroupCount * sizeof(int)];
    int *counts = storage.mutableBytes;
    int extraTotal = 0;
    int32_t kept = 0, enabled = 0;
    if (keptOut) *keptOut = 0;
    if (enabledOut) *enabledOut = 0;
    if (!ffSGGroupCounts(counts, NULL, &extraTotal) || !ffSGConfigArray(config, entries, count))
        return false;
    if (*entries == (uintptr_t)ffSGFilterData.mutableBytes) return false;
    ffSGFilterData = [NSMutableData dataWithLength:(NSUInteger)*count * sizeof(uintptr_t)];
    uintptr_t *ffSGFiltered = ffSGFilterData.mutableBytes;
    if (!ffSGFiltered) return false;
    if (ffSGActiveGroup < 0 || ffSGActiveGroup >= ffSGGroupCount || counts[ffSGActiveGroup] == 0) {
        for (int g = 0; g < ffSGGroupCount; g++) {
            if (counts[g] > 0) { ffSGActiveGroup = g; break; }
        }
    }
    for (int32_t i = 0; i < *count; i++) {
        uintptr_t entry = 0;
        if (!ffSGPtr(*entries + 8 * (size_t)i, &entry)) return false;
        if (ffSGEntryGroup(entry) == ffSGActiveGroup) {
            ffSGFiltered[kept++] = entry;
            uint8_t isEnabled = 0;
            if (ffSGHost->read(entry + 0x18, &isEnabled, 1) && isEnabled) enabled++;
        }
    }
    if (!kept || kept == *count) return false;
    if (keptOut) *keptOut = kept;
    if (enabledOut) *enabledOut = enabled;
    return ffSGReplacePair(*config, *entries, *count, (uintptr_t)ffSGFiltered, kept, false);
}

static void ffSGRestoreConfig(uintptr_t config, uintptr_t entries, int32_t count)
{
    (void)ffSGReplacePair(config, 0, 0, entries, count, true);
}

static bool ffSGLive(void)
{
    return ffSGHooks[FFSG_HOOK_GOTO].state == FFSG_LIVE &&
           ffSGHooks[FFSG_HOOK_CLICK].state == FFSG_LIVE;
}

static void ffSGLeaveMenu(void);

static void ffSGEndCallback(int index)
{
    ffSGDepth[index]--;
    if (ffSGLeavePending && !ffSGDepth[0] && !ffSGDepth[1]) ffSGLeaveMenu();
}

static FFSGRet ffSGGoTo(FFSG_ARGS)
{
    FFSGFn original = (FFSGFn)__atomic_load_n(&ffSGHooks[FFSG_HOOK_GOTO].orig, __ATOMIC_ACQUIRE);
    if (!pthread_main_np() || ffSGDepth[FFSG_HOOK_GOTO]) return original(FFSG_PASS);
    @synchronized (FFScenarioGroupView.class) {
        if (!ffSGLive() || ffSGLeavePending || !ffSGHasExtraCampaignsConfigured())
            return original(FFSG_PASS);
        ffSGDepth[FFSG_HOOK_GOTO]++;
        @try {
            if (!ffSGIsScenariosPanel(a)) return original(FFSG_PASS);
            int32_t state = (int32_t)b;
            bool selection = state == FFSG_SELECTION_STATE;
            uintptr_t config = 0, entries = 0;
            int32_t count = 0, kept = 0, enabled = 0;
            bool swapped = false;
            FFSGRet result;
            @try {
                if (selection || state == FFSG_DETAILS_STATE)
                    swapped = ffSGSwapConfig(&config, &entries, &count, &kept, &enabled);
                if (selection && swapped)
                    ffSGSay("GoToState(0) grupo=%d (%s): %d->%d entradas (%d habilitadas)",
                            ffSGActiveGroup, ffSGGroups[ffSGActiveGroup].label, count, kept, enabled);
                result = original(FFSG_PASS);
            } @finally {
                if (swapped) ffSGRestoreConfig(config, entries, count);
            }
            if (!ffSGLeavePending && ffSGIsScenariosPanel(a)) {
                ffSGPanelState = state;
                if (selection && swapped) {
                    ffSGBindArrows(a);
                    if (ffSGIsScenariosPanel(a)) ffSGUpdateTitle(a);
                }
            }
            return result;
        } @finally {
            ffSGEndCallback(FFSG_HOOK_GOTO);
        }
    }
}

static bool ffSGHandleClick(uintptr_t panel, uintptr_t info)
{
    uintptr_t button = 0;
    uint64_t userData = 0;
    int32_t curState = -1;
    if (info && ffSGHasExtraCampaignsConfigured() && ffSGIsScenariosPanel(panel) &&
        ffSGHost->read(panel + FFSG_PANEL_STATE_OFFSET, &curState, 4) && curState == FFSG_SELECTION_STATE) {
        bool hasButton = ffSGSafePtr(info + 0x08, &button);
        bool hasUser = ffSGHost->read(info + 0x18, &userData, 8);
        uintptr_t left = hasButton ? ffSGSelectorWidget(panel, FFSG_WIDGET_ARROW_LEFT) : 0;
        uintptr_t right = hasButton ? ffSGSelectorWidget(panel, FFSG_WIDGET_ARROW_RIGHT) : 0;
        int step = 0;
        if ((hasButton && left && button == left) || (hasUser && userData == FFSG_USERDATA_LEFT)) step = -1;
        else if ((hasButton && right && button == right) || (hasUser && userData == FFSG_USERDATA_RIGHT)) step = 1;
        if (step) {
            __attribute__((objc_precise_lifetime)) NSMutableData *storage = [NSMutableData dataWithLength:(NSUInteger)ffSGGroupCount * sizeof(int)];
            int *counts = storage.mutableBytes;
            int extraTotal = 0;
            if (ffSGGroupCounts(counts, NULL, &extraTotal) && extraTotal > 0 && ffSGIsScenariosPanel(panel)) {
                int candidate = ffSGActiveGroup;
                for (int tries = 0; tries < ffSGGroupCount; tries++) {
                    candidate = (candidate + step + ffSGGroupCount) % ffSGGroupCount;
                    if (counts[candidate] > 0) {
                        ffSGActiveGroup = candidate;
                        break;
                    }
                }
                ffSGSay("Selector grupo -> %d (%s)", ffSGActiveGroup, ffSGGroups[ffSGActiveGroup].label);
                ffSGGoTo(panel, FFSG_SELECTION_STATE, 0, 0, 0, 0);
            }
            return true;
        }
    }
    return false;
}

static void ffSGClick(uintptr_t panel, uintptr_t info)
{
    FFSGClickFn original = (FFSGClickFn)__atomic_load_n(&ffSGHooks[FFSG_HOOK_CLICK].orig, __ATOMIC_ACQUIRE);
    if (!pthread_main_np() || ffSGDepth[FFSG_HOOK_CLICK] || ffSGDepth[FFSG_HOOK_GOTO]) {
        original(panel, info);
        return;
    }
    @synchronized (FFScenarioGroupView.class) {
        ffSGDepth[FFSG_HOOK_CLICK]++;
        @try {
            if (!ffSGLive() || ffSGLeavePending || !ffSGHandleClick(panel, info)) original(panel, info);
        } @finally {
            ffSGEndCallback(FFSG_HOOK_CLICK);
        }
    }
}

#ifdef FF_SCENARIO_GROUP_STANDALONE_TEST
#define ffSGReport(status, reason) ((void)0)
#endif

static bool ffSGRemoveBoth(void)
{
    bool click = ffSGRemoveHook(FFSG_HOOK_CLICK);
    bool goTo = ffSGRemoveHook(FFSG_HOOK_GOTO);
    if (!click || !goTo) {
        ffSGReport(@"BLOCKED", @"SCENARIO_GROUPS_RECOVERY_PENDING");
        return false;
    }
    return true;
}

static void ffSGLeaveMenu(void)
{
    if (!pthread_main_np()) return;
    @synchronized (FFScenarioGroupView.class) {
        if (ffSGDepth[0] || ffSGDepth[1]) {
            ffSGLeavePending = true;
            return;
        }
        ffSGLeavePending = false;
        if (ffSGRemoveBoth() && ffSGHost && ffSGHasExtraCampaignsConfigured())
            ffSGReport(@"CONFIGURED", @"SCENARIO_GROUPS_WAITING_FOR_MENU");
        ffSGSetPanel(0);
        ffSGActiveGroup = 0;
    }
}

static void ffSGSyncOpenPanel(uintptr_t panel)
{
    if (!panel || !ffSGLive()) return;
    int32_t state = -1;
    if (!ffSGHost->read(panel + FFSG_PANEL_STATE_OFFSET, &state, 4)) {
        ffSGSetPanel(0);
        return;
    }
    if (state != FFSG_SELECTION_STATE) {
        ffSGSyncedOpenPanel = false;
        return;
    }
    if ((ffSGPanelState == FFSG_SELECTION_STATE && ffSGBoundLeft && ffSGBoundRight) || ffSGSyncedOpenPanel)
        return;
    ffSGSyncedOpenPanel = true;
    ffSGGoTo(panel, FFSG_SELECTION_STATE, 0, 0, 0, 0);
}

static void ffSGMenuTick(void)
{
    if (!pthread_main_np()) return;
    @synchronized (FFScenarioGroupView.class) {
        if (!ffSGHost || ffSGTicking || ffSGDepth[0] || ffSGDepth[1]) return;
        ffSGTicking = true;
        @try {
            if (!ffSGHasExtraCampaignsConfigured()) {
                ffSGRemoveBoth();
                return;
            }
            if (!ffSGSelectorReady()) {
                if (ffSGRemoveBoth()) ffSGReport(@"BLOCKED", @"SCENARIO_GROUPS_HELPERS");
                ffSGSetPanel(0);
                return;
            }
            bool installing = !ffSGLive();
            if (installing) {
                if (!ffSGRemoveBoth()) return;
                if (ffSGHost->guard(NO)) {
                    ffSGReport(@"CONFIGURED", @"SCENARIO_GROUPS_GUARD");
                    return;
                }
                if (!ffSGInstallHook(FFSG_HOOK_GOTO) || !ffSGInstallHook(FFSG_HOOK_CLICK)) {
                    if (ffSGRemoveBoth()) ffSGReport(@"BLOCKED", @"SCENARIO_GROUPS_INSTALL_FAILED");
                    return;
                }
            }
            if (!ffSGVerifyInstalled()) {
                if (ffSGRemoveBoth()) ffSGReport(@"BLOCKED", @"SCENARIO_GROUPS_VERIFY_FAILED");
                ffSGSetPanel(0);
                return;
            }
            if (installing) ffSGReport(@"LOADED", @"LIVE");
            ffSGSyncOpenPanel(ffSGCurrentPanel());
        } @finally {
            ffSGTicking = false;
        }
    }
}

static bool ffSGParseHexGuid(NSString *hex, uint8_t out[16])
{
    if (![hex isKindOfClass:NSString.class] || hex.length != 32) return false;
    const char *s = hex.UTF8String;
    if (!s) return false;
    for (int i = 0; i < 16; i++) {
        unsigned v = 0;
        for (int nib = 0; nib < 2; nib++) {
            char c = s[i * 2 + nib];
            unsigned d;
            if (c >= '0' && c <= '9') d = (unsigned)(c - '0');
            else if (c >= 'a' && c <= 'f') d = (unsigned)(c - 'a' + 10);
            else if (c >= 'A' && c <= 'F') d = (unsigned)(c - 'A' + 10);
            else return false;
            v = (v << 4) | d;
        }
        out[i] = (uint8_t)v;
    }
    return memcmp(out, (const uint8_t[16]){0}, 16) != 0;
}

static void ffSGResetManifest(void)
{
    ffSGLeaveMenu();
    if (ffSGHooks[0].state != FFSG_IDLE || ffSGHooks[1].state != FFSG_IDLE) return;
    ffSGGroups = NULL;
    ffSGScenarios = NULL;
    ffSGGroupData = ffSGMapData = nil;
    ffSGGroupCount = 0;
    ffSGScenarioCount = 0;
}

static bool ffSGCopyUTF8(NSString *value, char *out, size_t capacity)
{
    if (![value isKindOfClass:NSString.class]) return false;
    NSUInteger bytes = [value lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
    if (!bytes || bytes >= capacity) return false;
    const char *text = value.UTF8String;
    if (!text || strlen(text) != bytes) return false;  
    memcpy(out, text, bytes + 1);
    return true;
}

static NSString *ffSGConfigureJSON(NSData *jsonBytes)
{
    if (!pthread_main_np() || ffSGDepth[0] || ffSGDepth[1] || ffSGTicking)
        return @"SCENARIO_GROUPS_BUSY";
    ffSGResetManifest();
    if (ffSGHooks[0].state != FFSG_IDLE || ffSGHooks[1].state != FFSG_IDLE)
        return @"SCENARIO_GROUPS_RECOVERY_PENDING";
    if (!jsonBytes || !jsonBytes.length || jsonBytes.length > 65536) return @"SCENARIO_GROUPS_SIZE";
    NSDictionary *doc = [NSJSONSerialization JSONObjectWithData:jsonBytes options:0 error:NULL];
    if (![doc isKindOfClass:NSDictionary.class] || ![@"FrostScenarioGroups/1" isEqual:doc[@"schema"]])
        return @"SCENARIO_GROUPS_SCHEMA";
    NSArray *groups = doc[@"groups"];
    if (![groups isKindOfClass:NSArray.class]) return @"SCENARIO_GROUPS_LIST";
    if (groups.count <= 1) return nil;  
    if (groups.count > INT32_MAX) return @"SCENARIO_GROUPS_LIMIT";
    NSUInteger capacity = 0;
    for (NSDictionary *item in groups) {
        if (![item isKindOfClass:NSDictionary.class] || ![item[@"scenarios"] isKindOfClass:NSArray.class])
            return @"SCENARIO_GROUPS_ITEM";
        capacity += [item[@"scenarios"] count];
        if (capacity > INT32_MAX) return @"SCENARIO_GROUPS_SCENARIO_LIMIT";
    }
    NSMutableData *groupData = [NSMutableData dataWithLength:groups.count * sizeof(FFSGGroup)];
    NSMutableData *mapData = [NSMutableData dataWithLength:capacity * sizeof(FFSGScenarioMap)];
    FFSGGroup *parsedGroups = groupData.mutableBytes;
    FFSGScenarioMap *parsedScenarios = mapData.mutableBytes;
    if (!parsedGroups || !parsedScenarios) return @"SCENARIO_GROUPS_EMPTY";
    int scCount = 0;

    for (NSUInteger g = 0; g < groups.count; g++) {
        NSDictionary *item = groups[g];
        if (![item isKindOfClass:NSDictionary.class]) return @"SCENARIO_GROUPS_ITEM";
        NSString *gid = item[@"id"];
        NSString *glabel = item[@"label"];
        NSArray *scList = item[@"scenarios"];
        if (!ffSGCopyUTF8(gid, parsedGroups[g].ident, sizeof(parsedGroups[g].ident)) ||
            !ffSGCopyUTF8(glabel, parsedGroups[g].label, sizeof(parsedGroups[g].label)) ||
            ![scList isKindOfClass:NSArray.class])
            return @"SCENARIO_GROUPS_FIELDS";
        if (g == 0 && (![gid isEqualToString:@"main"] || scList.count != 0))
            return @"SCENARIO_GROUPS_MAIN";
        if (g > 0 && scList.count == 0)
            return @"SCENARIO_GROUPS_EMPTY";

        for (NSString *guidHex in scList) {
            if ((NSUInteger)scCount >= capacity) return @"SCENARIO_GROUPS_SCENARIO_LIMIT";
            uint8_t rawGuid[16];
            if (!ffSGParseHexGuid(guidHex, rawGuid)) return @"SCENARIO_GROUPS_GUID";
            for (int prev = 0; prev < scCount; prev++) {
                if (!memcmp(parsedScenarios[prev].guid, rawGuid, 16))
                    return @"SCENARIO_GROUPS_DUPLICATE_GUID";
            }
            memcpy(parsedScenarios[scCount].guid, rawGuid, 16);
            parsedScenarios[scCount].groupIndex = (int)g;
            scCount++;
        }
    }
    if (scCount == 0) return nil;

    ffSGGroupData = groupData;
    ffSGMapData = mapData;
    ffSGGroups = parsedGroups;
    ffSGScenarios = parsedScenarios;
    ffSGGroupCount = (int)groups.count;
    ffSGScenarioCount = scCount;
    return nil;
}

@implementation FFScenarioGroupView
- (BOOL)expanded { return NO; }
- (void)dismiss {}
- (void)cityTick { ffSGLeaveMenu(); }
- (NSString *)unavailableReason { return nil; }
- (NSView *)hitTest:(NSPoint)point { (void)point; return nil; }
- (BOOL)ownsMenuScreen
{
    if (pthread_main_np() && ffSGHost && !ffSGHost->inCity()) ffSGMenuTick();
    return NO;
}
- (void)dealloc
{
    if (pthread_main_np()) ffSGLeaveMenu();
    else dispatch_async(dispatch_get_main_queue(), ^{ ffSGLeaveMenu(); });
}
@end

#ifndef FF_SCENARIO_GROUP_STANDALONE_TEST
static void FFScenarioGroupsLoad(NSView *parent, NSMutableArray *views)
{
    const char *expectedSha = getenv("FF_SCENARIO_GROUPS");
    if (!expectedSha || !expectedSha[0] || !pthread_main_np()) return;

    NSString *reason = nil;
    NSString *path = [@(FFDirectoryPath) stringByAppendingPathComponent:@"ScenarioGroups.json"];
    struct stat st;
    if (!FFDirectoryValid() || lstat(path.fileSystemRepresentation, &st) || !S_ISREG(st.st_mode) ||
        st.st_uid != geteuid() || st.st_nlink != 1 || (st.st_mode & 0777) != 0600 ||
        st.st_size <= 0 || st.st_size > 65536) {
        reason = @"SCENARIO_GROUPS_FILE_INVALID";
    } else {
        NSData *bytes = [NSData dataWithContentsOfFile:path];
        if (bytes.length != (NSUInteger)st.st_size) {
            reason = @"SCENARIO_GROUPS_READ_FAILED";
        } else {
            unsigned char digest[CC_SHA256_DIGEST_LENGTH];
            char hex[65];
            CC_SHA256(bytes.bytes, (CC_LONG)bytes.length, digest);
            for (unsigned j = 0; j < CC_SHA256_DIGEST_LENGTH; j++) snprintf(hex + j * 2, 3, "%02x", digest[j]);
            if (strcmp(hex, expectedSha) != 0) {
                reason = @"SCENARIO_GROUPS_HASH_MISMATCH";
            } else {
                @synchronized (FFScenarioGroupView.class) {
                    ffSGHost = &FFServices;
                    reason = ffSGConfigureJSON(bytes);
                }
            }
        }
    }
    if (!reason && ffSGHasExtraCampaignsConfigured()) {
        ffSGReport(@"CONFIGURED", @"SCENARIO_GROUPS_WAITING_FOR_MENU");
        FFScenarioGroupView *view = [[FFScenarioGroupView alloc] initWithFrame:parent.bounds];
        view.hidden = YES;
        view.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
        [parent addSubview:view];
        [views addObject:view];
        if (!FFServices.inCity()) ffSGMenuTick();
    } else {
        ffSGReport(reason ? @"BLOCKED" : @"INACTIVE", reason ?: @"SCENARIO_GROUPS_EMPTY");
    }
}
#endif

#endif

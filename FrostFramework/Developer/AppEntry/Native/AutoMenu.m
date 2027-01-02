 

#include <AutoDevConsole.m>
#include "MenuGate.h"
#include "Interface.m"

static FFMenuSnapshot FFAutoPrevious;
static BOOL FFAutoHavePrevious, FFAutoPrepared;
static unsigned FFAutoSamples;
static const char *FFAutoLastReason = "WAITING_FOR_MAIN_MENU";
static const double FFAutoTimeout = 180.0;

static bool FFAutoRead(void *unused, uintptr_t address, void *bytes, size_t count)
{
    (void)unused;
    return FFRead(address, bytes, count) != NO;
}

static NSDictionary *FFAutoRecord(NSString *status, const char *reason, const FFMenuSnapshot *menu)
{
    return @{ @"schema": @1, @"kind": @"FROST_AUTO_MENU", @"run": FFString(FFRun, 36),
        @"pid": @(getpid()), @"status": status, @"reason": FFString(reason, 128),
        @"confirmation": @"AUTOMATIC_MAIN_MENU_STATE_AND_PANEL", @"main_thread": (pthread_main_np() != 0 ? @YES : @NO),
        @"executable_uuid": FFString(FFGameUUID, 36), @"vmaddr_slide": @((long long)FFSlide),
        @"monotonic": @(FFTime()), @"stable_samples": @(FFAutoSamples),
        @"state_index": @(menu->state_index), @"state": FFHex(menu->state),
        @"controller": FFHex(menu->controller), @"main_panel": FFHex(menu->panel),
        @"panel_id": @0x58, @"panel_stack_count": @(menu->stack_count),
        @"main_panel_open_and_top": ([status isEqualToString:@"READY"] ? @YES : @NO),
        @"user_confirmed": @NO, @"visual_validation": @NO, @"memory_written_by_gate": @NO,
        @"timeout_seconds": @(FFAutoTimeout), @"previous_wait_reason": FFString(FFAutoLastReason, 128) };
}

static void FFAutoBlocked(const char *reason)
{
    FFScenarioGroupsAbort();
    FFMenuSnapshot empty = {0}; const char *detail = NULL;
    if (FFDirectoryFD >= 0) (void)FFPublishDocument(FFAutoRecord(@"BLOCKED", reason, &empty), "AutoMenu", &detail);
    FFBlocked(reason);
}

static void FFAutoPoll(void *unused)
{
    (void)unused;
    @autoreleasepool {
        if (FFCurrentPhase == FFFinished || !FFRun[0]) return;
        @try {
            if (!pthread_main_np()) { FFAutoBlocked("AUTO_MENU_NOT_MAIN_THREAD"); return; }
            if (FFTime() < 0 || FFTime() - FFBootTime >= FFAutoTimeout) {
                FFAutoBlocked("AUTO_MENU_READINESS_TIMEOUT"); return;
            }
             
            if (FFDirectoryFD >= 0 && FFStartup.returned) {
                const char *abort = FFAbortGuard();
                if (abort) { FFAutoBlocked(abort); return; }
                 
                if (!FFAutoPrepared) {
                    ffSGReserveEarly(getenv("FF_SCENARIO_GROUPS"), FFSlide, "SDL");
                    const char *failure=FFPrepareNative();
                    if (failure) { FFAutoBlocked(failure); return; }
                    FFAutoPrepared=YES;
                    fprintf(stderr,"[FrostFramework] EARLY CORE SDL +%.3fs\n",FFTime()-FFBootTime);
                }
                FFSnapshot console;
                const char *reason=FFReadObjects(&console);
                if (!reason) reason=FFBootstrapReady(&console);
                if (!reason && !console.active) FFPrepareEarlyViews();
                FFMenuSnapshot menu;
                if (!reason) reason=FFMenuReadSnapshot(FFAutoRead,NULL,FFSlide,&menu);
                if (reason) {
                    FFAutoLastReason = reason; FFAutoHavePrevious = NO; FFAutoSamples = 0;
                } else {
                    if (FFAutoHavePrevious && memcmp(&menu, &FFAutoPrevious, sizeof(menu)) == 0) ++FFAutoSamples;
                    else FFAutoSamples = 1;
                    FFAutoPrevious = menu; FFAutoHavePrevious = YES;
                    if (FFAutoSamples >= 2) {
                        FFMenuSnapshot final;
                        reason = FFMenuReadSnapshot(FFAutoRead, NULL, FFSlide, &final);
                        if (!reason && memcmp(&menu, &final, sizeof(menu)) == 0) {
                            NSDictionary *record = FFAutoRecord(@"READY", "MAIN_MENU_STATE_AND_MAIN_PANEL_READY", &final);
                            const char *detail = NULL;
                            if (!FFPublishDocument(record, "AutoMenu", &detail)) {
                                FFScenarioGroupsAbort();
                                FFBlocked("AUTO_MENU_PUBLICATION_FAILED"); return;
                            }
                            FFResult[@"auto_menu"] = record;
                            FFResult[@"trigger_source"] = @"AUTO_MENU_SAME_MAIN_QUEUE_CALLBACK";
                            FFResult[@"trigger_monotonic"] = @(FFTime());
                            reason = FFClaim("Ready");
                            if (!reason) reason = FFReadObjects(&console);
                            if (!reason) reason = FFPublishBootstrap(&console);
                            if (!reason) reason = FFReadLua(&console);
                            if (!reason) reason = FFAbortGuard();
                            if (reason) { FFAutoBlocked(reason); return; }
                            bool active = FFIsActive((const void *)FFGame);
                            if (active != (console.active != 0)) {
                                FFAutoBlocked("GETTER_AND_ACTIVE_BYTE_DISAGREE"); return;
                            }
                            NSDictionary *ready = @{
                                @"schema": @1, @"kind": @"FROST_FRAMEWORK_NATIVE_READY",
                                @"run": FFString(FFRun,36), @"pid": @(getpid()),
                                @"status": @"READY", @"reason": @"BACKEND_READY_VISIBILITY_UNCHANGED",
                                @"profile": @"DEVELOPER", @"main_thread": @YES,
                                @"toggle_called": @NO, @"console_active": active ? @YES : @NO,
                                @"identity": FFResult[@"identity"], @"bootstrap": FFPublishedBootstrap,
                                @"auto_menu": record, @"before": FFSnapshotJSON(&console)
                            };
                            if (!FFPublishDocument(ready,"Ready",&detail)) {
                                FFScenarioGroupsAbort();
                                FFBlocked("READY_PUBLICATION_FAILED"); return;
                            }
                             

                            FFCurrentPhase = FFFinished;
                            FFInterfaceAwaitHost();
                            return;
                        }
                        FFAutoHavePrevious = NO; FFAutoSamples = 0;
                    }
                }
            }
        } @catch (__unused NSException *exception) {
            FFAutoBlocked("AUTO_MENU_OBJC_EXCEPTION"); return;
        }
        if (FFCurrentPhase != FFFinished)
            dispatch_after_f(dispatch_time(DISPATCH_TIME_NOW, (FFAutoHavePrevious ? 50 : 100) * NSEC_PER_MSEC),
                             dispatch_get_main_queue(), NULL, FFAutoPoll);
    }
}

__attribute__((constructor)) static void FFAutoMenuBoot(void)
{
    if (!FFValidUUID(getenv("FF_ORIGINAL_CONSOLE_RUN"))) return;
     

    const char *groups = getenv("FF_SCENARIO_GROUPS");
    if (groups && groups[0]) {
        const struct mach_header *header = _dyld_get_image_header(0);
        intptr_t slide = _dyld_get_image_vmaddr_slide(0);
        char uuid[37] = {0};
        if (header && (uintptr_t)header == FFMenuAddress(UINT64_C(0x100000000), slide) &&
            FFImageUUID(header, MH_EXECUTE, uuid) && !strcmp(uuid, FFGameUUID))
            ffSGReserveEarly(groups, slide, "BOOT");
    }
    dispatch_async_f(dispatch_get_main_queue(), NULL, FFAutoPoll);
}

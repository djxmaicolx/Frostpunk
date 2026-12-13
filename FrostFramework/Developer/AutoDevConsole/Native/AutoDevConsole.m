 





































#import <Foundation/Foundation.h>
#include <CommonCrypto/CommonDigest.h>
#include <crt_externs.h>
#include <dispatch/dispatch.h>
#include <dlfcn.h>
#include <errno.h>
#include <fcntl.h>
#include <inttypes.h>
#include <limits.h>
#include <mach/mach.h>
#include <mach/mach_vm.h>
#include <mach-o/dyld.h>
#include "Vendor/dyld-interposing.h"
#include <mach-o/loader.h>
#include <pthread.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

enum { FFMaxJSONBytes = 1024 * 1024, FFMaxReadBytes = 1024 * 1024 };
static const double FFTriggerSeconds = 600.0;
static const double FFPublicationSeconds = 10.0;
static const char *FFGameUUID = "381A9DB7-5849-39B1-85BC-208861544E41";
static const char *FFSDLUUID = "A2FF9A95-FCC7-35A8-A5C1-AC59BA88950C";
typedef enum { FFAwaitOpen, FFAwaitClose, FFFinished } FFPhase;
typedef struct lua_State lua_State;
typedef struct lua_Debug lua_Debug;
typedef void (*FFLuaHook)(lua_State *, lua_Debug *);
typedef void (*FFToggleFn)(void *);
typedef bool (*FFActiveFn)(const void *);
typedef int (*FFSDLInitFn)(uint32_t);
 
extern int SDL_Init(uint32_t flags);

static char FFRun[37];
static char *FFDirectoryPath, *FFExecutablePath, *FFSDLPath;
static BOOL FFConfigurationPrepared;
static BOOL FFDeveloperProfile;
static const char *FFProfile = "TRIAL";
static int FFDirectoryFD = -1;
static dev_t FFDirectoryDevice;
static ino_t FFDirectoryInode;
static double FFBootTime, FFPhaseTime, FFTriggerPublicationTime, FFAbortPublicationTime;
static const char *FFConfigurationError;
static FFPhase FFCurrentPhase = FFAwaitOpen;
static NSMutableDictionary *FFResult;
static NSDictionary *FFPublishedBootstrap;
static const struct mach_header *FFMainHeader;
static intptr_t FFSlide;
static uintptr_t FFGame, FFLuaWrapper, FFTimerManager, FFRenderer, FFConsoleMode, FFConsole;
static uintptr_t FFScreenVptr, FFElementVptr, FFOpenedScreen, FFOpenedConsoleThread;
static FFToggleFn FFToggle;
static FFActiveFn FFIsActive;
static int (*FFLuaGetTop)(lua_State *);
static int (*FFLuaType)(lua_State *, int);
static int (*FFLuaStatus)(lua_State *);
static int (*FFLuaGetStack)(lua_State *, int, lua_Debug *);
static const void *(*FFLuaToPointer)(lua_State *, int);
static FFLuaHook (*FFLuaGetHook)(lua_State *);

 



typedef struct {
    BOOL seen, forwarded, returned, main_thread, caller_match, flags_match;
    BOOL executable_match, sdl_match, code_checks_passed;
    BOOL argc_read, mode_before_read, mode_after_read, thread_before_read;
    BOOL mode_write_attempted, mode_written;
    uintptr_t caller, expected_caller, original_sdl, console_thread_before;
    intptr_t slide;
    uint32_t flags;
    int argc, sdl_return;
    int32_t mode_before, mode_after;
    kern_return_t write_result;
    char executable_uuid[37], sdl_uuid[37], run_hash[65], parser_hash[65];
    const char *reason;
} FFBootstrapState;
static FFBootstrapState FFStartup;

typedef struct {
    uintptr_t game_vptr, screen, screen_vptr, elements[3], element_vptrs[3], timer;
    uintptr_t console_thread, console_thread_vptr;
    BOOL console_thread_valid;
    uint8_t active, renderer_flag;
    int32_t mode;
    BOOL mode_read;
    lua_State *lua;
    int lua_top, lua_type, lua_status, lua_frame;
    const void *lua_table;
    FFLuaHook lua_hook;
} FFSnapshot;

static void FFPoll(void *unused);
static int FFSDLInit(uint32_t flags);

static double FFTime(void)
{
    struct timespec ts;
    if (clock_gettime(CLOCK_MONOTONIC, &ts) != 0) return -1.0;
    return (double)ts.tv_sec + (double)ts.tv_nsec / 1000000000.0;
}

static BOOL FFValidUUID(const char *s)
{
    if (!s || strnlen(s, 38) != 36) return NO;
    for (size_t i = 0; i < 36; ++i) {
        if (i == 8 || i == 13 || i == 18 || i == 23) {
            if (s[i] != '-') return NO;
        } else if (!((s[i] >= '0' && s[i] <= '9') ||
                     (s[i] >= 'a' && s[i] <= 'f') ||
                     (s[i] >= 'A' && s[i] <= 'F'))) return NO;
    }
    return YES;
}

static char *FFCopyPath(const char *name)
{
    const char *value = getenv(name);
    if (!value || value[0] != '/' || strnlen(value, PATH_MAX) >= PATH_MAX) return NULL;
    return strdup(value);
}

static NSString *FFString(const char *value, size_t limit)
{
    if (!value) return @"";
    return [[NSString alloc] initWithBytes:value length:strnlen(value, limit)
                                encoding:NSUTF8StringEncoding] ?: @"<non_utf8>";
}

static NSString *FFHex(uintptr_t value)
{
    char text[2 + sizeof(uintptr_t) * 2 + 1];
    snprintf(text, sizeof(text), "0x%" PRIxPTR, value);
    return FFString(text, sizeof(text) - 1);
}

static BOOL FFRead(uintptr_t address, void *output, size_t bytes)
{
    if (!address || !output || !bytes || bytes > FFMaxReadBytes || address > UINTPTR_MAX - bytes) return NO;
    mach_vm_size_t copied = 0;
    kern_return_t result = mach_vm_read_overwrite(mach_task_self(), (mach_vm_address_t)address,
        (mach_vm_size_t)bytes, (mach_vm_address_t)(uintptr_t)output, &copied);
    return result == KERN_SUCCESS && copied == (mach_vm_size_t)bytes;
}

static BOOL FFRegion(uintptr_t address, size_t bytes, vm_prot_t protection)
{
    if (!address || !bytes || address > UINTPTR_MAX - bytes) return NO;
    mach_vm_address_t start = (mach_vm_address_t)address;
    mach_vm_size_t size = 0;
    vm_region_basic_info_data_64_t info;
    mach_msg_type_number_t count = VM_REGION_BASIC_INFO_COUNT_64;
    mach_port_t object = MACH_PORT_NULL;
    kern_return_t result = mach_vm_region(mach_task_self(), &start, &size,
        VM_REGION_BASIC_INFO_64, (vm_region_info_t)&info, &count, &object);
    if (object != MACH_PORT_NULL) (void)mach_port_deallocate(mach_task_self(), object);
    return result == KERN_SUCCESS && start <= address && size >= bytes &&
        (mach_vm_size_t)(address - start) <= size - bytes &&
        (info.protection & protection) == protection;
}

static BOOL FFRuntime(uintptr_t fileAddress, uintptr_t *runtimeAddress)
{
    if (FFSlide >= 0) {
        if (fileAddress > UINTPTR_MAX - (uintptr_t)FFSlide) return NO;
        *runtimeAddress = fileAddress + (uintptr_t)FFSlide;
    } else {
        uintptr_t magnitude = (uintptr_t)(-(FFSlide + 1)) + 1;
        if (fileAddress < magnitude) return NO;
        *runtimeAddress = fileAddress - magnitude;
    }
    return *runtimeAddress != 0;
}

static BOOL FFCanonicalPathMatches(const char *actual, const char *expected)
{
    char actualPath[PATH_MAX], expectedPath[PATH_MAX];
    return actual && expected && realpath(actual, actualPath) && realpath(expected, expectedPath) &&
        strcmp(expected, expectedPath) == 0 && strcmp(actualPath, expectedPath) == 0;
}

static BOOL FFImageUUID(const struct mach_header *header, uint32_t filetype, char output[37])
{
    struct mach_header_64 h;
    if (!FFRead((uintptr_t)header, &h, sizeof(h)) || h.magic != MH_MAGIC_64 ||
        h.cputype != CPU_TYPE_X86_64 || h.filetype != filetype ||
        h.ncmds > 4096 || h.sizeofcmds > FFMaxReadBytes || h.sizeofcmds < sizeof(struct load_command)) return NO;
    unsigned char *commands = malloc(h.sizeofcmds);
    if (!commands) return NO;
    BOOL found = NO;
    if (FFRead((uintptr_t)header + sizeof(h), commands, h.sizeofcmds)) {
        size_t position = 0;
        for (uint32_t i = 0; i < h.ncmds; ++i) {
            struct load_command lc;
            if (position > h.sizeofcmds || h.sizeofcmds - position < sizeof(lc)) break;
            memcpy(&lc, commands + position, sizeof(lc));
            if (lc.cmdsize < sizeof(lc) || lc.cmdsize > h.sizeofcmds - position) break;
            if (lc.cmd == LC_UUID) {
                struct uuid_command command;
                if (lc.cmdsize < sizeof(command)) break;
                memcpy(&command, commands + position, sizeof(command));
                const unsigned char *u = command.uuid;
                snprintf(output, 37,
                    "%02X%02X%02X%02X-%02X%02X-%02X%02X-%02X%02X-%02X%02X%02X%02X%02X%02X",
                    u[0],u[1],u[2],u[3],u[4],u[5],u[6],u[7],u[8],u[9],u[10],u[11],u[12],u[13],u[14],u[15]);
                found = YES;
                break;
            }
            position += lc.cmdsize;
        }
    }
    free(commands);
    return found;
}

static BOOL FFCheckExecutable(char uuid[37])
{
    FFMainHeader = _dyld_get_image_header(0);
    FFSlide = _dyld_get_image_vmaddr_slide(0);
    uintptr_t expectedBase = 0;
    return FFImageUUID(FFMainHeader, MH_EXECUTE, uuid) && strcmp(uuid, FFGameUUID) == 0 &&
        FFRuntime(UINT64_C(0x100000000), &expectedBase) && expectedBase == (uintptr_t)FFMainHeader &&
        FFCanonicalPathMatches(_dyld_get_image_name(0), FFExecutablePath);
}

static const char *FFVerifyExecutable(void)
{
    char uuid[37] = {0};
    BOOL match = FFCheckExecutable(uuid);
    FFResult[@"identity"] = [@{ @"executable_uuid": uuid[0] ? FFString(uuid, 36) : [NSNull null],
        @"expected_uuid": FFString(FFGameUUID, 36), @"executable_match": @(match),
        @"architecture": @"x86_64", @"vmaddr_slide": @((long long)FFSlide) } mutableCopy];
    return match ? NULL : "EXECUTABLE_IDENTITY_MISMATCH";
}

static BOOL FFDirectoryValid(void)
{
    struct stat descriptor, path;
    return FFDirectoryFD >= 0 && fstat(FFDirectoryFD, &descriptor) == 0 &&
        lstat(FFDirectoryPath, &path) == 0 && S_ISDIR(descriptor.st_mode) && S_ISDIR(path.st_mode) &&
        descriptor.st_uid == geteuid() && (descriptor.st_mode & 07777) == 0700 &&
        descriptor.st_dev == FFDirectoryDevice && descriptor.st_ino == FFDirectoryInode &&
        path.st_dev == descriptor.st_dev && path.st_ino == descriptor.st_ino;
}

static const char *FFOpenDirectory(void)
{
    if (FFDirectoryFD >= 0) return FFDirectoryValid() ? NULL : "RUN_DIRECTORY_CHANGED";
    char canonical[PATH_MAX];
    if (!FFDirectoryPath || !realpath(FFDirectoryPath, canonical) || strcmp(FFDirectoryPath, canonical) != 0)
        return "RUN_DIRECTORY_NOT_CANONICAL";
    FFDirectoryFD = open(FFDirectoryPath, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
    if (FFDirectoryFD < 0) return "RUN_DIRECTORY_OPEN_FAILED";
    struct stat st;
    if (fstat(FFDirectoryFD, &st) != 0 || !S_ISDIR(st.st_mode) || st.st_uid != geteuid() ||
        (st.st_mode & 07777) != 0700) return "RUN_DIRECTORY_NOT_PRIVATE_0700";
    FFDirectoryDevice = st.st_dev;
    FFDirectoryInode = st.st_ino;
    return FFDirectoryValid() ? NULL : "RUN_DIRECTORY_CHANGED";
}

static BOOL FFWriteBounded(int fd, const unsigned char *bytes, size_t length)
{
    size_t written = 0;
    unsigned calls = 0, interrupted = 0;
    while (written < length && calls++ < 256) {
        ssize_t count = write(fd, bytes + written, length - written);
        if (count < 0 && errno == EINTR && interrupted++ < 16) continue;
        if (count <= 0) return NO;
        written += (size_t)count;
    }
    return written == length;
}

static BOOL FFSameFile(const struct stat *a, const struct stat *b)
{
    return a->st_dev == b->st_dev && a->st_ino == b->st_ino && a->st_mode == b->st_mode &&
        a->st_uid == b->st_uid && a->st_nlink == b->st_nlink && a->st_size == b->st_size &&
        a->st_mtimespec.tv_sec == b->st_mtimespec.tv_sec && a->st_mtimespec.tv_nsec == b->st_mtimespec.tv_nsec &&
        a->st_ctimespec.tv_sec == b->st_ctimespec.tv_sec && a->st_ctimespec.tv_nsec == b->st_ctimespec.tv_nsec;
}

 

static int FFReadTrigger(const char *name, double *publicationTime)
{
    if (!FFDirectoryValid()) return -1;
    int fd = openat(FFDirectoryFD, name, O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC);
    if (fd < 0) return errno == ENOENT ? 0 : -1;
    struct stat before, after, path;
    BOOL regular = fstat(fd, &before) == 0 && S_ISREG(before.st_mode) &&
        before.st_uid == geteuid() && (before.st_mode & 07777) == 0600 && before.st_size == 37;
    if (regular && before.st_nlink == 2) {
        close(fd);
        double now = FFTime();
        if (now < 0) return -1;
        if (*publicationTime == 0) *publicationTime = now;
        return now - *publicationTime < FFPublicationSeconds ? 2 : -1;
    }
    BOOL valid = regular && before.st_nlink == 1;
    char bytes[38] = {0};
    ssize_t count = -1;
    if (valid) {
        unsigned interrupted = 0;
        do { count = read(fd, bytes, sizeof(bytes)); }
        while (count < 0 && errno == EINTR && interrupted++ < 16);
        valid = fstat(fd, &after) == 0 && fstatat(FFDirectoryFD, name, &path, AT_SYMLINK_NOFOLLOW) == 0 &&
            FFSameFile(&before, &after) && FFSameFile(&before, &path);
    }
    if (close(fd) != 0) valid = NO;
    return valid && count == 37 && bytes[36] == '\n' && memcmp(bytes, FFRun, 36) == 0 ? 1 : -1;
}

static const char *FFAbortGuard(void)
{
    int result = FFReadTrigger("Abort.trigger", &FFAbortPublicationTime);
    if (result == 1) return "CONTROLLER_ABORT";
    if (result == 2) return "CONTROLLER_ABORT_PUBLISHING";
    return result < 0 ? "INVALID_ABORT_TRIGGER" : NULL;
}

static const char *FFClaim(const char *operation)
{
    if (!FFDirectoryValid()) return "RUN_DIRECTORY_CHANGED";
    char name[32], output[32];
    snprintf(name, sizeof(name), "%s.claim", operation);
    snprintf(output, sizeof(output), "%s.json", operation);
    struct stat st;
    if (fstatat(FFDirectoryFD, output, &st, AT_SYMLINK_NOFOLLOW) == 0) return "OUTPUT_ALREADY_EXISTS";
    if (errno != ENOENT) return "OUTPUT_CHECK_FAILED";
    int fd = openat(FFDirectoryFD, name, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0600);
    if (fd < 0) return errno == EEXIST ? "OPERATION_ALREADY_CLAIMED" : "CLAIM_CREATE_FAILED";
    BOOL ok = fchmod(fd, 0600) == 0 && fstat(fd, &st) == 0 && S_ISREG(st.st_mode) &&
        st.st_uid == geteuid() && st.st_nlink == 1 && (st.st_mode & 07777) == 0600 &&
        FFWriteBounded(fd, (const unsigned char *)FFRun, 36) &&
        FFWriteBounded(fd, (const unsigned char *)"\n", 1) && fsync(fd) == 0;
    if (close(fd) != 0) ok = NO;
    return ok ? NULL : "CLAIM_WRITE_FAILED";
}

static void FFNewResult(void)
{
    NSString *operation = FFCurrentPhase == FFAwaitOpen ? @"OPEN" : @"CLOSE";
    FFResult = [@{ @"schema": @1, @"kind": @"FROST_AUTO_DEVCONSOLE_ACTIVATION",
        @"run": FFString(FFRun, 36), @"pid": @(getpid()), @"operation": operation,
        @"profile": FFString(FFProfile, 16),
        @"status": @"PENDING", @"reason": @"WAITING_TRIGGER", @"before_active": [NSNull null],
        @"after_active": [NSNull null], @"console_mode_before": [NSNull null],
        @"console_mode_after": [NSNull null], @"toggle_called": @NO, @"guard_checks_passed": @NO,
        @"boot_monotonic": @(FFBootTime), @"identity": [NSMutableDictionary dictionary],
        @"execution_phase": @"MAIN_QUEUE_NO_LUA_FRAME_EXPERIMENTAL_HYPOTHESIS",
        @"bootstrap": FFPublishedBootstrap ?: (id)[NSNull null],
        @"claims": [@{ @"ui_created": @NO, @"input_hook_installed": @NO, @"lua_chunks_executed": @NO,
            @"lua_stack_modified_by_module": @NO, @"console_mode_written_by_module": @(FFStartup.mode_written),
            @"arguments_modified_by_module": @NO, @"game_console_init_called_by_module": @NO,
            @"game_code_patched": @NO, @"visibility_validated": @NO,
            @"all_display_modes_validated": @NO } mutableCopy],
        @"limits": @{ @"trigger_timeout_seconds": @(FFTriggerSeconds), @"max_json_bytes": @(FFMaxJSONBytes) }
    } mutableCopy];
}

static BOOL FFPublishDocument(NSDictionary *document, const char *label, const char **detail)
{
    const char *outcome = "OUTPUT_UNAVAILABLE";
    BOOL published = NO;
    @try {
        NSError *error = nil;
        NSData *data = [NSJSONSerialization dataWithJSONObject:document options:0 error:&error];
        if (!data || error) outcome = "JSON_ENCODING_FAILED";
        else if (data.length >= FFMaxJSONBytes) outcome = "JSON_SIZE_LIMIT";
        else if (!FFDirectoryValid()) outcome = "RUN_DIRECTORY_CHANGED";
        else {
            char temporary[NAME_MAX + 1], output[32];
            snprintf(temporary, sizeof(temporary), ".FrostAutoDevConsole.%s.%ld.%s.tmp", FFRun, (long)getpid(), label);
            snprintf(output, sizeof(output), "%s.json", label);
            int fd = openat(FFDirectoryFD, temporary, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0600);
            if (fd < 0) outcome = errno == EEXIST ? "TEMP_ALREADY_EXISTS" : "TEMP_OPEN_FAILED";
            else {
                BOOL ok = fchmod(fd, 0600) == 0 && FFWriteBounded(fd, data.bytes, data.length) &&
                    FFWriteBounded(fd, (const unsigned char *)"\n", 1) && fsync(fd) == 0;
                if (close(fd) != 0) ok = NO;
                if (!ok) outcome = "TEMP_WRITE_FAILED";
                else if (linkat(FFDirectoryFD, temporary, FFDirectoryFD, output, 0) != 0)
                    outcome = errno == EEXIST ? "OUTPUT_ALREADY_EXISTS" : "OUTPUT_PUBLISH_FAILED";
                else {
                    published = YES;
                    outcome = unlinkat(FFDirectoryFD, temporary, 0) == 0 ? "WRITTEN" : "WRITTEN_TEMP_RETAINED";
                }
            }
        }
    } @catch (__unused NSException *exception) { outcome = "OUTPUT_EXCEPTION"; }
    if (detail) *detail = outcome;
    return published;
}

static BOOL FFPublish(NSString *status, NSString *reason)
{
    FFResult[@"status"] = status;
    FFResult[@"reason"] = reason;
    FFResult[@"claims"][@"console_mode_written_by_module"] = @(FFStartup.mode_written);
    double now = FFTime();
    FFResult[@"monotonic"] = now < 0 ? [NSNull null] : @(now);
    const char *outcome = NULL;
    const char *operation = FFCurrentPhase == FFAwaitOpen ? "Open" : "Close";
    BOOL published = FFPublishDocument(FFResult, operation, &outcome);
    fprintf(stderr, "[FrostAutoDevConsole] RESULT run=%s pid=%ld operation=%s status=%s reason=%s output=%s\n",
        FFRun, (long)getpid(), [FFResult[@"operation"] UTF8String], status.UTF8String, reason.UTF8String, outcome);
    return published;
}

static void FFFinish(void)
{
    FFCurrentPhase = FFFinished;
    if (FFDirectoryFD >= 0) { close(FFDirectoryFD); FFDirectoryFD = -1; }
    free(FFDirectoryPath); FFDirectoryPath = NULL;
     

    FFResult = nil;
}

static void FFBlocked(const char *reason)
{
    if (!FFResult) FFNewResult();
    (void)FFPublish(@"BLOCKED", FFString(reason, 128));
    FFFinish();
}

static BOOL FFMainImageAddress(uintptr_t address)
{
    Dl_info info;
    memset(&info, 0, sizeof(info));
    return address && dladdr((const void *)address, &info) && info.dli_fbase == FFMainHeader &&
        FFCanonicalPathMatches(info.dli_fname, FFExecutablePath);
}

static void *FFResolve(const char *name, uintptr_t staticAddress, NSMutableArray *origins)
{
    void *address = dlsym(RTLD_DEFAULT, name);
    uintptr_t expected = 0;
    BOOL ok = FFRuntime(staticAddress, &expected) && (uintptr_t)address == expected && FFMainImageAddress(expected);
    [origins addObject:@{ @"symbol": FFString(name, 128), @"resolved": (address != NULL ? @YES : @NO),
        @"exact_image_and_slide": @(ok) }];
    return ok ? address : NULL;
}

typedef struct { const char *id; uintptr_t address; size_t length; const char *sha256; } FFCapturedBody;
static const FFCapturedBody FFCapturedBodies[] = {
    { "console_constructor", UINT64_C(0x100d6aa40), 1360, "20aabc11a3e72298665bd7073c52427a68d6f93a5651fe46ab43a175a2ff51c6" },
    { "console_constructor_entry", UINT64_C(0x100d6af90), 16, "59f714fc1463c95d20f8accc3557b659146aa53242f11154bcb31dfc6e45b50b" },
    { "console_toggle", UINT64_C(0x100d6afa0), 512, "f74b170e0dd40a2b373ec4ddbafdbcb74dcbe0d942ab1a71c64bfb818e1845c2" },
    { "game_on_char", UINT64_C(0x100f48b80), 272, "07153b396b9c58cf48ce577f2e27f0a2172ea7ae1ed85675ac3739f9ca4e4854" },
    { "console_is_active", UINT64_C(0x100f4a5a0), 32, "5dd3f4b93141907854b2e471c09880800d1d6c12b2f40b9391b11861c08ae563" },
    { "lua_console_is_active", UINT64_C(0x1010f4710), 64, "dcd90072b086852ce11a0f031f3e639d81ff97278bff6de53e3dc0a1ead358df" }
};

static const char *FFPrepareNative(void)
{
    const char *failure = FFVerifyExecutable();
    if (failure) return failure;
    NSMutableArray *origins = [NSMutableArray array];
    FFResult[@"identity"][@"symbols"] = origins;
#define FF_RESOLVE(target, name, address) do { \
    target = (__typeof__(target))FFResolve(name, UINT64_C(address), origins); \
    if (!target) return "SYMBOL_IMAGE_OR_SLIDE_MISMATCH"; \
} while (0)
    FF_RESOLVE(FFToggle, "_ZN19UIGameConsoleScreen6ToggleEv", 0x100d6afa0);
    FF_RESOLVE(FFIsActive, "_ZNK4Game19IsGameConsoleActiveEv", 0x100f4a5a0);
    FF_RESOLVE(FFGame, "gGame", 0x102ddd2b0);
    FF_RESOLVE(FFLuaWrapper, "gLuaWrapper", 0x102dcb578);
    FF_RESOLVE(FFTimerManager, "gTimerManager", 0x102ddce38);
    FF_RESOLVE(FFRenderer, "gLiquidRenderer", 0x102e8cd70);
    FF_RESOLVE(FFConsoleMode, "gConsoleMode", 0x102f94da4);
    FF_RESOLVE(FFConsole, "gConsole", 0x102f95778);
    FF_RESOLVE(FFScreenVptr, "_ZTV19UIGameConsoleScreen", 0x101900028);
    FF_RESOLVE(FFElementVptr, "_ZTV9UIElement", 0x1019057b0);
    FFScreenVptr += 0x10;  
    FFElementVptr += 0x10;  
    FF_RESOLVE(FFLuaGetTop, "lua_gettop", 0x1012cbdaa);
    FF_RESOLVE(FFLuaType, "lua_type", 0x1012cbf71);
    FF_RESOLVE(FFLuaStatus, "lua_status", 0x1012ccd83);
    FF_RESOLVE(FFLuaGetStack, "lua_getstack", 0x1012d71d8);
    FF_RESOLVE(FFLuaToPointer, "lua_topointer", 0x1012cc346);
    FF_RESOLVE(FFLuaGetHook, "lua_gethook", 0x1012d71bb);
#undef FF_RESOLVE
    NSMutableArray *hashes = [NSMutableArray array];
    FFResult[@"identity"][@"captured_code"] = hashes;
    size_t total = 0;
    for (size_t i = 0; i < sizeof(FFCapturedBodies) / sizeof(FFCapturedBodies[0]); ++i) {
        const FFCapturedBody *body = &FFCapturedBodies[i];
        uintptr_t address = 0;
        unsigned char bytes[1360], digest[CC_SHA256_DIGEST_LENGTH];
        char hex[CC_SHA256_DIGEST_LENGTH * 2 + 1];
        if (!FFRuntime(body->address, &address) || !FFMainImageAddress(address) ||
            !FFRegion(address, body->length, VM_PROT_READ | VM_PROT_EXECUTE) ||
            !FFRead(address, bytes, body->length)) return "CAPTURED_CODE_UNREADABLE";
        CC_SHA256(bytes, (CC_LONG)body->length, digest);
        for (size_t j = 0; j < sizeof(digest); ++j) snprintf(hex + j * 2, 3, "%02x", digest[j]);
        BOOL match = strcmp(hex, body->sha256) == 0;
        [hashes addObject:@{ @"id": FFString(body->id, 64), @"bytes": @(body->length),
            @"sha256": FFString(hex, 64), @"match": @(match) }];
        if (!match) return "CAPTURED_CODE_HASH_MISMATCH";
        total += body->length;
    }
    FFResult[@"identity"][@"captured_code_bytes"] = @(total);
    return NULL;
}

 


static const FFCapturedBody FFStartupBodies[] = {
    { "sdl_app_run", UINT64_C(0x100db1620), 240,
      "953ec106f1c34715b8976ea657ea44e78d99cc90c0f5f9e1d8fd9326e25d33bc" },
    { "process_console_params", UINT64_C(0x100db1710), 1184,
      "68bf478803e612d2b19be92c37e0bbba1e5ee864dd97712c6ee7575b0f71a1a9" }
};

static void *FFResolveRaw(const char *name, uintptr_t fileAddress)
{
    void *resolved = dlsym(RTLD_DEFAULT, name);
    uintptr_t expected = 0;
    return FFRuntime(fileAddress, &expected) && (uintptr_t)resolved == expected &&
        FFMainImageAddress(expected) ? resolved : NULL;
}

static const char *FFCheckStartupCode(void)
{
    if (!FFResolveRaw("_ZN6SDLApp3RunEv", UINT64_C(0x100db1620)) ||
        !FFResolveRaw("_ZN6SDLApp20ProcessConsoleParamsEv", UINT64_C(0x100db1710)))
        return "STARTUP_SYMBOL_IMAGE_OR_SLIDE_MISMATCH";
    for (size_t i = 0; i < sizeof(FFStartupBodies) / sizeof(FFStartupBodies[0]); ++i) {
        const FFCapturedBody *body = &FFStartupBodies[i];
        uintptr_t address = 0;
        unsigned char bytes[1184], digest[CC_SHA256_DIGEST_LENGTH];
        char *hex = i == 0 ? FFStartup.run_hash : FFStartup.parser_hash;
        if (!FFRuntime(body->address, &address) || !FFMainImageAddress(address) ||
            !FFRegion(address, body->length, VM_PROT_READ | VM_PROT_EXECUTE) ||
            !FFRead(address, bytes, body->length)) return "STARTUP_CODE_UNREADABLE";
        CC_SHA256(bytes, (CC_LONG)body->length, digest);
        for (size_t j = 0; j < sizeof(digest); ++j) snprintf(hex + j * 2, 3, "%02x", digest[j]);
        if (strcmp(hex, body->sha256) != 0) return "STARTUP_CODE_HASH_MISMATCH";
    }
    FFStartup.code_checks_passed = YES;
    return NULL;
}

static const char *FFCheckSDLOriginal(FFSDLInitFn original, char uuid[37])
{
    if (!original || original == FFSDLInit) return "SDL_ORIGINAL_RECURSION_OR_MISSING";
    Dl_info info;
    memset(&info, 0, sizeof(info));
    if (!dladdr((const void *)(uintptr_t)original, &info) ||
        !info.dli_fbase || !info.dli_saddr || (uintptr_t)info.dli_saddr != (uintptr_t)original ||
        !info.dli_sname || strcmp(info.dli_sname, "SDL_Init") != 0 ||
        !FFCanonicalPathMatches(info.dli_fname, FFSDLPath) ||
        !FFImageUUID((const struct mach_header *)info.dli_fbase, MH_DYLIB, uuid) ||
        strcmp(uuid, FFSDLUUID) != 0 ||
        !FFRegion((uintptr_t)original, 1, VM_PROT_READ | VM_PROT_EXECUTE))
        return "SDL_ORIGINAL_IMAGE_MISMATCH";
     

    char executableDirectory[PATH_MAX], framework[PATH_MAX];
    if (!FFExecutablePath || strlen(FFExecutablePath) >= sizeof(executableDirectory))
        return "SDL_GAME_FRAMEWORK_PATH_INVALID";
    memcpy(executableDirectory, FFExecutablePath, strlen(FFExecutablePath) + 1);
    char *slash = strrchr(executableDirectory, '/');
    if (!slash) return "SDL_GAME_FRAMEWORK_PATH_INVALID";
    *slash = '\0';
    int count = snprintf(framework, sizeof(framework),
        "%s/../Frameworks/SDL2.framework/Versions/A/SDL2", executableDirectory);
    if (count < 0 || (size_t)count >= sizeof(framework) ||
        !FFCanonicalPathMatches(framework, FFSDLPath)) return "SDL_NOT_GAME_FRAMEWORK";
    return NULL;
}

static const char *FFPrepareStartupWrite(void)
{
    if (FFConfigurationError) return FFConfigurationError;
    if (FFCurrentPhase == FFFinished) return "SESSION_ALREADY_FINISHED";
    if (!FFStartup.main_thread) return "STARTUP_NOT_MAIN_THREAD";
    if (!FFStartup.caller_match) return "SDL_CALLER_MISMATCH";
    if (!FFStartup.flags_match) return "SDL_FLAGS_MISMATCH";
    const char *failure = FFOpenDirectory();
    if (!failure) failure = FFAbortGuard();
    if (!failure) failure = FFCheckStartupCode();
    if (failure) return failure;
    int *argcAddress = _NSGetArgc();
    FFStartup.argc_read = FFRead((uintptr_t)argcAddress, &FFStartup.argc, sizeof(FFStartup.argc));
    if (!FFStartup.argc_read || FFStartup.argc != 1) return "STARTUP_ARGUMENT_COUNT_NOT_ONE";
    FFConsoleMode = (uintptr_t)FFResolveRaw("gConsoleMode", UINT64_C(0x102f94da4));
    FFConsole = (uintptr_t)FFResolveRaw("gConsole", UINT64_C(0x102f95778));
    if (!FFConsoleMode || !FFConsole) return "STARTUP_DATA_SYMBOL_MISMATCH";
    if (FFConsoleMode % sizeof(int32_t) != 0 ||
        !FFRegion(FFConsoleMode, sizeof(int32_t), VM_PROT_READ | VM_PROT_WRITE))
        return "CONSOLE_MODE_NOT_WRITABLE_DATA";
    FFStartup.mode_before_read = FFRead(FFConsoleMode, &FFStartup.mode_before, sizeof(FFStartup.mode_before));
    if (!FFStartup.mode_before_read || FFStartup.mode_before != 0) return "STARTUP_MODE_NOT_ZERO";
    FFStartup.thread_before_read = FFRead(FFConsole, &FFStartup.console_thread_before,
        sizeof(FFStartup.console_thread_before));
    if (!FFStartup.thread_before_read || FFStartup.console_thread_before != 0)
        return "CONSOLE_BACKEND_ALREADY_PRESENT_OR_UNREADABLE";
    failure = FFAbortGuard();
    if (failure) return failure;
     

    int32_t requested = 2;
    FFStartup.mode_write_attempted = YES;
    FFStartup.write_result = mach_vm_write(mach_task_self(), (mach_vm_address_t)FFConsoleMode,
        (vm_offset_t)(uintptr_t)&requested, (mach_msg_type_number_t)sizeof(requested));
    FFStartup.mode_after_read = FFRead(FFConsoleMode, &FFStartup.mode_after, sizeof(FFStartup.mode_after));
    FFStartup.mode_written = FFStartup.write_result == KERN_SUCCESS &&
        FFStartup.mode_after_read && FFStartup.mode_after == 2;
    return FFStartup.mode_written ? NULL : "CONSOLE_MODE_WRITE_NOT_CONFIRMED";
}

__attribute__((noinline)) static int FFSDLInit(uint32_t flags)
{
    FFSDLInitFn original = SDL_Init;
    if (original == FFSDLInit) return -1;
     

    if (!pthread_main_np() || !FFConfigurationPrepared || !FFRun[0]) return SDL_Init(flags);
    uintptr_t caller = (uintptr_t)__builtin_extract_return_addr(__builtin_return_address(0));
    char uuid[37] = {0};
    BOOL executableMatch = FFCheckExecutable(uuid);
    uintptr_t expectedCaller = 0;
    BOOL callerMatch = executableMatch && FFRuntime(UINT64_C(0x100db163b), &expectedCaller) &&
        caller == expectedCaller && FFMainImageAddress(caller);
     

    if (!callerMatch || FFStartup.seen) return SDL_Init(flags);
    FFStartup.seen = YES;
    FFStartup.caller = caller;
    FFStartup.expected_caller = expectedCaller;
    FFStartup.caller_match = callerMatch;
    FFStartup.flags = flags;
    FFStartup.flags_match = flags == UINT32_C(0xf231);
    FFStartup.main_thread = pthread_main_np() != 0;
    FFStartup.executable_match = executableMatch;
    memcpy(FFStartup.executable_uuid, uuid, sizeof(uuid));
    FFStartup.original_sdl = (uintptr_t)original;
    FFStartup.slide = FFSlide;
    const char *failure = FFCheckSDLOriginal(original, FFStartup.sdl_uuid);
    FFStartup.sdl_match = failure == NULL;
    if (failure) {
        FFStartup.reason = failure;
        fprintf(stderr, "[FrostAutoDevConsole] BOOTSTRAP_BLOCKED run=%s reason=%s\n", FFRun, failure);
        return -1;  
    }
    failure = FFPrepareStartupWrite();
    FFStartup.reason = failure ?: "SDL_INIT_IN_PROGRESS";
    FFStartup.forwarded = YES;
     

    int result = SDL_Init(flags);
    FFStartup.sdl_return = result;
    FFStartup.returned = YES;
    if (!failure) FFStartup.reason = result == 0 ? "MODE_2_SET_SDL_INITIALIZED" : "SDL_INIT_FAILED";
    fprintf(stderr, "[FrostAutoDevConsole] BOOTSTRAP run=%s caller=0x%" PRIxPTR
        " flags=%" PRIu32 " argc=%d wrote_mode=%d sdl_return=%d reason=%s\n",
        FFRun, caller, flags, FFStartup.argc, FFStartup.mode_written != NO, result, FFStartup.reason);
    return result;
}

DYLD_INTERPOSE(FFSDLInit, SDL_Init)

static const char *FFReadObjects(FFSnapshot *s)
{
    unsigned char game[0x3a0], screen[0x590];
    memset(s, 0, sizeof(*s));
    if (!FFRead(FFConsoleMode, &s->mode, sizeof(s->mode))) return "CONSOLE_MODE_UNREADABLE";
    s->mode_read = YES;
    if (s->mode != 2) return "CONSOLE_MODE_NOT_TWO";
    if (!FFRead(FFConsole, &s->console_thread, sizeof(s->console_thread)) || !s->console_thread)
        return "CONSOLE_BACKEND_NOT_INITIALIZED";
    if (!FFRegion(s->console_thread, sizeof(uintptr_t), VM_PROT_READ | VM_PROT_WRITE) ||
        !FFRead(s->console_thread, &s->console_thread_vptr, sizeof(s->console_thread_vptr)) ||
        !FFMainImageAddress(s->console_thread_vptr)) return "CONSOLE_BACKEND_OBJECT_UNREADABLE";
    s->console_thread_valid = YES;
    if (!FFRead(FFGame, game, sizeof(game))) return "GAME_OBJECT_UNREADABLE";
    memcpy(&s->game_vptr, game, sizeof(s->game_vptr));
    memcpy(&s->screen, game + 0x398, sizeof(s->screen));
     

    if (!FFMainImageAddress(s->game_vptr)) return "GAME_VPTR_IMAGE_MISMATCH";
    if (!s->screen || !FFRegion(s->screen, sizeof(screen), VM_PROT_READ | VM_PROT_WRITE) ||
        !FFRead(s->screen, screen, sizeof(screen))) return "CONSOLE_OBJECT_UNREADABLE";
    memcpy(&s->screen_vptr, screen, sizeof(s->screen_vptr));
    if (s->screen_vptr != FFScreenVptr) return "CONSOLE_VPTR_MISMATCH";
    s->active = screen[0x3b4];
    if (s->active > 1) return "CONSOLE_ACTIVE_BYTE_INVALID";
    for (unsigned i = 0; i < 3; ++i) {
        memcpy(&s->elements[i], screen + 0x3c0 + i * sizeof(uintptr_t), sizeof(uintptr_t));
        if (!s->elements[i] || !FFRegion(s->elements[i], 0x280, VM_PROT_READ | VM_PROT_WRITE) ||
            !FFRead(s->elements[i], &s->element_vptrs[i], sizeof(uintptr_t))) return "UI_ELEMENT_UNREADABLE";
        if (s->element_vptrs[i] != FFElementVptr) return "UI_ELEMENT_VPTR_MISMATCH";
    }
    if (!FFRead(FFTimerManager + 8, &s->timer, sizeof(s->timer)) || !s->timer) return "UI_TIMER_MISSING";
    unsigned char timerProbe[8];
    if (!FFRead(s->timer, timerProbe, sizeof(timerProbe))) return "UI_TIMER_UNREADABLE";
    if (!FFRead(FFRenderer + 0x99d, &s->renderer_flag, sizeof(s->renderer_flag))) return "RENDERER_FLAG_UNREADABLE";
    if (s->renderer_flag != 0) return "RENDERER_NATIVE_GATE_CLOSED";
    return NULL;
}

static const char *FFReadLua(FFSnapshot *s)
{
    const char *abort = FFAbortGuard();
    if (abort) return abort;
    if (!FFRead(FFLuaWrapper, &s->lua, sizeof(s->lua)) || !s->lua) return "LUA_STATE_MISSING";
    unsigned char probe[8];
    if (!FFRead((uintptr_t)s->lua, probe, sizeof(probe))) return "LUA_STATE_UNREADABLE";
    s->lua_top = FFLuaGetTop(s->lua);
    s->lua_type = FFLuaType(s->lua, 1);
    s->lua_table = FFLuaToPointer(s->lua, 1);
    if (s->lua_top != 1 || s->lua_type != 5 || !s->lua_table) return "LUA_BASELINE_UNEXPECTED";
    s->lua_status = FFLuaStatus(s->lua);
    if (s->lua_status != 0) return "LUA_STATUS_NOT_READY";
    void *record = calloc(1, 512);  
    if (!record) return "LUA_FRAME_RECORD_ALLOCATION_FAILED";
    s->lua_frame = FFLuaGetStack(s->lua, 0, (lua_Debug *)record);
    free(record);
    if (s->lua_frame != 0) return "LUA_FRAME_ACTIVE_OR_UNKNOWN";
     
    s->lua_hook = FFLuaGetHook(s->lua);
    return NULL;
}

static NSDictionary *FFSnapshotJSON(const FFSnapshot *s)
{
    return @{ @"game_object": FFHex(FFGame), @"game_vptr": FFHex(s->game_vptr),
        @"console_object": FFHex(s->screen), @"console_vptr": FFHex(s->screen_vptr),
        @"ui_elements": @[ FFHex(s->elements[0]), FFHex(s->elements[1]), FFHex(s->elements[2]) ],
        @"ui_timer": FFHex(s->timer), @"renderer_byte_0x99d": @(s->renderer_flag),
        @"console_thread": FFHex(s->console_thread), @"console_thread_vptr": FFHex(s->console_thread_vptr),
        @"console_thread_valid": @(s->console_thread_valid),
        @"active_byte": @(s->active), @"console_mode": @(s->mode), @"lua_state": FFHex((uintptr_t)s->lua),
        @"lua_top": @(s->lua_top), @"lua_type_1": @(s->lua_type), @"lua_status": @(s->lua_status),
        @"lua_frame_0": @(s->lua_frame), @"lua_table_1": FFHex((uintptr_t)s->lua_table),
        @"lua_hook_present": (s->lua_hook != NULL ? @YES : @NO) };
}

static BOOL FFSameContext(const FFSnapshot *a, const FFSnapshot *b)
{
    return a->screen == b->screen && a->screen_vptr == b->screen_vptr && a->timer == b->timer &&
        a->console_thread == b->console_thread && a->console_thread_vptr == b->console_thread_vptr &&
        a->console_thread_valid && b->console_thread_valid &&
        a->elements[0] == b->elements[0] && a->elements[1] == b->elements[1] && a->elements[2] == b->elements[2] &&
        a->lua == b->lua && a->lua_top == b->lua_top && a->lua_type == b->lua_type &&
        a->lua_status == b->lua_status && a->lua_frame == b->lua_frame &&
        a->lua_table == b->lua_table && a->lua_hook == b->lua_hook;
}

static const char *FFBootstrapReady(const FFSnapshot *menu)
{
    if (!FFStartup.seen) return "SDL_INIT_WRAPPER_NOT_OBSERVED";
    if (!FFStartup.executable_match || !FFStartup.sdl_match) return "BOOTSTRAP_IDENTITY_NOT_VERIFIED";
    if (!FFStartup.caller_match || !FFStartup.flags_match || !FFStartup.main_thread)
        return "BOOTSTRAP_CALL_CONTEXT_NOT_VERIFIED";
    if (!FFStartup.code_checks_passed) return "BOOTSTRAP_CODE_NOT_VERIFIED";
    if (!FFStartup.argc_read || FFStartup.argc != 1) return "BOOTSTRAP_ARGUMENT_COUNT_NOT_ONE";
    if (!FFStartup.mode_before_read || FFStartup.mode_before != 0 || !FFStartup.mode_after_read ||
        FFStartup.mode_after != 2 || !FFStartup.mode_written) return "BOOTSTRAP_MODE_WRITE_NOT_CONFIRMED";
    if (!FFStartup.thread_before_read || FFStartup.console_thread_before != 0)
        return "BOOTSTRAP_BACKEND_PRECONDITION_FAILED";
    if (!FFStartup.forwarded || !FFStartup.returned) return "SDL_INIT_NOT_RETURNED";
    if (FFStartup.sdl_return != 0) return "SDL_INIT_FAILED";
    if (!menu->mode_read || menu->mode != 2) return "MENU_CONSOLE_MODE_NOT_TWO";
    if (!menu->console_thread || !menu->console_thread_valid) return "MENU_CONSOLE_BACKEND_NOT_READY";
    return NULL;
}

static const char *FFPublishBootstrap(const FFSnapshot *menu)
{
    const char *failure = FFBootstrapReady(menu);
    NSString *status = failure ? @"BLOCKED" : @"READY";
    NSString *reason = failure ? FFString(failure, 128) : @"NATIVE_MODE_2_BACKEND_INITIALIZED";
    double now = FFTime();
     


    FFPublishedBootstrap = @{
        @"schema": @1, @"kind": @"FROST_AUTO_DEVCONSOLE_BOOTSTRAP",
        @"run": FFString(FFRun, 36), @"pid": @(getpid()), @"status": status, @"reason": reason,
        @"profile": FFString(FFProfile, 16),
        @"wrapper_seen": @(FFStartup.seen), @"forwarded": @(FFStartup.forwarded),
        @"returned": @(FFStartup.returned), @"main_thread": @(FFStartup.main_thread),
        @"caller": FFHex(FFStartup.caller), @"expected_caller": FFHex(FFStartup.expected_caller),
        @"caller_match": @(FFStartup.caller_match), @"flags": @(FFStartup.flags),
        @"flags_match": @(FFStartup.flags_match),
        @"argc": FFStartup.argc_read ? @(FFStartup.argc) : (id)[NSNull null],
        @"sdl_return": FFStartup.returned ? @(FFStartup.sdl_return) : (id)[NSNull null],
        @"console_mode_before": FFStartup.mode_before_read ? @(FFStartup.mode_before) : (id)[NSNull null],
        @"console_mode_after": FFStartup.mode_after_read ? @(FFStartup.mode_after) : (id)[NSNull null],
        @"console_mode_at_menu": menu->mode_read ? @(menu->mode) : (id)[NSNull null],
        @"console_thread_before": FFStartup.thread_before_read ? FFHex(FFStartup.console_thread_before) : (id)[NSNull null],
        @"console_thread_at_menu": FFHex(menu->console_thread),
        @"console_thread_present": (menu->console_thread != 0 ? @YES : @NO),
        @"console_thread_valid": @(menu->console_thread_valid),
        @"mode_write_attempted": @(FFStartup.mode_write_attempted),
        @"mode_write_api_result": FFStartup.mode_write_attempted ? @(FFStartup.write_result) : (id)[NSNull null],
        @"console_mode_written_by_module": @(FFStartup.mode_written),
        @"arguments_modified_by_module": @NO, @"game_code_patched": @NO,
        @"game_console_init_called_by_module": @NO, @"lua_chunks_executed": @NO,
        @"code_checks_passed": @(FFStartup.code_checks_passed),
        @"startup_reason": FFString(FFStartup.reason, 128),
        @"observed_on_operation": @"OPEN", @"monotonic": now >= 0 ? @(now) : (id)[NSNull null],
        @"identity": @{
            @"executable_uuid": FFStartup.executable_uuid[0] ? FFString(FFStartup.executable_uuid, 36) : (id)[NSNull null],
            @"executable_match": @(FFStartup.executable_match),
            @"expected_uuid": FFString(FFGameUUID, 36), @"architecture": @"x86_64",
            @"vmaddr_slide": @((long long)FFStartup.slide),
            @"sdl_uuid": FFStartup.sdl_uuid[0] ? FFString(FFStartup.sdl_uuid, 36) : (id)[NSNull null],
            @"sdl_expected_uuid": FFString(FFSDLUUID, 36), @"sdl_match": @(FFStartup.sdl_match),
            @"sdl_path": FFString(FFSDLPath, PATH_MAX - 1), @"sdl_original": FFHex(FFStartup.original_sdl)
        },
        @"startup_code": @[
            @{ @"id": @"sdl_app_run", @"bytes": @240, @"sha256": FFString(FFStartup.run_hash, 64) },
            @{ @"id": @"process_console_params", @"bytes": @1184, @"sha256": FFString(FFStartup.parser_hash, 64) }
        ]
    };
    FFResult[@"bootstrap"] = FFPublishedBootstrap;
    const char *publication = NULL;
    BOOL published = FFPublishDocument(FFPublishedBootstrap, "Bootstrap", &publication);
    fprintf(stderr, "[FrostAutoDevConsole] BOOTSTRAP_RESULT run=%s status=%s reason=%s output=%s\n",
        FFRun, status.UTF8String, reason.UTF8String, publication);
    return published ? failure : "BOOTSTRAP_PUBLICATION_FAILED";
}

static void FFPerform(void)
{
    const BOOL opening = FFCurrentPhase == FFAwaitOpen;
    const char *failure = FFClaim(opening ? "Open" : "Close");
    if (failure) { FFBlocked(failure); return; }
    failure = FFAbortGuard();
    if (!failure && !pthread_main_np()) failure = "NOT_MAIN_THREAD";
    FFResult[@"main_thread"] = pthread_main_np() != 0 ? @YES : @NO;
    if (!failure) failure = FFPrepareNative();
    FFSnapshot before, after;
    memset(&before, 0, sizeof(before));
    memset(&after, 0, sizeof(after));
    if (!failure) failure = FFReadObjects(&before);
    if (before.mode_read) FFResult[@"console_mode_before"] = @(before.mode);
    if (opening) {
        const char *bootstrapFailure = FFPublishBootstrap(&before);
        if (!failure) failure = bootstrapFailure;
    } else if (!FFPublishedBootstrap || ![FFPublishedBootstrap[@"status"] isEqualToString:@"READY"])
        failure = failure ?: "BOOTSTRAP_NOT_READY";
    if (!failure) {
        FFResult[@"console_object"] = FFHex(before.screen);
        if (!opening && before.screen != FFOpenedScreen) failure = "OPENED_CONSOLE_INSTANCE_CHANGED";
        if (!opening && before.console_thread != FFOpenedConsoleThread) failure = "OPENED_CONSOLE_BACKEND_CHANGED";
    }
    if (!failure) failure = FFReadLua(&before);
    if (!failure) failure = FFAbortGuard();  
    if (failure) { FFBlocked(failure); return; }
    bool active = FFIsActive((const void *)FFGame);
    FFResult[@"before_active"] = @(active);
    FFResult[@"before"] = FFSnapshotJSON(&before);
    if (active != (before.active != 0)) { FFBlocked("GETTER_AND_ACTIVE_BYTE_DISAGREE"); return; }
    if (opening && active) { FFBlocked("CONSOLE_ALREADY_ACTIVE_BEFORE_OPEN"); return; }
    FFResult[@"guard_checks_passed"] = @YES;
    if (opening || active) {
        failure = FFAbortGuard();  
        if (failure) { FFBlocked(failure); return; }
         
        uintptr_t currentScreen = 0;
        int32_t currentMode = -1;
        if (!FFRead(FFGame + 0x398, &currentScreen, sizeof(currentScreen)) || currentScreen != before.screen ||
            !FFRead(FFConsoleMode, &currentMode, sizeof(currentMode)) || currentMode != 2) {
            FFBlocked("CONTEXT_CHANGED_BEFORE_TOGGLE"); return;
        }
        FFResult[@"toggle_called"] = @YES;
        FFToggle((void *)before.screen);  
    }
    failure = FFReadObjects(&after);
    if (after.mode_read) FFResult[@"console_mode_after"] = @(after.mode);
    if (!failure) {
        if (after.screen != before.screen) failure = "CONSOLE_INSTANCE_CHANGED_AFTER_TOGGLE";
    }
    if (!failure) failure = FFReadLua(&after);
    if (!failure) failure = FFAbortGuard();  
    if (!failure) {
        bool result = FFIsActive((const void *)FFGame);
        FFResult[@"after_active"] = @(result);
        FFResult[@"after"] = FFSnapshotJSON(&after);
        if (result != (after.active != 0)) failure = "POST_GETTER_AND_ACTIVE_BYTE_DISAGREE";
        else if (!FFSameContext(&before, &after)) failure = "CONTEXT_CHANGED_DURING_OPERATION";
        else if (result != (opening ? true : false)) failure = "EXPECTED_ACTIVE_TRANSITION_MISSING";
    }
    if (failure) { FFBlocked(failure); return; }
    FFResult[@"lua_context_unchanged"] = @YES;
    FFResult[@"console_mode_unchanged"] = @YES;
    NSString *status = opening ? @"ACTIVE" : @"INACTIVE";
    NSString *reason = opening ? @"NATIVE_OPEN_COMPLETED_VISUAL_CONFIRMATION_PENDING" :
        active ? @"NATIVE_CLOSE_COMPLETED_VISUAL_CONFIRMATION_PENDING" : @"ALREADY_INACTIVE";
    if (!FFPublish(status, reason)) { FFFinish(); return; }
    if (opening) {
         

        if (FFDeveloperProfile) { FFFinish(); return; }
        FFOpenedScreen = before.screen;
        FFOpenedConsoleThread = before.console_thread;
        FFCurrentPhase = FFAwaitClose;
        FFPhaseTime = FFTime();
        FFTriggerPublicationTime = 0;
        FFResult = nil;
         
    } else FFFinish();
}

static void FFPoll(void *unused)
{
    (void)unused;
    @autoreleasepool {
        if (FFCurrentPhase == FFFinished) return;
        @try {
            if (!pthread_main_np()) { FFBlocked("NOT_MAIN_THREAD"); return; }
            double now = FFTime();
            if (now < 0) { FFBlocked("CLOCK_UNAVAILABLE"); return; }
            int abort = FFReadTrigger("Abort.trigger", &FFAbortPublicationTime);
            if (abort == 1) { FFBlocked("CONTROLLER_ABORT"); return; }
            if (abort < 0) { FFBlocked("INVALID_ABORT_TRIGGER"); return; }
            if (now - FFPhaseTime >= FFTriggerSeconds) {
                if (!FFResult) FFNewResult();
                (void)FFPublish(@"TIMEOUT", @"TRIGGER_TIMEOUT"); FFFinish(); return;
            }
            if (abort == 0) {
                const char *name = FFCurrentPhase == FFAwaitOpen ? "Open.trigger" : "Close.trigger";
                int trigger = FFReadTrigger(name, &FFTriggerPublicationTime);
                if (trigger < 0) { FFBlocked("INVALID_OPERATION_TRIGGER"); return; }
                if (trigger == 1) {
                    if (!FFResult) FFNewResult();
                    FFResult[@"trigger_monotonic"] = @(now);
                    FFPerform();
                }
            }
        } @catch (__unused NSException *exception) {
            FFBlocked("NATIVE_MODULE_OBJC_EXCEPTION"); return;
        }
        if (FFCurrentPhase != FFFinished)
            dispatch_after_f(dispatch_time(DISPATCH_TIME_NOW, 500 * NSEC_PER_MSEC),
                dispatch_get_main_queue(), NULL, FFPoll);
    }
}

static void FFStartMain(void *unused)
{
    (void)unused;
    @autoreleasepool {
        fprintf(stderr, "[FrostAutoDevConsole] MAIN_QUEUE run=%s pid=%ld\n", FFRun, (long)getpid());
        FFNewResult();
        if (!pthread_main_np()) { FFBlocked("NOT_MAIN_THREAD"); return; }
        if (FFConfigurationError) { FFBlocked(FFConfigurationError); return; }
         
        const char *failure = FFVerifyExecutable();
        if (failure) { FFBlocked(failure); return; }
        failure = FFOpenDirectory();
        if (failure) { FFBlocked(failure); return; }
        FFPoll(NULL);
    }
}

__attribute__((constructor)) static void FFAutoDevConsoleBoot(void)
{
    const char *run = getenv("FF_ORIGINAL_CONSOLE_RUN");
    if (!FFValidUUID(run)) return;
    memcpy(FFRun, run, sizeof(FFRun));
    FFDirectoryPath = FFCopyPath("FF_ORIGINAL_CONSOLE_DIRECTORY");
    FFExecutablePath = FFCopyPath("FF_ORIGINAL_CONSOLE_EXECUTABLE");
    FFSDLPath = FFCopyPath("FF_AUTO_DEVCONSOLE_SDL");
    FFBootTime = FFTime();
    FFPhaseTime = FFBootTime;
    FFStartup.argc = -1;
    FFStartup.mode_before = -1;
    FFStartup.mode_after = -1;
    const char *profile = getenv("FF_AUTO_DEVCONSOLE_PROFILE");
    if (profile) {
        if (strcmp(profile, "DEVELOPER") == 0) {
            FFDeveloperProfile = YES;
            FFProfile = "DEVELOPER";
        } else {
            FFProfile = "INVALID";
            FFConfigurationError = "INVALID_AUTO_DEVCONSOLE_PROFILE";
        }
    }
    if (!FFConfigurationError) {
        if (!FFDirectoryPath || !FFExecutablePath || !FFSDLPath) FFConfigurationError = "INVALID_CONFIGURATION";
        else if (FFBootTime < 0) FFConfigurationError = "CLOCK_UNAVAILABLE";
    }
    FFConfigurationPrepared = YES;
    fprintf(stderr, "[FrostAutoDevConsole] BOOT run=%s pid=%ld\n", FFRun, (long)getpid());
    dispatch_async_f(dispatch_get_main_queue(), NULL, FFStartMain);
}

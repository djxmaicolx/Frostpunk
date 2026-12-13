 





#ifndef _POSIX_C_SOURCE
#define _POSIX_C_SOURCE 200809L
#endif
#ifndef _DARWIN_C_SOURCE
#define _DARWIN_C_SOURCE 1
#endif
#ifndef _XOPEN_SOURCE
#define _XOPEN_SOURCE 700
#endif

#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <unistd.h>

enum {
    FF_FRAME_MAX = 4096,
    FF_FILE_MAX = 16 * 1024 * 1024,
    FF_DIAGNOSTIC_MAX = 256 * 1024,
    FF_SCRIPT_MAX = 64 * 1024,
    FF_EINTR_MAX = 16
};

typedef struct {
    int fd;
    int parent_fd;
    char *path;
    char *parent;
    char *name;
    dev_t device;
    ino_t inode;
    dev_t parent_device;
    ino_t parent_inode;
    uid_t owner;
    size_t bytes;
    size_t limit;
    int failed;
    int error_number;
    const char *reason;
} FFFile;

#define FF_FILE_INITIALIZER { .fd = -1, .parent_fd = -1 }

#ifdef FF_LOGGER_PORTABLE_TEST
 
static ssize_t (*ff_test_write)(int, const void *, size_t) = write;
#define FF_WRITE(fd, data, length) ff_test_write((fd), (data), (length))
#else
#define FF_WRITE(fd, data, length) write((fd), (data), (length))
#endif

static int ff_fail(FFFile *file, const char *reason)
{
    if (!file->failed) {
        file->failed = 1;
        file->reason = reason;
        file->error_number = errno;
    }
    return 0;
}

static void ff_close(FFFile *file)
{
    if (file->fd >= 0)
        close(file->fd);
    if (file->parent_fd >= 0)
        close(file->parent_fd);
    file->fd = file->parent_fd = -1;
    free(file->path);
    free(file->parent);
    free(file->name);
    file->path = file->parent = file->name = NULL;
}

static int ff_directory_ok(const struct stat *st, uid_t owner)
{
    return S_ISDIR(st->st_mode) && st->st_uid == owner &&
           (st->st_mode & 0022) == 0;
}

static int ff_file_ok(const struct stat *st, uid_t owner)
{
    return S_ISREG(st->st_mode) && st->st_uid == owner &&
           st->st_nlink == 1 && (st->st_mode & 0077) == 0;
}

static int ff_identity(FFFile *file)
{
    struct stat held, path, parent, parent_path;
    if (file->failed || file->fd < 0 || file->parent_fd < 0)
        return 0;
    if (fstat(file->parent_fd, &parent) != 0 ||
        lstat(file->parent, &parent_path) != 0 ||
        !ff_directory_ok(&parent, file->owner) ||
        !ff_directory_ok(&parent_path, file->owner) ||
        parent.st_dev != file->parent_device ||
        parent.st_ino != file->parent_inode ||
        parent_path.st_dev != file->parent_device ||
        parent_path.st_ino != file->parent_inode)
        return ff_fail(file, "parent identity changed");
    if (fstat(file->fd, &held) != 0 || lstat(file->path, &path) != 0 ||
        !ff_file_ok(&held, file->owner) || !ff_file_ok(&path, file->owner) ||
        held.st_dev != file->device || held.st_ino != file->inode ||
        path.st_dev != file->device || path.st_ino != file->inode ||
        held.st_size < 0 || path.st_size < 0 ||
        (uintmax_t)held.st_size != (uintmax_t)file->bytes ||
        (uintmax_t)path.st_size != (uintmax_t)file->bytes)
        return ff_fail(file, "file identity or size changed");
    return 1;
}

static int ff_create(FFFile *file, const char *path, size_t limit)
{
    struct stat parent, created;
    char *canonical = NULL;
    const char *slash;
    size_t parent_length;

    if (file->fd >= 0 || file->parent_fd >= 0 || file->failed)
        return ff_fail(file, "file instance already used");
    if (!path || path[0] != '/' || !(slash = strrchr(path, '/')) ||
        slash[1] == '\0' || !strcmp(slash + 1, ".") ||
        !strcmp(slash + 1, "..") || limit == 0)
        return ff_fail(file, "invalid absolute file path or budget");

    file->owner = geteuid();
    file->limit = limit;
    file->path = strdup(path);
    file->name = strdup(slash + 1);
    parent_length = slash == path ? 1 : (size_t)(slash - path);
    file->parent = malloc(parent_length + 1);
    if (!file->path || !file->name || !file->parent)
        goto failed;
    memcpy(file->parent, path, parent_length);
    file->parent[parent_length] = '\0';

    canonical = realpath(file->parent, NULL);
    if (!canonical || strcmp(canonical, file->parent) != 0) {
        ff_fail(file, "parent path must be canonical without symlinks");
        goto failed;
    }
    free(canonical);
    canonical = NULL;
    file->parent_fd = open(file->parent,
                          O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
    if (file->parent_fd < 0 || fstat(file->parent_fd, &parent) != 0 ||
        !ff_directory_ok(&parent, file->owner)) {
        ff_fail(file, "unsafe file parent");
        goto failed;
    }
    file->parent_device = parent.st_dev;
    file->parent_inode = parent.st_ino;
    file->fd = openat(file->parent_fd, file->name,
                      O_WRONLY | O_APPEND | O_CREAT | O_EXCL |
                      O_NOFOLLOW | O_CLOEXEC, 0600);
    if (file->fd < 0 || fstat(file->fd, &created) != 0 ||
        !ff_file_ok(&created, file->owner) || created.st_size != 0) {
        ff_fail(file, "exclusive file creation failed");
        goto failed;
    }
    file->device = created.st_dev;
    file->inode = created.st_ino;
    file->bytes = 0;
    if (!ff_identity(file))
        goto failed;
    return 1;

failed:
    free(canonical);
    ff_fail(file, "file allocation or creation failed");
    ff_close(file);
    return 0;
}

static int ff_append(FFFile *file, const void *data, size_t length)
{
    size_t position = 0;
    unsigned int interruptions = 0;
    if (file->failed)
        return 0;
    if (!data || length == 0 || file->bytes > file->limit ||
        length > file->limit - file->bytes)
        return ff_fail(file, "invalid write length or exhausted budget");
    if (!ff_identity(file))
        return 0;
    while (position < length) {
        ssize_t result = FF_WRITE(file->fd,
                                  (const unsigned char *)data + position,
                                  length - position);
        if (result < 0 && errno == EINTR && interruptions++ < FF_EINTR_MAX)
            continue;
        if (result <= 0 || (size_t)result > length - position)
            return ff_fail(file, "write failed or made no progress");
        position += (size_t)result;
        file->bytes += (size_t)result;
    }
     
    return ff_identity(file);
}

static int ff_frame(FFFile *file, const unsigned char *payload, size_t length)
{
    char line[2 * FF_FRAME_MAX + 80];
    static const char digits[] = "0123456789abcdef";
    size_t position;
    int header;
    if (file->failed)
        return 0;
    if (!payload || length == 0 || length > FF_FRAME_MAX)
        return ff_fail(file, "payload must contain 1..4096 bytes");
    header = snprintf(line, sizeof(line), "FROSTLOGGER_FRAME_V1: %zu:", length);
    if (header <= 0 || (size_t)header + 2 * length + 1 > sizeof(line))
        return ff_fail(file, "frame formatting failed");
    position = (size_t)header;
    for (size_t i = 0; i < length; ++i) {
        line[position++] = digits[payload[i] >> 4];
        line[position++] = digits[payload[i] & 15];
    }
    line[position++] = '\n';
    return ff_append(file, line, position);
}

#ifndef FF_LOGGER_PORTABLE_TEST
#ifndef __APPLE__
#error "Native registration requires the macOS SDK; use the portable writer test mode on other hosts."
#endif
#include <stdarg.h>
#include <pthread.h>
#include <dlfcn.h>
#include <dispatch/dispatch.h>
#include <mach-o/dyld.h>

typedef struct lua_State lua_State;
typedef struct lua_Debug lua_Debug;
typedef void (*LuaHook)(lua_State *, lua_Debug *);

 
static int (*gettop)(lua_State *);
static void (*settop)(lua_State *, int);
static int (*checkstack)(lua_State *, int);
static int (*luatype)(lua_State *, int);
static int (*loadbuffer)(lua_State *, const char *, size_t, const char *);
static int (*pcall)(lua_State *, int, int, int);
static const char *(*tolstring)(lua_State *, int, size_t *);
static LuaHook (*gethook)(lua_State *);
static const void *(*topointer)(lua_State *, int);
static int (*getstack)(lua_State *, int, lua_Debug *);
static int (*luastatus)(lua_State *);
static void (*pushcclosure)(lua_State *, int (*)(lua_State *), int);
static void (*pushboolean)(lua_State *, int);

static void *wrapper;
static lua_State *registered_state;
static unsigned int attempts;
static int writer_diagnosed;
static FFFile frames = FF_FILE_INITIALIZER;
static FFFile diagnostics = FF_FILE_INITIALIZER;
static char *script_path;
static char *trigger_path;

static void logmsg(const char *format, ...)
{
    char line[2048];
    va_list args;
    int count;
    size_t length;
    if (diagnostics.failed || diagnostics.fd < 0)
        return;
    va_start(args, format);
    count = vsnprintf(line, sizeof(line) - 1, format, args);
    va_end(args);
    if (count < 0)
        return;
    length = (size_t)count;
    if (length >= sizeof(line) - 1) {
        const char suffix[] = " [truncated]";
        length = sizeof(line) - 2;
        memcpy(line + length - (sizeof(suffix) - 1), suffix, sizeof(suffix) - 1);
    }
    line[length++] = '\n';
    (void)ff_append(&diagnostics, line, length);
}

static void *resolve(const char *name)
{
    void *p = dlsym(RTLD_DEFAULT, name);
    Dl_info info;
    memset(&info, 0, sizeof(info));
    if (!p || !dladdr(p, &info) ||
        info.dli_fbase != (const void *)_dyld_get_image_header(0)) {
        logmsg("SYMBOL REJECTED: %s", name);
        return NULL;
    }
    logmsg("RESOLVED: %s = %p", name, p);
    return p;
}

#define RESOLVE(target, symbol) \
    do { \
        target = (__typeof__(target))resolve(symbol); \
        if (!target) return 0; \
    } while (0)

static int resolve_api(void)
{
    wrapper = resolve("gLuaWrapper");
    if (!wrapper)
        return 0;
    uintptr_t expected = 0x102dcb578ULL +
                         (uintptr_t)_dyld_get_image_vmaddr_slide(0);
    if ((uintptr_t)wrapper != expected) {
        logmsg("WRAPPER ADDRESS MISMATCH");
        return 0;
    }
    RESOLVE(gettop, "lua_gettop");
    RESOLVE(settop, "lua_settop");
    RESOLVE(checkstack, "lua_checkstack");
    RESOLVE(luatype, "lua_type");
    RESOLVE(loadbuffer, "luaL_loadbuffer");
    RESOLVE(pcall, "lua_pcall");
    RESOLVE(tolstring, "lua_tolstring");
    RESOLVE(gethook, "lua_gethook");
    RESOLVE(topointer, "lua_topointer");
    RESOLVE(getstack, "lua_getstack");
    RESOLVE(luastatus, "lua_status");
    RESOLVE(pushcclosure, "lua_pushcclosure");
    RESOLVE(pushboolean, "lua_pushboolean");
    logmsg("LUA API RESOLVED");
    return 1;
}

static int active_frame(lua_State *L)
{
    void *record = calloc(1, 512);
    if (!record)
        return -1;
    int result = getstack(L, 0, (lua_Debug *)record);
    free(record);
    return result;
}

static void diagnose_writer(void)
{
    if (!writer_diagnosed && frames.failed) {
        writer_diagnosed = 1;
        logmsg("TRANSPORT FAILED: %s (errno=%d)",
               frames.reason ? frames.reason : "unspecified", frames.error_number);
    }
}

static int logger_write(lua_State *L)
{
    size_t length = 0;
    const char *payload = NULL;
    lua_State *current = NULL;
    int ok = 0;
     
    if (!pthread_main_np() || !wrapper || !registered_state) {
        ff_fail(&frames, "writer called outside registered main-thread context");
        diagnose_writer();
        return 0;
    }
    memcpy(&current, wrapper, sizeof(current));
    if (L != registered_state || current != registered_state) {
        ff_fail(&frames, "writer Lua state identity changed");
        diagnose_writer();
        return 0;
    }
    if (gettop(L) == 1 && luatype(L, 1) == 4)
        payload = tolstring(L, 1, &length);
    if (payload)
        ok = ff_frame(&frames, (const unsigned char *)payload, length);
    else
        ff_fail(&frames, "writer requires one string argument");
    diagnose_writer();
    pushboolean(L, ok);
    return 1;
}

static char *read_registration(size_t *length)
{
    struct stat before, after, path;
    char *code = NULL;
    int fd = -1;
    size_t position = 0;
    unsigned int interruptions = 0;
    unsigned char extra;
    if (!script_path || script_path[0] != '/')
        goto failed;
    fd = open(script_path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC);
    if (fd < 0 || fstat(fd, &before) != 0 ||
        !S_ISREG(before.st_mode) || before.st_uid != geteuid() ||
        before.st_nlink != 1 || (before.st_mode & 0022) != 0 ||
        before.st_size <= 0 || before.st_size > FF_SCRIPT_MAX)
        goto failed;
    code = malloc((size_t)before.st_size + 1);
    if (!code)
        goto failed;
    while (position < (size_t)before.st_size) {
        ssize_t count = read(fd, code + position, (size_t)before.st_size - position);
        if (count < 0 && errno == EINTR && interruptions++ < FF_EINTR_MAX)
            continue;
        if (count <= 0)
            goto failed;
        position += (size_t)count;
    }
    if (read(fd, &extra, 1) != 0 || fstat(fd, &after) != 0 ||
        lstat(script_path, &path) != 0 ||
        !S_ISREG(path.st_mode) || path.st_uid != geteuid() ||
        path.st_nlink != 1 || (path.st_mode & 0022) != 0 ||
        before.st_dev != after.st_dev || before.st_ino != after.st_ino ||
        before.st_size != after.st_size ||
        before.st_mtimespec.tv_sec != after.st_mtimespec.tv_sec ||
        before.st_mtimespec.tv_nsec != after.st_mtimespec.tv_nsec ||
        after.st_dev != path.st_dev || after.st_ino != path.st_ino ||
        after.st_size != path.st_size ||
        after.st_mtimespec.tv_sec != path.st_mtimespec.tv_sec ||
        after.st_mtimespec.tv_nsec != path.st_mtimespec.tv_nsec ||
        memchr(code, '\0', position))
        goto failed;
    code[position] = '\0';
    close(fd);
    *length = position;
    return code;

failed:
    if (fd >= 0)
        close(fd);
    free(code);
    logmsg("ABORT: INVALID OR CHANGING REGISTRATION SCRIPT");
    return NULL;
}

static void execute_registration(void *context)
{
    (void)context;
    struct stat trigger;
    if (!pthread_main_np()) {
        logmsg("ERROR: NOT MAIN THREAD");
        return;
    }
    if (attempts == 0)
        logmsg("MAIN QUEUE SERVICED");
    if (lstat(trigger_path, &trigger) != 0) {
        if (errno != ENOENT) {
            logmsg("ABORT: TRIGGER CHECK FAILED");
            return;
        }
        if (++attempts >= 600) {
            logmsg("TRIGGER TIMEOUT");
            return;
        }
        dispatch_after_f(dispatch_time(DISPATCH_TIME_NOW, 500 * NSEC_PER_MSEC),
                         dispatch_get_main_queue(), NULL, execute_registration);
        return;
    }
    if (!S_ISREG(trigger.st_mode) || trigger.st_uid != geteuid() ||
        trigger.st_nlink != 1 || (trigger.st_mode & 0022) != 0) {
        logmsg("ABORT: UNSAFE TRIGGER");
        return;
    }
    logmsg("EXECUTION SIGNAL RECEIVED");
    logmsg("MAIN THREAD VERIFIED");
    if (!resolve_api())
        return;

    lua_State *L = NULL;
    memcpy(&L, wrapper, sizeof(L));
    if (!L) {
        logmsg("ERROR: LUA STATE UNAVAILABLE");
        return;
    }
    logmsg("LUA STATE AVAILABLE: %p", (void *)L);
    int initial = gettop(L);
    logmsg("INITIAL STACK: %d", initial);
    if (initial != 1 || luatype(L, 1) != 5) {
        logmsg("ABORT: UNEXPECTED BASELINE STACK");
        return;
    }
    const void *original_table = topointer(L, 1);
    if (!original_table) {
        logmsg("ABORT: TABLE IDENTITY UNAVAILABLE");
        return;
    }
    logmsg("BASELINE TABLE: %p", original_table);
    int state_status = luastatus(L);
    logmsg("LUA STATE STATUS: %d", state_status);
    if (state_status != 0) {
        logmsg("ABORT: LUA STATE NOT READY");
        return;
    }
    int frame = active_frame(L);
    logmsg("ACTIVE LUA FRAME: %d", frame);
    if (frame != 0) {
        logmsg("ABORT: ACTIVE OR UNKNOWN LUA FRAME");
        return;
    }
    logmsg("BASELINE STACK VERIFIED");
    logmsg("NO ACTIVE LUA FRAME");
    if (gethook(L) != NULL) {
        logmsg("ABORT: LUA DEBUG HOOK ACTIVE");
        return;
    }
    if (!checkstack(L, 8)) {
        logmsg("ABORT: STACK CAPACITY");
        return;
    }
    size_t code_length = 0;
    char *code = read_registration(&code_length);
    if (!code)
        return;
    registered_state = L;
    int status = loadbuffer(L, code, code_length, "@FrostLoggerL3bRegistration");
    free(code);
    logmsg("LUA LOAD STATUS: %d", status);
    if (status == 0) {
        pushcclosure(L, logger_write, 0);
        status = pcall(L, 1, 2, 0);
        logmsg("LUA PCALL STATUS: %d", status);
    }
    int success = 0;
    if (status == 0 && gettop(L) == initial + 2 &&
        luatype(L, -2) == 4 && luatype(L, -1) == 4) {
        const char *marker = tolstring(L, -2, NULL);
        const char *session = tolstring(L, -1, NULL);
        if (marker && session) {
            logmsg("RESULT: %s", marker);
            logmsg("BRIDGE SESSION: %s", session);
            success = strcmp(marker, "FROSTLOGGER_L3B_OK") == 0;
        }
    }
    if (status != 0 && luatype(L, -1) == 4) {
        const char *error = tolstring(L, -1, NULL);
        if (error)
            logmsg("LUA ERROR: %s", error);
    }
    if (gettop(L) < initial || luatype(L, 1) != 5 ||
        topointer(L, 1) != original_table) {
        ff_fail(&frames, "registration changed baseline Lua table");
        diagnose_writer();
        logmsg("ABORT: BASELINE TABLE CHANGED");
        return;
    }
    settop(L, initial);
    int final = gettop(L);
    logmsg("FINAL STACK: %d", final);
    int table_preserved = final == initial && luatype(L, 1) == 5 &&
                          topointer(L, 1) == original_table;
    logmsg("BASELINE TABLE PRESERVED: %s", table_preserved ? "YES" : "NO");
    int final_frame = active_frame(L);
    logmsg("FINAL ACTIVE LUA FRAME: %d", final_frame);
    logmsg("FINAL LUA STATE STATUS: %d", luastatus(L));
    if (success && !frames.failed && final == initial && table_preserved &&
        final_frame == 0 && luastatus(L) == 0) {
        logmsg("NATIVE LUA REGISTRATION SUCCESS");
        logmsg("LUA STACK RESTORED");
        logmsg("=== FROSTLOGGER L3B REGISTERED ===");
    } else {
        ff_fail(&frames, "registration or restoration did not complete");
        diagnose_writer();
        logmsg("=== FROSTLOGGER L3B REGISTRATION FAILED ===");
    }
}

__attribute__((constructor))
static void frost_logger_init(void)
{
    const char *log_path = getenv("FF_L3B_LOG");
    const char *diagnostic_path = getenv("FF_L3B_DIAGNOSTIC");
    const char *script = getenv("FF_L3B_SCRIPT");
    const char *trigger = getenv("FF_L3B_TRIGGER");
    if (geteuid() == 0 || geteuid() != getuid() || !log_path ||
        !diagnostic_path || !script || !trigger || script[0] != '/' ||
        trigger[0] != '/' || !strcmp(log_path, diagnostic_path) ||
        !strcmp(log_path, script) || !strcmp(log_path, trigger) ||
        !strcmp(diagnostic_path, script) || !strcmp(diagnostic_path, trigger) ||
        !strcmp(script, trigger)) {
        fputs("FrostLogger L3b: invalid environment or user; registration not scheduled.\n", stderr);
        return;
    }
    script_path = strdup(script);
    trigger_path = strdup(trigger);
    if (!script_path || !trigger_path ||
        !ff_create(&diagnostics, diagnostic_path, FF_DIAGNOSTIC_MAX)) {
        fputs("FrostLogger L3b: diagnostic initialization failed.\n", stderr);
        return;
    }
    logmsg("FROSTLOGGER L3B LOADED");
    logmsg("PID=%ld", (long)getpid());
    if (!ff_create(&frames, log_path, FF_FILE_MAX)) {
        diagnose_writer();
        logmsg("ABORT: FRAME FILE INITIALIZATION FAILED");
        return;
    }
    dispatch_async_f(dispatch_get_main_queue(), NULL, execute_registration);
}

__attribute__((destructor))
static void frost_logger_close(void)
{
     
    ff_close(&frames);
    ff_close(&diagnostics);
    free(script_path);
    free(trigger_path);
}
#endif

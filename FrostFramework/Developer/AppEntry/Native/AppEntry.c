 



#include <errno.h>
#include <fcntl.h>
#include <inttypes.h>
#include <limits.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/file.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <time.h>
#include <unistd.h>

#if !defined(FF_FINDER_ENTRY_TEST)
#if !defined(__APPLE__)
#error AppEntry requires macOS.
#endif
#include <dlfcn.h>
#include <mach-o/dyld.h>
extern char **environ;
#endif

#define FF_ENTRY_LIMIT 1024
#define FF_PENDING_LIMIT 256

static bool FFSafeAbsolutePath(const char *path)
{
    if (!path || path[0] != '/' || strlen(path) >= PATH_MAX) return false;
    for (const unsigned char *p = (const unsigned char *)path; *p; ++p)
        if (*p < 32 || *p == 127 || *p == ':') return false;
    return true;
}

static bool FFSameNode(const struct stat *a, const struct stat *b)
{
    return a->st_dev == b->st_dev && a->st_ino == b->st_ino;
}

static bool FFOwnRegular(const struct stat *st, mode_t mode)
{
    return S_ISREG(st->st_mode) && st->st_uid == geteuid() &&
           st->st_nlink == 1 && (st->st_mode & 07777) == mode;
}

static bool FFPrivateDirectory(int fd)
{
    struct stat st;
    return fstat(fd, &st) == 0 && S_ISDIR(st.st_mode) &&
           st.st_uid == geteuid() && (st.st_mode & 07777) == 0700;
}

 
static int FFOpenCanonicalDirectory(const char *path, bool private_directory)
{
    char canonical[PATH_MAX];
    struct stat by_path, by_fd;
    if (!FFSafeAbsolutePath(path) || !realpath(path, canonical) ||
        strcmp(path, canonical) != 0 || lstat(path, &by_path) != 0 ||
        !S_ISDIR(by_path.st_mode) || by_path.st_uid != geteuid() ||
        (by_path.st_mode & 0022) != 0) {
        errno = EINVAL;
        return -1;
    }
    int fd = open(path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
    if (fd < 0) return -1;
    if (fstat(fd, &by_fd) != 0 || !FFSameNode(&by_path, &by_fd) ||
        (private_directory && !FFPrivateDirectory(fd))) {
        close(fd);
        errno = EINVAL;
        return -1;
    }
    return fd;
}

static bool FFCanonicalUUID(const char *text)
{
    if (!text || strlen(text) != 36) return false;
    for (size_t i = 0; i != 36; ++i) {
        if (i == 8 || i == 13 || i == 18 || i == 23) {
            if (text[i] != '-') return false;
        } else if (!((text[i] >= '0' && text[i] <= '9') ||
                     (text[i] >= 'A' && text[i] <= 'F'))) return false;
    }
    return true;
}

static void FFUUIDFromBytes(const unsigned char bytes[16], char output[37])
{
    static const char digits[] = "0123456789ABCDEF";
    size_t position = 0;
    for (size_t i = 0; i != 16; ++i) {
        if (i == 4 || i == 6 || i == 8 || i == 10) output[position++] = '-';
        output[position++] = digits[bytes[i] >> 4];
        output[position++] = digits[bytes[i] & 15];
    }
    output[position] = '\0';
}

static bool FFWriteAll(int fd, const char *bytes, size_t count)
{
    while (count != 0) {
        ssize_t written = write(fd, bytes, count);
        if (written < 0 && errno == EINTR) continue;
        if (written <= 0) return false;
        bytes += (size_t)written;
        count -= (size_t)written;
    }
    return true;
}

 

static bool FFExclusiveText(int directory, const char *name, const char *text,
                            size_t limit)
{
    size_t size = strlen(text);
    if (!size || size > limit) { errno = EINVAL; return false; }
    int fd = openat(directory, name,
                    O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0600);
    if (fd < 0) return false;
    struct stat st;
    bool ok = fstat(fd, &st) == 0 && FFOwnRegular(&st, 0600) &&
              FFWriteAll(fd, text, size) && fsync(fd) == 0;
    int saved = errno;
    if (close(fd) != 0 && ok) { ok = false; saved = errno; }
    errno = saved;
    return ok;
}

static int FFOpenLock(int directory, const char *name, bool create)
{
    int flags = O_RDWR | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC;
    if (create) flags |= O_CREAT;
    int fd = openat(directory, name, flags, 0600);
    if (fd < 0) return -1;
    struct stat from_fd, from_path;
    if (fstat(fd, &from_fd) != 0 || !FFOwnRegular(&from_fd, 0600) ||
        fstatat(directory, name, &from_path, AT_SYMLINK_NOFOLLOW) != 0 ||
        !FFSameNode(&from_fd, &from_path) ||
        flock(fd, LOCK_EX | LOCK_NB) != 0) {
        int saved = errno;
        close(fd);
        errno = saved ? saved : EINVAL;
        return -1;
    }
    if (fstatat(directory, name, &from_path, AT_SYMLINK_NOFOLLOW) != 0 ||
        !FFSameNode(&from_fd, &from_path)) {
        close(fd);
        errno = EINVAL;
        return -1;
    }
    return fd;
}

static const char *FFReserve(int session_directory, int finder_directory,
                             int entries_directory, const char *run,
                             pid_t pid, int64_t created, int *entry_directory)
{
    int session_lock = -1, launch_lock = -1;
    const char *reason = NULL;
    struct stat st;
    char pending[FF_PENDING_LIMIT], entry[FF_ENTRY_LIMIT];
    *entry_directory = -1;
    if (!FFPrivateDirectory(session_directory) ||
        !FFPrivateDirectory(finder_directory) ||
        !FFPrivateDirectory(entries_directory) || !FFCanonicalUUID(run) ||
        pid <= 0 || created <= 0) return "INVALID_RESERVATION_CONTEXT";

     
    session_lock = FFOpenLock(session_directory, "session.lock", true);
    if (session_lock < 0) return "DEVELOPER_SESSION_LOCK_UNAVAILABLE";
    launch_lock = FFOpenLock(finder_directory, "launch.lock", false);
    if (launch_lock < 0) { reason = "FINDER_LAUNCH_LOCK_UNAVAILABLE"; goto finish; }
    if (fstatat(finder_directory, "Pending.txt", &st, AT_SYMLINK_NOFOLLOW) == 0) {
        reason = "PENDING_HANDOFF_PRESERVED";
        goto finish;
    }
    if (errno != ENOENT) { reason = "PENDING_INSPECTION_FAILED"; goto finish; }
    if (mkdirat(entries_directory, run, 0700) != 0) {
        reason = "ENTRY_DIRECTORY_CREATION_FAILED";
        goto finish;
    }
    *entry_directory = openat(entries_directory, run,
                              O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
    if (*entry_directory < 0 || !FFPrivateDirectory(*entry_directory)) {
        reason = "ENTRY_DIRECTORY_INVALID";
        goto finish;
    }
    int written = snprintf(entry, sizeof(entry),
        "{\"schema\":1,\"kind\":\"FROST_FINDER_ENTRY\",\"run\":\"%s\","
        "\"finder_pid\":%ld,\"created_unix\":%" PRId64 ","
        "\"status\":\"EXEC_OPEN_REQUESTED\"}\n", run, (long)pid, created);
    if (written < 0 || (size_t)written >= sizeof(entry) ||
        !FFExclusiveText(*entry_directory, "Entry.json", entry, FF_ENTRY_LIMIT)) {
        reason = "ENTRY_PUBLICATION_FAILED";
        goto finish;
    }
    written = snprintf(pending, sizeof(pending), "%s\n%ld\n%" PRId64 "\n",
                       run, (long)pid, created);
    if (written < 0 || (size_t)written >= sizeof(pending) ||
        !FFExclusiveText(finder_directory, "Pending.txt", pending, FF_PENDING_LIMIT)) {
        reason = "PENDING_PUBLICATION_FAILED";
    }
finish:
    if (launch_lock >= 0) close(launch_lock);
    if (session_lock >= 0) close(session_lock);
    return reason;
}

 
static char **FFCleanEnvironment(char *const input[])
{
    size_t count = 0;
    if (!input) { errno = EINVAL; return NULL; }
    while (input[count]) {
        if (count >= 16384) { errno = E2BIG; return NULL; }
        ++count;
    }
    char **output = calloc(count + 1, sizeof(*output));
    if (!output) return NULL;
    size_t destination = 0;
    for (size_t i = 0; i != count; ++i) {
        if (strncmp(input[i], "DYLD_", 5) != 0 &&
            strncmp(input[i], "FF_", 3) != 0) output[destination++] = input[i];
    }
    return output;
}

static bool FFOpenArguments(const char *command, char *arguments[5])
{
    if (!FFSafeAbsolutePath(command)) return false;
    arguments[0] = (char *)"/usr/bin/open";
    arguments[1] = (char *)"-b";
    arguments[2] = (char *)"com.apple.Terminal";
    arguments[3] = (char *)command;
    arguments[4] = NULL;
    return true;
}

 


static bool FFTerminalProfile(int directory,const char *command)
{
    if (!FFSafeAbsolutePath(command)) return false;
    char quoted[PATH_MAX*4+80]; size_t q=0;
    const char *prefix="exec /usr/bin/python3 -E -s -B '";
    memcpy(quoted,prefix,strlen(prefix)); q=strlen(prefix);
    for (const char *p=command;*p;++p) {
        if (*p=='\'') { memcpy(quoted+q,"'\\''",4); q+=4; }
        else quoted[q++]=*p;
    }
    quoted[q++]='\''; quoted[q]=0;
    char xml[PATH_MAX*24+2048]; size_t used=0;
    const char *start="<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
        "<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">\n"
        "<plist version=\"1.0\"><dict><key>name</key><string>Frost Framework</string>"
        "<key>type</key><string>Window Settings</string><key>ProfileCurrentVersion</key><real>2.07</real>"
        "<key>shellExitAction</key><integer>1</integer><key>RunCommandAsShell</key><false/>"
        "<key>WindowTitle</key><string>Frost Framework</string><key>columnCount</key><integer>100</integer>"
        "<key>rowCount</key><integer>28</integer><key>CommandString</key><string>";
    memcpy(xml,start,strlen(start)); used=strlen(start);
    for (size_t i=0;i<q;++i) {
        const char *escaped=quoted[i]=='&'?"&amp;":quoted[i]=='<'?"&lt;":quoted[i]=='>'?"&gt;":NULL;
        if (escaped) { size_t n=strlen(escaped); memcpy(xml+used,escaped,n); used+=n; }
        else xml[used++]=quoted[i];
    }
    const char *end="</string></dict></plist>\n";
    memcpy(xml+used,end,strlen(end)+1);
    return FFExclusiveText(directory,"Session.terminal",xml,sizeof(xml));
}

#if !defined(FF_FINDER_ENTRY_TEST)
int main(void);

static void FFFail(const char *reason, int entry_directory)
{
    int saved = errno;
    char text[512];
    int count = snprintf(text, sizeof(text),
        "FrostFramework Finder: %s (errno=%d).\n"
        "Startup stopped. Any pending launch request has been preserved.\n",
        reason, saved);
    if (count > 0 && (size_t)count < sizeof(text)) {
        (void)FFWriteAll(STDERR_FILENO, text, (size_t)count);
        if (entry_directory >= 0 && FFPrivateDirectory(entry_directory))
            (void)FFExclusiveText(entry_directory, "Failure.txt", text, sizeof(text));
    }
     
    _exit(125);
}

static bool FFPathJoin(char output[PATH_MAX], const char *base, const char *tail)
{
    int size = snprintf(output, PATH_MAX, "%s/%s", base, tail);
    return size > 0 && size < PATH_MAX && FFSafeAbsolutePath(output);
}

static bool FFModuleFile(int module_directory, const char *name, mode_t mode)
{
    int fd = openat(module_directory, name,
                    O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC);
    if (fd < 0) return false;
    struct stat by_fd, by_path;
    bool valid = fstat(fd, &by_fd) == 0 && FFOwnRegular(&by_fd, mode) &&
                 fstatat(module_directory, name, &by_path, AT_SYMLINK_NOFOLLOW) == 0 &&
                 FFSameNode(&by_fd, &by_path);
    close(fd);
    return valid;
}

int main(void)
{
    char raw[PATH_MAX], executable[PATH_MAX], game[PATH_MAX];
    uint32_t capacity = sizeof(raw);
    static const char suffix[] = "/Frostpunk.app/Contents/MacOS/FrostAppEntry";
    if (_NSGetExecutablePath(raw, &capacity) != 0 || !realpath(raw, executable) ||
        !FFSafeAbsolutePath(executable)) FFFail("EXECUTABLE_PATH_INVALID", -1);
    size_t size = strlen(executable), tail = sizeof(suffix) - 1;
    if (size <= tail || strcmp(executable + size - tail, suffix) != 0)
        FFFail("EXECUTABLE_IDENTITY_MISMATCH", -1);
    memcpy(game, executable, size - tail);
    game[size - tail] = '\0';

    char framework[PATH_MAX], module[PATH_MAX], runtime[PATH_MAX];
    char entries[PATH_MAX], developer_runtime[PATH_MAX];
    char command[PATH_MAX];
    if (!FFPathJoin(framework, game, "FrostFramework") ||
        !FFPathJoin(module, framework, "Developer/AppEntry") ||
        !FFPathJoin(runtime, framework, "Runtime/Developer/AppEntry") ||
        !FFPathJoin(entries, runtime, "Entries") ||
        !FFPathJoin(developer_runtime, framework, "Runtime/Developer/AutoDevConsole") ||
        !FFPathJoin(command, module, "entry_host.py")) FFFail("DERIVED_PATH_INVALID", -1);
    int framework_directory = FFOpenCanonicalDirectory(framework, false);
    int module_directory = FFOpenCanonicalDirectory(module, false);
    int finder_directory = FFOpenCanonicalDirectory(runtime, true);
    int entries_directory = FFOpenCanonicalDirectory(entries, true);
    int session_directory = FFOpenCanonicalDirectory(developer_runtime, true);
    if (framework_directory < 0 || module_directory < 0 || finder_directory < 0 ||
        entries_directory < 0 || session_directory < 0)
        FFFail("INSTALLED_DIRECTORY_INVALID", -1);
    if (!FFModuleFile(module_directory, "entry_host.py", 0644))
        FFFail("MODULE_FILE_INVALID", -1);

    char *arguments[5];
    char profile[PATH_MAX], entry_path[PATH_MAX];
    char **environment = FFCleanEnvironment(environ);
    if (!environment)
        FFFail("HANDOFF_ARGUMENTS_INVALID", -1);
    unsigned char random[16];
    arc4random_buf(random, sizeof(random));
    random[6] = (random[6] & 0x0F) | 0x40;
    random[8] = (random[8] & 0x3F) | 0x80;
    char run[37];
    FFUUIDFromBytes(random, run);
    time_t created = time(NULL);
    int entry_directory = -1;
    const char *failure = FFReserve(session_directory, finder_directory, entries_directory,
                                    run, getpid(), (int64_t)created, &entry_directory);
    if (failure) FFFail(failure, entry_directory);
    if (!FFPathJoin(entry_path,entries,run) || !FFPathJoin(profile,entry_path,"Session.terminal") ||
        !FFTerminalProfile(entry_directory,command) || !FFOpenArguments(profile,arguments))
        FFFail("TERMINAL_PROFILE_FAILED",entry_directory);
    close(session_directory);
    close(entries_directory);
    close(finder_directory);
    close(module_directory);
    close(framework_directory);
     

    execve(arguments[0], arguments, environment);
    FFFail("EXEC_OPEN_FAILED", entry_directory);
    return 125;
}
#endif

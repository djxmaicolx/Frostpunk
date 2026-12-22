 

#if !defined(__APPLE__)
#error RegisterApp requires the macOS SDK and Launch Services.
#endif
#include <CoreFoundation/CoreFoundation.h>
#include <CoreServices/CoreServices.h>
#include <limits.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>

static int FFInvalid(const char *reason)
{
    fprintf(stderr, "FrostFramework Finder RegisterApp: %s\n", reason);
    puts("{\"schema\":1,\"kind\":\"FROST_FINDER_REGISTER\",\"status\":\"ERROR\","
         "\"os_status\":0,\"update\":true,\"registration_attempted\":false}");
    return 2;
}

int main(int argc, char **argv)
{
    char canonical[PATH_MAX];
    struct stat metadata;
    static const char suffix[] = "/Frostpunk.app";
    bool check = argc == 3 && strcmp(argv[1], "--check") == 0;
    if (check) { argv++; argc--; }
    if (argc != 2 || argv[1][0] != '/') return FFInvalid("Usage: RegisterApp /path/to/Frostpunk.app");
    size_t size = strlen(argv[1]);
    if (size >= sizeof(canonical) || size <= sizeof(suffix) - 1 ||
        strcmp(argv[1] + size - (sizeof(suffix) - 1), suffix) != 0)
        return FFInvalid("Use the absolute path to Frostpunk.app.");
    if (!realpath(argv[1], canonical) || strcmp(canonical, argv[1]) != 0 ||
        lstat(canonical, &metadata) != 0 || !S_ISDIR(metadata.st_mode))
        return FFInvalid("Expected the canonical path to an existing app directory.");
    if (check) {
        puts("{\"schema\":1,\"status\":\"READY\",\"registration_attempted\":false}");
        return 0;
    }
    CFURLRef url = CFURLCreateFromFileSystemRepresentation(kCFAllocatorDefault,
        (const UInt8 *)canonical, (CFIndex)size, true);
    if (!url) return FFInvalid("Could not create file URL.");
    OSStatus status = LSRegisterURL(url, true);
    CFRelease(url);
    printf("{\"schema\":1,\"kind\":\"FROST_FINDER_REGISTER\",\"status\":\"%s\","
           "\"os_status\":%ld,\"update\":true,\"registration_attempted\":true}\n",
           status == noErr ? "OK" : "ERROR", (long)status);
    if (status != noErr) {
        fprintf(stderr, "FrostFramework Finder RegisterApp: LSRegisterURL returned %ld.\n",
                (long)status);
        return 1;
    }
    return 0;
}

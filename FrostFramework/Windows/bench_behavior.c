#define WIN32_LEAN_AND_MEAN
#include "ModAPI.h"
#include <stdio.h>
static void logLine(const char *text) {puts(text);fflush(stdout);}
int main(void) {
    wchar_t here[MAX_PATH];
    if (!GetCurrentDirectoryW(MAX_PATH,here)) return 1;
    FFWindowsHostV1 host={1,sizeof(host),GetCurrentProcessId(),0,here,logLine};
    HMODULE plugin=LoadLibraryW(L"fixture.dll");
    FFWindowsCreateV1 create=plugin?(FFWindowsCreateV1)GetProcAddress(plugin,"FrostCreateModV1"):NULL;
    if (!create || !create(&host)) return 2;
    Sleep(2000);
    HWND panel=FindWindowW(L"FrostBehaviorPanel1",NULL);
    if (!panel || !IsWindowVisible(panel)) return 3;
    WCHAR label[256];
    GetWindowTextW(panel,label,256);
    printf("Window: %ls\n",label);
    if (!GetDlgItem(panel,1)) return 4;
    SendMessageW(panel,WM_COMMAND,MAKEWPARAM(1,BN_CLICKED),0);
    return GetFileAttributesW(L"Behaviors\\latest.json")==INVALID_FILE_ATTRIBUTES?5:0;
}

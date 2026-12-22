/* Banco local de las dos DLL. No inicia Steam ni Frostpunk. */
#define WIN32_LEAN_AND_MEAN
#define UNICODE
#ifdef FF_TEST_CLOCK
#define FROST_MOD_EXPORTS
#endif
#include "ModAPI.h"
#include <stdio.h>
#include <string.h>
#include <wchar.h>

#ifdef FF_TEST_CLOCK
/* Solo la DLL sintética lee los dos casos generados por bench_clock.c. */
#include "behavior_clock.h"
static BOOL fixture(char *s,size_t n) {
    FILE *f=fopen("clock.txt","r");
    if(!f)return FFWorldFrame(s,n);
    BOOL found=fgets(s,(int)n,f)!=NULL;
    if(found && GetFileAttributesW(L"stocks")!=INVALID_FILE_ATTRIBUTES)
        found=fgets(s,(int)n,f)!=NULL;
    fclose(f);
    return found;
}
#define FFWorldFrame fixture
#include "panel.c"
#else
#undef NDEBUG
#include <assert.h>
static wchar_t home[MAX_PATH];
static FFWindowsHostV1 hosts[2];
static LONG invalid;
static void record(const char *text) {
    puts(text);fflush(stdout);
    if(!strcmp(text,"UTILITY TOOL INVALID"))InterlockedIncrement(&invalid);
}
static HWND load(const wchar_t *path,const wchar_t *name,unsigned slot) {
    wchar_t file[MAX_PATH];
    assert(swprintf(file,MAX_PATH,L"%ls\\Active\\%ls",home,path)>0);
    HMODULE mod=LoadLibraryExW(file,NULL,LOAD_LIBRARY_SEARCH_SYSTEM32);
    assert(mod);
    FFWindowsCreateV1 create=(FFWindowsCreateV1)GetProcAddress(mod,"FrostCreateModV1");
    assert(create && !create(NULL));
    FFWindowsHostV1 *h=&hosts[slot/2];
    *h=(FFWindowsHostV1){1,sizeof(*h),GetCurrentProcessId(),slot,home,record};
    FFWindowsHostV1 bad=*h;
    bad.pid++;assert(!create(&bad));bad=*h;
    bad.slot=16;assert(!create(&bad));bad=*h;
    bad.version++;assert(!create(&bad));
    assert(create(h) && !create(h));
    for(unsigned i=0;i<200;++i){
        HWND w=FindWindowW(name,NULL);
        DWORD pid;
        if(w && GetWindowThreadProcessId(w,&pid) && pid==h->pid && IsWindowVisible(w)){
            HWND b=GetDlgItem(w,1),label=GetDlgItem(w,2);
            RECT client,button,info;
            assert(b && label && IsWindowEnabled(b));
            assert(GetClientRect(w,&client) && GetWindowRect(b,&button) && GetWindowRect(label,&info));
            MapWindowPoints(w,NULL,(POINT *)&client,2);
            assert(client.left<=button.left && button.right<=client.right && client.bottom>=button.bottom);
            assert(info.top>=client.top && info.bottom<button.top);
            return w;
        }
        Sleep(25);
    }
    return NULL;
}
static void click(HWND w) {
    SendMessageW(GetDlgItem(w,1),BM_CLICK,0,0);
}
static void has(HWND w,const wchar_t *expected) {
    wchar_t text[512];
    SendMessageW(w,WM_TIMER,1,0);
    assert(GetWindowTextW(GetDlgItem(w,2),text,512)>0 && wcsstr(text,expected));
}
static void signalReady(const wchar_t *file) {
    HANDLE marker=CreateFileW(file,GENERIC_WRITE,0,NULL,CREATE_NEW,FILE_ATTRIBUTE_NORMAL,NULL);
    assert(marker!=INVALID_HANDLE_VALUE);
    CloseHandle(marker);
}
int main(int argc,char **argv) {
    DWORD length=GetCurrentDirectoryW(MAX_PATH,home);
    assert(length && length+50<MAX_PATH);
    if(argc==2 && !strcmp(argv[1],"clock")){
        HWND t=load(L"Clock.dll",L"FrostTrainerPanel12",0);
        assert(t);
        has(t,L"Minutos: 27360");has(t,L"Pausa");has(t,L"Madera: —");
        signalReady(L"stocks");
        has(t,L"Carbón: 100");has(t,L"Madera: 101");has(t,L"Acero: 102");
        has(t,L"Núcleos: 103");has(t,L"Comida cruda: 104");has(t,L"Raciones: 105");
        puts("STOCKS OK");return 0;
    }
    HWND m=load(L"Mod-0.dll",L"FrostMapEditorPanel12",0);
    HWND t=load(L"Mod-2.dll",L"FrostTrainerPanel12",2);
    assert(m && t);
    has(t,L"Sin ciudad verificada");
    RECT a,b,overlap;
    assert(GetWindowRect(m,&a) && GetWindowRect(t,&b) && !IntersectRect(&overlap,&a,&b));
    click(m);
    assert(invalid==1 && IsWindowEnabled(GetDlgItem(m,1)));
    assert(MoveFileExW(L"map.pyz",L"Mods\\FrostMapEditor\\Tool.pyz",MOVEFILE_REPLACE_EXISTING));
    click(m);click(t);
    assert(!IsWindowEnabled(GetDlgItem(m,1)) && !IsWindowEnabled(GetDlgItem(t,1)));
    for(unsigned i=0;i<300;++i){
        if(GetFileAttributesW(L"FrostMapEditor.ok")!=INVALID_FILE_ATTRIBUTES &&
           GetFileAttributesW(L"FrostTrainer.ok")!=INVALID_FILE_ATTRIBUTES)break;
        Sleep(25);
    }
    assert(GetFileAttributesW(L"FrostMapEditor.ok")!=INVALID_FILE_ATTRIBUTES);
    assert(GetFileAttributesW(L"FrostTrainer.ok")!=INVALID_FILE_ATTRIBUTES);
    assert(!MoveFileW(L"Mods\\FrostMapEditor\\Tool.pyz",L"map.pyz"));
    signalReady(L"done");
    for(unsigned i=0;i<250 && (!IsWindowEnabled(GetDlgItem(m,1)) || !IsWindowEnabled(GetDlgItem(t,1)));++i)Sleep(25);
    assert(IsWindowEnabled(GetDlgItem(m,1)) && IsWindowEnabled(GetDlgItem(t,1)));
    SendMessageW(t,WM_CLOSE,0,0);assert(IsIconic(t));
    ShowWindow(t,SW_RESTORE);assert(IsWindowVisible(t) && !IsIconic(t));
    puts("PANELS OK");return 0;
}
#endif

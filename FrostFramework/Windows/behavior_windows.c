/* Adaptador opcional Windows x64. La vista y la VM comparten un hilo de la
 * DLL, acotado al proceso. El lector de Liquid no conserva punteros. */
#define WIN32_LEAN_AND_MEAN
#define UNICODE
#define FROST_MOD_EXPORTS
#include "ModAPI.h"
#include <stdio.h>
#include <stdlib.h>
#include <bcrypt.h>
#include <string.h>
#include "Behaviors.h"
#include "lua.h"
#ifndef FF_TEST_CLOCK
#include "behavior_clock.h"
#else
static BOOL FFWorldFrame(char *s,size_t n) {
    static unsigned i;
    unsigned t=i++;
    return snprintf(s,n,"{\"city\":\"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\",\"minutes\":%u,\"clock\":%lld,\"entities\":[]}",15*t,(long long)t*100)>0;
}
#endif

static const FFWindowsHostV1 *services;
static HWND window,description,buttons[12],status;
static int selected,count,clicked;
static char selectedID[97];
static char *plan,*frame;
static void *vm;
static wchar_t store[MAX_PATH];
static char current[33];
static long long minute=-1,previousTick=-1;
static int slot,misses;
static BOOL blocked;

static BOOL localPath(const wchar_t *path, BOOL folder) {
    DWORD a=GetFileAttributesW(path);
    return a!=INVALID_FILE_ATTRIBUTES && !(a&FILE_ATTRIBUTE_REPARSE_POINT)
        && ((a&FILE_ATTRIBUTE_DIRECTORY)!=0)==folder;
}
static char *readText(const wchar_t *path) {
    if (!localPath(path,FALSE)) return NULL;
    HANDLE h=CreateFileW(path,GENERIC_READ,FILE_SHARE_READ,NULL,OPEN_EXISTING,
                         FILE_FLAG_OPEN_REPARSE_POINT,NULL);
    if (h==INVALID_HANDLE_VALUE) return NULL;
    BY_HANDLE_FILE_INFORMATION info;
    char *s=NULL;
    if (GetFileInformationByHandle(h,&info) && !(info.dwFileAttributes&FILE_ATTRIBUTE_REPARSE_POINT)
            && info.nNumberOfLinks==1 && !info.nFileSizeHigh && info.nFileSizeLow>0 && info.nFileSizeLow<=2097152) {
        DWORD n=info.nFileSizeLow,got;
        s=malloc(n+1);
        if (s) {
            if (ReadFile(h,s,n,&got,NULL) && n==got && !memchr(s,0,n)) s[n]=0;
            else { free(s); s=NULL; }
        }
    }
    CloseHandle(h);
    return s;
}
static BOOL publish(const wchar_t *name,const char *s) {
    wchar_t path[MAX_PATH],tmp[MAX_PATH];
    if (!localPath(store,TRUE) || swprintf(path,MAX_PATH,L"%ls\\%ls",store,name)<0 ||
        swprintf(tmp,MAX_PATH,L"%ls\\pending-%lu.tmp",store,services->pid)<0) return FALSE;
    HANDLE h=CreateFileW(tmp,GENERIC_WRITE,0,NULL,CREATE_NEW,FILE_ATTRIBUTE_NORMAL,NULL);
    if (h==INVALID_HANDLE_VALUE) return FALSE;
    DWORD length=(DWORD)strlen(s),written;
    BOOL ok=WriteFile(h,s,length,&written,NULL) && length==written && FlushFileBuffers(h);
    CloseHandle(h);
    if (ok && MoveFileExW(tmp,path,MOVEFILE_REPLACE_EXISTING|MOVEFILE_WRITE_THROUGH)) return TRUE;
    DeleteFileW(tmp);
    return FALSE;
}
static BOOL checksum(const char *raw, size_t n, char hex[65]) {
    unsigned char hash[32];
    BCRYPT_ALG_HANDLE alg=NULL;
    if (BCryptOpenAlgorithmProvider(&alg,BCRYPT_SHA256_ALGORITHM,NULL,0)<0) return FALSE;
    NTSTATUS rc=BCryptHash(alg,NULL,0,(PUCHAR)raw,(ULONG)n,hash,sizeof(hash));
    BCryptCloseAlgorithmProvider(alg,0);
    if (rc<0) return FALSE;
    for (unsigned i=0;i<32;++i) snprintf(hex+2*i,3,"%02x",hash[i]);
    return TRUE;
}
static char *checkpoint(long long now) {
    long long best=-1;
    char *saved=NULL;
    slot=0;
    for (int i=0;i<32;++i) {
        wchar_t path[MAX_PATH];
        if (swprintf(path,MAX_PATH,L"%ls\\%hs-%02d.json",store,current,i)<0) break;
        char *s=readText(path);
        if (!s) continue;
        long long t;
        char expected[65],actual[65];
        size_t length=strlen(s);
        char *data=strstr(s,",\"state\":");
        if (length>96 && s[length-1]=='}' && data && data+9<s+length-1 &&
            sscanf(s,"{\"clock\":%lld,\"sha256\":\"%64[0123456789abcdef]\"",&t,expected)==2 &&
            t>=0 && t<=now && t>best &&
            checksum(data+9,length-1-(size_t)(data+9-s),actual) && !strcmp(actual,expected)) {
            free(saved); saved=s; best=t; slot=i;
        } else free(s);
    }
    return saved;
}
static void display(HWND target,const char *s) {
    wchar_t wide[4096];
    if (!s || !MultiByteToWideChar(CP_UTF8,MB_ERR_INVALID_CHARS,s,-1,wide,4096)) wide[0]=0;
    SetWindowTextW(target,wide);
}
int FFPresentPanel(lua_State *L) {
    int index=(int)lua_tointeger(L,1);
    if (!index) {
        count=(int)lua_tointeger(L,2);
        if (selected>=count) selected=0;
        const char *notice=lua_tostring(L,3);
        if (notice && *notice) display(status,notice);
        if (!count) ShowWindow(window,SW_HIDE);
        return 0;
    }
    if (index!=selected+1) return 0;
    const char *id=lua_tostring(L,4);
    if (!id || strlen(id)>96) return 0;
    strcpy(selectedID,id);
    char title[384];
    snprintf(title,sizeof title,"FrostFramework  %d/%d  %s  %.12s",index,count,lua_tostring(L,2),id);
    display(window,title);
    display(description,lua_tostring(L,3));
    for (int i=0;i<12;++i) {
        const char *label=lua_tostring(L,i+5);
        if (label) display(buttons[i],label);
        ShowWindow(buttons[i],label?SW_SHOW:SW_HIDE);
    }
    if (!IsWindowVisible(window)) ShowWindow(window,SW_SHOWNOACTIVATE);
    return 0;
}
static void stopVM(const char *reason) {
    blocked=TRUE;
    services->log(reason);
    ShowWindow(window,SW_HIDE);
}
static void sample(void) {
    if (blocked) return;
    if (!FFWorldFrame(frame,524288)) {
        if (++misses<5) return;
        if (vm) {FFBehaviorClose(vm);vm=NULL;}
        minute=-1;
        clicked=0;
        ShowWindow(window,SW_HIDE);
        return;
    }
    misses=0;
    char city[33];
    long long now,tick;
    if (sscanf(frame,"{\"city\":\"%32[0123456789abcdef]\",\"minutes\":%lld,\"clock\":%lld",city,&now,&tick)!=3 ||
        strlen(city)!=32 || now<0 || tick<0) {stopVM("BEHAVIOR INVALID FRAME");return;}
    BOOL reset=!vm || strcmp(current,city) || now<minute || tick<previousTick;
    static char lastFrame[524288];
    const char *inventory=strstr(frame,",\"paused\":");
    if (!inventory) inventory=strstr(frame,",\"entities\":[");
    if (!inventory) {stopVM("BEHAVIOR INCOMPLETE FRAME");return;}
    if (!reset && minute==now && !clicked && !strcmp(inventory,lastFrame)) return;
    strcpy(lastFrame,inventory);
    char *saved=NULL;
    if (reset) {
        FFBehaviorClose(vm);
        vm=FFBehaviorOpen(plan);
        if (!vm) {stopVM("BEHAVIOR INVALID PROGRAM");return;}
        strcpy(current,city);
        saved=checkpoint(tick);
        selected=0;
        clicked=0;
        services->log(saved?"BEHAVIOR RESTORE":"BEHAVIOR NEW");
    }
    char click[256]="";
    if (clicked>0 && strspn(selectedID,"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-$@")==strlen(selectedID))
        snprintf(click,sizeof click,",\"click\":{\"id\":\"%s\",\"panel\":%d,\"button\":%d}",selectedID,selected+1,clicked);
    size_t n=strlen(frame);
    if (n<2 || frame[n-1]!='}') {free(saved);stopVM("BEHAVIOR FRAME FORMAT");return;}
    wchar_t latest[MAX_PATH];
    swprintf(latest,MAX_PATH,L"%ls\\latest.json",store);
    char *prior=reset ? readText(latest) : NULL;
    size_t cap=n+512+(saved?strlen(saved):0)+(prior?strlen(prior):0);
    char *input=malloc(cap);
    if (!input) {free(prior);free(saved);stopVM("BEHAVIOR INPUT SIZE");return;}
    frame[n-1]=0;
    snprintf(input,cap,"%s%s%s%s%s%s}",frame,click,prior?",\"prior\":" : "",prior?prior:"",saved?",\"restore\":" : "",saved?saved:"");
    free(saved); free(prior);
    const char *out=FFBehaviorStep(vm,input);
    free(input);
    if (!out || !strstr(out,"\"state\":{")) {stopVM("BEHAVIOR STEP FAILED");return;}
    if (clicked>=0) {
        if (now!=minute && !reset) slot=(slot+1)%32;
        wchar_t name[80];
        swprintf(name,80,L"%hs-%02d.json",city,slot);
        char hex[65];
        if (!checksum(out,strlen(out),hex)) {stopVM("BEHAVIOR CHECKSUM");return;}
        size_t size=strlen(out)+160;
        char *record=malloc(size);
        if (!record) {stopVM("BEHAVIOR OUTPUT SIZE");return;}
        snprintf(record,size,"{\"clock\":%lld,\"sha256\":\"%s\",\"state\":%s}",tick,hex,out);
        BOOL ok=publish(name,record) && publish(L"latest.json",out);
        free(record);
        if (!ok) {stopVM("BEHAVIOR STORAGE FAILED");return;}
    }
    minute=now; previousTick=tick;
    clicked=0;
}
static LRESULT CALLBACK viewProc(HWND w,UINT msg,WPARAM wp,LPARAM lp) {
    if (msg==WM_TIMER) {sample();return 0;}
    if (msg==WM_CLOSE) {ShowWindow(w,SW_MINIMIZE);return 0;}
    if (msg==WM_COMMAND && HIWORD(wp)==BN_CLICKED) {
        int which=LOWORD(wp);
        if (which==99 && count) {selected=(selected+1)%count;clicked=-1;}
        else if (which>=1 && which<=12) clicked=which;
        sample();
        return 0;
    }
    return DefWindowProcW(w,msg,wp,lp);
}
static HWND control(const wchar_t *kind,const wchar_t *label,int id,int x,int y,int width,int h) {
    HWND c=CreateWindowW(kind,label,WS_CHILD|WS_VISIBLE,x,y,width,h,window,(HMENU)(INT_PTR)id,NULL,NULL);
    SendMessageW(c,WM_SETFONT,(WPARAM)GetStockObject(DEFAULT_GUI_FONT),TRUE);
    return c;
}
static DWORD WINAPI runVM(void *unused) {
    (void)unused;
    WNDCLASSW cls={0};
    cls.lpfnWndProc=viewProc; cls.lpszClassName=L"FrostBehaviorPanel1";
    cls.hInstance=GetModuleHandleW(NULL); cls.hCursor=LoadCursorW(NULL,IDC_ARROW);
    cls.hbrBackground=(HBRUSH)(COLOR_BTNFACE+1);
    if (!RegisterClassW(&cls)) return 1;
    window=CreateWindowExW(WS_EX_TOOLWINDOW,cls.lpszClassName,L"FrostFramework",
        WS_OVERLAPPED|WS_CAPTION|WS_SYSMENU|WS_MINIMIZEBOX,36,100,390,500,NULL,NULL,cls.hInstance,NULL);
    if (!window) return 1;
    description=control(L"STATIC",L"",0,12,10,360,182);
    status=control(L"STATIC",L"",0,12,194,360,44);
    control(L"BUTTON",L"Siguiente",99,10,240,356,28);
    for (int i=0;i<12;i++)
        buttons[i]=control(L"BUTTON",L"",i+1,10+(i%2)*180,272+(i/2)*31,176,28);
    if (!SetTimer(window,1,300,NULL)) return 1;
    services->log("BEHAVIOR PANEL READY");
    MSG msg;
    while (GetMessageW(&msg,NULL,0,0)>0) {TranslateMessage(&msg);DispatchMessageW(&msg);}
    FFBehaviorClose(vm);
    free(plan); free(frame);
    return 0;
}
BOOL FrostCreateModV1(const FFWindowsHostV1 *host) {
    wchar_t file[MAX_PATH];
    if (!host || host->version!=1 || host->size!=sizeof(*host) || host->pid!=GetCurrentProcessId()
        || !host->framework || wcslen(host->framework)+64>=MAX_PATH) return FALSE;
    services=host;
    swprintf(file,MAX_PATH,L"%ls\\Active\\Behaviors.json",host->framework);
    swprintf(store,MAX_PATH,L"%ls\\Behaviors",host->framework);
    plan=readText(file);
    frame=malloc(524288);
    if (!plan || !frame || !(CreateDirectoryW(store,NULL) || GetLastError()==ERROR_ALREADY_EXISTS)
        || !localPath(store,TRUE)) {host->log("BEHAVIOR LOAD FAILED");return TRUE;}
    void *test=FFBehaviorOpen(plan);
    if (!test) {host->log("BEHAVIOR PLAN REJECTED");return TRUE;}
    FFBehaviorClose(test);
    HANDLE thread=CreateThread(NULL,0,runVM,NULL,0,NULL);
    if (thread) CloseHandle(thread); else host->log("BEHAVIOR THREAD FAILED");
    return TRUE;
}

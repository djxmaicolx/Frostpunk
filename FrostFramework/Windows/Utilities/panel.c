/* Panel por proceso. Ni direcciones de macOS ni escrituras en el motor. */
#define WIN32_LEAN_AND_MEAN
#define UNICODE
#define FROST_MOD_EXPORTS
#include "ModAPI.h"
#include <bcrypt.h>
#include <stdio.h>
#include <wchar.h>
#include <string.h>
#ifdef TRAINER
#include "behavior_clock.h"
#define TITLE L"FrostTrainer"
#define LABEL L"Preparar ajustes para el próximo arranque"
#define LINES 8
#define NOTICE L"Sin ciudad verificada.\r\nLos ajustes no modifican la partida en curso."
static char frame[524288];
static const wchar_t *names[]={L"Carbón",L"Madera",L"Acero",L"Núcleos",L"Comida cruda",L"Raciones"};
#else
#define TITLE L"FrostMapEditor"
#define LABEL L"Abrir editor de mapas"
#define LINES 2
#define NOTICE L"Guarda el proyecto antes de cerrar Frostpunk.\r\nEl mapa se aplica en el siguiente arranque."
#endif

static const FFWindowsHostV1 *host;
static HANDLE helper,tool;
static HWND info,button;
static LONG started;

#ifdef IN_PROCESS
static DWORD WINAPI open_panel(void *unused) {
    (void)unused;
    HMODULE asi=GetModuleHandleW(L"FrostFramework.asi");
    FFWindowsOpenPanelV1 open=asi?(FFWindowsOpenPanelV1)GetProcAddress(asi,"FrostOpenPanelV1"):NULL;
    return open && open(host->slot)?0:1;
}

static void launch(void) {
    if(helper)return;
    helper=CreateThread(NULL,0,open_panel,NULL,0,NULL);
    if(!helper){host->log("PANEL THREAD ERROR");return;}
    EnableWindow(button,FALSE);
    SetWindowTextW(button,L"Abierto en el navegador local");
}
#else
/* El código auxiliar forma parte de la identidad de la DLL autorizada. */
static HANDLE verified(const wchar_t *path) {
    HANDLE h=CreateFileW(path,GENERIC_READ,FILE_SHARE_READ,NULL,OPEN_EXISTING,FILE_FLAG_OPEN_REPARSE_POINT,NULL);
    if(h==INVALID_HANDLE_VALUE)return NULL;
    BY_HANDLE_FILE_INFORMATION file;
    unsigned char hash[32];
    char hex[65];
    DWORD got=0;
    BCRYPT_ALG_HANDLE alg=NULL;
    BOOL ok=GetFileInformationByHandle(h,&file) && !(file.dwFileAttributes&FILE_ATTRIBUTE_REPARSE_POINT)
        && file.nNumberOfLinks==1 && !file.nFileSizeHigh && file.nFileSizeLow && file.nFileSizeLow<=1048576;
    unsigned char *data=ok?HeapAlloc(GetProcessHeap(),0,file.nFileSizeLow):NULL;
    ok=data && ReadFile(h,data,file.nFileSizeLow,&got,NULL) && got==file.nFileSizeLow &&
       BCryptOpenAlgorithmProvider(&alg,BCRYPT_SHA256_ALGORITHM,NULL,0)>=0 &&
       BCryptHash(alg,NULL,0,data,got,hash,sizeof(hash))>=0;
    if(alg)BCryptCloseAlgorithmProvider(alg,0);
    if(data)HeapFree(GetProcessHeap(),0,data);
    if(ok){
        for(unsigned i=0;i<32;i++)snprintf(hex+2*i,3,"%02x",hash[i]);
        if(!strcmp(hex,TOOL_SHA))return h;
    }
    CloseHandle(h);
    return NULL;
}

static void launch(void) {
    if(helper)return;
    wchar_t python[MAX_PATH],path[MAX_PATH],cmd[3*MAX_PATH];
    swprintf(python,MAX_PATH,L"%ls\\Runtime\\python.exe",host->framework);
    swprintf(path,MAX_PATH,L"%ls\\Mods\\" TITLE L"\\Tool.pyz",host->framework);
    // El intérprete vuelve a leer el ZIP al servir el panel. Conservar el
    // identificador sin compartir escritura ni borrado hasta que salga.
    tool=verified(path);
    if(!tool){
        host->log("UTILITY TOOL INVALID");
        SetWindowTextW(button,L"Revisa Tool.pyz y vuelve a pulsar aquí");
        return;
    }
    STARTUPINFOW start={.cb=sizeof(start)};
    PROCESS_INFORMATION child={0};
    swprintf(cmd,3*MAX_PATH,L"\"%ls\" -IB -X utf8 \"%ls\" --parent %lu",python,path,host->pid);
    if(!CreateProcessW(python,cmd,NULL,NULL,FALSE,CREATE_NO_WINDOW,NULL,host->framework,&start,&child)){
        CloseHandle(tool);tool=NULL;
        host->log("UTILITY HELPER FAILED");
        SetWindowTextW(button,L"Revisa Runtime y vuelve a pulsar aquí");
        return;
    }
    CloseHandle(child.hThread);
    helper=child.hProcess;
    EnableWindow(button,FALSE);
    SetWindowTextW(button,L"Abierto en el navegador local");
}

#endif

#ifdef TRAINER
static void sample(void) {
    wchar_t text[512]=NOTICE,value[64],previous[512];
    long long minutes;
    const char *time;
    if(FFWorldFrame(frame,sizeof(frame)) && (time=strstr(frame,"\"minutes\":")) &&
       sscanf(time,"\"minutes\":%lld",&minutes)==1){
        swprintf(text,512,L"Minutos: %lld  ·  %ls\r\n",minutes,strstr(frame,"\"paused\":true")?L"Pausa":L"En marcha");
        for(unsigned i=0;i<6;i++){
            char key[48];int n;
            snprintf(key,sizeof(key),"\"%s\":",ffWinResources[i][0]);
            const char *entry=strstr(frame,key);
            if(entry && sscanf(entry+strlen(key),"%d",&n)==1 && n>=0)swprintf(value,64,L"%ls: %d\r\n",names[i],n);
            else swprintf(value,64,L"%ls: —\r\n",names[i]);
            wcscat(text,value);
        }
        wcscat(text,L"Lectura de la ciudad · Sin cambios en vivo");
    }
    GetWindowTextW(info,previous,512);
    if(wcscmp(previous,text))SetWindowTextW(info,text);
}
#endif

static LRESULT CALLBACK events(HWND w,UINT msg,WPARAM wp,LPARAM lp) {
    if(msg==WM_CLOSE){ShowWindow(w,SW_MINIMIZE);return 0;}
    if(msg==WM_DESTROY){PostQuitMessage(0);return 0;}
    if(msg==WM_COMMAND && LOWORD(wp)==1 && HIWORD(wp)==BN_CLICKED && (HWND)lp==button){
        launch();return 0;
    }
    if(msg==WM_TIMER){
        if(helper && WaitForSingleObject(helper,0)==WAIT_OBJECT_0){
            DWORD code=1;GetExitCodeProcess(helper,&code);CloseHandle(helper);helper=NULL;
            if(tool){CloseHandle(tool);tool=NULL;}
            EnableWindow(button,TRUE);
            SetWindowTextW(button,code?L"Error: revisa FrostFramework.log y reintenta":LABEL);
            if(code)host->log("UTILITY HELPER ERROR");
        }
#ifdef TRAINER
        if(!IsIconic(w))sample();
#endif
        return 0;
    }
    return DefWindowProcW(w,msg,wp,lp);
}

static DWORD WINAPI panel(void *unused) {
    (void)unused;
    WNDCLASSW cls={0};
    cls.lpfnWndProc=events;cls.lpszClassName=TITLE L"Panel12";
    cls.hInstance=GetModuleHandleW(NULL);cls.hCursor=LoadCursorW(NULL,IDC_ARROW);
    cls.hbrBackground=(HBRUSH)(COLOR_BTNFACE+1);
    if(!RegisterClassW(&cls)){host->log("UTILITY CLASS FAILED");return 1;}
    // Reservar el lado izquierdo para Behaviors. Las dos utilidades mantienen
    // esquinas distintas aunque otras DLL alteren el orden de carga.
    NONCLIENTMETRICSW metrics={.cbSize=sizeof(metrics)};
    HFONT custom=SystemParametersInfoW(SPI_GETNONCLIENTMETRICS,sizeof(metrics),&metrics,0)
        ?CreateFontIndirectW(&metrics.lfMessageFont):NULL;
    HFONT font=custom?custom:GetStockObject(DEFAULT_GUI_FONT);
    HDC dc=GetDC(NULL);
    HGDIOBJ old=SelectObject(dc,font);
    TEXTMETRICW tm={0};
    GetTextMetricsW(dc,&tm);
    SelectObject(dc,old);ReleaseDC(NULL,dc);
    int line=max(16,tm.tmHeight+tm.tmExternalLeading),pad=line*2/3;
    int width=21*line,height=(LINES+2)*line+3*pad;
    DWORD style=WS_OVERLAPPED|WS_CAPTION|WS_SYSMENU|WS_MINIMIZEBOX;
    RECT work={0,0,GetSystemMetrics(SM_CXSCREEN),GetSystemMetrics(SM_CYSCREEN)};
    SystemParametersInfoW(SPI_GETWORKAREA,0,&work,0);
    RECT rect={0,0,width+2*pad,height};
    AdjustWindowRect(&rect,style,FALSE);
    int outerWidth=rect.right-rect.left,outerHeight=rect.bottom-rect.top;
    int x=max(work.left,work.right-outerWidth-pad),y=work.top+pad;
#ifdef TRAINER
    y=max(work.top,work.bottom-outerHeight-pad);
#endif
    HWND w=CreateWindowW(cls.lpszClassName,TITLE L" · Windows · Prueba",style,
                         x,y,outerWidth,outerHeight,NULL,NULL,cls.hInstance,NULL);
    if(!w){host->log("UTILITY WINDOW FAILED");goto failed;}
    info=CreateWindowW(L"STATIC",NOTICE,WS_CHILD|WS_VISIBLE,pad,pad,width,LINES*line,w,(HMENU)2,cls.hInstance,NULL);
    button=CreateWindowW(L"BUTTON",LABEL,WS_CHILD|WS_VISIBLE|WS_TABSTOP|BS_DEFPUSHBUTTON,
                         pad,2*pad+LINES*line,width,2*line,w,(HMENU)1,cls.hInstance,NULL);
    if(!info || !button || !SetTimer(w,1,1000,NULL)){host->log("UTILITY CONTROLS FAILED");DestroyWindow(w);goto failed;}
    SendMessageW(info,WM_SETFONT,(WPARAM)font,TRUE);
    SendMessageW(button,WM_SETFONT,(WPARAM)font,TRUE);
    ShowWindow(w,SW_SHOWNOACTIVATE);
#ifdef TRAINER
    host->log("FrostTrainer PANEL READY");
#else
    host->log("FrostMapEditor PANEL READY");
#endif
    MSG m;
    while(GetMessageW(&m,NULL,0,0)>0){
        if(!IsDialogMessageW(w,&m)){TranslateMessage(&m);DispatchMessageW(&m);}
    }
    if(helper)CloseHandle(helper);
    if(tool)CloseHandle(tool);
    if(custom)DeleteObject(custom);
    return 0;
failed:
    if(custom)DeleteObject(custom);
    return 1;
}

BOOL FrostCreateModV1(const FFWindowsHostV1 *api) {
    if(!api || api->version!=1 || api->size!=sizeof(*api) || !api->log || !api->framework ||
       api->pid!=GetCurrentProcessId() || api->slot>=16 || wcslen(api->framework)+50>=MAX_PATH ||
       InterlockedExchange(&started,1))return FALSE;
    host=api;
    HANDLE thread=CreateThread(NULL,0,panel,NULL,0,NULL);
    if(!thread)return FALSE;
    CloseHandle(thread);return TRUE;
}

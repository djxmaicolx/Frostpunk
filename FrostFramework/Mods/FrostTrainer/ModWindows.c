#define UNICODE
#define WIN32_LEAN_AND_MEAN
#define FROST_MOD_EXPORTS
#include "../../Windows/ModAPI.h"
#include "TrainerWindows.h"
#include <windowsx.h>
#include <wchar.h>

/* Ficha de reserva de Windows. La ventana pertenece al juego y nunca toma
   el foco. No se toca el procedimiento de ventana ni el dispositivo gráfico. */
static const FFWindowsHostV1 *host;
static HWND owner,hammer,sheet;
static ULONGLONG nextUpdate;
static bool stockReady;
static const char *lastStatus;
static void status(const char *text) {
    if (!lastStatus || strcmp(text,lastStatus)) host->log(text);
    lastStatus=text;
}
static bool opened,busy,tracking,spanish;
static bool gatherWaiting;
static int trackedSources=-1;
static FFWinScene scene;
static FFTrainerSnapshot snapshot;
static int height,unit,warning,diameter;
static const wchar_t *title;
static wchar_t caption[72];
enum { HOPE=11,RESEARCH,GATHER,MAX_ROWS };
typedef struct { int key,steps[3]; const wchar_t *label; wchar_t value[32]; } Row;
static Row rows[MAX_ROWS];
static int count;
static const wchar_t *label(int index) {
    static const wchar_t *names[][2]={
        {L"Coal",L"Carbón"},{L"Wood",L"Madera"},{L"Steel",L"Acero"},{L"Steam Cores",L"Núcleos de vapor"},
        {L"Raw Food",L"Comida cruda"},{L"Food Rations",L"Raciones"},{L"Structural Profiles",L"Perfiles estructurales"},
        {L"Steel Composites",L"Aleaciones de acero"},{L"Steam Exchangers",L"Intercambiadores de vapor"},
        {L"Prostheses",L"Prótesis"},{L"Bodies",L"Cadáveres"},{L"Hope",L"Esperanza"},
        {L"Research",L"Investigación"},{L"Gathering",L"Recolección"},{L"Motivation",L"Motivación"}
    };
    return names[index][spanish];
}
static bool useSpanish(void) {
    HMODULE steam=GetModuleHandleW(L"steam_api64.dll");
    if (steam) {
        void *(*apps)(void)=(void *)GetProcAddress(steam,"SteamAPI_SteamApps_v008");
        const char *(*language)(void *)=(void *)GetProcAddress(steam,"SteamAPI_ISteamApps_GetCurrentGameLanguage");
        void *api=apps && language?apps():NULL;
        const char *code=api?language(api):NULL;
        if (code) return !strcmp(code,"spanish") || !strcmp(code,"latam");
    }
    return PRIMARYLANGID(GetUserDefaultUILanguage())==LANG_SPANISH;
}
static const wchar_t *campaign(void) {
    static const struct { const char *guid; const wchar_t *name[2]; } known[]={
        {"eab266e3fb82e2b1334c7cc1e953e30f",{L"A New Home",L"Nuevo hogar"}},
        {"0ceac2f7219f89964a45446bc21662c6",{L"The Last Autumn",L"El último otoño"}},
        {"3203eecf9b55fbbce646ddee5daffb8f",{L"The Arks",L"Las arcas"}},
        {"5360c71c99fb6cbd0143cd5638b14537",{L"The Refugees",L"Refugiados"}},
        {"8a8172f35cb473bb3640418c4aef8151",{L"The Fall of Winterhome",L"La caída de Invernia"}},
        {"e8ee77b75aabe198eb41f64e582f5a90",{L"On the Edge",L"Al límite"}},
        {"697c2a05d8915fbbace754ae525c5d6b",{L"The Last Autumn - What If",L"El último otoño - What If"}}
    };
    uintptr_t entry,p; unsigned char id[16]; char hex[33];
    if (ffWinRead(scene.scenario+0x68,&entry,8) && ffWinAddress(entry) && ffWinRead(entry+8,id,16)) {
        ffWinHex(hex,id);
        for (unsigned i=0;i<sizeof known/sizeof *known;i++)
            if (!strcmp(hex,known[i].guid)) return known[i].name[spanish];
        if (ffWinRead(entry,&p,8)) for (int i=0;i<63;i++) {
            unsigned char ch;
            if (!ffWinRead(p+i,&ch,1) || ch>126 || (ch && ch<32)) break;
            caption[i]=ch=='_'?L' ':ch;
            if (!ch && i) return caption;
        }
    }
    return spanish?L"Modo infinito":L"Endless Mode";
}
static void refresh(void) {
    title=campaign();
    count=0;
    for (int i=0;i<FFResourceCount;i++) if (snapshot.resource[i]) {
        Row *row=&rows[count++];
        *row=(Row){i,{0},label(i),L""};
        swprintf(row->value,32,L"%d",snapshot.amount[i]);
        for (int k=0;k<3;k++) {
            int value=FFSmallSteps(i)?(int[]){0,1,5}[k]:(int[]){-50,50,100}[k],target;
            if (FFMaterialTarget(&snapshot,i,value,&target)) row->steps[k]=value;
        }
    }
    Morale m;
    Row *row=&rows[count++];
    *row=(Row){HOPE,{0},label(HOPE),L"—"};
    if (morale(&scene,&m)) {
        if (m.motivation) row->label=label(MAX_ROWS);
        swprintf(row->value,32,L"%.0f%%",100*m.average);
        if (m.average<.99999f) { row->steps[1]=5; row->steps[2]=10; }
    }
    for (int i=RESEARCH;i<=GATHER;i++) {
        Rates r;
        row=&rows[count++];
        *row=(Row){i,{0},label(i),L"—"};
        if (!rates(i==GATHER,scene.raw,&r)) continue;
        bool active=r.count && r.boosted==r.count;
        row->steps[1]=1; row->steps[2]=2;
        wcscpy(row->value,i==GATHER && tracking && !r.count?L"×2…":
               active?L"×2":r.boosted?L"±":L"×1");
    }
}
static bool sameCity(const FFWinScene *s) {
    return s->state==scene.state && s->scenario==scene.scenario && s->timer==scene.timer &&
        !memcmp(scene.guid,s->guid,16) && s->raw>=scene.raw;
}
/* Staffing changes can replace the whole list. Re-read it on each tick.
   An empty list means no one is gathering right now. */
static void trackGathering(int64_t now) {
    if (!tracking) return;
    Rates current;
    if (!rates(true,now,&current) || (current.boosted<current.count &&
        (!bindEngine() || !setRates(true,now,true) || !rates(true,now,&current) ||
         current.boosted!=current.count))) {
        tracking=gatherWaiting=false;
        warning=18;
        if (host) host->log("FrostTrainer GATHER UNCONFIRMED");
        return;
    }
    gatherWaiting=current.count==0;
    if (host && trackedSources!=current.count) {
        char line[96];
        snprintf(line,sizeof line,"FrostTrainer GATHER %s sources=%d boosted=%d",
                 gatherWaiting?"WAIT":"ACTIVE",current.count,current.boosted);
        host->log(line);
    }
    trackedSources=current.count;
}
static bool action(int key,int delta) {
    FFWinScene s;
    FFTrainerSnapshot before,after;
    if (!delta || !bindEngine() || !ffWinScene(base,&s) || !sameCity(&s) ||
        !stock(&s,&before) || before.economy!=snapshot.economy || before.entries!=snapshot.entries ||
        before.count!=snapshot.count) return false;
    if (key<HOPE) {
        int wanted;
        if (!FFMaterialTarget(&before,key,delta,&wanted) || before.resource[key]!=snapshot.resource[key] ||
            before.amount[key]!=snapshot.amount[key] || !writable(before.economy,0x2250) ||
            !writable(before.entries,before.count*0x70)) return false;
        engine.resource((void *)before.economy,(void *)before.resource[key],delta,0);
        return stock(&s,&after) && before.economy==after.economy && before.entries==after.entries &&
            before.count==after.count &&
            before.resource[key]==after.resource[key] && after.amount[key]==wanted;
    }
    if (key==HOPE) {
        Morale a,b;
        if ((delta!=5 && delta!=10) || !morale(&s,&a) || a.average>=.99999f || !writable(a.system,0x2180)) return false;
        float change[2]={delta/100.f,1}; uint64_t bits;
        memcpy(&bits,change,8);
        engine.hope((void *)a.system,bits,NULL);
        return morale(&s,&b) && b.system==a.system && b.motivation==a.motivation &&
            b.average>a.average && b.average<=a.average+change[0]+.001f;
    }
    if ((key!=RESEARCH && key!=GATHER) || (delta!=1 && delta!=2)) return false;
    if (key==GATHER) {
        tracking=gatherWaiting=false;
        trackedSources=-1;
    }
    if (!setRates(key==GATHER,s.raw,delta==2)) return false;
    if (key==GATHER && delta==2) {
        tracking=true;
        trackGathering(s.raw);
        return tracking;
    }
    return true;
}

static void box(HDC dc,int x,int y,int w,int h,COLORREF color,const wchar_t *text) {
    RECT r={x,y,x+w,y+h};
    SetDCBrushColor(dc,color);
    FillRect(dc,&r,GetStockObject(DC_BRUSH));
    DrawTextW(dc,text,-1,&r,DT_SINGLELINE|DT_CENTER|DT_VCENTER|DT_END_ELLIPSIS|DT_NOPREFIX);
}
static void paint(HWND window) {
    PAINTSTRUCT ps; RECT bounds;
    HDC draw=BeginPaint(window,&ps),dc=CreateCompatibleDC(draw);
    GetClientRect(window,&bounds);
    int w=bounds.right,h=bounds.bottom,u=unit;
    HBITMAP buffer=CreateCompatibleBitmap(draw,w,h);
    HGDIOBJ old=SelectObject(dc,buffer);
    HFONT font=CreateFontW(-u/2,0,0,0,FW_SEMIBOLD,0,0,0,DEFAULT_CHARSET,0,0,CLEARTYPE_QUALITY,0,L"Segoe UI");
    HGDIOBJ prev=SelectObject(dc,font);
    SetBkMode(dc,TRANSPARENT);
    const COLORREF ink=RGB(25,25,25),ice=RGB(235,235,232),edge=RGB(68,68,66);
    SetTextColor(dc,ice);
    box(dc,0,0,w,h,ink,L"");
    if (window==hammer) {
        HPEN rim=CreatePen(PS_SOLID,1,edge),pen=CreatePen(PS_SOLID,max(1,w/11),RGB(162,162,162));
        HGDIOBJ save=SelectObject(dc,rim),brush=SelectObject(dc,GetStockObject(NULL_BRUSH));
        Ellipse(dc,0,0,w,h);
        Ellipse(dc,w/8,h/8,w-w/8,h-h/8);
        SelectObject(dc,pen);
        MoveToEx(dc,w*3/8,h*3/4,NULL); LineTo(dc,w*9/16,h*3/8);
        MoveToEx(dc,w*3/8,h/4,NULL); LineTo(dc,w*11/16,h*7/16);
        SelectObject(dc,brush); SelectObject(dc,save);
        DeleteObject(pen); DeleteObject(rim);
    } else {
        box(dc,0,0,w-u,u,edge,L"FROST TRAINER");
        box(dc,w-u,0,u,u,RGB(116,56,47),L"×");
        box(dc,0,u,w,u,ink,title);
        for (int i=0;i<count;i++) {
            Row *row=&rows[i]; int y=(i+2)*u;
            COLORREF shade=i%2?RGB(34,34,33):ink;
            bool motivation=row->key==HOPE && row->label==label(MAX_ROWS);
            if (motivation) SetTextColor(dc,RGB(255,198,0));
            box(dc,0,y,7*u,u,shade,row->label);
            box(dc,7*u,y,2*u,u,shade,row->value);
            SetTextColor(dc,ice);
            for (int k=0;k<3;k++) {
                int n=row->steps[k];
                bool capped=!n && row->key==HOPE && k>0 && row->value[0]!=L'—';
                if (capped) n=k==1?5:10;
                if (!n) continue;
                SetTextColor(dc,capped?RGB(144,144,144):ice);
                wchar_t text[16];
                swprintf(text,16,row->key>=RESEARCH?L"×%d":L"%+d",n);
                box(dc,(9+2*k)*u+2,y+2,2*u-4,u-4,edge,text);
            }
        }
        SetTextColor(dc,ice);
        const wchar_t *status=spanish?L"Esc para cerrar":L"Esc to close";
        if (!stockReady) status=spanish?L"Esperando los recursos":L"Waiting for resources";
        if (warning) status=spanish?L"Cambio sin confirmar":L"Change unconfirmed";
        else if (tracking && gatherWaiting) status=spanish?L"En espera de recolección":L"Waiting for gathering to start";
        else if (tracking) status=spanish?L"Recolección ×2 activa":L"Gathering ×2 active";
        box(dc,0,h-u,w,u,ink,status);
    }
    BitBlt(draw,0,0,w,h,dc,0,0,SRCCOPY);
    SelectObject(dc,prev); DeleteObject(font);
    SelectObject(dc,old); DeleteObject(buffer); DeleteDC(dc); EndPaint(window,&ps);
}
static void toggle(void) {
    opened=!opened;
    host->log(opened?"FrostTrainer PANEL OPEN":"FrostTrainer PANEL CLOSED");
    if (!opened) ShowWindow(sheet,SW_HIDE);
}
static LRESULT CALLBACK view(HWND w,UINT msg,WPARAM wp,LPARAM lp) {
    if (msg==WM_MOUSEACTIVATE) return MA_NOACTIVATE;
    if (msg==WM_PAINT) { paint(w); return 0; }
    if (msg==WM_LBUTTONDOWN && !busy && unit && GetForegroundWindow()==owner) {
        int x=GET_X_LPARAM(lp),y=GET_Y_LPARAM(lp);
        if (w==hammer || (y<unit && x>=14*unit)) { toggle(); return 0; }
        int i=y/unit-2,k=(x/unit-9)/2;
        if (!opened || i<0 || i>=count || x<9*unit || k>=3 || !rows[i].steps[k]) return 0;
        busy=true;
        bool ok=action(rows[i].key,rows[i].steps[k]);
        warning=ok?0:18;
        char line[100];
        snprintf(line,sizeof line,"FrostTrainer ACTION row=%d value=%d %s",rows[i].key,rows[i].steps[k],ok?"OK":"UNCONFIRMED");
        host->log(line);
        busy=false;
        return 0;
    }
    return DefWindowProcW(w,msg,wp,lp);
}
static void update(void);
static LRESULT CALLBACK input(int code,WPARAM wp,LPARAM lp) {
    if (code==HC_ACTION && wp==PM_REMOVE && !busy) {
        ULONGLONG now=GetTickCount64();
        if (now>=nextUpdate) {
            nextUpdate=now+150;
            busy=true;
            update();
            busy=false;
        }
        MSG *m=(MSG *)lp;
        if (opened && m->message==WM_KEYDOWN && m->wParam==VK_ESCAPE && GetForegroundWindow()==owner) {
            toggle(); m->message=WM_NULL;
        }
    }
    return CallNextHookEx(NULL,code,wp,lp);
}
static HWND popup(void) {
    return CreateWindowExW(WS_EX_TOOLWINDOW|WS_EX_NOACTIVATE,L"FFTrainerCity14",L"",WS_POPUP,
        0,0,1,1,owner,NULL,GetModuleHandleW(NULL),NULL);
}
static void update(void) {
    HWND game=GetForegroundWindow(); RECT r; POINT origin={0};
    FFWinScene s;
    if (!game || GetWindowThreadProcessId(game,NULL)!=GetCurrentThreadId() ||
        !IsWindowVisible(game) || IsIconic(game) || !GetClientRect(game,&r) || r.right<640 || r.bottom<400 ||
        !ClientToScreen(game,&origin)) goto hide;
    if (!ffWinScene(base,&s)) {
        status(!s.state?"FrostTrainer WAIT STATE":!s.timer?"FrostTrainer WAIT GAMEPLAY":
               !s.scenario?"FrostTrainer WAIT CLOCK":!s.buildings?"FrostTrainer WAIT SCENARIO":
               "FrostTrainer WAIT BUILDINGS");
        tracking=opened=false;
        memset(&scene,0,sizeof scene);
        goto hide;
    }
    if (!sameCity(&s)) {
        opened=tracking=false;
        spanish=useSpanish();
        host->log("FrostTrainer CITY READY");
    }
    scene=s;
    stockReady=stock(&s,&snapshot);
    if (!stockReady) {
        tracking=false;
        warning=0;
        count=0;
        title=L"FrostTrainer";
        memset(&snapshot,0,sizeof snapshot);
    }
    if (owner!=game || !IsWindow(hammer) || !IsWindow(sheet)) {
        if (hammer) DestroyWindow(hammer);
        if (sheet) DestroyWindow(sheet);
        owner=game;
        hammer=popup(); sheet=popup(); diameter=0;
        if (!hammer || !sheet) { status("FrostTrainer WINDOW ERROR"); goto hide; }
    }
    trackGathering(s.raw);
    unit=min(48,min(r.bottom/20,r.right/19));
    double scale=min(r.right/1280.,r.bottom/720.);
    int d=(int)(24*scale+.5);
    int left=origin.x+(int)(FFGearX*scale+.5)-d/2,top=origin.y+(int)(FFHammerY*scale+.5)-d/2;
    if (diameter!=d) {
        HRGN clip=CreateEllipticRgn(0,0,d,d);
        if (clip && SetWindowRgn(hammer,clip,TRUE)) diameter=d;
        else if (clip) DeleteObject(clip);
    }
    UINT flags=SWP_NOACTIVATE|SWP_SHOWWINDOW|SWP_NOOWNERZORDER;
    if (!SetWindowPos(hammer,HWND_TOP,left,top,d,d,flags)) {
        status("FrostTrainer HAMMER ERROR"); goto hide;
    }
    status(stockReady?"FrostTrainer HAMMER READY":stockIssue);
    if (!opened) return;
    if (stockReady) refresh();
    height=(count+3)*unit;
    SetWindowPos(sheet,HWND_TOP,left,top+d+unit/4,15*unit,height,flags);
    InvalidateRect(sheet,NULL,FALSE);
    if (warning) warning--;
    return;
hide:
    if (sheet) ShowWindow(sheet,SW_HIDE);
    if (hammer) ShowWindow(hammer,SW_HIDE);
}
/* El cargador puede ejecutarse antes de crear la ventana y en otro hilo.
   El auxiliar solo localiza la ventana del propio proceso. Toda operación de
   escena y de interfaz queda en el hilo que despacha sus mensajes. */
static DWORD WINAPI waitForWindow(void *unused) {
    DWORD pid=GetCurrentProcessId();
    for (;;) {
        Sleep(150);
        HWND w=GetForegroundWindow();
        DWORD ownerPid=0,tid=GetWindowThreadProcessId(w,&ownerPid);
        RECT r;
        if (!tid || ownerPid!=pid || !IsWindowVisible(w) || IsIconic(w) ||
            !GetClientRect(w,&r) || r.right<640 || r.bottom<400) continue;
        HHOOK messages=SetWindowsHookExW(WH_GETMESSAGE,input,NULL,tid);
        if (!messages) { status("FrostTrainer WINDOW THREAD ERROR"); continue; }
        host->log("FrostTrainer WINDOW THREAD READY");
        while (IsWindow(w) && GetWindowThreadProcessId(w,&ownerPid)==tid && ownerPid==pid) {
            PostMessageW(w,WM_NULL,0,0);
            Sleep(150);
        }
        UnhookWindowsHookEx(messages);
    }
}
BOOL FrostCreateModV1(const FFWindowsHostV1 *api) {
    if (!api || api->version!=1 || api->size!=sizeof *api || api->pid!=GetCurrentProcessId() ||
        !api->log || host) return FALSE;
    host=api;
    base=(uintptr_t)GetModuleHandleW(NULL);
    if (!bindEngine()) { host->log("FrostTrainer INACTIVE PE PROFILE"); return FALSE; }
    WNDCLASSW wc={.lpfnWndProc=view,.hInstance=(HINSTANCE)base,.hCursor=LoadCursorW(NULL,IDC_ARROW),
                  .lpszClassName=L"FFTrainerCity14"};
    if (!RegisterClassW(&wc)) return FALSE;
    HANDLE worker=CreateThread(NULL,0,waitForWindow,NULL,0,NULL);
    if (!worker) return FALSE;
    CloseHandle(worker);
    host->log("FrostTrainer 1.4.0 WAITING FOR CITY");
    return TRUE;
}

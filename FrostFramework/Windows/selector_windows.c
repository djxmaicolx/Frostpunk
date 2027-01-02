/* Adaptador de FrostScenarioGroups/1 para Frostpunk Steam x64 20303936.
 * El preparador valida la huella de la imagen y publica la sesión en Active.
 * Una única instancia del panel 91 recibe la tabla privada. No se modifican
 * el código, las tablas de clases, los permisos ni las recetas del juego. */
#define WIN32_LEAN_AND_MEAN
#define FROST_MOD_EXPORTS
#include "ModAPI.h"
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <wchar.h>

typedef uintptr_t Addr;
enum {
    FILE_LIMIT=1024*1024, PANEL_ID=91,
    GAME=0x2b8cfa0, CONFIG=0x2b91010, VTABLE=0x205bd40,
    UI_BUTTON=0x1d7b158, UI_TEXT=0x1daea90, UI_TEXT_BOX=0x1deed28,
    UI_LAYOUT=0x1de1f08, UI_ELEMENT=0x1d79c40,
    DESTRUCTOR=0, OPEN=0x100/8, UPDATE=0x110/8, APPLY=0x170/8, BACK=0x178/8,
    LEFT=0x4646474c, RIGHT=0x46464752
};
typedef struct { wchar_t text[128]; double seconds; } Frame;
typedef struct { char id[48]; wchar_t label[64],empty[121]; unsigned frames; Frame *sequence; } Group;
typedef struct { unsigned char guid[16]; unsigned group; } Campaign;
typedef struct { Group *groups; Campaign *campaigns; unsigned count,total; bool empty; } Manifest;
typedef struct { const unsigned char *data; size_t left; } Reader;

static void release_manifest(Manifest *m) {
    if(m->groups) for(unsigned i=0;i<m->count;i++) free(m->groups[i].sequence);
    free(m->groups);
    free(m->campaigns);
    *m=(Manifest){0};
}
static bool take(Reader *r,void *dst,size_t bytes) {
    if(bytes>r->left) return false;
    memcpy(dst,r->data,bytes);
    r->data+=bytes;
    r->left-=bytes;
    return true;
}
static bool wide(Reader *r,wchar_t *out,unsigned capacity,unsigned length,bool blank) {
    if(!length || length>=capacity || length>r->left) return false;
    int n=MultiByteToWideChar(CP_UTF8,MB_ERR_INVALID_CHARS,(const char*)r->data,length,out,capacity-1);
    if(n<=0) return false;
    for(int i=0;i<n;i++) {
        if(out[i]<32 || (out[i]>=127 && out[i]<=159)) return false;
        if(out[i]!=L' ') blank=true;
    }
    out[n]=0;
    r->data+=length;
    r->left-=length;
    return blank;
}
static uint32_t checksum(const unsigned char *p,size_t n) {
    uint32_t crc=0xffffffff;
    while(n--) {
        crc^=*p++;
        for(int i=0;i<8;i++) crc=(crc>>1) ^ ((crc&1)?0xedb88320u:0);
    }
    return ~crc;
}
static int compare_guid(const void *a,const void *b) { return memcmp(a,b,16); }
static bool decode(Manifest *out,const unsigned char *data,size_t size) {
    uint32_t h[4];
    Reader r={data,size};
    if(size>FILE_LIMIT || !take(&r,h,sizeof h) || memcmp(h,"FSG1",4) ||
       h[1]<2 || (uint64_t)h[1]*10+(uint64_t)h[2]*16>r.left ||
       checksum(r.data,r.left)!=h[3]) return false;
    Manifest m={.count=h[1],.total=h[2]};
    m.groups=calloc(m.count,sizeof(Group));
    m.campaigns=calloc(m.total?m.total:1,sizeof(Campaign));
    if(!m.groups || !m.campaigns) goto bad;
    unsigned next=0;
    for(unsigned i=0;i<m.count;i++) {
        Group *g=m.groups+i;
        unsigned char lengths[4];
        uint32_t count;
        if(!take(&r,lengths,4) || !take(&r,&count,4) || count>m.total-next ||
           !lengths[0] || lengths[0]>=sizeof g->id || !take(&r,g->id,lengths[0])) goto bad;
        for(int j=0;j<lengths[0];j++) {
            char c=g->id[j];
            if(!(c>='a' && c<='z') && !(j && ((c>='0' && c<='9') || c=='_' || c=='-'))) goto bad;
        }
        if((!i && (count || strcmp(g->id,"main"))) || (i && !strcmp(g->id,"main")) ||
           !wide(&r,g->label,64,lengths[1],false)) goto bad;
        if(i && !count) {
            if(!wide(&r,g->empty,121,lengths[2],false)) goto bad;
            m.empty=true;
        } else if(lengths[2]) goto bad;
        for(unsigned j=0;j<count;j++) {
            Campaign *entry=m.campaigns+next++;
            if(!take(&r,entry->guid,16) || !memcmp(entry->guid,(char[16]){0},16)) goto bad;
            entry->group=i;
        }
        if((g->frames=lengths[3])) {
            if(count!=1 || g->frames>32 || !(g->sequence=calloc(g->frames,sizeof(Frame)))) goto bad;
            for(unsigned j=0;j<g->frames;j++) {
                Frame *f=g->sequence+j;
                unsigned char length;
                if(!take(&r,&length,1) || !take(&r,&f->seconds,8) ||
                   !(f->seconds>=.06 && f->seconds<=60.) || !wide(&r,f->text,128,length,true)) goto bad;
            }
        }
    }
    if(next!=m.total || r.left) goto bad;
    qsort(m.campaigns,m.total,sizeof(Campaign),compare_guid);
    for(unsigned i=1;i<m.total;i++) if(!compare_guid(m.campaigns+i,m.campaigns+i-1)) goto bad;
    *out=m;
    return true;
bad:
    release_manifest(&m);
    return false;
}
static bool load_manifest(Manifest *m,const wchar_t *root) {
    wchar_t file[MAX_PATH];
    if(swprintf(file,MAX_PATH,L"%ls\\Active\\ScenarioGroups.bin",root)<0) return false;
    HANDLE h=CreateFileW(file,GENERIC_READ,FILE_SHARE_READ,NULL,OPEN_EXISTING,
                         FILE_FLAG_OPEN_REPARSE_POINT,NULL);
    if(h==INVALID_HANDLE_VALUE) return false;
    BY_HANDLE_FILE_INFORMATION info;
    DWORD bytes=0;
    unsigned char *data=NULL;
    bool ok=GetFileInformationByHandle(h,&info) &&
            !(info.dwFileAttributes&(FILE_ATTRIBUTE_DIRECTORY|FILE_ATTRIBUTE_REPARSE_POINT)) &&
            !info.nFileSizeHigh && info.nFileSizeLow>=16 && info.nFileSizeLow<=FILE_LIMIT &&
            (data=malloc(info.nFileSizeLow)) && ReadFile(h,data,info.nFileSizeLow,&bytes,NULL) &&
            bytes==info.nFileSizeLow && decode(m,data,bytes);
    free(data);
    CloseHandle(h);
    return ok;
}

typedef void (*Action)(Addr,Addr);
typedef void (*Unary)(Addr);
typedef struct {
    Addr (*find)(Addr,const char **);
    void (*text)(Addr,const wchar_t *,Addr);
    void (*visible)(Addr,bool,bool,bool);
    void (*bind)(Addr,Addr,Action,int,uint64_t,int);
    void (*select)(Addr,int);
    Action apply,back;
    Unary open,update;
    Addr (*destroy)(Addr,unsigned);
} Native;
typedef struct {
    const FFWindowsHostV1 *host;
    Manifest manifest;
    Native api;
    Addr base,panel,table[49];
    DWORD thread;
    UINT_PTR timer;
    bool busy,failed,bound;
    unsigned active;
    int frame,state;
    ULONGLONG due;
} Session;

static Session sg;
static void log_event(const char *event) { if(sg.host) sg.host->log(event); }
static bool read_at(Addr p,void *out,size_t bytes) {
    SIZE_T got;
    return p>=65536 && p<UINT64_C(0x800000000000)-bytes &&
           ReadProcessMemory(GetCurrentProcess(),(const void*)p,out,bytes,&got) && got==bytes;
}
static Addr pointer(Addr p) { Addr v=0; return read_at(p,&v,8)?v:0; }
static int number(Addr p) { int v; return read_at(p,&v,4)?v:-1; }
static int flag(Addr p) { unsigned char v; return read_at(p,&v,1)?v:-1; }
static bool writable(Addr p,size_t bytes) {
    MEMORY_BASIC_INFORMATION m;
    if(VirtualQuery((void*)p,&m,sizeof m)!=sizeof m || m.State!=MEM_COMMIT ||
       p+bytes>(Addr)m.BaseAddress+m.RegionSize) return false;
    /* La sección de datos de una imagen PE puede ser de copia privada al
       escribir. El panel sí debe ser una instancia ordinaria de memoria RW. */
    bool config=p==sg.base+CONFIG+0x88 || p==sg.base+CONFIG+0x90;
    return m.Protect==PAGE_READWRITE || (config && m.Type==MEM_IMAGE &&
           (Addr)m.AllocationBase==sg.base && m.Protect==PAGE_WRITECOPY);
}
static bool exchange(Addr p,Addr old,Addr value) {
    return !(p&7) && writable(p,8) &&
        (Addr)InterlockedCompareExchangePointer((void *volatile *)p,(void*)value,(void*)old)==old;
}
static bool profile(Addr base) {
    IMAGE_DOS_HEADER dos;
    IMAGE_NT_HEADERS64 nt;
    if(!read_at(base,&dos,sizeof dos) || dos.e_magic!=IMAGE_DOS_SIGNATURE ||
       dos.e_lfanew<64 || dos.e_lfanew>=4096 || !read_at(base+dos.e_lfanew,&nt,sizeof nt) ||
       nt.Signature!=IMAGE_NT_SIGNATURE || nt.FileHeader.Machine!=IMAGE_FILE_MACHINE_AMD64 ||
       nt.FileHeader.TimeDateStamp!=0x68e665d9 || nt.OptionalHeader.Magic!=IMAGE_NT_OPTIONAL_HDR64_MAGIC ||
       nt.OptionalHeader.SizeOfImage!=0x4508000) return false;
    /* Huella de entrada y disposición de la clase del PE. El instalador comprueba
       además la imagen completa antes de cargar este módulo. */
    static const struct { unsigned rva; uint64_t first; } methods[]={
        {0x19c9a20,0x5541544155c48b48},{0xebfbe0,0x83485708245c8948},
        {0xfb5710,0x74894808245c8948},{0xef5650,0x83485708245c8948},
        {0xef4b80,0x4156415441c48b48},{0x19cb8e0,0x8b4820ec83485340},
        {0x19cb810,0xc74840ec83485740},{0x19cb910,0x4100000190818b44},
        {0x19cc430,0x70ec834857c48b48},{0x18035a0,0x83485708245c8948}
    };
    for(unsigned i=0;i<sizeof methods/sizeof *methods;i++)
        if(pointer(base+methods[i].rva)!=methods[i].first) return false;
    if(!read_at(base+VTABLE-8,sg.table,sizeof sg.table) || sg.table[0]!=base+0x22d1d78 ||
       pointer(base+VTABLE+0x180)!=base+0x22d1eb8) return false;
    Addr *v=sg.table+1;
    for(int i=0;i<=BACK;i++) if(v[i]<base+0x1000 || v[i]>=base+0x1cc8000) return false;
    if(v[APPLY]!=base+0x19cb8e0 || v[OPEN]!=base+0x19cb810 || v[BACK]!=base+0x19cb910 ||
       v[UPDATE]!=base+0x19cc430 || v[DESTRUCTOR]!=base+0x18035a0) return false;
    sg.api=(Native){
        .find=(void*)(base+0xebfbe0),.text=(void*)(base+0xfb5710),
        .visible=(void*)(base+0xef5650),.bind=(void*)(base+0xef4b80),
        .select=(void*)(base+0x19c9a20),.apply=(Action)v[APPLY],.back=(Action)v[BACK],
        .open=(Unary)v[OPEN],.update=(Unary)v[UPDATE],.destroy=(void*)v[DESTRUCTOR]
    };
    return true;
}

static Addr current_panel(void) {
    Addr game=sg.base+GAME;
    if(pointer(game)!=sg.base+0x1e02e28) return 0;
    int index=number(game+0x438);
    if(index<0 || index>=5) return 0;
    Addr state=pointer(game+0x410+index*8);
    if(!state || pointer(state)!=sg.base+0x1e03128) return 0;
    Addr menu=pointer(state+0x18);
    if(!menu || pointer(menu)!=sg.base+0x205b208) return 0;
    Addr p=pointer(menu+0x70+PANEL_ID*8);
    return p && !(p&7) && number(p+0xc8)==PANEL_ID && pointer(p+0x50)==menu ? p : 0;
}
static bool owned(Addr p) {
    return p && p==sg.panel && pointer(p)==(Addr)(sg.table+1);
}
static bool valid(Addr p) {
    return !sg.failed && sg.thread==GetCurrentThreadId() && owned(p) && p==current_panel();
}
static Addr weak(Addr address) { return pointer(pointer(address)); }
static Addr child(Addr root,const char *name) { return root?sg.api.find(root,&name):0; }
static bool is_type(Addr p,Addr rva) { return p && pointer(p)==sg.base+rva; }
/* UITextRecipe crea UITextBox con ajuste o salto de línea (105d0ed,
   105d0f6 y 10cafcc). Ambas clases usan UITextBase en el desplazamiento
   cero y su setter 0xfb5710. Solo se admiten esas dos clases de texto. */
static bool is_text(Addr p) {
    Addr type=p?pointer(p):0;
    return type==sg.base+UI_TEXT || type==sg.base+UI_TEXT_BOX;
}
static void set_text(Addr widget,const wchar_t *s) {
    sg.api.text(widget,s,sg.base+0x2b5a1b8);
}

typedef struct { Addr list,left,right,title,empty; } Controls;
static bool controls(Addr p,Controls *c) {
    Addr root=weak(p+0xa8),list=weak(p+0xd8);
    if(!root || !is_type(list,UI_LAYOUT) || child(root,"SCENARIO_SELECTION_LAYOUT")!=list) {
        log_event("SCENARIO_GROUPS INVALID_LAYOUT");
        return false;
    }
    Addr box=child(root,"FF_SCENARIO_GROUP_SELECTOR");
    if(!is_type(box,UI_ELEMENT)) { log_event("SCENARIO_GROUPS INVALID_GROUP"); return false; }
    *c=(Controls){list,child(box,"FF_GROUP_ARROW_LEFT"),child(box,"FF_GROUP_ARROW_RIGHT"),
                 child(box,"FF_GROUP_TITLE"),sg.manifest.empty?child(root,"FF_GROUP_EMPTY"):0};
    if(c->left==c->right || !is_type(c->left,UI_BUTTON) || !is_type(c->right,UI_BUTTON)) {
        log_event("SCENARIO_GROUPS INVALID_ARROWS");
        return false;
    }
    if(!is_text(c->title)) { log_event("SCENARIO_GROUPS INVALID_TITLE"); return false; }
    if(sg.manifest.empty && !is_text(c->empty)) {
        log_event("SCENARIO_GROUPS INVALID_NOTICE");
        return false;
    }
    return true;
}
static void arrow(Addr p,Addr info);
static bool registered(Addr button,Addr p,Addr data) {
    int count=number(button+0x260);
    Addr records=pointer(button+0x258);
    if(!records || count<=0 || count>number(button+0x264)) return false;
    for(int i=0;i<count;i++) {
        Addr record=records+(size_t)i*32;
        if(weak(record)==p && pointer(record+8)==(Addr)arrow && number(record+16)==0 &&
           number(record+20)==1 && pointer(record+24)==data) return true;
    }
    return false;
}
static bool bind_button(Addr button,Addr p,Addr data) {
    if(registered(button,p,data)) return true;
    sg.api.bind(button,p,arrow,0,data,1);
    return valid(p) && registered(button,p,data);
}

typedef struct {
    Addr original,*copy;
    int count,kept;
    unsigned group;
    bool changed;
} Filter;
static bool replace_count(int from,int to) {
    Addr field=sg.base+CONFIG+0x90;
    return writable(field,4) && InterlockedCompareExchange((LONG *)field,to,from)==from;
}
static void finish(Filter *f) {
    if(f->changed) {
        Addr slot=sg.base+CONFIG+0x88;
        /* Se repone primero el vector largo. Nunca liberar una copia publicada
           si otra intervención ha cambiado la propiedad del campo. */
        bool restored=!f->kept ? pointer(slot)==f->original :
                      exchange(slot,(Addr)f->copy,f->original);
        if(!restored || !replace_count(f->kept,f->count)) {
            sg.failed=true;
            log_event("SCENARIO_GROUPS CONFIG_CONFLICT");
            if(!restored && f->kept) f->copy=NULL;
        }
    }
    free(f->copy);
}
/* Los dos recorridos nativos (selección y puntos) consultan el mismo vector.
   Solo durante su llamada síncrona se reduce el recuento y se publica la vista.
   Las entradas y sus opciones de desbloqueo permanecen intactas. */
static bool begin(Filter *f,int step) {
    const Manifest *m=&sg.manifest;
    Addr cfg=sg.base+CONFIG;
    if(!is_type(cfg,0x1e15310)) return false;
    f->original=pointer(cfg+0x88);
    f->count=number(cfg+0x90);
    if(!f->original || f->count<=0 || f->count>number(cfg+0x94)) return false;
    MEMORY_BASIC_INFORMATION region;
    if(!VirtualQuery((void*)f->original,&region,sizeof region) ||
       (size_t)f->count*8>region.RegionSize-(f->original-(Addr)region.BaseAddress)) return false;
    f->copy=calloc(f->count,sizeof(Addr));
    unsigned *tags=calloc(f->count,sizeof(unsigned));
    bool *present=calloc(m->count,sizeof(bool));
    bool ok=false;
    if(!f->copy || !tags || !present || !read_at(f->original,f->copy,(size_t)f->count*8)) goto done;
    unsigned found=0;
    /* FrostpunkScenarioEntry registra GUID (+8) y Enabled (+24) en la
       reflexión de Windows, RVA 0x149e862 y 0x149e889. */
    for(int i=0;i<f->count;i++) {
        Addr entry=f->copy[i];
        unsigned char guid[16];
        if(!entry || !read_at(entry+8,guid,16) || (unsigned)flag(entry+0x18)>1) goto done;
        Campaign *match=bsearch(guid,m->campaigns,m->total,sizeof(Campaign),compare_guid);
        if(match) { tags[i]=match->group; found++; }
        present[tags[i]]=true;
    }
    if(found!=m->total || !present[0]) goto done;
    f->group=sg.active;
    if(step>0) f->group=(sg.active+1)%m->count;
    if(step<0) f->group=sg.active?sg.active-1:m->count-1;
    if(!present[f->group] && !m->groups[f->group].empty[0]) goto done;
    for(int i=0;i<f->count;i++)
        if(tags[i]==f->group) f->copy[f->kept++]=f->copy[i];
    if(pointer(cfg+0x88)!=f->original || number(cfg+0x90)!=f->count) goto done;
    if(f->kept!=f->count) {
        if(!replace_count(f->count,f->kept)) goto done;
        if(f->kept && !exchange(cfg+0x88,f->original,(Addr)f->copy)) {
            if(!replace_count(f->kept,f->count)) sg.failed=true;
            goto done;
        }
        f->changed=true;
    }
    ok=true;
done:
    free(tags);
    free(present);
    return ok;
}

static void animate(Addr p,bool start) {
    int state=number(p+0x190);
    const Group *g=sg.manifest.groups+sg.active;
    if((unsigned)state>1 || !g->frames || number(p+0x1a0)!=1 || (!start && sg.state!=state)) {
        sg.frame=-1;
        return;
    }
    ULONGLONG now=GetTickCount64();
    if(!start && (sg.frame<0 || now<sg.due)) return;
    Addr layout=state?child(weak(p+0xa8),"SCENARIO_SELECTOR"):weak(p+0xd8);
    Addr title=child(layout,"TITLE_TEXT");
    if(!is_text(title) || !valid(p)) { sg.frame=-1; return; }
    sg.frame=start?0:(sg.frame+1)%g->frames;
    const Frame *f=&g->sequence[sg.frame];
    sg.due=now+(ULONGLONG)(f->seconds*1000.0+.5);
    set_text(title,f->text);
}
static void refresh(Addr p) {
    Controls c;
    sg.frame=-1;
    if(!valid(p) || !controls(p,&c)) return;
    sg.state=number(p+0x190);
    const Group *g=sg.manifest.groups+sg.active;
    bool empty=sg.state==0 && g->empty[0];
    if(empty && number(p+0x1a0)!=0) {
        sg.failed=true;
        log_event("SCENARIO_GROUPS EMPTY_MISMATCH");
        return;
    }
    if(c.empty) {
        if(empty) set_text(c.empty,g->empty);
        if(!valid(p)) return;
        sg.api.visible(c.empty,empty,false,false);
    }
    if(sg.state==0 && valid(p)) set_text(c.title,g->label);
    if(valid(p)) animate(p,true);
}

static void invoke(Addr p,int method,Addr arg) {
    switch(method) {
        case APPLY: sg.api.apply(p,arg); break;
        case OPEN: sg.api.open(p); break;
        case UPDATE: sg.api.update(p); break;
        case BACK: sg.api.back(p,arg); break;
    }
}
/* El motor aplica los argumentos antes de marcar abierto el panel. El enlace
   solo se hace en esa transición y conserva el registro débil de Liquid. */
static void transition(Addr p,int method,Addr arg,int step) {
    if(sg.busy || !valid(p)) {
        if(!step && !sg.busy) invoke(p,method,arg);
        return;
    }
    sg.busy=true;
    Controls c;
    Filter filter={0};
    bool ready=controls(p,&c);
    if(ready && method==APPLY) {
        ready=bind_button(c.left,p,LEFT) && bind_button(c.right,p,RIGHT);
        if(!ready) log_event("SCENARIO_GROUPS BIND_FAILED");
        if(ready && !sg.bound) log_event("SCENARIO_GROUPS BOUND");
        sg.bound=ready;
    }
    if(ready && sg.bound && valid(p) && begin(&filter,step)) {
        if(step) sg.api.select(p,0);
        else invoke(p,method,arg);
        finish(&filter);
        if(valid(p)) {
            sg.active=filter.group;
            if(method!=UPDATE || sg.state!=number(p+0x190)) refresh(p);
            if(step && valid(p)) {
                char msg[100];
                snprintf(msg,sizeof msg,"SCENARIO_GROUPS SELECT %s %d",
                         sg.manifest.groups[sg.active].id,number(p+0x1a0));
                log_event(msg);
            }
        }
    } else {
        finish(&filter);
        if(!step && owned(p)) {
            sg.frame=-1;
            sg.bound=false;
            sg.active=0;
            log_event(method==APPLY?"SCENARIO_GROUPS UNAVAILABLE APPLY":
                      method==OPEN?"SCENARIO_GROUPS UNAVAILABLE OPEN":"SCENARIO_GROUPS UNAVAILABLE");
            invoke(p,method,arg);
        }
    }
    sg.busy=false;
}
static void arrow(Addr p,Addr info) {
    if(!info || sg.busy || !sg.bound || !valid(p) || flag(p+0x30)!=1 ||
       number(p+0x190)!=0 || flag(p+0x1b4)!=0) return;
    Addr data=pointer(info+0x18);
    if(data==LEFT || data==RIGHT) transition(p,0,0,data==LEFT?-1:1);
}
static void apply(Addr p,Addr args) { transition(p,APPLY,args,0); }
static void opened(Addr p) { transition(p,OPEN,0,0); }
static void back(Addr p,Addr info) {
    if(sg.busy) return;
    if(valid(p) && sg.bound && number(p+0x190)>0) transition(p,BACK,info,0);
    else {
        if(owned(p)) sg.frame=-1;
        sg.api.back(p,info);
    }
}
static void update(Addr p) {
    if(sg.busy) return;
    if(!sg.bound || !valid(p) || flag(p+0x30)!=1) {
        sg.api.update(p);
        return;
    }
    if(flag(p+0x1b4)==1) {
        /* Un evento residual de detalle no debe bloquear las flechas. Se
           conserva el fin del fundido nativo y se descarta solo su destino. */
        int pending=number(p+0x1c4);
        if(sg.manifest.groups[sg.active].empty[0] && pending!=0) {
            if((pending!=1 && pending!=2) || number(p+0x190)!=0 || number(p+0x1a0)!=0 ||
               !writable(p+0x1c4,4) ||
               InterlockedCompareExchange((LONG*)(p+0x1c4),0,pending)!=pending) return;
            sg.state=-1;
        }
        transition(p,UPDATE,0,0);
    } else {
        sg.api.update(p);
        if(!valid(p)) return;
        sg.busy=true;
        if(number(p+0x190)!=sg.state) refresh(p);
        else if(sg.frame>=0) animate(p,false);
        sg.busy=false;
    }
}
static void detach(void) {
    Addr p=sg.panel;
    if(!p) return;
    if(owned(p) && !exchange(p,(Addr)(sg.table+1),sg.base+VTABLE)) {
        sg.failed=true;
        log_event("SCENARIO_GROUPS RESTORE_CONFLICT");
    }
    sg.panel=0;
    sg.bound=false;
    sg.frame=sg.state=-1;
    sg.active=0;
    log_event("SCENARIO_GROUPS DETACHED");
}
static Addr destroy(Addr p,unsigned deleting) {
    if(p==sg.panel) detach();
    return sg.api.destroy(p,deleting);
}
static void prepare_table(void) {
    Addr *v=sg.table+1;
    v[DESTRUCTOR]=(Addr)destroy;
    v[APPLY]=(Addr)apply;
    v[OPEN]=(Addr)opened;
    v[BACK]=(Addr)back;
    v[UPDATE]=(Addr)update;
}
static void observe(void) {
    if(sg.busy || sg.thread!=GetCurrentThreadId()) return;
    Addr p=current_panel();
    if(sg.panel && (sg.failed || sg.panel!=p || !owned(p))) detach();
    if(!p || sg.failed || sg.panel || !is_type(p,VTABLE) || flag(p+0x30)!=0 ||
       !weak(p+0xa8) || !is_type(weak(p+0xd8),UI_LAYOUT)) return;
    if(exchange(p,sg.base+VTABLE,(Addr)(sg.table+1))) {
        sg.panel=p;
        sg.state=sg.frame=-1;
        log_event("SCENARIO_GROUPS ATTACHED 91");
    }
}
/* El temporizador de mensajes identifica la instancia en el hilo propietario.
   Nunca solicita aperturas ni transiciones. El contrato V1 mantiene la DLL
   cargada durante la vida del proceso, incluso entre dos visitas al menú. */
static void CALLBACK timer(HWND hwnd,UINT message,UINT_PTR id,DWORD now) {
    (void)hwnd; (void)message; (void)now;
    if(!id || id!=sg.timer) return;
    DWORD pid=0;
    HWND window=GetActiveWindow();
    if(sg.panel || (window && GetWindowThreadProcessId(window,&pid)==sg.thread && pid==sg.host->pid))
        observe();
    if(sg.failed && !sg.busy) {
        KillTimer(NULL,sg.timer);
        sg.timer=0;
    }
}

BOOL FrostCreateModV1(const FFWindowsHostV1 *host) {
    if(sg.host || !host || host->version!=1 || host->size!=sizeof *host ||
       host->pid!=GetCurrentProcessId() || !host->framework || !host->log) return FALSE;
    sg.host=host;
    sg.base=(Addr)GetModuleHandleW(NULL);
    sg.thread=GetCurrentThreadId();
    if(!profile(sg.base)) log_event("SCENARIO_GROUPS PROFILE");
    else if(!load_manifest(&sg.manifest,host->framework)) log_event("SCENARIO_GROUPS MANIFEST");
    else {
        prepare_table();
        sg.timer=SetTimer(NULL,0,100,timer);
        if(sg.timer) {
            log_event("SCENARIO_GROUPS WAITING 91");
            return TRUE;
        }
        log_event("SCENARIO_GROUPS TIMER");
    }
    release_manifest(&sg.manifest);
    sg=(Session){0};
    return FALSE;
}

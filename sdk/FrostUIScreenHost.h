#pragma once
#include "FrostUIScreen.h"

/* Registro local de FrostUI. Un único propietario controla la rama externa
 * del menú durante una visita. Nunca asigna un eUIPanel ni altera la pila.
 * Se guarda la identidad para comparar, nunca para desreferenciarla. */
typedef enum {
    FFHostEmpty, FFHostReady, FFHostOpen, FFHostOpeningScenarios,
    FFHostInScenarios, FFHostRecover
} FFHostPhase;
typedef enum {
    FFHostRegister, FFHostEnter, FFHostSuspend, FFHostObserveScenarios,
    FFHostResume, FFHostClose, FFHostUnregister, FFHostCancelSuspend
} FFHostEvent;
typedef struct {
    uintptr_t controller,scene,screen,root,main;
    uintptr_t slots[FFScreenCapacity];
} FFHostIdentity;
typedef struct {
    FFHostIdentity identity;
    char name[32];
    FFHostPhase phase;
    bool updating;
} FFScreenHost;
typedef bool (*FFHostVisible)(void *,uintptr_t,bool);

/* Los dos bits de vista representan el menú principal y la pantalla propia.
 * Toda mutación usa referencias de esta muestra, nunca las de la anterior. */
static inline bool FFHostRead(FFMenuReader read,void *ctx,intptr_t slide,const char *name,
                               bool scenarios,FFHostIdentity *identity,unsigned *view) {
    const FFScreenProfile main={88,0x1017f2020,0x1017f21a8,"EXT_MAIN_MENU_PANEL"};
    const FFScreenProfile picker={91,0x101882490,0x101882618,"EXT_SCENARIOS_PANEL"};
    const int32_t route[]={88,91};
    for(int pass=0;pass<2;pass++) {
        FFScreenTopSnapshot top;
        FFScreenRegistrySnapshot reg;
        FFHostIdentity sample={0};
        int32_t ids[2];
        int owner=-1;
        uintptr_t parent=0;
        uint32_t flags[2];
        unsigned char busy=1;
        if(!FFScreenTop(read,ctx,slide,scenarios?&picker:&main,&top) ||
           top.depth!=(scenarios?2u:1u) || !read(ctx,top.stack,ids,top.depth*4) ||
           memcmp(ids,route,top.depth*4) ||
           !read(ctx,top.controller+0x70,sample.slots,sizeof sample.slots) ||
           !FFScreenRegistry(read,ctx,slide,top.controller,scenarios?0:top.panel,name,&reg,&owner) ||
           owner!=-1 || !reg.target || reg.panel || top.root!=(scenarios?reg.scenarios:reg.main) ||
           !FFScreenRoot(read,ctx,top.controller+0x30,&sample.screen) ||
           !FFMenuType(read,ctx,sample.screen,slide,0x101921488,0x101921930) ||
           !read(ctx,reg.scene+0x230,&parent,8) || parent!=sample.screen) return false;
        sample.controller=top.controller; sample.scene=reg.scene;
        sample.root=reg.target; sample.main=reg.main;
        for(int i=0;i<2;i++) {
            uintptr_t node=i?reg.target:reg.main;
            if(!read(ctx,node+0x270,&flags[i],4) || !read(ctx,node+0x274,&busy,1) || busy) return false;
        }
        unsigned state=(flags[0]&1)|((flags[1]&1)<<1);
        if(pass && (memcmp(&sample,identity,sizeof sample) || state!=*view)) return false;
        *identity=sample; *view=state;
    }
    return true;
}

/* Validar la rama privada entera antes de enlazar el controlador. Evita
 * reclamar un hermano oculto del juego solo por tener un nombre EXT_*. */
static inline bool FFHostPages(FFMenuReader read,void *ctx,intptr_t slide,uintptr_t root,
                               const char *name,const char *page,uintptr_t *found) {
    size_t length=strlen(name);
    if(length<12 || strcmp(name+length-6,"_PANEL")) return false;
    size_t prefix=length-10;
    if(prefix>10) return false;
    uintptr_t first=0,last=0;
    for(int pass=0;pass<2;pass++) {
        uintptr_t item=0,prev=0,end=0,match=0;
        char keys[16][32]={{0}};
        if(!read(ctx,root+0x220,&item,8) || !item || !read(ctx,root+0x228,&end,8)) return false;
        for(int i=0;item && i<16;i++) {
            uintptr_t links[3],text=0;
            if(item>UINTPTR_MAX-0x275 || !FFMenuType(read,ctx,item,slide,0x1019057c0,0x101906018) ||
               !read(ctx,item+0x230,links,24) || links[0]!=root || links[1]!=prev ||
               !read(ctx,item+0x1d8,&text,8) || !text || text>UINTPTR_MAX-32 ||
               !read(ctx,text,keys[i],31) || strncmp(keys[i],name+4,prefix) ||
               keys[i][prefix]!='_' || !keys[i][prefix+1]) return false;
            for(int j=0;j<i;j++) if(!strcmp(keys[i],keys[j])) return false;
            if(page && !strcmp(keys[i],page)) match=item;
            prev=item; item=links[2];
        }
        if(item || prev!=end || (page && !match) || (pass && (match!=first || end!=last))) return false;
        first=match; last=end;
    }
    if(found) *found=first;
    return true;
}

/* Solo para consumo inmediato en el hilo del menú. */
static inline bool FFHostFindPage(const FFScreenHost *host,FFMenuReader read,void *ctx,
                                   intptr_t slide,const char *page,uintptr_t *found) {
    if(!found) return false;
    *found=0;
    if(!host || !read || host->updating || host->phase!=FFHostOpen || !page) return false;
    FFHostIdentity current;
    unsigned view;
    return FFHostRead(read,ctx,slide,host->name,false,&current,&view) && view==2 &&
           !memcmp(&current,&host->identity,sizeof current) &&
           FFHostPages(read,ctx,slide,current.root,host->name,page,found);
}

/* En caso de fallo tras ocultar el menú, volver a resolver la raíz antes
 * de restaurarla. Si cambió el propietario no tocar la nueva escena. */
static inline bool FFHostSwitch(FFScreenHost *host,FFMenuReader read,FFHostVisible show,
                                 void *ctx,intptr_t slide,bool enter) {
    unsigned wanted=enter?2:1;
    for(int step=0;step<3;step++) {
        FFHostIdentity current;
        unsigned view;
        if(!FFHostRead(read,ctx,slide,host->name,false,&current,&view) ||
           memcmp(&current,&host->identity,sizeof current)) return false;
        if(view==wanted) return true;
        if(step==2 || !show) return false;
        unsigned other=enter?1:2;
        bool hide=(view&other)!=0;
        uintptr_t item=(hide?other:wanted)==1?current.main:current.root;
        if(!show(ctx,item,!hide)) return false;
    }
    return false;
}
static inline bool FFHostDispatch(FFScreenHost *host,FFMenuReader read,FFHostVisible show,
                                  void *ctx,intptr_t slide,const char *name,FFHostEvent event) {
    if(!host || host->updating || !read || !name || strncmp(name,"EXT_",4) ||
       strlen(name)>=sizeof host->name || !name[4]) return false;
    FFHostPhase phase=host->phase;
    if((event==FFHostRegister)!=(phase==FFHostEmpty) ||
       (phase!=FFHostEmpty && strcmp(name,host->name))) return false;
    bool scenarios=event==FFHostObserveScenarios;
    FFHostIdentity current;
    unsigned view;
    bool ok=false;
    host->updating=true;
    if(!FFHostRead(read,ctx,slide,name,scenarios,&current,&view) ||
       (phase!=FFHostEmpty && memcmp(&current,&host->identity,sizeof current))) goto finish;
    switch(event) {
    case FFHostRegister:
        if(view!=1 || !FFHostPages(read,ctx,slide,current.root,name,NULL,NULL)) break;
        host->identity=current; memcpy(host->name,name,strlen(name)+1);
        host->phase=FFHostReady; ok=true; break;
    case FFHostUnregister:
        if(phase!=FFHostReady || view!=1) break;
        *host=(FFScreenHost){0}; ok=true; break;
    case FFHostObserveScenarios:
        if(phase!=FFHostOpeningScenarios || (view&2)) break;
        host->phase=FFHostInScenarios; ok=true; break;
    case FFHostEnter: case FFHostResume: case FFHostCancelSuspend:
        if(view!=1 || !show ||
           phase!=(event==FFHostEnter?FFHostReady:event==FFHostResume?FFHostInScenarios:FFHostOpeningScenarios))
            break;
        ok=FFHostSwitch(host,read,show,ctx,slide,true);
        if(ok) host->phase=FFHostOpen;
        else if(!FFHostSwitch(host,read,show,ctx,slide,false)) host->phase=FFHostRecover;
        break;
    case FFHostClose: case FFHostSuspend:
        if(!show || (phase!=FFHostOpen && !(event==FFHostClose && phase==FFHostRecover))) break;
        ok=FFHostSwitch(host,read,show,ctx,slide,false);
        host->phase=!ok?FFHostRecover:event==FFHostClose?FFHostReady:FFHostOpeningScenarios;
        break;
    }
finish:
    host->updating=false;
    return ok;
}

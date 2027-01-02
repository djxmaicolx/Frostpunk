#pragma once
#include "MenuGate.h"
#include <strings.h>

/* macOS 381A9DB7. Se vuelve a leer el panel en cada paso. No se reutiliza el
 * orden de los mapas de Windows ni se conserva una dirección entre ticks. */
typedef struct { uintptr_t panel, entry; int index, state, selected; } MPScenario;
static bool MPMain(FFMenuSnapshot *menu) {
    return FFMenuReadSnapshot(MPRead,NULL,services->slide,menu)==NULL;
}
static bool MPGetPanel(int expected,uintptr_t *panel,bool active) {
    if(expected!=91 && expected!=97 && expected!=98) return false;
    uintptr_t table=expected==91?0x101882490:expected==97?0x10178d8c0:0x1017bbc40;
    uintptr_t type=expected==91?0x101882618:expected==97?0x10178da48:0x1017bbdc8;
    intptr_t slide=services->slide;
    uintptr_t game=FFMenuAddress(0x102dbcc60,slide),state=0,controller=0,stack=0,ptr=0;
    int index=0,count=0,top=0,id=0; uint8_t open=0;
    if(!game || !services->read(FFMenuAddress(0x10174fbc8,slide),&ptr,8) || ptr!=game ||
       !FFMenuType(MPRead,NULL,game,slide,0x101808b28,0x101808ae0) ||
       !services->read(game+0x438,&index,4) || index<0 || index>=5 ||
       !services->read(game+0x410+8*index,&state,8) ||
       !FFMenuType(MPRead,NULL,state,slide,0x10178bc90,0x10178bd28) ||
       !services->read(state+0x18,&controller,8) ||
       !FFMenuType(MPRead,NULL,controller,slide,0x1017d1308,0x1017d14a8) ||
       !services->read(controller+0x3c8,&stack,8) || !stack || stack>UINTPTR_MAX-512 ||
       !services->read(controller+0x3d0,&count,4) || count<1 || count>128 ||
       !services->read(stack+4*(count-1),&top,4) || (active && top!=expected) ||
       !services->read(controller+0x70+8*expected,panel,8) ||
       !FFMenuType(MPRead,NULL,*panel,slide,table,type) ||
       !services->read(*panel+0xc8,&id,4) || id!=expected ||
       !services->read(*panel+0x30,&open,1) || (active && open!=1)) return false;
    uintptr_t weak=0;
    return services->read(FFMenuAddress(0x102dbb4a0,slide),&weak,8) && weak &&
           services->read(weak,&ptr,8) && ptr==controller;
}
static bool MPPanelOf(int expected,uintptr_t *panel) { return MPGetPanel(expected,panel,true); }
static bool MPPanel(uintptr_t *panel) { return MPPanelOf(91,panel); }
static bool MPStoryAt(uintptr_t panel,const char *key,MPScenario *result) {
    uintptr_t entries=0,again=0;
    int count=0,state=0,index=0; uint8_t fade=1,iron=1;
    if(!services->read(panel+0x1a0,&state,4) || state<0 || state>2 ||
       !services->read(panel+0x1c4,&fade,1) || fade ||
       !services->read(panel+0x1f0,&iron,1) || iron ||
       !services->read(panel+0x1a8,&entries,8) || !entries || entries>UINTPTR_MAX-256 ||
       !services->read(panel+0x1b0,&count,4) || count<1 || count>32 ||
       !services->read(panel+0x1c0,&index,4)) return false;
    for(int i=0;i<count;i++) {
        char name[64]; uintptr_t entry=0;
        if(!services->read(entries+i*8,&entry,8) || !entry || entry>UINTPTR_MAX-0x280 ||
           !FFTrainerName(MPRead,NULL,entry,name)) return false;
        if(strcasecmp(name,key)) continue;
        if(!MPPanel(&again) || again!=panel || !services->read(entries+i*8,&again,8) || again!=entry) return false;
        *result=(MPScenario){panel,entry,i,state,index};
        return true;
    }
    return false;
}
static bool MPScenarioFind(const char *key,MPScenario *result) {
    uintptr_t panel=0;
    return MPPanel(&panel) && MPStoryAt(panel,key,result) && result->state!=2;
}
static bool MPDLC(uintptr_t link) {
    unsigned char guid[16],zero[16]={0};
    if(!services->read(link,guid,16)) return false;
    if(!memcmp(guid,zero,16)) return true;
    /* Consulta de propiedad idéntica a la ruta del botón. GetEntry es local. */
    uintptr_t system=0;
    if(!services->read(FFMenuAddress(0x102dbcab8,services->slide),&system,8) || !system ||
       !services->verifyCode(0x10041a588,63,"b78596e154b39c05be75f1cf30c742ee5a4293cc09fbde66676218ae9d48b20a") ||
       !services->verifyCode(0x10048749c,32,"aac6f0a09f9503db4623797b1714727ea4816354d6eef3cb300106d7337b1e6a")) return false;
    const void *(*lookup)(const void *)=(void *)FFMenuAddress(0x10041a588,services->slide);
    bool (*installed)(void *,const void *)=services->resolve(
        "_ZN18FrostpunkDLCSystem14IsDLCInstalledEPK27FrostpunkDLCDefinitionEntry",0x10048749c);
    const void *dlc=lookup?lookup((void *)(link)):NULL;
    return installed && dlc && installed((void *)system,dlc);
}
static bool MPHasContent(uintptr_t entry) { return MPDLC(entry+0x263); }
/* Check locally before consent. If Steam is unavailable on LAN,
 * the game selector still checks each DLC link before starting.
 * Never transmit the list of expansions. */
static const char *MPMissingExpansion(unsigned map,unsigned options) {
    bool rifts=map==7, autumn=map==5 || (map>6 && (options&3)==MPBuilders);
    bool edge=map==6 || (map>6 && (options&MPSettlements));
    if(!rifts && !autumn && !edge) return NULL;
    NSString *path=[NSBundle.mainBundle.executablePath.stringByDeletingLastPathComponent
                    stringByAppendingPathComponent:@"libsteam_api.dylib"];
    void *lib=dlopen(path.fileSystemRepresentation,RTLD_NOLOAD|RTLD_LOCAL|RTLD_LAZY);
    if(!lib) return NULL;
    void *(*apps)(void)=dlsym(lib,"SteamAPI_SteamApps_v008");
    bool (*installed)(void *,uint32_t)=dlsym(lib,"SteamAPI_ISteamApps_BIsDlcInstalled");
    void *api=apps && installed?apps():NULL;
    const char *missing=NULL;
    if(api) {
        if(rifts && !installed(api,1125020)) missing="DLC_RIFTS";
        else if(autumn && !installed(api,1146960)) missing="DLC_AUTUMN";
        else if(edge && !installed(api,1147010)) missing="DLC_EDGE";
    } else fprintf(stderr,"[FFMP] DLC_CHECK_NATIVE_ONLY\n");
    dlclose(lib);
    return missing;
}
static bool MPOpenMenuPanel(int panel) {
    if(panel!=91 && panel!=97) return false;
    FFMenuSnapshot menu;
    uint8_t enabled=0;
    void (*open)(void *,int,void *)=services->resolve(
        "_ZN21FrostpunkUIController9OpenPanelE8eUIPanelP29FrostpunkUIPanelArgumentsBase",0x1000f54ae);
    if(!open || !services->verifyCode(0x1000f54ae,28,"57fd7cbcf8f297d43d42cb657038e7ca4848e7e7ef2ea81edd5b3d14e572b7e3") ||
       services->guard(YES) || !MPMain(&menu) ||
       !services->read(menu.controller+0x3e1,&enabled,1) || enabled!=1) return false;
    open((void *)menu.controller,panel,NULL);
    return true;
}
static bool MPOpenScenarios(void) { return MPOpenMenuPanel(91); }
typedef void (*MPClick)(void *,void *);
static bool MPSelectScenario(MPScenario selected) {
    MPClick choose=services->resolve(
        "_ZN33FrostpunkUIMainMenuScenariosPanel23OnScenarioButtonClickedEP21UIAdditionalEventInfo",0x10086e0e6);
    if(!choose || !services->verifyCode(0x10086e0e6,205,"c3879e1e30faa814cf2d30af501b27a7dba03b7cc681f6e689b7a94f9255b568") ||
       services->guard(YES) || selected.state || !MPHasContent(selected.entry)) return false;
    /* El cuerpo comprobado lee únicamente el índice de 64 bits en +0x18.
     * El callback conserva las comprobaciones de progreso y la transición. */
    uint64_t event[4]={0,0,0,(uint64_t)selected.index};
    choose((void *)selected.panel,event);
    return true;
}
static MPClick MPStartCallback(void) {
    if(!services->verifyCode(0x10086c0be,507,"7687b613b73e0df60016993749e2ce605c8e7be1d1dd2eb513c26fb564c60f07")) return NULL;
    return services->resolve(
        "_ZN33FrostpunkUIMainMenuScenariosPanel28OnStartScenarioButtonClickedEP21UIAdditionalEventInfo",0x10086c0be);
}


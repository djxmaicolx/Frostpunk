#pragma once
#import <CommonCrypto/CommonDigest.h>
#include "Liquid.h"

/* Prueba desde el menú de una sesión con perfil de usuario desechable.
 * La configuración, preparada antes del arranque, añade dos parejas propias
 * de escenario y ciudad. No cambiar entradas existentes ni guardar punteros
 * del motor entre consultas. Las escenas se montan por separado en la VFS. */
typedef struct {
    uintptr_t scenario, city;
} MEPlayEntries;

static bool MEPlayGUID(const char *hex,uint8_t out[16]) {
    if(!hex || strlen(hex)!=32) return false;
    memset(out,0,16);
    for(unsigned i=0;i<32;i++) {
        unsigned char c=hex[i];
        if(!((c>='0' && c<='9') || (c>='a' && c<='f'))) return false;
        out[i/2]=(out[i/2]<<4)+(c>='a'?c-'a'+10:c-'0');
    }
    return memcmp(out,(uint8_t[16]){0},16)!=0;
}

static bool MEPlayName(MELiquid *api,uintptr_t field,const char *expected) {
    char name[64];
    uintptr_t ptr=0;
    size_t n=strlen(expected)+1;
    return n<=sizeof name && MERead(api,field,&ptr,8) && MERead(api,ptr,name,n) &&
        !strncasecmp(name,expected,n);
}

/* Escenarios +0x88, ciudades +0x2d8. EntryCollection::GetEntryFromGUID
 * compara los 16 bytes en +8. Exigir una sola coincidencia por identidad. */
static bool MEPlayRows(MELiquid *api,uintptr_t table,int expected,const uint8_t id[16],
                       const char *sourceID,uintptr_t *target,uintptr_t *source) {
    uintptr_t array=0,again=0;
    uint8_t original[16];
    int count=0;
    if(!MEPlayGUID(sourceID,original) || !memcmp(original,id,16) ||
       !MERead(api,table,&array,8) || !array || array>UINTPTR_MAX-32*8 ||
       !MERead(api,table+8,&count,4) || count!=expected) return false;
    *target=*source=0;
    for(int i=0;i<count;i++) {
        uintptr_t entry=0;
        uint8_t guid[16];
        if(!MERead(api,array+8*i,&entry,8) || !entry || entry>UINTPTR_MAX-0x298 ||
           !MERead(api,entry+8,guid,16)) return false;
        if(!memcmp(guid,id,16)) {
            if(*target || i<count-2) return false;
            *target=entry;
        }
        if(!memcmp(guid,original,16)) {
            if(*source || i>=count-2) return false;
            *source=entry;
        }
    }
    return *target && *source && MERead(api,table,&again,8) && again==array &&
        MERead(api,table+8,&count,4) && count==expected;
}

/* GoToState (0x10086caa8) deja fuera del selector las fichas deshabilitadas.
 * InitScenario (0x1004d4178) toma la ciudad del único enlace en +0x1d8.
 * El DLC coincide con el de la ficha original que comprueba MEHasAutumn. */
static bool MEPlayPair(MELiquid *api,uintptr_t scenario,uintptr_t city,
                       const uint8_t cityID[16],const char *name,const char *route,bool original) {
    static const char dlc[]="28790aa5a5c85f8f3046e8a0434f0d46";
    uint8_t expected[16],actual[16],flags[2];
    uintptr_t links=0,tags=0;
    int count=0;
    return MEPlayName(api,scenario,name) && MERead(api,scenario+0x18,flags,2) &&
        flags[0]==original && !flags[1] && MEZero(api,scenario+0x28,4) &&
        MEPlayGUID(dlc,expected) && MERead(api,scenario+0x263,actual,16) && !memcmp(actual,expected,16) &&
        MERead(api,scenario+0x80,&tags,8) && MERead(api,scenario+0x88,&count,4) && count==1 &&
        MEPlayName(api,tags,"TLA") &&
        MERead(api,scenario+0x1d8,&links,8) && MERead(api,scenario+0x1e0,&count,4) && count==1 &&
        MERead(api,links,actual,16) && !memcmp(actual,cityID,16) &&
        MEPlayName(api,city,original?"Builders":strrchr(route,'/')+1) &&
        MEPlayName(api,city+0x18,route) && MEZero(api,city+0x28,4);
}

static bool MEPlayLookup(MELiquid *api,const char *scenarioID,const char *cityID,
                         const char *route,MEPlayEntries *entries) {
    static const char sid[]="0ceac2f7219f89964a45446bc21662c6";
    static const char cid[]="6b434518798f488b48477466830e7bff";
    static const char prefix[]="CityMaps/BUILDERS/ME_";
    uintptr_t config=0,originalCity=0,originalScenario=0;
    uint8_t sc[16],ct[16],source[16];
    if(!route || strncmp(route,prefix,sizeof prefix-1) || strlen(route)!=sizeof prefix-1+8 ||
       strspn(route+sizeof prefix-1,"0123456789abcdef")!=8 ||
       !MEPlayGUID(scenarioID,sc) || !MEPlayGUID(cityID,ct) || !memcmp(sc,ct,16) ||
       !MEPlayGUID(cid,source) || !MESlot(api,0x10174fbf8,&config) ||
       config!=FFMenuAddress(0x102dc8878,api->host->slide) ||
       !FFMenuType(MERead,api,config,api->host->slide,0x1018d8a80,0x1018d8bc0) ||
       !MEPlayRows(api,config+0x88,16,sc,sid,&entries->scenario,&originalScenario) ||
       !MEPlayRows(api,config+0x2d8,32,ct,cid,&entries->city,&originalCity)) return false;
    char name[32];
    snprintf(name,sizeof name,"FFME_%s",strrchr(route,'/')+1);
    return MEPlayPair(api,originalScenario,originalCity,source,"BUILDERS",
                      "CityMaps/BUILDERS/Builders_14",true) &&
           MEPlayPair(api,entries->scenario,entries->city,ct,name,route,false);
}

/* También sirve tras la salida normal de la prueba, antes de reabrir el
 * documento. El controlador puede tener un fundido hacia una carga pendiente
 * incluso cuando el panel 88 sigue abierto (OnSmoothTick, 0x1002ed1da). */
static inline bool MEPlayMenu(MELiquid *api) {
    FFMenuSnapshot menu;
    uint8_t enabled=0;
    return api && api->host && NSThread.isMainThread && MEIsIdle(api,ME_MAIN) &&
        MERequestsDone(api) && MEViewportReady(api) &&
        !FFMenuReadSnapshot(MERead,api,api->host->slide,&menu) && menu.state_index==ME_MAIN &&
        menu.controller<=UINTPTR_MAX-0x468 && MEZero(api,menu.controller+0x458,4) &&
        MERead(api,menu.controller+0x3e1,&enabled,1) && enabled==1;
}

static inline bool MECanRequestPlay(MELiquid *api,const char *scenarioID,const char *cityID,
                                    const char *route) {
    MEPlayEntries entries;
    uintptr_t difficulty=0;
    return MEPlayMenu(api) && !api->host->guard(YES) &&
        MEPlayLookup(api,scenarioID,cityID,route,&entries) && MEHasAutumn(api) &&
        MESlot(api,0x102db9f60,&difficulty) &&
        FFMenuType(MERead,api,difficulty,api->host->slide,0x1017a9578,0x1017a9698) &&
        api->host->resolve("_ZN13FrostpunkGame19RequestStartNewGameEPK22FrostpunkScenarioEntryb",
                           0x1004caa06);
}

/* Llamar una vez tras montar y verificar los miembros de la revisión guardada.
 * true significa solicitud emitida. No repetir si una lectura posterior falla.
 * El argumento true selecciona InitDifficultyStartingFromEditor (0x10019c38c)
 * y desactiva Ironman en la prueba. El propio juego crea el estado 1. */
static inline bool MERequestPlay(MELiquid *api,const char *scenarioID,const char *cityID,
                                 const char *route) {
    if(!MECanRequestPlay(api,scenarioID,cityID,route)) return false;
    const FFModHostV1 *h=api->host;
    void (*request)(void *,const void *,bool)=h->resolve(
        "_ZN13FrostpunkGame19RequestStartNewGameEPK22FrostpunkScenarioEntryb",0x1004caa06);
    bool (*exists)(void *,const char *,const char *,const char *)=h->resolve(
        "_ZN10FileSystem17FileSystemVirtual10FileExistsEPKcS2_S2_",0x101289244);
    void *vfs=h->resolve("_ZN10FileSystem7VirtualE",0x102f92930);
    MEPlayEntries entries;
    if(!request || !exists || !vfs || !exists(vfs,route,"BinaryScene","scenes") ||
       !MEPlayLookup(api,scenarioID,cityID,route,&entries) || !MEHasAutumn(api) ||
       h->guard(YES) || !MEPlayMenu(api)) return false;
    request(api->frost,(const void *)entries.scenario,true);
    uintptr_t pending=(uintptr_t)api->frost+0x1de0,target=0;
    uint8_t valid=0,editor=0;
    bool queued=MERead(api,pending,&valid,1) && valid==1 &&
        MERead(api,pending+8,&target,8) && target==entries.scenario &&
        MEZero(api,pending+16,8) && MERead(api,pending+24,&editor,1) && editor==1;
    fprintf(stderr,"[FFME] PLAY_%s route=%s\n",queued?"QUEUED":"REQUEST_UNCONFIRMED",route);
    return true;
}

/* FrostpunkScene::LoadScene (0x1009253b8) carga COMMON y adjunta CITY y
 * WORLD_MAP. GetCurrentSceneName no identifica la ciudad adjunta. Validar
 * en cambio gScene->CITY y el GUID de raíz derivado por preview.private_scene.
 * El HUD puede seguir en una introducción. host->inCity() confirma control. */
static inline bool MEPlayLoaded(MELiquid *api,const char *scenarioID,const char *cityID,
                                 const char *route) {
    if(!api || !api->host || !NSThread.isMainThread || api->host->guard(NO)) return false;
    uintptr_t game=(uintptr_t)api->frost,state=0,system=0,scene=0,city=0,ptr=0;
    intptr_t slide=api->host->slide;
    int index=0,phase=0;
    MEPlayEntries entries;
    uint8_t guid[16],expected[CC_SHA256_DIGEST_LENGTH];
    if(!MESlot(api,0x10174fbc8,&ptr) || ptr!=game || !MERequestsDone(api) ||
       !MERead(api,game+0x438,&index,4) || index!=1 ||
       !MERead(api,game+0x418,&state,8) || state>UINTPTR_MAX-0x54 ||
       !FFMenuType(MERead,api,state,slide,0x1017cf188,0x1017cf228) ||
       !MERead(api,state+0x50,&phase,4) || phase!=3 ||
       !MEPlayLookup(api,scenarioID,cityID,route,&entries) ||
       !MESlot(api,0x102dbeae0,&system) || system>UINTPTR_MAX-0x90 ||
       !FFMenuType(MERead,api,system,slide,0x101809200,0x101809320) ||
       !MERead(api,system+0x68,&ptr,8) || ptr!=entries.scenario ||
       !MERead(api,system+0x88,&ptr,8) || ptr!=entries.city ||
       !MESlot(api,0x102dc4578,&scene) || scene>UINTPTR_MAX-0x40 ||
       !FFMenuType(MERead,api,scene,slide,0x1018942b0,0x1018943d0) ||
       !MERead(api,scene+0x38,&city,8) || city>UINTPTR_MAX-0x50 ||
       !FFMenuType(MERead,api,city,slide,0x1019167c8,0x101916a08) ||
       !MERead(api,city+0x14,guid,16) || !MEPlayName(api,city+0x48,route)) return false;
    CC_SHA256(route,(CC_LONG)strlen(route),expected);
    return !memcmp(guid,expected,16) && MERead(api,game+0x438,&index,4) && index==1 &&
        MERead(api,scene+0x38,&ptr,8) && ptr==city;
}

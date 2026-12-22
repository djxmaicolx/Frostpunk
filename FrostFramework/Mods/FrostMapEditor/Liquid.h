#pragma once
#include "ModAPI.h"
#include "MenuGate.h"
#include <strings.h>

/* Steam Mac 1.6.1 x86_64. Perfil F1 y cuerpos de F2. La tabla de API 1
 * comprueba imagen, símbolo y desplazamiento ASLR. Ningún enlace de partida. */
typedef struct {
    const FFModHostV1 *host;
    void *game, *frost;
    void (*change)(void *,int,const void *);
    void (*queue)(void *,const char *,unsigned,const void *,void *);
    bool (*queued)(void *,const char *);
    const char *(*current)(void *);
    bool (*renders)(void *);
    void (*back)(void *,bool,bool);
    void (*name)(void *,const char *);
    void (*releaseName)(void *);
    void *(*create)(void *);
    void (*destroy)(void *,bool);
    void (*viewport)(void *,const unsigned *);
    void (*clip)(void *,float,float,float);
    void (*rotate)(void *,float,float);
    void (*zoom)(void *,float);
    void (*move)(void *,const float *);
    void (*present)(void *,bool);
} MELiquid;

static bool MELink(MELiquid *api,const FFModHostV1 *h) {
    if(!h || h->version!=1 || !h->resolve || !h->guard || !h->read || !h->verifyCode) return false;
    *api=(MELiquid){.host=h};
#define ME_BIND(field,symbol,address) if(!(api->field=h->resolve(symbol,address))) return false
    ME_BIND(game,"gGame",0x102ddd2b0);
    ME_BIND(frost,"gFrostpunkGame",0x102dbcc60);
    ME_BIND(change,"_ZN13FrostpunkGame13GoToGameStateE10eGameStateRK3Any",0x1004c90ea);
    ME_BIND(queue,"_ZN4Game11SwitchSceneEPKcjRK10NameStringP17CountingSemaphore",0x100f47e70);
    ME_BIND(queued,"_ZNK4Game24IsLastSwitchedSceneEqualEPKc",0x100f47f40);
    ME_BIND(current,"_ZNK13FrostpunkGame19GetCurrentSceneNameEv",0x1004c90d2);
    ME_BIND(renders,"_ZN4Game24GetSceneRenderingEnabledEv",0x100f49be0);
    ME_BIND(back,"_ZN13FrostpunkGame20RequestEnterMainMenuEbb",0x1004ca928);
    ME_BIND(name,"_ZN10NameStringC1EPKc",0x10127b862);
    ME_BIND(releaseName,"_ZN10NameStringD1Ev",0x10127b2f0);
    ME_BIND(create,"_ZN10RTTIHelper6CreateI16TargetViewCameraEEPvS2_",0x10105f5d0);
    ME_BIND(destroy,"_ZN10RTTIHelper7DestroyI16TargetViewCameraEEvPvb",0x10105f620);
    ME_BIND(viewport,"_ZN20RenderCameraViewport7SetSizeERK8Vector2CIjE",0x101055840);
    ME_BIND(clip,"_ZN20RenderCameraViewport19SetClipPlanesAndFOVEfff",0x101055820);
    ME_BIND(rotate,"_ZN16TargetViewCamera11SetYawPitchEff",0x10105e300);
    ME_BIND(zoom,"_ZN16TargetViewCamera17AlterViewDistanceEf",0x10105ea90);
    ME_BIND(move,"_ZN16TargetViewCamera9MoveLocalERK6Vector",0x10105eb00);
    ME_BIND(present,"_ZN10BaseCamera22SetViewportAndMatricesEb",0x10105e050);
#undef ME_BIND
    return true;
}

static bool MERead(void *ctx,uintptr_t at,void *out,size_t bytes) {
    const MELiquid *api=ctx;
    return at && at<=UINTPTR_MAX-bytes && api->host->read(at,out,bytes);
}
static bool MESlot(MELiquid *api,uintptr_t addr,uintptr_t *out) {
    return MERead(api,FFMenuAddress(addr,api->host->slide),out,8);
}
static bool MEZero(MELiquid *api,uintptr_t address,size_t n) {
    uint64_t value=0;
    return n<=8 && MERead(api,address,&value,n) && !value;
}
/* MainMenuScenariosPanel::GoToState y FrostMultiplayer/Scenario.h.
 * Respetar el DLC del escenario también al abrir un diseño derivado. */
static bool MEHasContent(MELiquid *api,const char *story) {
    const FFModHostV1 *h=api->host;
    uintptr_t config=0,rows=0,system=0;
    int count=0;
    if(!MESlot(api,0x10174fbf8,&config) || config!=FFMenuAddress(0x102dc8878,h->slide) ||
       !MERead(api,config+0x88,&rows,8) || !rows || rows>UINTPTR_MAX-256 ||
       !MERead(api,config+0x90,&count,4) || count<1 || count>32 ||
       !MESlot(api,0x102dbcab8,&system) || !system) return false;
    for(int i=0;i<count;i++) {
        uintptr_t entry=0,p=0,again=0;
        char key[sizeof "Reconquest"]={0};
        size_t length=strlen(story)+1;
        if(length>sizeof key) return false;
        if(!MERead(api,rows+i*8,&entry,8) || !entry || entry>UINTPTR_MAX-0x280 ||
           !MERead(api,entry,&p,8) || !MERead(api,p,key,length)) return false;
        if(strncasecmp(key,story,length)) continue;
        if(!MERead(api,rows+i*8,&again,8) || again!=entry ||
           !h->verifyCode(0x10041a588,63,"b78596e154b39c05be75f1cf30c742ee5a4293cc09fbde66676218ae9d48b20a") ||
           !h->verifyCode(0x10048749c,32,"aac6f0a09f9503db4623797b1714727ea4816354d6eef3cb300106d7337b1e6a"))
            return false;
        const void *(*lookup)(const void *)=(void *)FFMenuAddress(0x10041a588,h->slide);
        bool (*installed)(void *,const void *)=h->resolve(
            "_ZN18FrostpunkDLCSystem14IsDLCInstalledEPK27FrostpunkDLCDefinitionEntry",0x10048749c);
        if(!installed || !lookup) return false;
        const void *dlc=lookup((void *)(entry+0x263));
        return dlc && installed((void *)system,dlc);
    }
    return false;
}

static inline bool MEHasAutumn(MELiquid *api) { return MEHasContent(api,"BUILDERS"); }
static bool MEEditorContent(MELiquid *api,const char *route) {
    if(!strncmp(route,"CityMaps/ME_5c086a66_",21)) return MEHasContent(api,"Reconquest");
    if(!strncmp(route,"CityMaps/ME_",12)) return true;
    return MEHasAutumn(api);
}

enum { ME_MAIN=0, ME_NONE=5 };
static bool MEIsIdle(MELiquid *api,int expected) {
    uintptr_t f=(uintptr_t)api->frost,g=(uintptr_t)api->game,ptr=0;
    int state=-1;
    intptr_t slide=api->host->slide;
    if(!NSThread.isMainThread || api->host->guard(NO) ||
       !MESlot(api,0x10174fbc8,&ptr) || ptr!=f ||
       !FFMenuType(MERead,api,f,slide,0x101808b28,0x101808ae0) ||
       !FFMenuType(MERead,api,g,slide,0x101911a28,0x101911a50) ||
       !MERead(api,f+0x438,&state,4) || state!=expected ||
       !MEZero(api,f+0x448,4) || !MEZero(api,f+0x460,4)) return false;
    const unsigned requests[]={0x1dd8,0x1de0,0x1e00,0x1e10};
    for(size_t i=0;i<4;i++) if(!MEZero(api,f+requests[i],1)) return false;
    /* Reloj, misiones, ciudadanos y cámara de partida deben seguir ausentes. */
    const uintptr_t gameplay[]={0x102dbf120,0x102db7118,0x102dbfd40,0x102dbbac8};
    for(size_t i=0;i<4;i++) if(!MESlot(api,gameplay[i],&ptr) || ptr) return false;
    return true;
}
static bool MEViewportReady(MELiquid *api) {
    uintptr_t system=0,current=0;
    return MESlot(api,0x102dcab98,&system) && system && system<=UINTPTR_MAX-0x2520 &&
        FFMenuType(MERead,api,system,api->host->slide,0x1018fbbe0,0x1018fbd68) &&
        MERead(api,system+0x20f8,&current,8) && current==system+0x2100;
}
static bool MERequestsDone(MELiquid *api) {
    uintptr_t g=(uintptr_t)api->game;
    return MEZero(api,g+0x3c0,1) && MEZero(api,g+0x4a4,1);
}

static bool MEBeginVariant(MELiquid *api,const char *route,const char *variant) {
    FFMenuSnapshot menu;
    if(!MEIsIdle(api,ME_MAIN) || !MERequestsDone(api) || !MEViewportReady(api) ||
       FFMenuReadSnapshot(MERead,api,api->host->slide,&menu) || menu.state_index!=ME_MAIN ||
       !MEEditorContent(api,route) || api->host->guard(YES) || !MEIsIdle(api,ME_MAIN)) return false;
    uintptr_t variation=0;
    if(variant && *variant) {
        api->name(&variation,variant);
        if(!variation) return false;
    }
    /* Bit 0 conserva las plantillas durante el cambio. SwitchScene encola
     * el trabajo de deserialización en Game, nunca carga una campaña. */
    api->queue(api->game,route,1,&variation,NULL);
    if(variation) api->releaseName(&variation);
    /* Una vez aceptada la ruta, mantener siempre su supervisión. El temporizador
     * comprobará los dos indicadores de trabajo antes de presentar la escena. */
    if(!api->queued(api->game,route)) return false;
    /* El estado 5 cierra el controlador de menú y omite OnEnter. No entrar
     * en 2, que duplicaría los sistemas globales de la edición comercial. */
    const uint64_t empty[2]={0};
    api->change(api->frost,ME_NONE,empty);
    return true;
}

static inline bool MEBeginScene(MELiquid *api,const char *route) {
    return MEBeginVariant(api,route,"Var1");
}

static bool MEIsLoaded(MELiquid *api,const char *route) {
    uintptr_t manager=0;
    char actual[76]={0};
    size_t n=strlen(route)+1;
    if(n>sizeof actual || !MERequestsDone(api) || !api->queued(api->game,route) ||
       !MESlot(api,0x102dcb5f0,&manager) || !manager || manager>UINTPTR_MAX-0x2388) return false;
    return MERead(api,(uintptr_t)api->current(api->frost),actual,n) &&
        !memcmp(actual,route,n) && api->renders(api->game) && MEViewportReady(api);
}

/* Propiedad exclusiva del mod desde Create hasta Destroy. Los datos del
 * motor solo se leen. La cámara recibe los cambios por sus propios métodos. */
typedef struct {
    void *camera;
    float yaw,pitch,distance,applied;
    float dx,dy,dz;
    int elevationSign;
    bool changed;
} MECamera;
static bool MECameraType(MELiquid *api,MECamera *c) {
    return FFMenuType(MERead,api,(uintptr_t)c->camera,api->host->slide,0x10191e408,0x10191e610);
}
static void MEReleaseCamera(MELiquid *api,MECamera *c) {
    if(c->camera && MECameraType(api,c)) api->destroy(c->camera,true);
    *c=(MECamera){0};
}
static bool MEDraw(MELiquid *api,MECamera *c,unsigned width,unsigned height) {
    if(!width || !height || width>32768 || height>32768 || !MEViewportReady(api)) return false;
    if(!c->camera) {
        c->camera=api->create(NULL);
        c->yaw=135;
        c->pitch=52;
        c->distance=117;
        c->elevationSign=1;
    }
    if(!MECameraType(api,c)) return false;
    const unsigned size[]={width,height};
    api->viewport((unsigned char *)c->camera+0x20,size);
    if(!c->applied) api->clip((unsigned char *)c->camera+0x20,1,1000,55);
    api->zoom(c->camera,c->distance-c->applied);
    const float delta[4] __attribute__((aligned(16)))={c->dx,c->dy,c->dz,0};
    api->rotate(c->camera,c->yaw,c->pitch*c->elevationSign);
    api->move(c->camera,delta);
    if(!c->applied) {
        /* Confirmar qué lado de la órbita queda por encima de la costa. */
        float y=0;
        if(!MERead(api,(uintptr_t)c->camera+0x444,&y,4) || !isfinite(y)) return false;
        if(y<0) {
            c->elevationSign=-1;
            api->rotate(c->camera,c->yaw,-c->pitch);
            const float zero[4] __attribute__((aligned(16)))={0};
            api->move(c->camera,zero);
            if(!MERead(api,(uintptr_t)c->camera+0x444,&y,4)) return false;
        }
        if(!isfinite(y) || y<1) return false;
    }
    c->applied=c->distance;
    c->dx=c->dy=c->dz=0;
    c->changed=false;
    api->present(c->camera,true);
    return true;
}

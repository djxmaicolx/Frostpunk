/* Dobles de API 1. Ninguna dirección del banco pertenece a un proceso del juego.
 * La función de consulta del DLC se sitúa en la dirección que el host simulado
 * comunica como desplazamiento. Todas las lecturas pasan por la tabla local. */
#include "Liquid.h"
#include <stdio.h>
#include <stdlib.h>

#define CHECK(expr) do { if(!(expr)) { fprintf(stderr,"line %d: %s\n", __LINE__, #expr); exit(1); } } while(0)
#define LENGTH(a) (sizeof(a)/sizeof((a)[0]))
static const char route[]="CityMaps/BUILDERS/ME_abcdef01";
static const uintptr_t systems[]={0x102dbf120,0x102db7118,0x102dbfd40,0x102dbbac8};
static const unsigned requests[]={0x1dd8,0x1de0,0x1e00,0x1e10};
static unsigned char camera[0x4a0];
static FFModHostV1 host;
static MELiquid api;
static struct {
    struct { uintptr_t address; size_t size; uint8_t bytes[80]; } cells[128];
    size_t count;
    uintptr_t denied, missing, signature;
    bool guarded, luaGuard, noDLC, rejectQueue, noName, noRender, noCamera, unreadableAfterQueue;
    int names, releases, queues, changes, creates, destroys, presents, rotations;
    float elevation, distance, yaw, pitch, position[3];
    unsigned size[2];
} sim;

static uintptr_t address(uintptr_t key) { return FFMenuAddress(key,host.slide); }
static void put(uintptr_t at,const void *data,size_t size) {
    CHECK(size<=sizeof sim.cells[0].bytes && sim.count<LENGTH(sim.cells));
    size_t i=sim.count++;
    sim.cells[i].address=at;
    sim.cells[i].size=size;
    memcpy(sim.cells[i].bytes,data,size);
}
static void word(uintptr_t at,uint64_t value) { put(at,&value,sizeof value); }
static BOOL readCell(uintptr_t at,void *out,size_t size) {
    if(at==sim.denied) return NO;
    for(size_t i=sim.count;i--;) {
        uintptr_t delta=at-sim.cells[i].address;
        if(delta<sim.cells[i].size && size<=sim.cells[i].size-delta) {
            memcpy(out,sim.cells[i].bytes+delta,size);
            return YES;
        }
    }
    return NO;
}
static void typed(uintptr_t instance,uintptr_t vptr,uintptr_t type) {
    uint64_t header[]={0,address(type)};
    word(instance,address(vptr));
    put(address(vptr)-16,header,sizeof header);
}
static const char *guard(BOOL lua) { return sim.guarded || (lua && sim.luaGuard) ? "BLOCKED" : NULL; }
static const void *lookup(const void *p) {
    CHECK((uintptr_t)p==0x90263);
    return (void *)0xa0000;
}
static bool installed(void *system,const void *dlc) {
    CHECK((uintptr_t)system==0xb0000 && (uintptr_t)dlc==0xa0000);
    return !sim.noDLC;
}
static BOOL verify(uintptr_t at,size_t size,const char *sha) {
    if(sim.signature==at) return NO;
    if(at==0x10041a588)
        return address(at)==(uintptr_t)lookup && size==63 &&
               !strcmp(sha,"b78596e154b39c05be75f1cf30c742ee5a4293cc09fbde66676218ae9d48b20a");
    return at==0x10048749c && size==32 &&
           !strcmp(sha,"aac6f0a09f9503db4623797b1714727ea4816354d6eef3cb300106d7337b1e6a");
}
static void setName(void *p,const char *key) {
    CHECK(!strcmp(key,"Var1"));
    sim.names++;
    *(uintptr_t *)p=sim.noName?0:42;
}
static void releaseName(void *p) {
    CHECK(*(uintptr_t *)p==42);
    ++sim.releases;
}
static void queueScene(void *g,const char *path,unsigned flags,const void *variation,void *semaphore) {
    CHECK(g==api.game && !strcmp(path,route) && flags==1 && !semaphore && *(const uintptr_t *)variation==42);
    CHECK(!sim.changes && !sim.releases && !sim.guarded);
    ++sim.queues;
    if(!sim.rejectQueue) word((uintptr_t)g+0x3c0,1);
    if(sim.unreadableAfterQueue) sim.denied=(uintptr_t)g+0x3c0;
}
static bool queued(void *g,const char *path) {
    return g==api.game && sim.queues==1 && !sim.rejectQueue && !strcmp(path,route);
}
static void changeState(void *f,int state,const void *params) {
    CHECK(f==api.frost && state==ME_NONE && sim.queues==1 && sim.releases==1);
    CHECK(!memcmp(params,(uint64_t[]){0,0},16));
    ++sim.changes;
    word((uintptr_t)f+0x438,state);
}
static const char *current(void *f) { CHECK(f==api.frost); return (const char *)0x70000; }
static bool renders(void *g) { CHECK(g==api.game); return !sim.noRender; }
static void back(void *f,bool a,bool b) { CHECK(f==api.frost && a && !b); }
static void *create(void *p) {
    CHECK(p==NULL && !sim.guarded);
    ++sim.creates;
    return sim.noCamera ? NULL : camera;
}
static void destroy(void *p,bool release) { CHECK(p==camera && release); ++sim.destroys; }
static void viewport(void *p,const unsigned *size) {
    CHECK(p==camera+0x20);
    memcpy(sim.size,size,sizeof sim.size);
}
static void clip(void *p,float near,float far,float fov) {
    CHECK(p==camera+0x20 && near==1 && far==1000 && fov==55);
}
static void zoom(void *p,float delta) { CHECK(p==camera); sim.distance+=delta; }
static void rotate(void *p,float yaw,float pitch) {
    CHECK(p==camera);
    sim.yaw=yaw;
    sim.pitch=pitch;
    ++sim.rotations;
}
static void move(void *p,const float *delta) {
    CHECK(p==camera && delta[3]==0 && !((uintptr_t)delta & 15));
    for(unsigned i=0;i<3;i++) sim.position[i]+=delta[i];
    float y=sim.pitch<0?-sim.elevation:sim.elevation;
    put((uintptr_t)camera+0x444,&y,4);
}
static void present(void *p,bool refresh) {
    CHECK(p==camera && refresh && !sim.guarded);
    ++sim.presents;
}
static void *resolve(const char *symbol,uintptr_t key) {
    CHECK(symbol && *symbol);
    if(key==sim.missing) return NULL;
    switch(key) {
        case 0x102ddd2b0: case 0x102dbcc60: return (void *)address(key);
        case 0x1004c90ea: return changeState;
        case 0x100f47e70: return queueScene;
        case 0x100f47f40: return queued;
        case 0x1004c90d2: return current;
        case 0x100f49be0: return renders;
        case 0x1004ca928: return back;
        case 0x10127b862: return setName;
        case 0x10127b2f0: return releaseName;
        case 0x10105f5d0: return create;
        case 0x10105f620: return destroy;
        case 0x101055840: return viewport;
        case 0x101055820: return clip;
        case 0x10105e300: return rotate;
        case 0x10105ea90: return zoom;
        case 0x10105eb00: return move;
        case 0x10105e050: return present;
        case 0x10048749c: return installed;
        default: return NULL;
    }
}

static void setup(void) {
    memset(&sim,0,sizeof sim);
    host=(FFModHostV1){.version=1,.slide=(intptr_t)lookup-0x10041a588,
        .read=readCell,.guard=guard,.verifyCode=verify,.resolve=resolve};
    CHECK(MELink(&api,&host));
    uintptr_t f=(uintptr_t)api.frost,g=(uintptr_t)api.game;
    typed(f,0x101808b28,0x101808ae0);
    typed(g,0x101911a28,0x101911a50);
    word(address(0x10174fbc8),f);
    uint64_t states[6]={0x10000};
    put(f+0x410,states,0x2c);
    word(f+0x448,0); word(f+0x460,0);
    for(unsigned i=0;i<LENGTH(requests);i++) word(f+requests[i],0);
    for(unsigned i=0;i<LENGTH(systems);i++) word(address(systems[i]),0);
    word(g+0x3c0,0); word(g+0x4a4,0);
    typed(0x10000,0x10178bc90,0x10178bd28);
    typed(0x20000,0x1017d1308,0x1017d14a8);
    typed(0x30000,0x1017f2020,0x1017f21a8);
    word(0x10018,0x20000); word(0x20070+8*0x58,0x30000);
    word(0x300c8,0x58); word(0x30030,1);
    word(0x203c8,0x40000); word(0x203d0,1); word(0x40000,0x58);
    word(address(0x10174fbf8),address(0x102dc8878));
    word(address(0x102dc8878)+0x88,0x80000); word(address(0x102dc8878)+0x90,1);
    word(address(0x102dbcab8),0xb0000);
    word(0x80000,0x90000); word(0x90000,0x91000); put(0x91000,"BUILDERS",9);
    word(address(0x102dcab98),0x50000);
    typed(0x50000,0x1018fbbe0,0x1018fbd68); word(0x520f8,0x52100);
    typed((uintptr_t)camera,0x10191e408,0x10191e610);
    word(address(0x102dcb5f0),0x60000); put(0x70000,route,sizeof route);
    sim.elevation=75;
}

static void blocked(void) {
    CHECK(!MEBeginScene(&api,route));
    CHECK(!sim.queues && !sim.changes && !sim.creates);
}
static void admission(void) {
    setup(); host.version=2; CHECK(!MELink(&api,&host));
    setup(); sim.missing=0x100f47e70; CHECK(!MELink(&api,&host));
    setup(); sim.missing=0x10105f620; CHECK(!MELink(&api,&host));
    setup(); sim.guarded=true; blocked();
    setup(); sim.luaGuard=true; blocked();
    setup(); sim.noDLC=true; blocked();
    setup(); sim.signature=0x10041a588; blocked();
    setup(); sim.signature=0x10048749c; blocked();
    setup(); sim.missing=0x10048749c; blocked();
    setup(); word(0x40000,0x57); blocked();
    setup(); word(0x30030,0); blocked();
    setup(); word((uintptr_t)api.game+0x3c0,1); blocked();
    setup(); word((uintptr_t)api.game+0x4a4,1); blocked();
    setup(); word(0x520f8,0); blocked();
    setup(); sim.denied=address(0x10174fbc8); blocked();
    setup(); word((uintptr_t)api.frost+0x438,1); blocked();
    for(unsigned i=0;i<LENGTH(systems);i++) { setup(); word(address(systems[i]),1); blocked(); }
    for(unsigned i=0;i<LENGTH(requests);i++) { setup(); word((uintptr_t)api.frost+requests[i],1); blocked(); }
    setup(); sim.noName=true; blocked();
    setup(); sim.rejectQueue=true;
    CHECK(!MEBeginScene(&api,route) && sim.queues==1 && !sim.changes && sim.releases==1);
    /* No devolver el control al menú si ya hay una petición aceptada. */
    setup(); sim.unreadableAfterQueue=true;
    CHECK(MEBeginScene(&api,route) && sim.changes==1 && !MERequestsDone(&api));
    CHECK(!MEIsLoaded(&api,route));
}
static void load(void) {
    setup();
    CHECK(MEBeginScene(&api,route));
    CHECK(sim.names==1 && sim.releases==1 && sim.queues==1 && sim.changes==1);
    CHECK(MEIsIdle(&api,ME_NONE) && !MEIsIdle(&api,ME_MAIN));
    CHECK(!MERequestsDone(&api) && !MEIsLoaded(&api,route));
    word((uintptr_t)api.game+0x3c0,0);
    CHECK(MERequestsDone(&api) && MEIsLoaded(&api,route));
}
static void loading(void) {
    load();
    CHECK(!MEBeginScene(&api,route) && sim.queues==1);
    CHECK(!MEIsLoaded(&api,"MainMenu"));
    sim.noRender=true; CHECK(!MEIsLoaded(&api,route)); sim.noRender=false;
    word(0x520f8,0); CHECK(!MEIsLoaded(&api,route)); word(0x520f8,0x52100);
    word(address(0x102dcb5f0),0); CHECK(!MEIsLoaded(&api,route));
    word(address(0x102dcb5f0),0x60000);
    sim.denied=0x70000; CHECK(!MEIsLoaded(&api,route)); sim.denied=0;
    const char other[sizeof route]="MainMenu";
    put(0x70000,other,sizeof other); CHECK(!MEIsLoaded(&api,route));
    load();
    sim.guarded=true; CHECK(!MEIsIdle(&api,ME_NONE)); sim.guarded=false;
    for(unsigned i=0;i<LENGTH(systems);i++) {
        word(address(systems[i]),1); CHECK(!MEIsIdle(&api,ME_NONE));
        word(address(systems[i]),0); CHECK(MEIsIdle(&api,ME_NONE));
    }
    CHECK(!sim.creates && !sim.presents);
}
static void movement(void) {
    load();
    MECamera c={0};
    sim.elevation=-80;
    CHECK(MEDraw(&api,&c,1920,1080));
    CHECK(sim.creates==1 && sim.rotations==2 && sim.presents==1 && sim.pitch==-52 && sim.yaw==135);
    CHECK(sim.distance==117 && sim.size[0]==1920 && sim.size[1]==1080);
    c.yaw=20; c.pitch=55; c.distance=115; c.dx=3; c.dy=-2; c.dz=7; c.changed=true;
    CHECK(MEDraw(&api,&c,1280,720));
    CHECK(sim.creates==1 && sim.presents==2 && sim.distance==115 && sim.pitch==-55 && sim.yaw==20);
    CHECK(sim.position[0]==3 && sim.position[1]==-2 && sim.position[2]==7);
    CHECK(!c.changed && !c.dx && !c.dy && !c.dz);
    MEReleaseCamera(&api,&c); MEReleaseCamera(&api,&c);
    CHECK(!c.camera && sim.destroys==1);
}
static void invalidCamera(void) {
    load();
    MECamera c={0};
    CHECK(!MEDraw(&api,&c,0,1080) && !MEDraw(&api,&c,1280,32769));
    CHECK(!sim.creates);
    sim.noCamera=true; CHECK(!MEDraw(&api,&c,1280,720)); sim.noCamera=false;
    sim.elevation=NAN;
    CHECK(!MEDraw(&api,&c,1280,720) && !sim.presents);
    MEReleaseCamera(&api,&c);
    CHECK(sim.destroys==1);
    word((uintptr_t)camera,0);
    CHECK(!MEDraw(&api,&c,1280,720));
    MEReleaseCamera(&api,&c);
    CHECK(sim.destroys==1 && !sim.presents);
}
int main(int argc,char **argv) {
    @autoreleasepool {
        CHECK(argc==2);
        if(!strcmp(argv[1],"admission")) admission();
        else if(!strcmp(argv[1],"loading")) loading();
        else if(!strcmp(argv[1],"movement")) movement();
        else if(!strcmp(argv[1],"invalid")) invalidCamera();
        else return 2;
    }
    return 0;
}

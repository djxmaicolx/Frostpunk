/* Dobles del motor. El banco anterior establece un estado 5 sin campaña. */
#define main liquidHarness
#include "test_liquid.m"
#undef main
#define ME_NATIVE_BUILD "{\"path\":\"Graphics/FFMEConstruction\",\"root\":\"FFME_BUILD\",\"pages\":[[0],[1]],\"tabs\":[0]}"
#include "NativeBuild.h"

enum { SCREEN, HAMMER, BAR, PREV, NEXT, CANCEL, TAB, PICK1, PICK2, DOCK, GOODS, NUM };
static const char *names[]={"","FFME_HAMMER","FFME_BUILD","FFME_PREV","FFME_NEXT","FFME_CANCEL",
                            "FFME_TAB_0","FFME_PICK_0_0","FFME_PICK_1_0","FFME_DOCK","FFME_GOODS"};
static unsigned owners[]={0,DOCK,SCREEN,BAR,BAR,BAR,BAR,BAR,BAR,SCREEN,DOCK};
static struct {
    uint8_t node[NUM][0x400];
    MENativeArray stack;
    uintptr_t slots[2],other,safe;
    MENativeCandidate corners[8];
    unsigned animations,creates,appends,released,cleaned;
    bool failAppend;
} screen;

static BOOL sample(uintptr_t at,void *out,size_t bytes) {
    if(at==(uintptr_t)api.game+0x2f0 && bytes==sizeof screen.stack) {
        memcpy(out,&screen.stack,bytes);
        return YES;
    }
    if(at>=(uintptr_t)&screen && at+bytes<=(uintptr_t)&screen+sizeof screen) {
        memcpy(out,(void *)at,bytes);
        return YES;
    }
    return readCell(at,out,bytes);
}
static void symbol(void *p,const char *name) { *(const char **)p=name; }
static void forget(void *p) { *(uintptr_t *)p=0; }
static void *lookupChild(void *parent,const void *key) {
    for(unsigned i=1;i<NUM;i++)
        if(screen.node[owners[i]]==parent && !strcmp(names[i],*(const char *const *)key)) return screen.node[i];
    return NULL;
}
static void *build(const char *path,void *p) {
    CHECK(!strcmp(path,"Graphics/FFMEConstruction") && p==&screen);
    ++screen.creates;
    return screen.node[SCREEN];
}
static void appendScreen(void *g,void *s) {
    CHECK(g==api.game && s==screen.node[SCREEN] && screen.stack.count==1);
    ++screen.appends;
    if(!screen.failAppend) {
        screen.slots[1]=(uintptr_t)&screen.safe;
        screen.safe=(uintptr_t)s;
        screen.stack.count++;
    }
}
static void show(void *p,bool active,bool instant,bool force) {
    if(!instant) {
        CHECK(p==screen.node[DOCK] || p==screen.node[BAR]);
        screen.animations++;
    } else CHECK(!force || p==screen.node[SCREEN]);
    ((uint8_t *)p)[0x270]=active;
}
static void selectControl(void *p,bool selected,bool instant,unsigned x,unsigned y) {
    uint8_t *flags=(uint8_t *)p+0x270;
    CHECK((flags[1]&2) && instant && x==0xffff && y==0xffff);
    *flags=(*flags&~0x40)|(selected?0x40:0);
}
static void releaseScreen(void *p) {
    CHECK(p==screen.node[SCREEN]);
    screen.safe=0;
    ++screen.released;
}
static void cleanup(void *p) {
    CHECK((uintptr_t)p==(uintptr_t)api.game+0x2f0 && !screen.safe && screen.other==33);
    ++screen.cleaned;
    screen.stack.count=1;
}
static void project(void *s,const float *p,unsigned w,unsigned h,float *out) {
    CHECK(s==screen.node[SCREEN] && w && h);
    out[0]=p[0]/1280;
    out[1]=p[1]/720;
}
static BOOL checkCode(uintptr_t at,size_t len,const char *sha) {
    return at==0x100c36530 && len==465 && !strcmp(sha,"68a5fce2963848f9c24d905c362aa58797ab50ae353df2d2c1b82629fe7b0c23");
}
static void *hudResolve(const char *name,uintptr_t at) {
    CHECK(*name);
    if(sim.missing==at) return NULL;
    switch(at) {
        case 0x102dc9c10: return &screen;
        case 0x10108b520: return build;
        case 0x100ed0b90: return appendScreen;
        case 0x100c36530: return show;
        case 0x100c359a0: return selectControl;
        case 0x100e0f3a0: return lookupChild;
        case 0x100e0d8c0: return releaseScreen;
        case 0x100d8c910: return cleanup;
        case 0x10108e030: return project;
        default: return NULL;
    }
}
static void prepare(void) {
    load();
    memset(&screen,0,sizeof screen);
    host.read=sample; host.verifyCode=checkCode; host.resolve=hudResolve;
    api.name=symbol; api.releaseName=forget;
    screen.other=33; screen.slots[0]=(uintptr_t)&screen.other;
    screen.stack=(MENativeArray){(uintptr_t)screen.slots,1,2};
    for(unsigned i=0;i<NUM;i++) {
        bool btn=i!=DOCK && i!=BAR;
        uintptr_t v=address(i==SCREEN?0x101921488:btn?0x10190f728:0x1019057c0);
        uintptr_t type=address(i==SCREEN?0x101921930:btn?0x10190fb40:0x101906018);
        put(v-16,(uintptr_t[]){0,type},16);
        memcpy(screen.node[i],&v,8);
        uintptr_t parent=(uintptr_t)screen.node[owners[i]];
        memcpy(screen.node[i]+0x230,&parent,8);
        memcpy(screen.node[i]+0x1e4,&i,4);
        screen.node[i][0x270]=1;
        if(btn) screen.node[i][0x271]=2;
    }
    memcpy(screen.node[BAR]+0xc0,(float[]){8,552},8);
    memcpy(screen.node[BAR]+0x100,(float[]){1264,168},8);
    MENativeArray array={(uintptr_t)screen.corners,2,2};
    memcpy(screen.node[SCREEN]+0x2f0,&array,sizeof array);
    screen.corners[0]=(MENativeCandidate){.uid=TAB};
    screen.corners[1]=(MENativeCandidate){.uid=HAMMER,.corner={{0,0},{.5,0},{.5,-.5},{0,-.5}}};
}
static void boundaries(void) {
    prepare();
    MENativeBuild hud={0};
    NSRect rect;
    CHECK(MENativeShow(&api,&hud) && !MENativeShow(&api,&hud) && screen.appends==1);
    CHECK(screen.node[DOCK][0x270] && !screen.node[BAR][0x270]);
    CHECK(!MENativeRect(&api,&hud,"FFME_PICK_0",1280,720,&rect));
    CHECK(MENativeRect(&api,&hud,"FFME_HAMMER",1280,720,&rect));
    CHECK(NSEqualRects(rect,NSMakeRect(640,360,320,180)));
    CHECK(MENativePage(&api,&hud,0) && !MENativePage(&api,&hud,2));
    CHECK(!screen.node[DOCK][0x270] && screen.node[BAR][0x270]);
    CHECK(screen.node[PICK1][0x270] && !screen.node[PICK2][0x270]);
    CHECK(!MENativeSelection(&api,&hud,1,0) && !MENativeSelection(&api,&hud,0,1));
    CHECK(MENativeSelection(&api,&hud,0,0));
    CHECK(screen.node[PICK1][0x270]==0x41 && screen.node[TAB][0x270]==0x41);
    CHECK(MENativeSelection(&api,&hud,0,UINT_MAX));
    CHECK(screen.node[PICK1][0x270]==1 && screen.node[TAB][0x270]==0x41);
    CHECK(MENativeSelection(&api,&hud,UINT_MAX,UINT_MAX) && screen.node[TAB][0x270]==1);
    CHECK(!MENativeRect(&api,&hud,"FFME_HAMMER",1280,720,&rect));
    CHECK(MENativeRect(&api,&hud,"FFME_BUILD",1280,720,&rect));
    CHECK(fabs(rect.origin.x-8)<.01 && fabs(rect.size.width-1264)<.01);
    screen.corners[1].uid=PICK1;
    CHECK(MENativeRect(&api,&hud,"FFME_PICK_0",2560,1440,&rect));
    CHECK(NSEqualRects(rect,NSMakeRect(1280,720,640,360)));
    CHECK(MENativePage(&api,&hud,1));
    CHECK(!screen.node[PICK1][0x270] && screen.node[PICK2][0x270]);
    CHECK(!MENativeRect(&api,&hud,"FFME_PICK_0",1280,720,&rect));
    CHECK(!MENativeCard(&api,&hud,0,0) && MENativeCard(&api,&hud,1,0));
    CHECK(MENativeProject(&api,&hud,NSMakeRect(0,0,640,360),NSMakeSize(2560,1440),&rect));
    CHECK(NSEqualRects(rect,NSMakeRect(0,0,1280,720)));
    screen.corners[1].uid=PICK2;
    CHECK(MENativeRect(&api,&hud,"FFME_PICK_0",1280,720,&rect));
    screen.corners[1].corner[0][0]=NAN;
    CHECK(!MENativeRect(&api,&hud,"FFME_PICK_0",1280,720,&rect));
    CHECK(MENativePage(&api,&hud,UINT_MAX) && screen.node[DOCK][0x270] && !screen.node[BAR][0x270]);
    CHECK(screen.animations==5);
    screen.corners[1].corner[0][0]=0;
    for(unsigned i=0;i<2;i++) {
        screen.corners[1].uid= (unsigned[]){HAMMER,GOODS}[i];
        CHECK(MENativeRect(&api,&hud,meDockButtons[i],1280,720,&rect));
    }
    CHECK(MENativeHide(&api,&hud) && MENativeHide(&api,&hud));
    CHECK(screen.released==1 && screen.cleaned==1 && screen.stack.count==1 && screen.other==33);
}
static void rejection(void) {
    MENativeBuild hud={0};
    prepare();
    sim.luaGuard=true;
    CHECK(!MENativeShow(&api,&hud) && !screen.creates);
    sim.luaGuard=false; sim.missing=0x100d8c910;
    CHECK(!MENativeShow(&api,&hud) && !screen.creates);
    sim.missing=0; word(address(systems[0]),1);
    CHECK(!MENativeShow(&api,&hud) && !screen.creates);
    prepare();
    screen.node[PICK2][0]^=1;
    CHECK(!MENativeShow(&api,&hud) && !screen.appends && screen.released==1);
    prepare();
    screen.failAppend=true;
    CHECK(!MENativeShow(&api,&hud) && screen.cleaned==1 && screen.released==1 && !hud.screen);
    prepare();
    sim.missing=0x100c359a0;
    CHECK(MENativeShow(&api,&hud) && MENativePage(&api,&hud,0));
    CHECK(!MENativeSelection(&api,&hud,0,0) && MENativeHide(&api,&hud));
    prepare();
    CHECK(MENativeShow(&api,&hud));
    screen.safe=screen.other;
    CHECK(!MENativePage(&api,&hud,1) && !MENativeHide(&api,&hud) && !screen.released);
    screen.safe=hud.screen;
    screen.node[PICK2][0x274]=1;
    CHECK(!MENativePage(&api,&hud,1) && screen.node[DOCK][0x270] && !screen.node[BAR][0x270]);
    CHECK(MENativeHide(&api,&hud));
}
int main(void) {
    @autoreleasepool { boundaries(); rejection(); }
    return 0;
}

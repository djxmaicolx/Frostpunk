/* Synthetic city memory and HUD services shared by the test views. */
#import "../../../Developer/AppEntry/Native/ModAPI.h"
#include <dlfcn.h>
static NSMutableDictionary *memory,*hud;
static uint8_t arena[0x18000] __attribute__((aligned(16)));
static NSDictionary *receipt;
static unsigned calls;
static BOOL playable=YES;
static BOOL readFixture(uintptr_t address,void *out,size_t n)
{
    if (n<=sizeof arena && address-(uintptr_t)arena<=sizeof arena-n) {
        memcpy(out,(void *)address,n);
        return YES;
    }
    NSData *value=memory[@(address).stringValue] ?: hud[@(address).stringValue];
    if (value.length>=n) { memcpy(out,value.bytes,n); return YES; }
    for (NSString *key in memory) {
        NSData *data=memory[key];
        uintptr_t offset=address-key.longLongValue;
        if (n<=data.length && offset<=data.length-n) {
            memcpy(out,(const char *)data.bytes+offset,n);
            return YES;
        }
    }
    return NO;
}
static int32_t change(void *economy,const void *resource,int32_t delta,int32_t kind)
{
    assert((uintptr_t)economy==0x400000 && !kind);
    uintptr_t index=((uintptr_t)resource-0x600000)/256;
    assert(index==0 || index==3 || (index>=6 && index<=8));
    NSString *key=@(0x500000+index*0x70).stringValue;
    NSMutableData *row=[memory[key] mutableCopy];
    assert(row.length==17);
    int32_t *amount=(int32_t *)((char *)row.mutableBytes+8);
    *amount+=delta;
    memory[key]=row;
    calls++;
    return delta;
}
#define AT(type,offset) (*(type *)(arena+(offset)))
#define PTR(offset) ((uintptr_t)(arena+(offset)))
static void put(uintptr_t addr,const void *bytes,size_t n) {
    memory[@(addr).stringValue]=[NSData dataWithBytes:bytes length:n];
}
static void systemMock(uintptr_t slot,int offset,uintptr_t vp,uintptr_t ti) {
    uintptr_t address=PTR(offset),header[]={0,ti};
    put(slot,&address,8); put(vp-16,header,16); AT(uintptr_t,offset)=vp;
}
static void prepareCity(void) {
    systemMock(0x102dbf6a0,0,0x10182d950,0x10182dae0);
    systemMock(0x102dbf048,0x3000,0x1018145f8,0x101814718);
    systemMock(0x102dc39f0,0x4000,0x101885c00,0x101885d88);
    systemMock(0x102dbf120,0x5000,0x101816c98,0x101816db8);
    systemMock(0x102dc2c38,0x6000,0x101875fd0,0x101876160);
    systemMock(0x102dc0e50,0x9000,0x1018523c0,0x101852550);
    systemMock(0xc00000,0xc000,0x101847018,0x101847150);
    AT(uintptr_t,0x2060)=PTR(0xe000); AT(uintptr_t,0xe000+99*8)=PTR(0xeb00);
    AT(int,0x2068)=AT(int,0x206c)=AT(int,0x2168)=100;
    AT(uint8_t,0x2160)=AT(uint8_t,0x2161)=1;
    AT(float,0x2164)=50;
    put(0xa03260,arena+0x2160,1);
    AT(int64_t,0x50b0)=123;
    AT(uintptr_t,0xb078)=PTR(0xd000);
    AT(int,0xb080)=AT(int,0xb084)=1;
    AT(uintptr_t,0xd000)=PTR(0xd100);
    AT(uintptr_t,0xd008)=PTR(0xc000);
    AT(uintptr_t,0xc0e8)=PTR(0xd200);
    AT(int,0xc0f0)=1; AT(int,0xc0f4)=2;
    AT(float,0x82a8)=AT(float,0xd250)=AT(float,0xd2e8)=1;
}
typedef struct { float amount,factor; } MockChange;
static void morale(void *obj,MockChange m,const void *reason) {
    assert(obj==arena && m.factor==1 && !reason && (m.amount==.05f || m.amount==.1f));
    AT(float,0x2164)=fminf(100,AT(float,0x2164)+m.amount*100);
}
static unsigned rateCalls;
static void multiplier(void *obj,int64_t time,float f,bool add) {
    int at=(uint8_t *)obj-arena;
    assert(time==123 && (at==0x8268 || at==0xd210 || at==0xd2a8));
    int *n=&AT(int,at+0x50);
    float *mods=&AT(float,at+0x1000);
    AT(uintptr_t,at+0x48)=(uintptr_t)mods;
    AT(int,at+0x54)=2;
    if (add) { assert(*n<2); mods[(*n)++]=f; }
    else { assert(*n>0 && mods[--(*n)]==f); }
    AT(float,at+0x40)+=(add?1:-1)*(f-1);
    rateCalls++;
}
static uint32_t flags(uintptr_t p) {
    uint32_t state;
    assert(readFixture(p+0x270,&state,4));
    return state;
}
static NSMutableSet<NSNumber *> *shown;
static uintptr_t watchedHammer;
static unsigned hammerHides,hammerShows;
static void visible(void *obj,bool on,bool a,bool b) {
    uintptr_t p=(uintptr_t)obj;
    assert(!a && !b);
    if (p==watchedHammer) {
        if (on) hammerShows++; else hammerHides++;
    }
    uint32_t state=(flags(p)&~1u)|on;
    put(p+0x270,&state,4);
    if (on) [shown addObject:@(p)]; else [shown removeObject:@(p)];
}
static NSMutableDictionary<NSNumber *,NSString *> *captions;
static void textMock(void *obj,const uint16_t *value) {
    assert(obj && *value);
    NSUInteger size=0;
    while (value[size]) size++;
    captions[@((uintptr_t)obj)]=[NSString stringWithCharacters:value length:size];
}
static uintptr_t toolsRoot,cardRoot;
static float rootX,rootY;
static NSMutableDictionary<NSNumber *, NSValue *> *positions;
static void moveMock(void *obj,float x,float y,float z) {
    assert(obj && z==0);
    if ((uintptr_t)obj==toolsRoot || (uintptr_t)obj==cardRoot) {
        rootX=x; rootY=y;
    } else {
        assert(x>0 && y>0);
        positions[@((uintptr_t)obj)]=[NSValue valueWithPoint:NSMakePoint(x,y)];
    }
}
#ifdef FF_TRAINER_WINTER_FIXTURE
static int boosts=0,lookups=0,ready=0,points=41;
static bool wrong=false;
static void setName(uintptr_t *key,const char *name) { *key=(uintptr_t)name; }
static void releaseName(uintptr_t *key) { assert(*key); *key=0; }
static uintptr_t valType(void) { return 0x121212; }
static uintptr_t lookup(uintptr_t executor,const uintptr_t *key) {
    assert(executor==PTR(0x11000));
    lookups++;
    const char *name=(const char *)*key;
    assert(!strcmp(name,"Site113Motivation") || !strcmp(name,"Site113MotivationReady"));
    AT(uintptr_t,0x13000)=valType();
    AT(int,0x13008)=strcmp(name,"Site113Motivation")?ready:points;
    return PTR(0x13000);
}
static uintptr_t resolveEvent(const uint8_t *guid) {
    const uint8_t ids[][16]={{0x45,0x84,0x74,0x95,0x31,0x32,0x53,0xc5,0xa4,0x72,0x50,0xd3,0x71,0x88,0xe3,0x00},
    {0xdd,0xa3,0x8a,0x18,0xa4,0x07,0x5a,0x3c,0xb4,0x04,0x17,0xf3,0x3b,0x81,0x89,0x08}};
    assert(!memcmp(guid,ids[0],16) || !memcmp(guid,ids[1],16));
    memcpy(arena+0x13108,ids[wrong?0:(guid[0]==0xdd)],16);
    return PTR(0x13100);
}
static void initCtx(void *ctx,uintptr_t entity,void *parent) { assert(!entity && !parent); *(int*)ctx=1; }
static void invoke(uintptr_t events,uintptr_t entry,const void *ctx,bool check) {
    assert(events==PTR(0x12000) && entry==PTR(0x13100) && check && *(int*)ctx==1);
    points=MIN(100,points+(arena[0x13108]==0xdd?10:5)); boosts++;
}
static void doneCtx(void *ctx) { assert(*(int*)ctx==1); }
#endif
static NSMutableDictionary *paints,*scales;
static void scaleMock(void *node,float x,float y,float z) {
    assert(node && x>0 && x==y && z==1);
    if (!scales) scales=[NSMutableDictionary dictionary];
    scales[@((uintptr_t)node)]=@(x);
}
static void colorMock(void *node,float r,float g,float b,float a) {
    if (!paints) paints=[NSMutableDictionary dictionary];
    paints[@((uintptr_t)node)]=@[@(r),@(g),@(b),@(a)];
}
static void *resolve(const char *name,uintptr_t address) {
    assert(name);
    switch (address) {
#ifdef FF_TRAINER_WINTER_FIXTURE
        case 0x10127b80c:return setName;
        case 0x10127b2f0:return releaseName;
        case 0x1007637b6:return lookup;
        case 0x100099dcc:return valType;
        case 0x100082d0c:return resolveEvent;
        case 0x1000dfe90:return initCtx;
        case 0x10054604a:return invoke;
        case 0x10005d360:return doneCtx;
#endif
        case 0x100103674:return change;
        case 0x1005ef614:return morale;
        case 0x100b6f4e4:return multiplier;
        case 0x100e11490:
            assert(!strcmp(name,"_ZN9UIElement8SetScaleEfff"));
            return scaleMock;
        case 0x100e116f0:
            assert(!strcmp(name,"_ZN9UIElement8SetColorEffff"));
            return colorMock;
        case 0x100c36530:return visible;
        case 0x100f10610:return textMock;
        case 0x100e10790:return moveMock;
        default:return NULL;
    }
}
static void settle(void) {
    [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.025]];
}
static void cityPress(NSControl *b) {
    assert([b accessibilityPerformPress]);
    settle();
}
static void click(NSView<FFCityMod> *trainer,uintptr_t p) {
    assert(flags(p)&1);
    uint32_t state=(flags(p)^64)|16;
    put(p+0x270,&state,4);
    [trainer cityTick]; settle(); [trainer cityTick];
}
static BOOL verify(uintptr_t a,size_t n,const char *h) { return a && n && h; }
static const char *guard(BOOL lua) { (void)lua; return NULL; }
static BOOL inCity(void) { return playable; }
static const char *claim(const char *name) { assert(name); return NULL; }
static BOOL publish(NSDictionary *doc,const char *name,const char **result)
{
    assert(name); receipt=doc; *result="SIMULATION"; return YES;
}
@interface FFMockWindow : NSWindow
@end
@implementation FFMockWindow
- (BOOL)isKeyWindow { return YES; }
@end
static void press(NSControl *button)
{
    receipt=nil;
    assert([button accessibilityPerformPress]);
    NSDate *deadline=[NSDate dateWithTimeIntervalSinceNow:1];
    while (!receipt && deadline.timeIntervalSinceNow>0)
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    assert(receipt);
}

/* Mod real, ciudad y economía sintéticas. No abre ninguna ventana visible. */
#import "../Native/ModAPI.h"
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
static void visible(void *obj,bool on,bool a,bool b) {
    uintptr_t p=(uintptr_t)obj;
    assert(!a && !b);
    uint32_t state=(flags(p)&~1u)|on;
    put(p+0x270,&state,4);
}
static void textMock(void *obj,const uint16_t *value) { assert(obj && *value); }
static uintptr_t toolsRoot,cardRoot;
static float rootX,rootY;
static void moveMock(void *obj,float x,float y,float z) {
    assert(obj && z==0);
    if ((uintptr_t)obj==toolsRoot || (uintptr_t)obj==cardRoot) {
        rootX=x; rootY=y;
    } else assert(x>0 && y>0);
}
static void *resolve(const char *name,uintptr_t address) {
    assert(name);
    switch (address) {
        case 0x100103674:return change;
        case 0x1005ef614:return morale;
        case 0x100b6f4e4:return multiplier;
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
int main(int argc,char **argv)
{
    @autoreleasepool {
        assert(argc==3 || argc==5);
        memory=[NSMutableDictionary dictionaryWithContentsOfFile:@(argv[1])];
        assert(memory); prepareCity();
        [NSApplication sharedApplication];
        NSRect bounds=NSMakeRect(0,0,1512,949);
        FFMockWindow *window=[[FFMockWindow alloc] initWithContentRect:bounds styleMask:NSWindowStyleMaskBorderless
            backing:NSBackingStoreBuffered defer:NO];
        FFModHostV1 host={1,"TEST",0,readFixture,resolve,verify,guard,inCity,claim,publish};
        void *handle=dlopen(argv[2],RTLD_NOW|RTLD_LOCAL|RTLD_FIRST);
        assert(handle);
        FFCreateModV1 create=(FFCreateModV1)dlsym(handle,"FrostCreateModV1");
        assert(create);
        NSView<FFCityMod> *trainer=create(&host,bounds);
        [window.contentView addSubview:trainer]; trainer.hidden=NO;
        NSEvent *event=[NSEvent mouseEventWithType:NSEventTypeLeftMouseDown location:NSMakePoint(25,890)
            modifierFlags:0 timestamp:0 windowNumber:window.windowNumber context:nil eventNumber:1 clickCount:1 pressure:1];
        [trainer mouseDown:event];
        NSArray<NSControl *> *buttons=[trainer valueForKey:@"steps"];
        assert(buttons.count==23);
        press(buttons[2]);
        assert([receipt[@"after"] intValue]==200);
        press(buttons[0]);
        assert([receipt[@"after"] intValue]==150);
        for (unsigned i=0;i<4;i++) {
            int k=i?15+2*i:9;
            int base=i?0:103;
            press(buttons[k]);
            assert([receipt[@"delta"] intValue]==1 && [receipt[@"after"] intValue]==base+1);
            press(buttons[k+1]);
            assert([receipt[@"delta"] intValue]==5 && [receipt[@"after"] intValue]==base+6);
        }
        NSArray<NSControl *> *actions=[trainer valueForKey:@"actions"];
        assert(actions.count==6);
        NSArray *labels=[trainer valueForKey:@"names"];
        assert([[labels[0] stringValue] isEqual:@"Motivation"]);
        cityPress(actions[0]); cityPress(actions[1]);
        assert(AT(float,0x2164)==65);
        AT(float,0x2164)=97; cityPress(actions[1]);
        assert(AT(float,0x2164)==100 && !actions[1].enabled);
        cityPress(actions[3]);
        assert(AT(float,0x82a8)==2 && AT(float,0xd250)==1 && !actions[3].enabled);
        cityPress(actions[5]);
        assert(AT(float,0xd250)==2 && rateCalls==4);
        [trainer dismiss];
        AT(int,0xc0f0)=2;
        for (int i=0;i<10;i++) [trainer cityTick];
        assert(AT(float,0xd2e8)==2 && rateCalls==6);
        uint8_t off=0; put(0xa03260,&off,1);
        [trainer mouseDown:event];
        actions=[trainer valueForKey:@"actions"];
        labels=[trainer valueForKey:@"names"];
        assert([[labels[0] stringValue] isEqual:@"Hope"]);
        cityPress(actions[2]); cityPress(actions[4]);
        assert(AT(float,0x82a8)==1 && AT(float,0xd250)==1 && AT(float,0xd2e8)==1 && rateCalls==12);
        AT(int,0x82b8)=1;
        cityPress(actions[3]);
        assert(rateCalls==12 && !actions[3].enabled);
        playable=NO;
        press([trainer valueForKey:@"steps"][2]);
        assert([receipt[@"native_called"] boolValue]==NO && calls==10);
        [trainer dismiss];
        if (argc==5) {
            playable=YES;
            hud=[NSMutableDictionary dictionaryWithContentsOfFile:@(argv[3])];
            NSDictionary *paths=[NSDictionary dictionaryWithContentsOfFile:@(argv[4])];
            assert(hud && paths);
            toolsRoot=[paths[@"FRAME/HUD/FFTR_TOOLS"] longLongValue];
            cardRoot=[paths[@"FRAME/HUD/FFTR_CARD"] longLongValue];
            [trainer setValue:@0 forKey:@"nextProbe"];
            [trainer cityTick];
            assert([[trainer valueForKey:@"native"] boolValue]);
            uintptr_t mp=[paths[@"FRAME/HUD/FFMP_TOOLS"] longLongValue];
            uint32_t original=flags(mp);
            click(trainer,[paths[@"FRAME/HUD/FFTR_TOOLS/FF_ROW_0"] longLongValue]);
            assert(trainer.expanded);
            uintptr_t card=[paths[@"FRAME/HUD/FFTR_CARD"] longLongValue];
            assert(flags(card)&1);
            assert(flags([paths[@"FRAME/HUD/FFTR_CARD/FF_ROW_0"] longLongValue])&1);
            assert(flags([paths[@"FRAME/HUD/FFTR_CARD/FF_ROW_60"] longLongValue])&1);
            assert(![trainer hitTest:NSMakePoint(800,450)]);
            for (NSValue *frame in @[[NSValue valueWithSize:NSMakeSize(1512,949)],
                    [NSValue valueWithSize:NSMakeSize(1920,1080)],[NSValue valueWithSize:NSMakeSize(2560,1080)]]) {
                NSSize sz=frame.sizeValue;
                [trainer setFrameSize:sz]; [trainer cityTick];
                CGFloat scale=MIN(sz.width/1280,sz.height/720);
                assert(fabs((rootX+21-640)*scale+sz.width/2-21*scale)<.01);
                assert(fabs((rootY+46-360)*scale+sz.height/2-46*scale)<.01);
            }
            click(trainer,[paths[@"FRAME/HUD/FFTR_CARD/FF_ROW_7"] longLongValue]);
            assert(calls==11 && [receipt[@"delta"] intValue]==100);
            click(trainer,[paths[@"FRAME/HUD/FFTR_CARD/FF_ROW_19"] longLongValue]);
            assert(calls==12 && [receipt[@"delta"] intValue]==5);
            click(trainer,[paths[@"FRAME/HUD/FFTR_CARD/FF_ROW_2"] longLongValue]);
            assert(!trainer.expanded && !(flags(card)&1) && flags(mp)==original);
            click(trainer,[paths[@"FRAME/HUD/FFTR_TOOLS/FF_ROW_0"] longLongValue]);
            assert(trainer.expanded);
            click(trainer,[paths[@"FRAME/HUD/FFTR_CARD/FF_ROW_0"] longLongValue]);
            assert(!trainer.expanded && !(flags(card)&1) && flags(mp)==original);
            puts("NATIVE_HUD_STEPS_PASS");
        }
        puts("OFFSCREEN_MATERIAL_STEPS_PASS");
    }
}

/* Paneles sintéticos. Ninguna dirección se ejecuta en el juego. */
#include "../Session.h"
#import <QuartzCore/QuartzCore.h>
@interface FFOverlayView : NSView
@property int scene;
@end
@implementation FFOverlayView
- (NSView *)hitTest:(NSPoint)p { (void)p; return nil; }
@end
static unsigned opens,choices,starts;
static void storeInt(uintptr_t address,int value) {
    memory[@(address).stringValue]=[NSData dataWithBytes:&value length:4];
}
static void storePointer(uintptr_t address,uintptr_t value) {
    memory[@(address).stringValue]=[NSData dataWithBytes:&value length:8];
}
static NSData *endlessWorld(void) {
    const unsigned char world[]={227,62,129,7,138,38,32,142,216,74,49,13,254,57,70,185};
    return [NSData dataWithBytes:world length:16];
}
static BOOL browsing;
static unsigned browseOpens,browseCloses;
static void chooseEndurance(void *panel,uintptr_t *info) {
    assert((uintptr_t)panel==0x990000 && (browsing || *(uintptr_t *)info[1]==0x9b1000) && !choices);
    if(browsing) {
        uintptr_t mode=0;
        assert(fastRead(*(uintptr_t *)info[1]+0x200,&mode,8)); storePointer(0x9a00f0,mode);
        storeInt(0x9a00d0,0); storeInt(0x9a0110,0);
        storeInt(0x9a01b8,mode==0x9c0128?4:3);
    }
    storeInt(0x940000,98);
}
static void pickEndless(void *panel,int index) {
    assert((uintptr_t)panel==0x9a0000 && index==1 && !choices);
    choices++; storeInt(0x9a0110,index);
}
static void startEndless(void *panel,void *info) {
    assert((uintptr_t)panel==0x9a0000 && !info && choices && !starts);
    starts++;
}
static void openPanel(void *controller,int panel,void *args) {
    if(browsing) {
        assert(panel==91); browseOpens++;
        storeInt(0x940000,panel); storeInt(0x9601a0,0); storeInt(0x9601c0,-1);
        return;
    }
    assert((uintptr_t)controller==0x300000 && panel==(getenv("MP_TEST_ENDLESS")?97:91) && !args && !opens);
    opens++;
    storeInt(0x940000,panel);
}
static void chooseMap(void *panel,uint64_t *event) {
    if(browsing) { storeInt(0x9601a0,1); storeInt(0x9601c0,event[3]); return; }
    assert((uintptr_t)panel==0x960000 && !event[3] && !choices && opens);
    choices++;
    storeInt(0x9601a0,1); storeInt(0x9601c0,0);
}
static void startMap(void *panel,void *event) {
    assert((uintptr_t)panel==0x960000 && !event && !starts && choices);
    starts++;
}
static int backs;
static void goBack(void *p,void *info) {
    assert(!info && (uintptr_t)p==0x960000 && !starts);
    if(++backs==1) { storeInt(0x9601a0,0); storeInt(0x9601c0,-1); }
    else { assert(backs==2); storeInt(0x940000,88); }
}
static void visibleFixture(void *p,bool show,bool immediate,bool force) {
    int flags=0;
    uintptr_t at=(uintptr_t)p+0x270;
    assert(!immediate && !force && fastRead(at,&flags,4));
    storeInt(at,(flags&~1)|show);
}
static NSString *inputFixture(uintptr_t field) {
    uint16_t chars[241]={0};
    struct {uintptr_t buffer;int len,capacity;} data;
    assert(fastRead(field+0x678,&data,16) && data.len<=data.capacity && data.capacity<=240);
    assert(fastRead(data.buffer,chars,(data.len+1)*2));
    return [NSString stringWithCharacters:chars length:data.len];
}
static void cursorFixture(void *input,int position) {
    assert(position>=0 && position<=240); storeInt((uintptr_t)input+0x688,position);
}
static void setInputFixture(void *input,const uint16_t *value) {
    uintptr_t field=(uintptr_t)input;
    struct {uintptr_t buffer;int len,capacity;} data;
    assert(fastRead(field+0x678,&data,16));
    data.len=0;
    while(value[data.len]) { data.len++; assert(data.len<=data.capacity); }
    memory[@(field+0x678).stringValue]=[NSData dataWithBytes:&data length:16];
    memory[@(data.buffer).stringValue]=[NSData dataWithBytes:value length:(data.len+1)*2];
    cursorFixture(input,data.len);
}
static void showCursorFixture(void *input) { storeInt((uintptr_t)input+0x6a0,1); }
static void hideCursorFixture(void *input) { storeInt((uintptr_t)input+0x6a0,0); }
static unsigned labelChanges;
static void setNativeLabel(void *btn,const uint16_t *value) {
    assert(btn && value && value[0]);
    labelChanges++;
}
static void rangeFixture(void *slider,int low,int high) {
    assert(low==0 && high==3);
    memory[@((uintptr_t)slider+0x314).stringValue]=[NSData dataWithBytes:(int[]){0,low,high} length:12];
}
static void levelFixture(void *slider,int level,bool force) {
    assert(level>=0 && level<4 && !force);
    memory[@((uintptr_t)slider+0x314).stringValue]=[NSData dataWithBytes:(int[]){level,0,3} length:12];
}
static void toggleFixture(void *btn,bool selected,bool immediate,unsigned a,unsigned b) {
    assert(immediate && a==65535 && b==65535);
    storeInt((uintptr_t)btn+0x270,(browsing?521:9)+(selected?64:0));
}
#include "vanilla_fixture.inc"
static void moveFixture(void *p,float x,float y,float z) {
    assert(p && isfinite(x) && isfinite(y) && z==0);
    memory[@((uintptr_t)p+0x100).stringValue]=[NSData dataWithBytes:(float[]){x,y} length:8];
}
static void *resolveMenu(const char *name,uintptr_t address) {
    if(address==0x100e10790) return moveFixture;
    if(address==0x100c35fb0) return addTest;
    if(address==0x100c36260) return removeTest;
    if(address==0x100019cac) return closeTest;
    if(address==0x100241664 || address==0x10086c3d0) return arrowTest;
    if(address==0x100c359a0) return toggleFixture;
    if(address==0x1000efe7a) return rangeFixture;
    if(address==0x1000f02c8) return levelFixture;
    if(address==0x1000c8202) return chooseEndurance;
    if(address==0x100242402) return pickEndless;
    if(address==0x100240ffa) return startEndless;
    if(address==0x100ec6700) return setInputFixture;
    if(address==0x100ec6b80) return showCursorFixture;
    if(address==0x100ec6d10) return hideCursorFixture;
    if(address==0x100ec5f60) return cursorFixture;
    if(address==0x100f10610) return setNativeLabel;
    if(address==0x100c36530) return visibleFixture;
    if(address==0x10086e1b4) return goBack;
    if(address==0x1000f54ae) return openPanel;
    if(address==0x10086e0e6) return chooseMap;
    if(address==0x10086c0be) return startMap;
    if(!strncmp(name,"lua",3)) {
        static void *lib;
        if(!lib) lib=dlopen(getenv("MP_TEST_LUA"),RTLD_LOCAL|RTLD_NOW);
        assert(lib);
        return dlsym(lib,name);
    }
    return NULL;
}

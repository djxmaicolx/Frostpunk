/* Reutilizamos los servicios de la prueba de FrostTrainer con filas de recursos comunes. */
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wreturn-type"
#define main trainerFixture
#include "../../../Developer/AppEntry/tests/step_fixture.m"
#undef main
#pragma clang diagnostic pop
@interface MPWindow : FFMockWindow
@property NSPoint simulatedPointer;
@end
@implementation MPWindow
- (NSPoint)mouseLocationOutsideOfEventStream { return self.simulatedPointer; }
@end
static BOOL fastRead(uintptr_t address,void *out,size_t size) {
    NSData *value=memory[@(address).stringValue];
    if(value.length>=size) { memcpy(out,value.bytes,size); return YES; }
    return readFixture(address,out,size);
}
#include "lobby.inc"
#include "peer.inc"
static void pump(NSView<FFCityMod> *mp) {
    for(int i=0;i<12;i++) {
        [mp cityTick];
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.005]];
    }
}
static int32_t applyStock(void *economy,const void *resource,int32_t delta,int32_t kind) {
    assert((uintptr_t)economy==0x400000 && !kind);
    uintptr_t index=((uintptr_t)resource-0x600000)/256;
    assert(index<6);
    NSString *key=@(0x500000+index*0x70).stringValue;
    NSMutableData *row=[memory[key] mutableCopy];
    assert(row.length==17);
    int32_t *amount=(int32_t *)((char *)row.mutableBytes+8);
    *amount+=delta;
    memory[key]=row; calls++;
    return delta;
}
static unsigned pauses;
static bool panelBlocked(const void *controller) {
    assert((uintptr_t)controller==0x300000); return false;
}
static void pauseClock(void *system,bool pause,bool force) {
    assert((uintptr_t)system==0xb60000 && !force);
    pauses++; storeInt(0xb600e0,pause);
}
static unsigned speeds;
static void speedClock(void *system,int speed) {
    assert((uintptr_t)system==0xb60000 && speed==1);
    float v=2; speeds++;
    memory[@(0xbf00d0).stringValue]=[NSData dataWithBytes:&v length:4];
}
static unsigned laws,builds;
static void lawClose(void *panel,void *event) {
    assert((uintptr_t)panel==0xb80000 && !event);
    laws++; storeInt(0xb80030,0);
}
static void *lookup(void *entry) { assert((uintptr_t)entry==0xbc0000); return (void *)0xba0000; }
static bool allowed(void *system,void *tpl,void *errors) {
    assert((uintptr_t)system==0xb10000 && (uintptr_t)tpl==0xba0000 && errors); return true;
}
static bool valid(void *system,void *tpl,const float *p,float yaw,void *snap,void *errors,void *warnings) {
    assert((uintptr_t)system==0xb90000 && (uintptr_t)tpl==0xba0000 && !snap && errors && !warnings);
    assert(p[0]==11 && p[1]==0 && p[2]==19 && p[3]==1 && yaw==0); return true;
}
static void *startBuild(void *system,void *tpl) {
    assert((uintptr_t)system==0xb90000 && (uintptr_t)tpl==0xba0000);
    storeInt(0xb92068,1); return (void *)0xbe0000;
}
static void moveGhost(void *system,void *entity,const float *pos,float yaw,void *snap) {
    assert((uintptr_t)system==0xb90000 && (uintptr_t)entity==0xbe0000 && !snap && !yaw && pos[0]==11);
}
static bool finishBuild(void *system,void *entity,void *errors) {
    assert((uintptr_t)system==0xb90000 && (uintptr_t)entity==0xbe0000 && errors);
    builds++; storeInt(0xb92068,0); storeInt(0xb122e0,4); return true;
}
static void cancelBuild(void *s,void *g) { (void)s;(void)g; assert(false); }
static void *resolveStock(const char *name,uintptr_t address) {
    if(address==0x100b36220) return lawClose;
    if(address==0x10029cdf2) return lookup;
    if(address==0x10063371a) return allowed;
    if(address==0x100285af4) return valid;
    if(address==0x100285e6a) return startBuild;
    if(address==0x100286696) return moveGhost;
    if(address==0x100286060) return finishBuild;
    if(address==0x1002865e6) return cancelBuild;
    if(address==0x10053a74e) return speedClock;
    if(address==0x10053a56e) return pauseClock;
    if(address==0x1000f61b0) return panelBlocked;
    return name && address==0x100103674 ? (void *)applyStock : resolveMenu(name,address);
}
static void finishFade(NSView *view) {
    double until=CACurrentMediaTime()+3;
    while(([view valueForKey:@"menuCurtain"] || [[view valueForKey:@"nativeInk"] boolValue]) && CACurrentMediaTime()<until)
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.01]];
    assert(![view valueForKey:@"menuCurtain"]);
}
static void click(NSView *view,CGFloat x,CGFloat y) {
    NSPoint location=[view convertPoint:NSMakePoint(x,y) toView:nil];
    for(int i=0;i<2;i++) {
        NSEvent *event=[NSEvent mouseEventWithType:i?NSEventTypeLeftMouseUp:NSEventTypeLeftMouseDown
            location:location modifierFlags:0 timestamp:0 windowNumber:view.window.windowNumber
            context:nil eventNumber:1 clickCount:1 pressure:1];
        if(!i) [view mouseDown:event]; else [view mouseUp:event];
    }
    if(x==615 && y==291) finishFade(view);
}
static void render(NSView *view,const char *path) {
    @autoreleasepool {
        NSBitmapImageRep *bitmap;
        if(view.wantsUpdateLayer) {
            view.needsDisplay=YES;
            [view displayIfNeeded];
            CGImageRef frame=(__bridge CGImageRef)view.layer.contents;
            assert(frame && CFGetTypeID(frame)==CGImageGetTypeID());
            assert(CGImageGetWidth(frame)>=view.bounds.size.width);
            bitmap=[[NSBitmapImageRep alloc] initWithCGImage:frame];
        } else {
            NSData *pdf=[view dataWithPDFInsideRect:view.bounds];
            NSImage *image=[[NSImage alloc] initWithData:pdf];
            bitmap=[[NSBitmapImageRep alloc] initWithData:image.TIFFRepresentation];
        }
        NSData *png=[bitmap representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
        assert([png writeToFile:@(path) atomically:YES]);
    }
}
@protocol MPTesting
- (void)menuTick;
- (void)connect:(int)action;
- (BOOL)route:(NSString *)action;
- (void)show:(int)next;
- (BOOL)nativeMenuBack;
- (void)menuPress:(int)tag;
- (BOOL)canStart;
- (void)updateCityUI;
- (void)hideCityUI;
- (void)copyID:(NSPasteboard *)board;
@end
static void MPTypeText(NSView *mp,NSString *s) {
    [mp keyDown:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0
        timestamp:0 windowNumber:mp.window.windowNumber context:nil characters:s charactersIgnoringModifiers:s isARepeat:NO keyCode:4]];
}
#include "room_flow.inc"
#include "native_city.inc"
int main(int argc,char **argv) {
    @autoreleasepool {
        assert(argc==6);
        memory=[NSMutableDictionary dictionaryWithContentsOfFile:@(argv[1])];
        assert(memory);
        [NSApplication sharedApplication];
        NSString *mock=[NSBundle.mainBundle.executablePath.stringByDeletingLastPathComponent
                          stringByAppendingPathComponent:@"libsteam_api.dylib"];
        assert(dlopen(mock.fileSystemRepresentation,RTLD_NOW|RTLD_LOCAL));
        NSRect bounds=NSMakeRect(0,0,960,600);
        FFMockWindow *window=[[MPWindow alloc] initWithContentRect:bounds styleMask:NSWindowStyleMaskBorderless
            backing:NSBackingStoreBuffered defer:NO];
        FFModHostV1 host={1,"TEST",0,fastRead,resolveStock,verify,guard,inCity,claim,publish};
        NSView<FFCityMod> *mp=nil;
        for(int i=2;i<=3;i++) {
            void *handle=dlopen(argv[i],RTLD_NOW|RTLD_LOCAL|RTLD_FIRST);
            assert(handle);
            FFCreateModV1 create=(FFCreateModV1)dlsym(handle,"FrostCreateModV1");
            assert(create);
            NSView<FFCityMod> *view=create(&host,bounds);
            assert(view && !view.unavailableReason);
            [window.contentView addSubview:view]; view.hidden=NO;
            if(i==2) mp=view;
            else assert(![view hitTest:NSMakePoint(22,520)] && [view hitTest:NSMakePoint(22,558)]);
        }
        // Una partida normal deja libre tanto la zona MP como la del martillo.
        for(int endless=0;endless<=1;endless++) {
            NSMutableDictionary *saved=memory;
            memory=[memory mutableCopy];
            if(endless) {
                storePointer(0xa02068,0); storePointer(0xa02080,0x999000);
                memory[@(0x999050).stringValue]=endlessWorld();
            }
            [mp cityTick];
            assert(![mp hitTest:NSMakePoint(22,520)] && ![mp hitTest:NSMakePoint(22,558)]);
            click(mp,22,80);
            assert(!mp.expanded && window.firstResponder!=mp);
            memory=saved;
        }
        puts("PASS solo campaign and endless: no MP target or focus");
        if(getenv("MP_TEST_SOLO")) return 0;
        // Entrada explícita del banco para probar identidad y transporte aislados.
        [(id<MPTesting>)mp show:1];
        assert(mp.expanded && window.firstResponder==mp);
        assert([[mp valueForKey:@"player"] isEqual:@"Capitán Norte"]);
        assert([[mp valueForKey:@"steamID"] isEqual:@"76561198000000000"]);
        NSPasteboard *board=[NSPasteboard pasteboardWithUniqueName];
        [(id<MPTesting>)mp copyID:board];
        assert([[board stringForType:NSPasteboardTypeString] isEqual:@"76561198000000000"]);
        [board releaseGlobally];
        [mp setValue:@"192.168.1.20" forKey:@"addresses"];
        render(mp,argv[4]);
        [mp dismiss]; assert(!mp.expanded && ![mp hitTest:NSMakePoint(500,350)]);
        puts("PASS x86_64 mod + trainer, button targets, Steam persona and ID, private clipboard");
        if(getenv("MP_TEST_HUD")) {
            testCityControls(mp,[@(argv[5]) stringByDeletingLastPathComponent]);
            return 0;
        }
        if(getenv("MP_TEST_TCP")) {
            [(id<MPTesting>)mp show:1];
            MPTypeText(mp,@"127.0.0.1");
            [(id<MPTesting>)mp connect:4];
            peerConnect(); pump(mp);
            NSArray *history=[mp valueForKey:@"history"];
            assert(!mp.expanded && history.count==1 && !calls);
            assert([[[history lastObject] string] containsString:@"Valle Azul   ¿Te hace falta madera?"]);
            assert(![mp hitTest:NSMakePoint(710,434)]);
            click(mp,22,80);
            assert(mp.expanded && ![mp hitTest:NSMakePoint(500,350)]);
            assert([mp hitTest:NSMakePoint(122,520)]);
            click(mp,22,100);
            assert(mp.expanded);
            render(mp,argv[5]);
            click(mp,581,405); pump(mp);
            assert(calls==1 && [receipt[@"applied"] intValue]==10);
            click(mp,610,405); pump(mp);
            assert(calls==2 && [receipt[@"applied"] intValue]==-1);
            peerCheck(); pump(mp);
            assert(calls==3 && [receipt[@"applied"] intValue]==1);
            click(mp,22,131);
            assert(mp.expanded && window.firstResponder==mp);
            MPTypeText(mp,@"¡Gracias! Enseguida te envío carbón.");
            click(mp,904,316); pump(mp);
            assert(history.count==2 && [[[history lastObject] string] containsString:@"Capitán Norte   ¡Gracias!"]);
            NSString *dir=[@(argv[5]) stringByDeletingLastPathComponent];
            render(mp,[dir stringByAppendingPathComponent:@"chat.png"].fileSystemRepresentation);
            [mp dismiss];
            assert(!mp.expanded && window.firstResponder!=mp);
            click(mp,928,92);
            assert(![[mp valueForKey:@"chatVisible"] boolValue]);
            click(mp,22,131); [mp dismiss];
            assert([[mp valueForKey:@"chatVisible"] boolValue]);
            [mp setFrameSize:NSMakeSize(1512,949)];
            click(mp,22,122);
            render(mp,[dir stringByAppendingPathComponent:@"wide.png"].fileSystemRepresentation);
            click(mp,22,98);
            click(mp,115,98);
            assert(!mp.expanded && !history.count);
            peerClose(); pump(mp);
            assert(![mp hitTest:NSMakePoint(22,851)] && !mp.expanded);
            if(getenv("MP_TEST_LUA")) testLobby(mp,window,dir);
            puts("PASS TCP with independent FBP1 peer, local and remote names, chat, input, trade credit/debit/refund, disconnect");
        }
        return 0;
    }
}

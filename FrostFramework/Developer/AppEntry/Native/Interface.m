 
#import <Cocoa/Cocoa.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#include "SceneGate.h"
#include "InputOwnership.h"

#include "ModAPI.h"
@protocol FFNativeMenuNavigation
- (BOOL)nativeMenuBack;
- (BOOL)usesNativePointer;
- (BOOL)allowsCityCamera;
@end
static IMP FFOriginalSendEvent, FFAppKitSendEvent;
static Method FFSendEventMethod;
static FFInputOwnership FFInput;
static uint64_t FFOwnedEvents, FFForwardedEvents;
static double FFHostWaitStarted, FFHostPublication;
static bool FFSceneReader(void *ctx,uintptr_t address,void *target,size_t size)
{ (void)ctx; return FFRead(address,target,size)!=NO; }

static FFScene FFCurrentScene(void)
{
    uintptr_t screen=0,vptr=0; uint8_t active=0;
    if (!pthread_main_np() || !FFGame || !FFRead(FFGame+0x398,&screen,8) ||
        !screen || !FFRead(screen,&vptr,8) || vptr!=FFScreenVptr ||
        !FFRead(screen+0x3b4,&active,1) || active) return FFHidden;
    return FFSceneRead(FFSceneReader,NULL,FFSlide,FFRenderer);
}

 


static const char *FFReturnDifficulty(void)
{
    FFMenuSnapshot menu;
    if (!pthread_main_np() || FFCurrentScene()!=FFMainMenu ||
        FFMenuReadSnapshot(FFSceneReader,NULL,FFSlide,&menu) || menu.state_index==1)
        return "SKIP_SCENE";
    uintptr_t slot=(uintptr_t)FFResolveRaw("gDifficultySystem",0x102db9f60);
    uintptr_t system=0,again=0,gameplay=0;
    uint8_t ironman=0;
    if (!slot || !FFRead(slot,&system,8) || !system || system>UINTPTR_MAX-0x49 ||
        !FFMenuType(FFSceneReader,NULL,system,FFSlide,0x1017a9578,0x1017a9698) ||
        !FFRead(system+0x48,&ironman,1) || ironman>1)
        return "SKIP_DIFFICULTY";
    if (!ironman) return "ALREADY_NORMAL";
    typedef void (*SetIronman)(void *,bool);
    SetIronman set=(SetIronman)FFResolveRaw("_ZN25FrostpunkDifficultySystem14SetIronmanModeEb",0x10019c256);
    unsigned char code[100],digest[CC_SHA256_DIGEST_LENGTH];
    static const unsigned char expected[]={
        0x17,0xff,0x7b,0xd5,0x49,0x38,0x50,0xc3,0x9d,0x1d,0xa6,0xae,0x1a,0xec,0x42,0xb6,
        0x3e,0x67,0x01,0x35,0x56,0x11,0xca,0xa4,0xdf,0x1c,0xd1,0xb1,0xeb,0xc6,0xc8,0x9d};
    if (!set || !FFRegion((uintptr_t)set,sizeof(code),VM_PROT_READ|VM_PROT_EXECUTE) ||
        !FFRead((uintptr_t)set,code,sizeof(code))) return "SKIP_SYMBOL";
    CC_SHA256(code,sizeof(code),digest);
    if (memcmp(expected,digest,sizeof(expected))) return "SKIP_PROFILE";
    FFMenuSnapshot last;
    if (FFMenuReadSnapshot(FFSceneReader,NULL,FFSlide,&last) || memcmp(&menu,&last,sizeof(menu)) ||
        !FFRead(menu.game+0x418,&gameplay,8) || gameplay==menu.state ||
        !FFRead(slot,&again,8) || again!=system ||
        !FFRegion(system+0x48,1,VM_PROT_READ|VM_PROT_WRITE) ||
        !FFRead(system+0x48,&ironman,1) || ironman!=1) return "SKIP_CHANGED";
    set((void *)system,false);
    return FFRead(slot,&again,8) && again==system && FFRead(system+0x48,&ironman,1) && !ironman
        ? "RESTORED_NORMAL" : "UNCONFIRMED";
}

static void FFObserveReturn(FFScene next)
{
    static bool enteredCity=false;
    if (next==FFCity) enteredCity=true;
    if (next!=FFMainMenu || !enteredCity) return;
    enteredCity=false;
    const char *run=getenv("FF_162_RETURN");
    if (run && FFRun[0] && !strcmp(run,FFRun))
        fprintf(stderr,"[Frost162] RETURN %s\n",FFReturnDifficulty());
}

 

static NSFont *FFReadyFont(CGFloat size)
{
    static NSFont *base;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *dir=[[NSString stringWithUTF8String:__FILE__] stringByDeletingLastPathComponent];
        NSData *bytes=[NSData dataWithContentsOfFile:[dir stringByAppendingPathComponent:@"JosefinSans.ttf"]];
        CGDataProviderRef data=bytes?CGDataProviderCreateWithCFData((__bridge CFDataRef)bytes):NULL;
        CGFontRef font=data?CGFontCreateWithDataProvider(data):NULL;
        CTFontRef initial=font?CTFontCreateWithGraphicsFont(font,14,NULL,NULL):NULL;
        if (initial) {
            NSDictionary *variation=@{@(0x77676874):@560};  
            NSDictionary *attrs=@{(__bridge NSString *)kCTFontVariationAttribute:variation};
            CTFontDescriptorRef descriptor=CTFontDescriptorCreateWithAttributes((__bridge CFDictionaryRef)attrs);
            base=CFBridgingRelease(CTFontCreateCopyWithAttributes(initial,14,NULL,descriptor));
            CFRelease(descriptor);
            CFRelease(initial);
        }
        if (font) CGFontRelease(font);
        if (data) CGDataProviderRelease(data);
        if (!base) base=[NSFont fontWithName:@"AvenirNext-DemiBold" size:14] ?: [NSFont boldSystemFontOfSize:14];
        fprintf(stderr,"[FrostFramework] READY_FONT %s\n",base.fontName.UTF8String);
    });
    return CFBridgingRelease(CTFontCreateCopyWithAttributes((__bridge CTFontRef)base,size,NULL,NULL));
}


static const char *FFModGuard(BOOL checkLua)
{
    if (!pthread_main_np()) return "NOT_MAIN_THREAD";
    const char *reason=FFAbortGuard();
    FFSnapshot console;
    if (!reason) reason=FFReadObjects(&console);
    if (!reason && console.active) reason="CONSOLE_IS_OPEN";
    if (!reason && checkLua) reason=FFReadLua(&console);
    return reason;
}
static BOOL FFInCity(void) { return FFCurrentScene()==FFCity; }
static BOOL FFVerifyCode(uintptr_t fileAddress,size_t length,const char *expected)
{
    uintptr_t address=0;
    unsigned char bytes[4096],digest[32]; char hex[65];
    if (!expected || !length || length>sizeof(bytes) || !FFRuntime(fileAddress,&address) ||
        !FFMainImageAddress(address) || !FFRegion(address,length,VM_PROT_READ|VM_PROT_EXECUTE) ||
        !FFRead(address,bytes,length)) return NO;
    CC_SHA256(bytes,(CC_LONG)length,digest);
    for (unsigned j=0;j<32;++j) snprintf(hex+j*2,3,"%02x",digest[j]);
    return !strcmp(hex,expected);
}
#include "ModLoader.m"

@interface FFOverlayView : NSView
@property FFScene scene;
@property FFScene candidate;
@property BOOL reportedDraw,menuOwned;
@property(strong) dispatch_source_t sceneTimer;
@property(strong) NSMutableArray<NSView<FFCityMod> *> *mods;
- (void)checkScene;
@end
static FFOverlayView *FFOverlay;
@implementation FFOverlayView
- (instancetype)initWithFrame:(NSRect)frame
{
    if ((self=[super initWithFrame:frame])) {
        self.hidden=YES;
        self.autoresizingMask=NSViewWidthSizable|NSViewHeightSizable;
        self.wantsLayer=YES;
        self.layer.backgroundColor=NSColor.clearColor.CGColor;
        self.mods=[NSMutableArray array];
    }
    return self;
}
- (void)resizeSubviewsWithOldSize:(NSSize)oldSize
{
    [super resizeSubviewsWithOldSize:oldSize];
    self.needsDisplay=YES;
}
- (NSView<FFCityMod> *)modal
{
    for (NSView<FFCityMod> *mod in self.mods.reverseObjectEnumerator)
        if (!mod.hidden && mod.expanded) return mod;
    return nil;
}
- (NSView *)hitTest:(NSPoint)point
{
    if (self.hidden || self.scene!=FFCity) return nil;
    NSPoint local=[self convertPoint:point fromView:self.superview];
    NSView<FFCityMod> *modal=self.modal;
    if (modal) return [modal hitTest:local];
    for (NSView<FFCityMod> *mod in self.mods.reverseObjectEnumerator) {
        NSView *hit=[mod hitTest:local];
        if (hit) return hit;
    }
    return nil;
}
- (void)drawReady
{
    CGFloat w=self.bounds.size.width,h=self.bounds.size.height;
    CGFloat scale=MIN(w/1512.0,h/949.0);
    CGFloat size=MAX(8,13*scale);
    NSFont *font=FFReadyFont(size);
    NSDictionary *attrs=@{NSFontAttributeName:font,NSKernAttributeName:@(size*.10),
        NSForegroundColorAttributeName:[NSColor colorWithSRGBRed:1 green:1 blue:1 alpha:.16]};
     
    CGFloat baseline=h-round(10*scale+font.capHeight/2)-.5;
    NSString *badge=@"FROST FRAMEWORK  ·  READY";
    [badge drawAtPoint:NSMakePoint(round(17*scale),baseline+font.descender)
        withAttributes:attrs];
}
- (void)drawRect:(NSRect)dirty
{
    NSRectFillUsingOperation(dirty,NSCompositingOperationClear);
    if (self.scene==FFHidden) return;
    if (self.scene!=FFCity && !self.menuOwned) [self drawReady];
    if (!self.reportedDraw && self.window) {
        self.reportedDraw=YES;
        fprintf(stderr,"[FrostFramework] FIRST_DRAW run=%s window=%ld size=%.0fx%.0f\n",
                FFRun,(long)self.window.windowNumber,self.bounds.size.width,self.bounds.size.height);
    }
}
- (void)observeScene:(FFScene)scene
{
     
    FFScene next=scene==self.candidate?scene:FFHidden;
    self.candidate=scene;
    if (next==self.scene) return;
    FFObserveReturn(next);
    for (NSView<FFCityMod> *mod in self.mods) {
        if (next!=FFCity) [mod dismiss];
        mod.hidden=next!=FFCity;
    }
    self.scene=next; self.hidden=next==FFHidden || (next==FFCity && !self.mods.count); self.needsDisplay=YES;
    static const char *names[]={"HIDDEN","MAIN_MENU","PAUSE_MENU","CITY"};
    fprintf(stderr,"[FrostFramework] SCENE %s\n",names[next]);
}
- (void)stopWatching
{
    if (self.sceneTimer) dispatch_source_cancel(self.sceneTimer);
    self.sceneTimer=nil;
}
- (void)checkScene
{
    FFScene scene=self.window && self.superview==self.window.contentView ? FFCurrentScene():FFHidden;
    [self observeScene:scene];
    BOOL owned=NO;
    for (NSView<FFCityMod> *mod in self.mods)
        if ([mod respondsToSelector:@selector(ownsMenuScreen)] && [mod ownsMenuScreen]) {
            owned=YES; break;
        }
    if (owned!=self.menuOwned) { self.menuOwned=owned; self.needsDisplay=YES; }
    if (self.scene==FFCity)
        for (NSView<FFCityMod> *mod in self.mods) [mod cityTick];
}
@end

static void FFRouteEvent(id app,SEL selector,NSEvent *event,BOOL attached);

static void FFInterfaceSendEvent(id app,SEL selector,NSEvent *event)
{
    BOOL attached=FFOverlay && FFOverlay.window && FFOverlay.superview==FFOverlay.window.contentView;
    if (attached && FFOverlay.scene==FFCity &&
        (event.type==NSEventTypeLeftMouseDown || (FFOverlay.modal && event.type==NSEventTypeKeyDown)))
        [FFOverlay checkScene];
    FFRouteEvent(app,selector,event,attached);
}

static void FFRouteEvent(id app,SEL selector,NSEvent *event,BOOL attached)
{
    BOOL local=attached && event.window==FFOverlay.window;
    BOOL inside=local && [FFOverlay hitTest:[FFOverlay.superview convertPoint:event.locationInWindow fromView:nil]];
    NSView<FFCityMod> *panel=local ? FFOverlay.modal : nil;
    BOOL nativePointer=panel && (FFOverlay.scene==FFMainMenu || FFOverlay.scene==FFCity) &&
        [panel respondsToSelector:@selector(usesNativePointer)] &&
        [(id<FFNativeMenuNavigation>)panel usesNativePointer];
     
     
    BOOL floating=panel && FFOverlay.scene==FFCity &&
        [panel respondsToSelector:@selector(allowsCityCamera)] &&
        [(id<FFNativeMenuNavigation>)panel allowsCityCamera];
    if (floating) {
        BOOL key=event.type==NSEventTypeKeyDown || event.type==NSEventTypeKeyUp;
        if (!key || event.keyCode!=53) panel=nil;
    }
    if(nativePointer && event.type!=NSEventTypeKeyDown && event.type!=NSEventTypeKeyUp) panel=nil;
    BOOL owned=NO;
    switch (event.type) {
        case NSEventTypeKeyDown:
        case NSEventTypeKeyUp:
            if(local && (!panel || nativePointer) && FFOverlay.scene==FFMainMenu && event.keyCode==53 &&
               event.type==NSEventTypeKeyDown && !event.isARepeat && !FFInput.keys[53]) {
                for(NSView<FFCityMod> *mod in FFOverlay.mods.reverseObjectEnumerator)
                    if(!mod.hidden && [mod respondsToSelector:@selector(nativeMenuBack)] && [(id<FFNativeMenuNavigation>)mod nativeMenuBack]) {
                        FFOwnKey(&FFInput,53,true,false,true); ++FFOwnedEvents; return;
                    }
            }
            owned=FFOwnKey(&FFInput,event.keyCode,event.type==NSEventTypeKeyDown,event.isARepeat,panel!=nil);
            if (owned && event.type==NSEventTypeKeyDown && event.keyCode==53) {
                if(!event.isARepeat) [FFOverlay.modal dismiss];
                ++FFOwnedEvents; return;
            }
            break;
        case NSEventTypeLeftMouseDown: case NSEventTypeRightMouseDown: case NSEventTypeOtherMouseDown:
            if (panel && !inside) {
                [panel dismiss];
                FFOwnMouse(&FFInput,(unsigned)event.buttonNumber,true,false,true);
                return;  
            }
            owned=FFOwnMouse(&FFInput,(unsigned)event.buttonNumber,true,false,inside); break;
        case NSEventTypeLeftMouseUp: case NSEventTypeRightMouseUp: case NSEventTypeOtherMouseUp:
            owned=FFOwnMouse(&FFInput,(unsigned)event.buttonNumber,false,true,false); break;
        case NSEventTypeLeftMouseDragged: case NSEventTypeRightMouseDragged: case NSEventTypeOtherMouseDragged:
            owned=FFOwnMouse(&FFInput,(unsigned)event.buttonNumber,false,false,false); break;
        case NSEventTypeMouseMoved: case NSEventTypeScrollWheel: if (panel && !inside) return; owned=inside; break;
        default: break;
    }
    if (owned) {
        ++FFOwnedEvents; ((void(*)(id,SEL,NSEvent *))FFAppKitSendEvent)(app,selector,event);
         
        if ((event.type==NSEventTypeLeftMouseDown || event.type==NSEventTypeRightMouseDown ||
             event.type==NSEventTypeOtherMouseDown) && event.buttonNumber<32 &&
            !(NSEvent.pressedMouseButtons & (UINT32_C(1)<<event.buttonNumber)))
            FFInput.buttons &= ~(UINT32_C(1)<<event.buttonNumber);
    }
    else { ++FFForwardedEvents; ((void(*)(id,SEL,NSEvent *))FFOriginalSendEvent)(app,selector,event); }
}

static const char *FFInterfaceAttach(void)
{
    Class sdl=objc_getClass("SDLApplication");
    if (!sdl || ![NSApp isKindOfClass:sdl] ||
        !FFCanonicalPathMatches(class_getImageName(sdl),FFSDLPath)) return "SDL_APPLICATION_NOT_VERIFIED";
    NSWindow *window=nil;
    for (NSWindow *candidate in NSApp.windows) {
        NSView *root=candidate.contentView;
        if ([NSStringFromClass(root.class) isEqualToString:@"SDLView"] && candidate.isVisible) {
            if (window) return "SDL_WINDOW_AMBIGUOUS"; window=candidate;
        }
    }
    NSView *root=window.contentView;
    if (!root || root.wantsLayer || !FFCanonicalPathMatches(class_getImageName(root.class),FFSDLPath))
        return "SDL_VIEW_NOT_VERIFIED";
    unsigned metal=0;
    for (NSView *child in root.subviews) if ([NSStringFromClass(child.class) isEqualToString:@"SDL_cocoametalview"] &&
        [child.layer isKindOfClass:CAMetalLayer.class] && FFCanonicalPathMatches(class_getImageName(child.class),FFSDLPath)) ++metal;
    if (metal!=1) return "METAL_VIEW_NOT_VERIFIED";
    Method method=class_getInstanceMethod(sdl,@selector(sendEvent:));
    Method cocoa=class_getInstanceMethod(NSApplication.class,@selector(sendEvent:));
    if (!method || !cocoa || strcmp(method_getTypeEncoding(method),"v24@0:8@16") ||
        class_getMethodImplementation(NSApp.class,@selector(sendEvent:))!=method_getImplementation(method))
        return "EVENT_DISPATCH_CONTRACT_CHANGED";
    Dl_info origin={0};
    IMP original=method_getImplementation(method);
    if (!dladdr((const void *)original,&origin) || !FFCanonicalPathMatches(origin.dli_fname,FFSDLPath))
        return "EVENT_DISPATCH_ALREADY_HOOKED";
    FFOriginalSendEvent=original; FFAppKitSendEvent=method_getImplementation(cocoa); FFSendEventMethod=method;
    FFOverlay=[[FFOverlayView alloc] initWithFrame:root.bounds];
    [root addSubview:FFOverlay positioned:NSWindowAbove relativeTo:nil];
    if (FFOverlay.superview!=root || FFOverlay.window!=window ||
        NSIsEmptyRect(FFOverlay.bounds)) {
        [FFOverlay removeFromSuperview]; FFOverlay=nil;
        return "OVERLAY_NOT_IN_GAME_WINDOW";
    }
    FFLoadMods(FFOverlay,FFOverlay.mods);
    [FFOverlay checkScene];
    dispatch_source_t ticker=dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER,0,0,dispatch_get_main_queue());
    dispatch_source_set_timer(ticker,dispatch_time(DISPATCH_TIME_NOW,100*NSEC_PER_MSEC),
        100*NSEC_PER_MSEC,10*NSEC_PER_MSEC);
    dispatch_source_set_event_handler(ticker,^{ @autoreleasepool { [FFOverlay checkScene]; } });
    FFOverlay.sceneTimer=ticker;
    dispatch_resume(ticker);
    if (FFOverlay.mods.count) method_setImplementation(method,(IMP)FFInterfaceSendEvent);
    [[NSNotificationCenter defaultCenter] addObserverForName:NSApplicationDidResignActiveNotification object:NSApp
        queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note){ [FFOverlay.modal dismiss]; memset(&FFInput,0,sizeof(FFInput)); }];
    [[NSNotificationCenter defaultCenter] addObserverForName:NSWindowWillCloseNotification object:window
        queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note){
            [FFOverlay stopWatching];
            [FFOverlay.modal dismiss]; [FFOverlay removeFromSuperview]; FFOverlay=nil;
            if (method_getImplementation(FFSendEventMethod)==(IMP)FFInterfaceSendEvent)
                method_setImplementation(FFSendEventMethod,FFOriginalSendEvent);
        }];
    return NULL;
}

static void FFInterfaceHostPoll(void *unused)
{
    (void)unused;
    @autoreleasepool {
        const char *reason=FFAbortGuard();
        int ready=reason ? -1 : FFReadTrigger("FrameworkReady.trigger",&FFHostPublication);
        if (!reason && (ready==0 || ready==2) && FFTime()-FFHostWaitStarted<60) {
            dispatch_after_f(dispatch_time(DISPATCH_TIME_NOW,200*NSEC_PER_MSEC),dispatch_get_main_queue(),NULL,FFInterfaceHostPoll);
            return;
        }
        if (!reason && ready!=1) reason=ready==0?"HOST_READY_TIMEOUT":"HOST_READY_INVALID";
        if (!reason) {
            @try { reason=FFInterfaceAttach(); }
            @catch (__unused NSException *exception) {
                reason="INTERFACE_OBJC_EXCEPTION";
                if (FFSendEventMethod && method_getImplementation(FFSendEventMethod)==(IMP)FFInterfaceSendEvent)
                    method_setImplementation(FFSendEventMethod,FFOriginalSendEvent);
                [FFOverlay stopWatching]; [FFOverlay removeFromSuperview]; FFOverlay=nil;
            }
        }
        if (reason) FFScenarioGroupsAbort();
        NSDictionary *record=@{@"schema":@1,@"kind":@"FROST_FRAMEWORK_UI",@"run":FFString(FFRun,36),@"pid":@(getpid()),
            @"status":reason?@"BLOCKED":@"ATTACHED",@"reason":reason?FFString(reason,128):@"OWN_VIEW_ATTACHED_TO_SDL_WINDOW",
            @"core_connection_acknowledged":ready==1?@YES:@NO,@"external_window_created":@NO,
            @"input_hook_installed":(!reason && FFOverlay.mods.count>0)?@YES:@NO,@"visual_validation":@NO,
            @"mods":FFModResults ?: @[],
            @"window_number":FFOverlay.window?@(FFOverlay.window.windowNumber):@0};
        const char *publication=NULL; (void)FFPublishDocument(record,"FrameworkUI",&publication);
        fprintf(stderr,"[FrostFramework] UI %s publication=%s\n",reason?:"ATTACHED",publication?:"FAILED");
    }
}
static void FFInterfaceAwaitHost(void)
{
    FFHostWaitStarted=FFTime();
    dispatch_async_f(dispatch_get_main_queue(),NULL,FFInterfaceHostPoll);
}

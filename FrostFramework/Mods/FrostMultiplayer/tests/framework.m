/* Test the framework container and transitions passed to Clang.
 * This AppKit test requires neither SDL nor Frostpunk startup. */
#include <AutoMenu.m>
int SDL_Init(uint32_t flags) { (void)flags; return -1; }
/* El Lua de Frostpunk recibe float en xmm0. El intérprete del banco
 * de pruebas usa double. Imitar la frontera de la API del juego. */
static void *lib;
static NSDictionary *menu;
static BOOL readMenu(uintptr_t address,void *out,size_t n) {
    for(NSString *key in menu) {
        NSData *bytes=menu[key];
        uintptr_t offset=address-key.longLongValue;
        if(offset<=bytes.length && n<=bytes.length-offset) {
            memcpy(out,(const char *)bytes.bytes+offset,n);
            return YES;
        }
    }
    return NO;
}
static void gameNumber(void *vm,float n) {
    fprintf(stderr,"game lua_pushnumber received %g\n",(double)n);
    void (*push)(void *,double)=dlsym(lib,"lua_pushnumber");
    assert(push); push(vm,n);
}
static void gameInteger(void *vm,ptrdiff_t n) {
    fprintf(stderr,"game lua_pushinteger received %td\n",n);
    assert(n>=1 && n<=14);
    void (*push)(void *,ptrdiff_t)=dlsym(lib,"lua_pushinteger");
    assert(push); push(vm,n);
}
static void *resolveFixture(const char *name,uintptr_t address) {

    if(!getenv("MP_TEST_LUA")) return NULL;
    if(!lib) lib=dlopen(getenv("MP_TEST_LUA"),RTLD_LOCAL|RTLD_NOW);
    assert(lib);
    if(!strcmp(name,"lua_pushnumber")) {
        assert(address==0x1012cc3dd); return gameNumber;
    }
    if(!strcmp(name,"lua_pushinteger")) {
        assert(address==0x1012cc3f7); return gameInteger;
    }
    return dlsym(lib,name);
}
static BOOL verifyFixture(uintptr_t a,size_t n,const char *h) {
    return a==0x1012cc3f7 && n==31 &&
        !strcmp(h,"49b5494af973a17cf6b2cfbe8fd08bc761aeda29c50c452d4a95e9cce6898297");
}
static void pumpMain(void) {
    [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.5]];
}
int main(int argc,char **argv) {
    @autoreleasepool {
        assert(argc==5);
        menu=[NSDictionary dictionaryWithContentsOfFile:@(argv[4])]; assert(menu);
        [NSApplication sharedApplication];
        NSRect bounds=NSMakeRect(0,0,1512,949);
        NSWindow *window=[[NSWindow alloc] initWithContentRect:bounds styleMask:NSWindowStyleMaskBorderless
            backing:NSBackingStoreBuffered defer:NO];
        FFOverlayView *parent=[[FFOverlayView alloc] initWithFrame:bounds];
        [window.contentView addSubview:parent positioned:NSWindowAbove relativeTo:nil];
        Method hitTest=class_getInstanceMethod(FFOverlayView.class,@selector(hitTest:));
        IMP initialHit=method_getImplementation(hitTest);
        FFServices=(FFModHostV1){1,"TEST",0,readMenu,resolveFixture,verifyFixture,FFModGuard,
            FFInCity,FFModClaim,FFModPublish};
        for(int i=1;i<=2;i++) {
            void *handle=dlopen(argv[i],RTLD_NOW|RTLD_LOCAL|RTLD_FIRST);
            assert(handle);
            FFCreateModV1 create=(FFCreateModV1)dlsym(handle,"FrostCreateModV1");
            assert(create);
            NSView<FFCityMod> *view=create(&FFServices,parent.bounds);
            assert(view && (i==2 || !view.unavailableReason));
            view.hidden=YES;
            view.autoresizingMask=NSViewWidthSizable|NSViewHeightSizable;
            [parent addSubview:view]; [parent.mods addObject:view];
        }
        NSView<FFCityMod> *mp=parent.mods.firstObject;
        assert(method_getImplementation(hitTest)!=initialHit);
        [parent observeScene:FFMainMenu]; [parent observeScene:FFMainMenu]; pumpMain();
        NSPoint point=NSMakePoint(969,489);
        fprintf(stderr,"view parent=%s hidden=%d scene=%d active=%d hit=%d\n",
            NSStringFromClass(mp.superview.class).UTF8String,mp.hidden,parent.scene,
            [[mp valueForKey:@"menuActive"] boolValue],[parent hitTest:point]==mp);
        if(mp.hidden || [parent hitTest:point]!=mp || [parent hitTest:NSMakePoint(755,489)]) return 2;
        if(getenv("MP_TEST_LUA")) {
            assert([[mp valueForKey:@"mapKey"] isEqual:@"DEFAULT"]);
            assert([[mp valueForKey:@"screen"] isEqual:@"home"]);
        } else assert(![mp valueForKey:@"labels"]);
        NSData *pdf=[parent dataWithPDFInsideRect:bounds];
        NSImage *image=[[NSImage alloc] initWithData:pdf];
        NSBitmapImageRep *bitmap=[[NSBitmapImageRep alloc] initWithData:image.TIFFRepresentation];
        NSData *png=[bitmap representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
        assert([png writeToFile:@(argv[3]) atomically:YES]);
        [parent observeScene:FFHidden]; pumpMain();
        assert(mp.hidden && ![parent hitTest:point]);
        [parent observeScene:FFCity]; [parent observeScene:FFCity]; pumpMain();
        assert(!mp.hidden && ![parent hitTest:NSMakePoint(20,855)]);
        assert([parent hitTest:NSMakePoint(25,894)]==parent.mods.lastObject);
        assert(![parent hitTest:point] && ![[mp valueForKey:@"menuActive"] boolValue]);
        NSBitmapImageRep *city=[mp bitmapImageRepForCachingDisplayInRect:bounds];
        [mp cacheDisplayInRect:bounds toBitmapImageRep:city];
        for(int x=6;x<54;x+=3) for(int y=84;y<111;y+=3)
            assert([city colorAtX:x*city.pixelsWide/1512 y:y*city.pixelsHigh/949].alphaComponent<.01);
        for(int x=900;x<1040;x+=3) for(int y=445;y<509;y+=3)
            assert([city colorAtX:x*city.pixelsWide/1512 y:y*city.pixelsHigh/949].alphaComponent<.01);
        [parent observeScene:FFPauseMenu]; [parent observeScene:FFPauseMenu]; pumpMain();
        assert(mp.hidden && ![parent hitTest:point]);
        [parent observeScene:FFMainMenu]; [parent observeScene:FFMainMenu]; pumpMain();
        assert(!mp.hidden && [parent hitTest:point]==mp);
        [parent removeFromSuperview];
        assert(method_getImplementation(hitTest)==initialHit);
        puts("PASS AppKit menu, hidden, city, pause, return, hitTest restored");
    }
}

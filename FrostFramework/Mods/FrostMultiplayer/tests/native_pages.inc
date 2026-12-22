/* Jerarquía generada a partir del ZIP y las plantillas locales por package_menu.py. */
static void testPages(NSView<FFCityMod> *mp,FFOverlayView *parent,NSString *dir) {
    NSDictionary *paths=[NSDictionary dictionaryWithContentsOfFile:[dir stringByAppendingPathComponent:@"paths.plist"]];
    if(!getenv("MP_TEST_PAGES")) return;
    assert(paths);
    [mp setValue:[dir stringByAppendingPathComponent:NSUUID.UUID.UUIDString] forKey:@"friendsRoot"];
    NSMutableDictionary *saved=memory;
    memory=[saved mutableCopy];
    [memory addEntriesFromDictionary:[NSDictionary dictionaryWithContentsOfFile:[dir stringByAppendingPathComponent:@"widgets.plist"]]];
    id<MPTesting> tick=(id<MPTesting>)mp;
    void (^step)(void)=^{[tick menuTick];};
    int (^pageID)(void)=^{return [[mp valueForKey:@"nativePage"] intValue];};
    uintptr_t (^widget)(NSString *)=^uintptr_t(NSString *suffix) {
        uintptr_t obj=[paths[[@"FRAME/FFMP_" stringByAppendingString:suffix]] unsignedLongLongValue];
        assert(obj); return obj;
    };
    BOOL (^visible)(NSString *)=^BOOL(NSString *suffix) {
        uint32_t flags=0;
        assert(fastRead(widget(suffix)+0x270,&flags,4));
        return !!(flags&1);
    };
    void (^point)(CGFloat,CGFloat)=^(CGFloat x,CGFloat y) {
        CGFloat scale=MIN(NSWidth(mp.bounds)/1280.,NSHeight(mp.bounds)/720.);
        NSPoint pt=NSMakePoint(NSMidX(mp.bounds)+(x-640)*scale,NSMidY(mp.bounds)+(y-360)*scale);
        ((MPWindow *)mp.window).simulatedPointer=[mp convertPoint:pt toView:nil];
        step();
    };
    void (^choose)(NSString *)=^(NSString *suffix) {
        uintptr_t at=widget(suffix)+0x270;
        unsigned flags=0;
        assert(fastRead(at,&flags,4) && (flags&0x209)==0x209);
        storeInt(at,(flags^0x40)|0x30); step();
        storeInt(at,(flags^0x40)|0x10); step();
        storeInt(at,(flags^0x40)&~0x30);
    };
    step();
    assert(![parent hitTest:NSMakePoint(615,309)]);
    choose(@"LOBBY_BUTTON");
    if(!NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion) {
        assert(!pageID() && [[mp valueForKey:@"nativeInk"] boolValue] && ![mp valueForKey:@"menuCurtain"]);
        assert([parent hitTest:NSMakePoint(475,305)]==mp);
        assert([tick nativeMenuBack] && ![[mp valueForKey:@"nativeInk"] boolValue] && !pageID());
        step(); choose(@"LOBBY_BUTTON"); finishFade(mp);
        assert(![[mp valueForKey:@"nativeInk"] boolValue] && ![parent hitTest:NSMakePoint(475,305)]);
        fprintf(stderr,"PASS fade to black, cancel, reopen under cover, reveal and release input\n");
    }
    void (^checkScreen)(BOOL)=^(BOOL owned) {
        assert([mp ownsMenuScreen]==owned);
        for(NSString *name in @[@"SCREEN/BACKGROUND",@"SCREEN/WATERMARK",@"SCREEN/TERMS_CONTAINER",
                              @"FRAME/INK_PANEL",@"FRAME/FFMP_LOBBY_BUTTON"]) {
            uintptr_t node=[paths[name] unsignedLongLongValue];
            int f=0; assert(node && fastRead(node+0x270,&f,4) && !!(f&1)!=owned);
        }
    };
    assert(pageID()==1 && !mp.expanded);
    checkScreen(YES);
    storeInt(widget(@"MODES/FF_ACTION_0")+0x270,0x299);
    storeInt(widget(@"MODES/FF_ACTION_1")+0x270,0x299);
    for(int pass=0;pass<4;pass++) {
        point(354,380); assert(visible(@"MODES/FF_LIGHT_0") && !visible(@"MODES/FF_LIGHT_1") && visible(@"MODES/FF_HOT_0"));
        point(926,380); assert(!visible(@"MODES/FF_LIGHT_0") && visible(@"MODES/FF_LIGHT_1") && !visible(@"MODES/FF_HOT_0"));
        point(640,380); assert(!visible(@"MODES/FF_LIGHT_0") && !visible(@"MODES/FF_LIGHT_1"));
    }
    point(354,380);
    choose(@"MODES/FF_ACTION_1"); assert(pageID()==2 && !mp.expanded);
    assert(!visible(@"MODES/FF_LIGHT_0") && !visible(@"MODES/FF_LIGHT_1"));
    void (^checkArt)(int)=^(int focus) {
        for(int i=0;i<2;i++) for(NSString *state in @[@"IDLE",@"HOT",@"DIM"]) {
            NSString *key=[NSString stringWithFormat:@"HOME/FF_ART_%@_%d",state,i];
            assert(visible(key)==[state isEqual:!focus?@"IDLE":focus==i+1?@"HOT":@"DIM"]);
        }
    };
    point(640,90); checkArt(0);
    for(int pass=0;pass<3;pass++) {
        point(354,380); checkArt(1);
        point(926,380); checkArt(2);
        point(640,90); checkArt(0);
    }
    assert(!visible(@"HOME/FF_NOTICE")); checkScreen(YES);
    fprintf(stderr,"PASS FrostUI native hand focus, dim and reset\n");
    assert([tick nativeMenuBack] && pageID()==1);
    step(); assert(!visible(@"MODES/FF_LIGHT_0") && !visible(@"MODES/FF_LIGHT_1"));
    choose(@"MODES/FF_ACTION_1");
    choose(@"HOME/FF_ACTION_1"); assert(pageID()==3 && !mp.expanded);
    id artwork=[mp valueForKey:@"art"];
    [mp setValue:nil forKey:@"art"];
    assert([[mp valueForKey:@"pendingPeers"] isKindOfClass:NSDictionary.class]);
    choose(@"GUEST/FF_ACTION_2");
    assert(pageID()==5 && mp.expanded && [[mp valueForKey:@"screen"] isEqual:@"guest"] && labelChanges>=15);
    assert([[(id)mp valueForKey:@"nativeRows"] count]==15); checkScreen(YES);
    void (^key)(int)=^(int code) {
        [mp keyDown:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0
            timestamp:0 windowNumber:mp.window.windowNumber context:nil characters:@"" charactersIgnoringModifiers:@"" isARepeat:NO keyCode:code]];
        step();
    };
    assert(visible(@"BOARD/FF_INPUT_8") && visible(@"BOARD/FF_FOCUS_8") && !visible(@"BOARD/FF_INPUT_2"));
    MPTypeText(mp,@"127.0.01"); key(123); MPTypeText(mp,@"."); step();
    assert([inputFixture(widget(@"BOARD/FF_INPUT_8")) isEqual:@"127.0.0.1"]);
    key(117); key(51); key(36); assert(pageID()==5);
    [mp setValue:@"" forKey:@"input"];
    choose(@"BOARD/FF_ROW_14"); assert(pageID()==3 && !mp.expanded);
    choose(@"GUEST/FF_ACTION_1"); assert(pageID()==5);
    choose(@"BOARD/FF_ROW_11"); step();
    assert(visible(@"BOARD/FF_INPUT_2") && visible(@"BOARD/FF_INPUT_4") && !visible(@"BOARD/FF_INPUT_8"));
    MPTypeText(mp,@"76561198000000001"); step();
    assert([inputFixture(widget(@"BOARD/FF_INPUT_2")) isEqual:@"76561198000000001"]);
    key(48); assert(visible(@"BOARD/FF_FOCUS_4") && !visible(@"BOARD/FF_FOCUS_2"));
    key(48); assert(visible(@"BOARD/FF_FOCUS_2"));
    choose(@"BOARD/FF_ROW_4"); step();
    MPTypeText(mp,@"Á🌨️"); key(51); key(51);
    MPTypeText(mp,@"Norte"); step();
    assert([inputFixture(widget(@"BOARD/FF_INPUT_4")) isEqual:@"Norte"]);
    fprintf(stderr,"PASS native fields, focus, cursor, deletion and Unicode\n");
    choose(@"BOARD/FF_ROW_11"); step();
    assert([[[mp valueForKey:@"book"] objectForKey:@"76561198000000001"] isEqual:@"Norte"]);
    choose(@"BOARD/FF_ROW_1"); step();
    assert([[mp valueForKey:@"socialTab"] intValue]==100);
    assert([tick nativeMenuBack] && pageID()==3);
    choose(@"GUEST/FF_ACTION_0"); assert(pageID()==5);
    assert([tick nativeMenuBack] && pageID()==3);
    [mp setValue:artwork forKey:@"art"];
    fprintf(stderr,"PASS native board, contacts and inbox without fallback artwork\n");
    choose(@"GUEST/FF_BACK"); assert(pageID()==2);
#include "vanilla_flow.inc"
    choose(@"HOME/FF_BACK"); assert(pageID()==1);
    choose(@"MODES/FF_ACTION_0"); assert(pageID()==2 && [[mp valueForKey:@"probeChoice"] boolValue]);
    assert([tick nativeMenuBack] && pageID()==1);
    assert([tick nativeMenuBack] && !pageID() && !mp.expanded);
    step(); choose(@"LOBBY_BUTTON"); finishFade(mp);
    assert(pageID()==1 && [tick nativeMenuBack] && !pageID());
    checkScreen(NO);
    uintptr_t terms=[paths[@"SCREEN/TERMS_CONTAINER"] unsignedLongLongValue];
    storeInt(terms+0x270,8);
    step(); choose(@"LOBBY_BUTTON"); finishFade(mp);
    assert(pageID()==1 && [tick nativeMenuBack]);
    int f=0; assert(fastRead(terms+0x270,&f,4) && f==8);
    storeInt(terms+0x270,9);
    storeInt(terms+0x274,1);
    step(); choose(@"LOBBY_BUTTON"); finishFade(mp);
    assert(!pageID() && mp.expanded && ![[mp valueForKey:@"hiddenMenu"] unsignedIntValue]);
    [mp dismiss]; storeInt(terms+0x274,0);
    checkScreen(NO);
    fprintf(stderr,"PASS rollback after a busy footer during menu isolation\n");
    fprintf(stderr,"PASS menu isolation, Ready ownership, back and preservation of hidden links\n");
    opens=0; memory=saved;
    [mp setValue:@1 forKey:@"mapChoice"]; step();
    fprintf(stderr,"PASS packaged tree, selector, both modes, join, host, native map, back, cancel, no start\n");
}

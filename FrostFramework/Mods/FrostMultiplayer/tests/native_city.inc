static void testCityControls(NSView<FFCityMod> *mp,NSString *dir) {
    NSDictionary *paths=[NSDictionary dictionaryWithContentsOfFile:[dir stringByAppendingPathComponent:@"hud_paths.plist"]];
    assert(paths);
    [memory addEntriesFromDictionary:[NSDictionary dictionaryWithContentsOfFile:[dir stringByAppendingPathComponent:@"hud.plist"]]];
    [mp setValue:@0 forKey:@"nextHud"];
    uintptr_t (^widget)(NSString *)=^uintptr_t(NSString *suffix) {
        uintptr_t obj=[paths[[@"FRAME/HUD/FFMP_" stringByAppendingString:suffix]] unsignedLongLongValue];
        assert(obj); return obj;
    };
    void (^choose)(NSString *)=^(NSString *name) {
        [mp cityTick];
        uintptr_t addr=widget(name)+0x270;
        unsigned flags=0;
        assert(fastRead(addr,&flags,4) && (flags&0x209)==0x209);
        storeInt(addr,(flags^0x40)|0x30); [mp cityTick];
        storeInt(addr,(flags^0x40)|0x10); [mp cityTick];
        storeInt(addr,(flags^0x40)&~0x30); [mp cityTick];
    };
    [mp cityTick];
    unsigned flags=1;
    [(id<MPTesting>)mp updateCityUI];
    assert(![[mp valueForKey:@"nativeCity"] boolValue] && ![mp hitTest:NSMakePoint(22,520)]);
    assert(fastRead(widget(@"TOOLS")+0x270,&flags,4) && !(flags&1));
    [(id<MPTesting>)mp show:1];
    MPTypeText(mp,@"127.0.0.1");
    [(id<MPTesting>)mp connect:4];
    peerConnect(); pump(mp);
    assert(!mp.expanded && [[mp valueForKey:@"history"] count]==1);
    choose(@"TOOLS/FF_ROW_1");
    assert(mp.expanded);
    testMarket(mp,^(int row) {
        choose([NSString stringWithFormat:@"CITY/FF_ROW_%d",row]);
    });
    choose(@"CITY/FF_ROW_14");
    choose(@"TOOLS/FF_ROW_2");
    MPTypeText(mp,@"¡Gracias por la madera!"); [mp cityTick];
    assert([inputFixture(widget(@"CITY/FF_INPUT_8")) isEqual:@"¡Gracias por la madera!"]);
    choose(@"CITY/FF_ROW_11"); pump(mp);
    assert([[mp valueForKey:@"history"] count]==4 && !inputFixture(widget(@"CITY/FF_INPUT_8")).length);
    choose(@"CITY/FF_ROW_14");
    choose(@"TOOLS/FF_ROW_0");
    choose(@"CITY/FF_ROW_11"); peerClose();
    assert(!mp.expanded && ![[mp valueForKey:@"history"] count]);
    assert(![[mp valueForKey:@"nativeCity"] boolValue] && ![mp hitTest:NSMakePoint(22,520)]);
    assert(fastRead(widget(@"CITY")+0x270,&flags,4) && !(flags&1));
    [mp cityTick]; mp.hidden=YES;
    assert(fastRead(widget(@"TOOLS")+0x270,&flags,4) && !(flags&1));
    fprintf(stderr,"PASS native city controls, direct address, TCP trade, refund, chat, disconnection and hide\n");
}

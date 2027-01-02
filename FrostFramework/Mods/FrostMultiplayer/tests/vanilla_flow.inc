    browsing=YES;
    for(NSString *file in @[@"chooser.plist",@"scenario.plist"])
        [memory addEntriesFromDictionary:[NSDictionary dictionaryWithContentsOfFile:[dir stringByAppendingPathComponent:file]]];
    NSDictionary *nodes=[NSDictionary dictionaryWithContentsOfFile:[dir stringByAppendingPathComponent:@"scenario_paths.plist"]];
    uintptr_t (^item)(NSString *)=^uintptr_t(NSString *path) {
        for(NSString *key in nodes) if([key hasSuffix:[@"/" stringByAppendingString:path]]) return [nodes[key] unsignedLongLongValue];
        assert(0);
    };
    int (^flagsFor)(NSString *)=^(NSString *name) {
        int f=0; assert(fastRead(item(name)+0x270,&f,4)); return f;
    };
    void (^toggle)(NSString *)=^(NSString *name) {
        storeInt(item(name)+0x270,flagsFor(name)^64); step();
    };
    panelTest();
    int (^stage)(void)=^{return [[mp valueForKey:@"pickerStage"] intValue];};
    void (^advance)(void)=^{
        for(int i=0;i<16 && stage() && stage()!=5;i++) step();
    };
    void (^expectMap)(int)=^(int map){
        advance();
        assert(stage()==5 && !pageID() && !mp.expanded && !starts);
        assert([[mp valueForKey:@"mapChoice"] intValue]==map);
        assert([[mp valueForKey:@"pickerPanel"] intValue]==91 && browseOpens==browseCloses+1);
        assert((flagsFor(@"FFMP_DOTS")&1) && !(flagsFor(@"CAROUSEL_DOTS_LAYOUT")&1));
        for(int i=0;i<14;i++) {
            assert((flagsFor([NSString stringWithFormat:@"FF_POINT_%d/FF_MARK",i])&1)==(i==map-1));
            if(map>6) {
                assert((flagsFor([NSString stringWithFormat:@"FF_SLIDE_%d",i])&1)==(i==map-1));
                assert((flagsFor([NSString stringWithFormat:@"FF_CARD_%d",i])&1)==(i==map-1));
                assert((flagsFor([NSString stringWithFormat:@"FF_NAME_%d",i])&1)==(i==map-1));
            }
        }
        assert((flagsFor(@"FFMP_MODES")&1)==(map>6));
        assert((flagsFor(@"FFMP_ART")&1)==(map>6 || [[mp valueForKey:@"pickerLocked"] boolValue]));
    };
    [mp setValue:@1 forKey:@"mapChoice"];
    // Frost162 has one Economy row.
    storePointer(0x960148,0);
    storeInt(0xf10df8,5); storeInt(0x9601e0,5);
    choose(@"HOME/FF_ACTION_0"); expectMap(1);
    parent.scene=0; parent.hidden=YES; [mp dismiss]; mp.hidden=YES; step();
    assert(stage()==5 && !mp.expanded);
    storeInt(0x9601c4,1); fireTest(2); step();
    assert([[mp valueForKey:@"mapChoice"] intValue]==1);
    storeInt(0x9601c4,0); step(); expectMap(2);
    parent.hidden=NO; parent.scene=1; step();
    for(int i=2;i<=14;i++) {
        fireTest(2); step(); expectMap(i%14+1);
    }
    for(int i=14;i>=1;i--) {
        fireTest(1); step(); expectMap(i);
    }
    assert(browseOpens==1 && !browseCloses);
    // El panel de historia puede omitir escenarios según el progreso.
    storeInt(0x9601b0,1); fireTest(2); step(); expectMap(2);
    assert(flagsFor(@"FFMP_LOCK")&1);
    fireTest(0); step(); expectMap(2);
    fireTest(1); step(); expectMap(1); storeInt(0x9601b0,6);
    storeInt(0x9601a0,0); step(); advance();
    assert(pageID()==2 && !stage() && !(flagsFor(@"FFMP_DOTS")&1) && (flagsFor(@"CAROUSEL_DOTS_LAYOUT")&1));
    choose(@"HOME/FF_ACTION_0"); expectMap(1);
    storeInt(0x9601a0,2); step();
    assert(!(flagsFor(@"FFMP_OPTIONS")&1) && (flagsFor(@"SCENARIO_CUSTOMISATION_LAYOUT")&1));
    levelFixture((void *)0x963000,3,false);
    levelFixture((void *)0x965000,2,false);
    levelFixture((void *)0x966000,0,false);
    fireTest(0); step(); advance();
    unsigned custom=MPWithLevel(MPWithLevel(MPWithLevel(0,1,3),3,2),4,0);
    assert(pageID()==4 && [[mp valueForKey:@"gameOptions"] unsignedIntValue]==custom);
    fprintf(stderr,"PASS Frost162 five rows, weather and attitudes, optional global slider\n");
    TestHandler original;
    assert(fastRead(testButton(0)+0x440,&original,sizeof original) && original.fn==startMap);
    assert([tick nativeMenuBack]); expectMap(1);
    fireTest(1); step(); expectMap(14);
    for(int i=1;i<=3;i++) {
        toggle(@"FF_MODE_1"); expectMap(14);
        assert(([[mp valueForKey:@"gameOptions"] intValue]&3)==i%3);
        assert((flagsFor(@"FFMP_OPTIONS/FF_ROW_3")&1)==(i==1));
    }
    storeInt(0x9601a0,2); step();
    assert((flagsFor(@"FFMP_OPTIONS")&1) && !(flagsFor(@"SCENARIO_CUSTOMISATION_LAYOUT")&1));
    NSString *hazard=@"FF_TOGGLE_0/PARAMETER_TOGGLE_BUTTON",*settle=@"FF_TOGGLE_1/PARAMETER_TOGGLE_BUTTON";
    toggle(hazard); assert(!(flagsFor(hazard)&64));
    toggle(settle); assert((flagsFor(hazard)&64) && (flagsFor(settle)&64));
    toggle(hazard); assert(!(flagsFor(settle)&64));
    toggle(@"FF_RESET"); assert((flagsFor(hazard)&64) && !(flagsFor(settle)&64));
    levelFixture((void *)item(@"FF_ROW_0/SLIDER"),2,false);
    toggle(settle);
    storeInt(0x9601a0,1); step(); expectMap(14);
    toggle(@"FF_MODE_1"); expectMap(14);
    assert([[mp valueForKey:@"gameOptions"] intValue]==MPBuilders);
    toggle(@"FF_MODE_0"); expectMap(14);
    assert([[mp valueForKey:@"gameOptions"] intValue]==(MPWithLevel(0,1,2)|MPSettlements));
    storeInt(0x9601a0,2); step(); fireTest(0); step(); advance();
    assert(pageID()==4 && [[mp valueForKey:@"mapKey"] isEqual:@"ENDURANCE_715"]);
    assert([[mp valueForKey:@"gameOptions"] intValue]==(MPWithLevel(0,1,2)|MPSettlements));
    choose(@"HOST/FF_ACTION_1"); assert(pageID()==5 && mp.expanded);
    [tick menuPress:46]; assert(pageID()==4);
    assert([tick nativeMenuBack]); expectMap(14);
    storeInt(0x9601a0,0); step(); advance();
    assert(pageID()==2 && !starts && !stage() && browseOpens==browseCloses);
    assert(fastRead(testButton(0)+0x440,&original,sizeof original) && original.fn==startMap);
    assert((flagsFor(@"START_BUTTON/TEXT")&1) && !(flagsFor(@"FFMP_CREATE")&1));
    assert((flagsFor(@"PICTURE_A")&1) && !(flagsFor(@"FFMP_ART")&1));
    [mp setValue:@1 forKey:@"mapChoice"]; [mp setValue:@0 forKey:@"gameOptions"];
    // Reject rooms with any other number of definitions.
    storeInt(0xf10df8,4); storeInt(0x9601e0,4);
    choose(@"HOME/FF_ACTION_0"); advance();
    assert(!stage() && pageID()==2 && [[mp valueForKey:@"mapUnavailable"] boolValue] && !starts);
    storeInt(0xf10df8,5); storeInt(0x9601e0,5);
    // Same size, but the first category now belongs to another row.
    storePointer(0x962228,0x962880);
    choose(@"HOME/FF_ACTION_0"); advance();
    assert(!stage() && pageID()==2 && [[mp valueForKey:@"mapUnavailable"] boolValue] && !starts);
    storePointer(0x962228,0x962800);
    storeInt(testButton(0)+0x260,0);
    choose(@"HOME/FF_ACTION_0"); advance();
    assert(!stage() && pageID()==2 && [[mp valueForKey:@"mapUnavailable"] boolValue] && !starts);
    step(); assert(visible(@"HOME/FF_NOTICE"));
    float position[2];
    assert(fastRead(widget(@"HOME/FF_NOTICE")+0x100,position,sizeof position));
    assert(position[0]==640 && position[1]==625);
    browsing=NO;
    fprintf(stderr,"PASS one panel 91, 14 markers in both directions, filtered list, modes, controls and restoration, no launch\n");

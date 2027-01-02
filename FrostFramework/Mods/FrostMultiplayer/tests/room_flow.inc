static void lobbyClick(NSView<FFCityMod> *mp,int x,int y,int fullX,int fullY) {
    if(getenv("MP_TEST_SELECTOR")) click(mp,fullX,fullY);
    else click(mp,x,y);
}
// Las pruebas de red arrancan en la invitación. El recorrido del selector
// completo se verifica por separado con el panel de escenarios.
static void testInvite(NSView<FFCityMod> *mp,int map) {
    id<MPTesting> tick=(id<MPTesting>)mp;
    [mp setValue:@(map) forKey:@"mapChoice"];
    assert([tick route:@"create"] && [tick route:@"invite"]);
    [tick show:1];
}
#include "contacts.inc"
#include "probe_flow.inc"
#include "native_button.inc"
#include "native_pages.inc"
static void testLobby(NSView<FFCityMod> *mp,NSWindow *window,NSString *dir) {
    NSMutableDictionary *city=memory;
    playable=NO;
    memory=[NSMutableDictionary dictionaryWithContentsOfFile:[dir stringByAppendingPathComponent:@"menu.plist"]];
    assert(memory);
    [mp removeFromSuperview]; mp.hidden=YES;
    FFOverlayView *parent=[[FFOverlayView alloc] initWithFrame:window.contentView.bounds];
    [window.contentView addSubview:parent];
    parent.scene=1; mp.frame=parent.bounds;
    [parent addSubview:mp];
    [(id<MPTesting>)mp menuTick];
    assert([parent hitTest:NSMakePoint(615,309)]==mp);
    assert(![parent hitTest:NSMakePoint(480,309)]);
    testNativeButton(mp,parent);
    render(mp,[dir stringByAppendingPathComponent:@"button.png"].fileSystemRepresentation);
    BOOL full=getenv("MP_TEST_SELECTOR")!=NULL;
    if(full) {
        for(int i=0;i<200 && ![mp valueForKey:@"stories"];i++)
            [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.025]];
        assert([[mp valueForKey:@"art"] count]==8 && [[mp valueForKey:@"stories"] count]==14);
    }
    testPages(mp,parent,dir);
    click(mp,615,291);
    assert([[mp valueForKey:@"useSelector"] boolValue]==full);
    assert(mp.expanded && [[mp valueForKey:@"screen"] isEqual:@"modes"]);
    render(mp,[dir stringByAppendingPathComponent:@"modes.png"].fileSystemRepresentation);
    if(full) {
        [mp setFrameSize:NSMakeSize(1512,949)];
        render(mp,[dir stringByAppendingPathComponent:@"retina.png"].fileSystemRepresentation);
        [mp setFrameSize:parent.bounds.size];
        click(mp,480,301);
        assert(mp.expanded && [[mp valueForKey:@"screen"] isEqual:@"modes"]);
        [(MPWindow *)window setSimulatedPointer:[mp convertPoint:NSMakePoint(250,420) toView:nil]];
        [(id<MPTesting>)mp menuTick];
        assert([[mp valueForKey:@"selectorHover"] intValue]==48);
        if(!NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion)
            assert(fabs([mp.layer animationForKey:@"transition"].duration-.45)<.001);
        render(mp,[dir stringByAppendingPathComponent:@"left.png"].fileSystemRepresentation);
        [(MPWindow *)window setSimulatedPointer:[mp convertPoint:NSMakePoint(710,420) toView:nil]];
        [(id<MPTesting>)mp menuTick];
        assert([[mp valueForKey:@"selectorHover"] intValue]==49);
        [(MPWindow *)window setSimulatedPointer:[mp convertPoint:NSMakePoint(250,420) toView:nil]];
        [(id<MPTesting>)mp menuTick];
        assert([[mp valueForKey:@"selectorHover"] intValue]==48);
        [(MPWindow *)window setSimulatedPointer:[mp convertPoint:NSMakePoint(710,420) toView:nil]];
        [(id<MPTesting>)mp menuTick];
        assert([[mp valueForKey:@"selectorHover"] intValue]==49);
        [(MPWindow *)window setSimulatedPointer:NSZeroPoint];
        render(mp,[dir stringByAppendingPathComponent:@"right.png"].fileSystemRepresentation);
        if(!NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion)
            assert([mp valueForKey:@"snow"]);
        click(mp,480,547); assert(!mp.expanded && ![mp valueForKey:@"snow"]);
        testContacts(mp,dir);
        [mp setValue:@1 forKey:@"mapChoice"];
        click(mp,615,291); assert(mp.expanded);
    }
    click(mp,full?250:480,full?420:245);
    assert([[mp valueForKey:@"probeChoice"] boolValue]);
    lobbyClick(mp,480,440,480,530); click(mp,full?710:480,full?420:350);
    assert(![[mp valueForKey:@"probeChoice"] boolValue] && [[mp valueForKey:@"screen"] isEqual:@"home"]);
    render(mp,[dir stringByAppendingPathComponent:@"home.png"].fileSystemRepresentation);
    lobbyClick(mp,480,328,710,420);
    assert([[mp valueForKey:@"screen"] isEqual:@"guest"]);
    [mp setValue:@"192.168.1.20" forKey:@"addresses"];
    render(mp,[dir stringByAppendingPathComponent:@"join.png"].fileSystemRepresentation);
    lobbyClick(mp,480,440,480,530);
    BOOL endless=getenv("MP_TEST_ENDLESS")!=NULL;
    if(endless) {
        // Both synthetic license checks succeed.
        for(int i=0;i<2;i++) memory[@(0xf30000+0x31*i+0x21).stringValue]=[NSMutableData dataWithLength:16];
    }
    testInvite(mp,endless?14:2);
    assert([[mp valueForKey:@"mapKey"] isEqual:(endless?@"ENDURANCE_715":@"TECHHAVEN")]);
    unsigned variant=endless?atoi(getenv("MP_TEST_ENDLESS"))-1:0;
    unsigned opts=MPWithLevel(variant,1,3);
    if(endless) opts|=MPSettlements|(variant?MPHazards:0);
    else opts=MPWithLevel(opts,2,2);
    if(variant==MPBuilders) opts=MPWithLevel(opts,5,0);
    [mp setValue:@(opts) forKey:@"gameOptions"];
    assert([[mp valueForKey:@"screen"] isEqual:@"host"]);
    [mp setValue:@"192.168.1.20" forKey:@"addresses"];
    render(mp,[dir stringByAppendingPathComponent:@"invite.png"].fileSystemRepresentation);
    if(getenv("MP_TEST_SELECTOR")) click(mp,680,145);
    MPTypeText(mp,@"127.0.0.1"); lobbyClick(mp,325,366,350,407);
    MPNode guest={0};
    strcpy(guest.player,"Valle Azul");
    assert(MPLan(&guest.link,"127.0.0.1",false,MPPort));
    double start=CACurrentMediaTime();
    MPBegin(&guest.session,MPNonce(),0,start);
    roomInit(&guest.room,false,0,start);
    BOOL authorized=NO;
    while(CACurrentMediaTime()-start<10) {
        double now=CACurrentMediaTime();
        assert(MPTick(&guest,now,NULL));
        if(guest.room.phase==Waiting && guest.room.peerPhase==Waiting) {
            assert(!opens && ![(id<MPTesting>)mp canStart] && guest.room.map==(endless?14:2));
            assert(guest.room.options==opts);
            assert(roomAction(&guest.room,now));
        }
        if(!authorized && [(id<MPTesting>)mp canStart]) {
            assert(!opens && [[mp valueForKey:@"peerName"] isEqual:@"Valle Azul"]);
            render(mp,[dir stringByAppendingPathComponent:@"ready.png"].fileSystemRepresentation);
            lobbyClick(mp,480,367,480,424); authorized=YES;
        }
        if(guest.room.phase==Preparing) roomMove(&guest.room,Prepared,now);
        if(guest.room.phase==Countdown && now>=guest.room.startAt) roomMove(&guest.room,Loading,now);
        if(guest.room.phase==Loading && starts) roomMove(&guest.room,Arrived,now);
        if(opens && parent.scene==1) {
            [mp dismiss]; mp.hidden=YES; parent.scene=0; parent.hidden=YES;
            assert(![parent hitTest:NSMakePoint(615,309)]);
        }
        if(starts && !playable) {
            int value=0;
            assert(readFixture(endless?0x9a3314:0x963314,&value,4) && value==3);
            if(!endless) {
                assert(readFixture(0x964314,&value,4) && value==2);
                assert(readFixture(0x965314,&value,4) && value==2);
            }
            if(endless) {
                assert(readFixture(0xf50270,&value,4) && (value&64));
                assert(readFixture(0xf51270,&value,4) && (value&64));
                if(variant==MPBuilders) assert(readFixture(0x9a6314,&value,4) && value==0);
            }
            assert(authorized && guest.room.startAt && fabs(now-guest.room.startAt)<.5);
            memory=city;
            if(endless) {
                memory=[city mutableCopy];
                storePointer(0xa02068,0); storePointer(0xa02080,0x999000);
                memory[@(0x999050).stringValue]=endlessWorld();
            }
            playable=YES;
            mp.hidden=NO; parent.scene=3; parent.hidden=NO;
            // The city view appears before the HUD.
            NSMutableDictionary *readyMemory=memory;
            memory=[readyMemory mutableCopy];
            storePointer(0x800000+54*0x200+0x120,0);
            [mp cityTick];
            assert(![[mp valueForKey:@"citiesReady"] boolValue] && ![[mp valueForKey:@"multiplayerCity"] boolValue]);
            memory=readyMemory;
        }
        if(playable) [mp cityTick];
        if([[mp valueForKey:@"citiesReady"] boolValue] && guest.room.peerPhase==Arrived) break;
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.015]];
    }
    if(!starts) fprintf(stderr,"guest phase=%u peerPhase=%u map=%u authorized=%d opens=%u choices=%u time=%f\n",
        guest.room.phase,guest.room.peerPhase,guest.room.map,authorized,opens,choices,CACurrentMediaTime()-start);
    assert(starts==1 && [[mp valueForKey:@"citiesReady"] boolValue] && guest.room.peerPhase==Arrived);
    assert([[mp valueForKey:@"chatVisible"] boolValue] && !mp.expanded);
    assert([[mp valueForKey:@"multiplayerCity"] boolValue]);
    assert([[mp valueForKey:@"nativeCity"] boolValue] || [mp hitTest:NSMakePoint(22,520)]==mp);
    // A modal panel removes the HUD but the connection and chat stay active.
    NSUInteger beforeChat=[[mp valueForKey:@"history"] count];
    unsigned beforeCalls=calls;
    playable=NO;
    [mp dismiss]; mp.hidden=YES; parent.scene=2; parent.hidden=YES;
    const char message[]="En el mapa";
    assert(MPSend(&guest.link,&guest.session,MPChat,message,sizeof message-1) && MPFlush(&guest.link));
    for(int i=0;i<60 && [[mp valueForKey:@"history"] count]==beforeChat;i++) {
        [(id<MPTesting>)mp menuTick];
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.005]];
    }
    assert([[mp valueForKey:@"history"] count]==beforeChat+1 && [[mp valueForKey:@"citiesReady"] boolValue]);
    assert([[[[mp valueForKey:@"history"] lastObject] string] containsString:@"En el mapa"]);
    parent.scene=0; [(id<MPTesting>)mp menuTick];
    assert(calls==beforeCalls && [[mp valueForKey:@"multiplayerCity"] boolValue]);
    playable=YES; parent.scene=3; parent.hidden=NO; mp.hidden=NO;
    pump(mp);
    assert(calls==beforeCalls && [[mp valueForKey:@"citiesReady"] boolValue] && starts==1);
    puts("PASS hidden city, TCP chat without writes, HUD restored without another launch");
    MPStop(&guest.link);
    if(endless) {
        pump(mp);
        assert(![[mp valueForKey:@"multiplayerCity"] boolValue]);
    }
    mp.hidden=YES;
    if(endless) {
        assert(opens==1 && choices==1 && starts==1);
        printf("PASS endless variant %u, real room options, filtered index, TCP map 14, countdown and custom city\n",variant);
        memory=city; playable=YES; [mp removeFromSuperview]; return;
    }
    /* Segunda vuelta. El invitado recibe el mapa, consiente y cambia la
     * selección en el panel nativo. Debe abortarse sin solicitar inicio. */
    playable=NO;
    memory=[NSMutableDictionary dictionaryWithContentsOfFile:[dir stringByAppendingPathComponent:@"menu.plist"]];
    parent.scene=1;
    [(id<MPTesting>)mp menuTick];
    assert([parent hitTest:NSMakePoint(615,309)]==mp);
    opens=choices=starts=0;
    click(mp,615,291); click(mp,full?710:480,full?420:350); [mp setValue:@3 forKey:@"mapChoice"]; assert([(id<MPTesting>)mp route:@"init"]);
    assert([[mp valueForKey:@"mapKey"] isEqual:@"REFUGEES"]);
    lobbyClick(mp,480,328,710,420);
    MPNode owner={0};
    strcpy(owner.player,"Otra ciudad");
    assert(MPLan(&owner.link,"127.0.0.1",true,MPPort));
    start=CACurrentMediaTime();
    MPBegin(&owner.session,MPNonce(),0,start);
    roomInit(&owner.room,true,2,start);
    if(getenv("MP_TEST_SELECTOR")) click(mp,680,145);
    MPTypeText(mp,@"127.0.0.1"); lobbyClick(mp,460,366,350,407);
    BOOL ready=NO,changed=NO,closed=NO;
    while(CACurrentMediaTime()-start<8) {
        double now=CACurrentMediaTime();
        if(!MPTick(&owner,now,NULL)) { closed=YES; break; }
        if(!ready && [(id<MPTesting>)mp canStart]) {
            assert(!opens && [[mp valueForKey:@"mapKey"] isEqual:(endless?@"ENDURANCE_715":@"TECHHAVEN")]);
            render(mp,[dir stringByAppendingPathComponent:@"guest.png"].fileSystemRepresentation);
            lobbyClick(mp,480,367,480,424); ready=YES;
        }
        if(owner.room.phase==Waiting && owner.room.peerPhase==Accepted) {
            assert(ready && roomAction(&owner.room,now));
        } else if(owner.room.phase==Preparing && owner.room.peerPhase==Preparing) {
            roomMove(&owner.room,Prepared,now);
        }
        if(opens && parent.scene==1) {
            [mp dismiss]; mp.hidden=YES; parent.scene=0; parent.hidden=YES;
        }
        if(!changed && owner.room.peerPhase==Prepared) {
            storeInt(0x9601c0,4); changed=YES;
        }
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.015]];
    }
    assert(changed && closed && !starts);
    MPStop(&owner.link);
    testPlan(mp,window,dir,parent,city);
    [mp removeFromSuperview];
    memory=city;
    puts("PASS guest override, confirmation, abort on changed native selection");
    puts("PASS Lua, menu target, guest/back, 14 maps, TCP lobby, ready, synthetic select/start once, matching cities");
}

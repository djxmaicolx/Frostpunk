static void testPlan(NSView<FFCityMod> *mp,NSWindow *window,NSString *dir,FFOverlayView *parent,NSMutableDictionary *city) {
    (void)window;
    playable=NO;
    memory=[NSMutableDictionary dictionaryWithContentsOfFile:[dir stringByAppendingPathComponent:@"menu.plist"]];
    BOOL hud=getenv("MP_TEST_PAGES")!=NULL;
    NSDictionary *pages=[NSDictionary dictionaryWithContentsOfFile:[dir stringByAppendingPathComponent:@"paths.plist"]];
    if(hud) [memory addEntriesFromDictionary:[NSDictionary dictionaryWithContentsOfFile:[dir stringByAppendingPathComponent:@"widgets.plist"]]];
    void (^choosePage)(NSString *)=^(NSString *name) {
        id<MPTesting> tick=(id<MPTesting>)mp;
        [tick menuTick];
        uintptr_t btn=[pages[[@"FRAME/FFMP_" stringByAppendingString:name]] unsignedLongLongValue];
        int f=0; assert(btn && fastRead(btn+0x270,&f,4) && (f&0x209)==0x209);
        storeInt(btn+0x270,(f^64)|0x30); [tick menuTick];
        storeInt(btn+0x270,(f^64)|0x10); [tick menuTick];
        storeInt(btn+0x270,(f^64)&~0x30);
    };
    parent.hidden=NO; parent.scene=1;
    [(id<MPTesting>)mp menuTick];
    opens=choices=starts=0;
    if(hud) {
        choosePage(@"LOBBY_BUTTON"); finishFade(mp);
        choosePage(@"MODES/FF_ACTION_0"); choosePage(@"HOME/FF_ACTION_1"); choosePage(@"GUEST/FF_ACTION_2");
        assert([[mp valueForKey:@"nativePage"] intValue]==5);
    } else {
        click(mp,615,291); click(mp,getenv("MP_TEST_SELECTOR")?250:480,getenv("MP_TEST_SELECTOR")?420:245);
        lobbyClick(mp,480,328,710,420);
    }
    assert([[mp valueForKey:@"screen"] isEqual:@"guest"]);
    MPNode owner={0};
    strcpy(owner.player,"Valle Azul");
    assert(MPLan(&owner.link,"127.0.0.1",true,MPPort));
    double start=CACurrentMediaTime();
    MPBegin(&owner.session,MPNonce(),0,start);
    roomInit(&owner.room,true,2,start); owner.room.probe=true;
    if(!hud && getenv("MP_TEST_SELECTOR")) click(mp,680,145);
    MPTypeText(mp,@"127.0.0.1");
    if(hud) choosePage(@"BOARD/FF_ROW_10"); else lobbyClick(mp,460,366,350,407);
    BOOL ready=NO,sent=NO,clicked=NO;
    NSDictionary *widgets=[NSDictionary dictionaryWithContentsOfFile:[dir stringByAppendingPathComponent:@"hud_paths.plist"]];
    uintptr_t (^node)(NSString *)=^uintptr_t(NSString *suffix) {
        uintptr_t ptr=[widgets[[@"FRAME/HUD/FFMP_" stringByAppendingString:suffix]] unsignedLongLongValue];
        assert(ptr); return ptr;
    };
    BOOL (^shown)(NSString *)=^BOOL(NSString *suffix) {
        int f=0; assert(fastRead(node(suffix)+0x270,&f,4)); return !!(f&1);
    };
    void (^position)(NSString *,float,float)=^(NSString *suffix,float x,float y) {
        float xy[2]={0};
        assert(shown(suffix) && fastRead(node(suffix)+0x100,xy,8));
        assert(fabs(xy[0]-x)<.01 && fabs(xy[1]-y)<.01);
    };
    void (^chooseHUD)(NSString *)=^(NSString *name) {
        id<MPTesting> tick=(id<MPTesting>)mp;
        [tick updateCityUI];
        uintptr_t btn=[widgets[[@"FRAME/HUD/FFMP_" stringByAppendingString:name]] unsignedLongLongValue];
        int f=0; assert(btn && fastRead(btn+0x270,&f,4) && (f&0x209)==0x209);
        storeInt(btn+0x270,(f^64)|0x30); [tick updateCityUI];
        storeInt(btn+0x270,(f^64)|0x10); [tick updateCityUI];
        storeInt(btn+0x270,(f^64)&~0x30); [tick updateCityUI];
    };
    while(CACurrentMediaTime()-start<10) {
        double now=CACurrentMediaTime();
        assert(MPTick(&owner,now,NULL));
        if(opens && parent.scene==1) {
            if(hud) {
                assert(![[mp valueForKey:@"nativePage"] intValue] && ![[mp valueForKey:@"hiddenMenu"] intValue]);
                fprintf(stderr,"PASS native lobby restored before opening scenario over TCP\n");
            }
            [mp dismiss]; mp.hidden=YES; parent.scene=0; parent.hidden=YES;
        }
        if(starts && !playable) {
            memory=city; playable=YES;
            mp.hidden=NO; parent.scene=3; parent.hidden=NO;
            [(MPWindow *)window setSimulatedPointer:[mp convertPoint:NSMakePoint(480,300) toView:nil]];
        }
        if(playable) [mp cityTick];
        if(!ready && [(id<MPTesting>)mp canStart]) {
            if(hud) choosePage(@"BOARD/FF_ROW_11"); else lobbyClick(mp,480,367,480,424);
            ready=YES;
        }
        if(owner.room.phase==Waiting && owner.room.peerPhase==Accepted) {
            assert(ready && roomAction(&owner.room,now));
        } else if(owner.room.phase==Preparing && owner.room.peerPhase>=Preparing)
            roomMove(&owner.room,Prepared,now);
        else if(owner.room.phase==Countdown && owner.room.startAt && now>=owner.room.startAt)
            roomMove(&owner.room,Loading,now);
        else if(owner.room.phase==Loading && owner.room.peerPhase>=Loading)
            roomMove(&owner.room,Arrived,now);
        else if(owner.room.phase==Arrived && owner.room.peerPhase==Arrived && !sent) {
            MPProbe p={owner.room.token,owner.room.peerToken,{.26f,.12f},1,0,{100,75,60,2,88,36}};
            p.permit=151; p.signal=1;
            MPMapPacket map={.source=p.source,.destination=p.destination,.total=20};
            for(unsigned i=0;i<20;i++) map.points[i]=(MPPoint){50*cos(i*.314),50*sin(i*.314)};
            assert(MPSend(&owner.link,&owner.session,MPMapChunk,&map,sizeof map));
            assert(MPSend(&owner.link,&owner.session,MPObservationPacket,&p,sizeof p));
            sent=YES;
        }
        if(sent && !clicked && [[mp valueForKey:@"showPointer"] boolValue] && owner.observation.remote.visible) {
            assert(!mp.expanded && [[mp valueForKey:@"citiesReady"] boolValue]);
            puts("PASS bidirectional cursor before any guest action");
            if(hud) {
                memory=[city mutableCopy];
                [memory addEntriesFromDictionary:[NSDictionary dictionaryWithContentsOfFile:[dir stringByAppendingPathComponent:@"hud.plist"]]];
                [mp setValue:@0 forKey:@"nextHud"];
                [(id<MPTesting>)mp updateCityUI];
                assert(shown(@"TOOLS/FF_PEER") && shown(@"TOOLS/FF_PIN"));
                assert(!shown(@"TOOLS/FF_ROW_1") && !shown(@"TOOLS/FF_ROW_3"));
                chooseHUD(@"TOOLS/FF_ROW_0");
                [(id<MPTesting>)mp updateCityUI];
                assert(shown(@"CITY") && shown(@"CITY/FF_ROW_7"));
                chooseHUD(@"CITY/FF_ROW_7");
                [(id<MPTesting>)mp updateCityUI];
                assert(!shown(@"TOOLS") && shown(@"PLAN"));
                NSString *first=@"PLAN/FF_PLOT/FF_SITE_0";
                position(first,640+100/.75,288);
                position(@"PLAN/FF_PEER",640+.52/.75,384+.24/.75);
                position(@"PLAN/FF_PIN",640+.52/.75,384+.24/.75);
                assert(shown(@"PLAN/FF_PLOT/FF_SITE_19") && !shown(@"PLAN/FF_PLOT/FF_SITE_20"));
                assert(shown(@"PLAN/FF_PLOT/FF_X_0") && shown(@"PLAN/FF_PLOT/FF_Y_0"));
                [mp setValue:@80 forKey:@"planZoom"];
                [(id<MPTesting>)mp updateCityUI];
                assert(!shown(first));
                [mp setValue:@2 forKey:@"planZoom"];
                [(id<MPTesting>)mp updateCityUI];
                position(first,640+100/.75,288);
                fprintf(stderr,"PASS HUD pointer and pin, native grid, 20 buildings, zoom, clipping and reprojection\n");
                assert([[mp valueForKey:@"nativeCity"] boolValue]);
            } else click(mp,80,107);
            assert(mp.expanded);
            render(mp,[dir stringByAppendingPathComponent:@"plan.png"].fileSystemRepresentation);
            if(hud) chooseHUD(@"PLAN/FF_ROW_1"); else click(mp,750,24);
            click(mp,510,hud?318:321); clicked=YES;
        }
        if(owner.observation.signaled) break;
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.015]];
    }
    assert(owner.observation.pauseRequest==151);
    assert(clicked && owner.observation.signaled && starts==1 && opens==1 && choices==1);
    assert(fabs(owner.observation.pin.x-15)<.01 && fabs(owner.observation.pin.z)<.01);
    if(hud) {
        double deadline=CACurrentMediaTime()+3.05;
        // Seguir enviando mensajes de sesión sin posiciones ni observaciones.
        while(CACurrentMediaTime()<deadline) {
            assert(MPTick(&owner,CACurrentMediaTime(),NULL));
            [mp cityTick];
            [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.015]];
        }
        [(id<MPTesting>)mp updateCityUI];
        assert(shown(@"PLAN") && !shown(@"PLAN/FF_PEER") && !shown(@"PLAN/FF_PIN"));
        assert(!shown(@"PLAN/FF_PLOT/FF_SITE_0") && shown(@"PLAN/FF_PLOT/FF_X_0"));
        fprintf(stderr,"PASS stale buildings, pointer and pin retired while grid remains\n");
        chooseHUD(@"PLAN/FF_ROW_2");
        [(id<MPTesting>)mp updateCityUI];
        assert(!shown(@"PLAN") && shown(@"TOOLS"));
        [(id<MPTesting>)mp hideCityUI]; memory=city;
        fprintf(stderr,"PASS native plan controls, pause request, map signal and return to 3D\n");
    } else click(mp,895,24);
    assert(!mp.expanded);
    MPProbe clock={.source=owner.room.token,.destination=owner.room.peerToken,.speed=2};
    for(int i=0;i<3;i++) {
        clock.paused=i==1;
        assert(MPSend(&owner.link,&owner.session,MPObservationPacket,&clock,sizeof clock) && MPFlush(&owner.link));
        for(int j=0;j<6;j++) { pump(mp); assert(MPTick(&owner,CACurrentMediaTime(),NULL)); }
        assert(speeds==1 && pauses==i);
    }
    puts("PASS guest speed, pause and resume follow host");
    pauses=0;
    assert(owner.observation.remote.buildPermit);
    parent.scene=0; parent.hidden=YES; mp.hidden=YES; playable=NO;
    storeInt(0xb80030,1);
    [(id<MPTesting>)mp menuTick];
    assert(laws==1 && MPTick(&owner,CACurrentMediaTime(),NULL));
    for(int j=0;j<20 && !owner.observation.held;j++) {
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.01]];
        assert(MPTick(&owner,CACurrentMediaTime(),NULL));
    }
    assert(owner.observation.held && !owner.observation.remote.buildPermit);
    parent.scene=3; parent.hidden=NO; mp.hidden=NO; playable=YES;
    for(int j=0;j<5;j++) { pump(mp); assert(MPTick(&owner,CACurrentMediaTime(),NULL)); }
    assert(!owner.observation.held && owner.observation.remote.buildPermit);
    MPBuild b={owner.room.token,owner.room.peerToken,owner.observation.remote.buildPermit,1,0,{{91},11,0,19,0}};
    for(int id=1;id<=3;id++) {
        b.serial=id; b.permit=owner.observation.remote.buildPermit;
        if(id==3) b.item.guid[0]=92;
        owner.works.sent[id]=b; owner.works.outgoing=id; owner.works.deadline[id]=CACurrentMediaTime()+6;
        assert(MPSend(&owner.link,&owner.session,MPConstruction,&b,sizeof b) && MPFlush(&owner.link));
        for(int i=0;i<8;i++) { pump(mp); assert(MPTick(&owner,CACurrentMediaTime(),NULL)); }
        assert(builds==1 && owner.works.confirmed==id && !owner.works.incoming);
        assert(owner.works.diverged==(id==3));
        if(id==1) {
            assert(!owner.works.sentSites[id].remoteDone);
            storeInt(0xb122f4,-1);
            for(int j=0;j<7;j++) { pump(mp); assert(MPTick(&owner,CACurrentMediaTime(),NULL)); }
            assert(owner.works.sentSites[id].remoteDone && builds==1);
            puts("PASS placement and later completion, single charge, no echo");
        }
    }
    puts("PASS guest 3D flow, optional map, hidden scene, guest law lock, placement, deduplication, rejection");
    uint64_t tokens[]={owner.room.token,owner.room.peerToken};
    assert(MPSend(&owner.link,&owner.session,MPEnd,tokens,sizeof tokens) && MPFlush(&owner.link));
    pump(mp); pump(mp);
    assert(![[mp valueForKey:@"citiesReady"] boolValue]);
    MPStop(&owner.link);
    storeInt(0xb122e0,3); storeInt(0xb122f4,3);
    opens=choices=starts=0; playable=NO;
    memory=[NSMutableDictionary dictionaryWithContentsOfFile:[dir stringByAppendingPathComponent:@"menu.plist"]];
    parent.hidden=NO; parent.scene=1;
    [(id<MPTesting>)mp menuTick];
    /* Anfitrión real del mod, invitado de red y ciudad de prueba. */
    click(mp,615,291); click(mp,getenv("MP_TEST_SELECTOR")?250:480,getenv("MP_TEST_SELECTOR")?420:245); testInvite(mp,2); if(getenv("MP_TEST_SELECTOR")) click(mp,680,145);
    MPTypeText(mp,@"127.0.0.1"); lobbyClick(mp,325,366,350,407);
    MPNode peer={0};
    strcpy(peer.player,"Valle Azul");
    assert(MPLan(&peer.link,"127.0.0.1",false,MPPort));
    start=CACurrentMediaTime();
    MPBegin(&peer.session,MPNonce(),0,start);
    roomInit(&peer.room,false,0,start); peer.room.probe=true;
    ready=NO;
    BOOL waited=NO;
    while(CACurrentMediaTime()-start<10) {
        double now=CACurrentMediaTime();
        assert(MPTick(&peer,now,NULL));
        if(peer.room.phase==Waiting && peer.room.peerPhase==Waiting) assert(roomAction(&peer.room,now));
        if(!ready && [(id<MPTesting>)mp canStart]) { lobbyClick(mp,480,367,480,424); ready=YES; }
        if(peer.room.phase==Preparing) roomMove(&peer.room,Prepared,now);
        if(peer.room.phase==Countdown && now>=peer.room.startAt) roomMove(&peer.room,Loading,now);
        if(peer.room.phase==Loading && peer.room.peerPhase==Arrived) {
            assert(![[mp valueForKey:@"citiesReady"] boolValue] && !mp.expanded);
            assert([[mp valueForKey:@"probeStatus"] isEqual:@"Esperando al compañero…"]);
            waited=YES;
            roomMove(&peer.room,Arrived,now);
        }
        if(opens && parent.scene==1) {
            [mp dismiss]; mp.hidden=YES; parent.scene=0; parent.hidden=YES;
        }
        if(starts && !playable) {
            memory=city; playable=YES;
            mp.hidden=NO; parent.scene=3; parent.hidden=NO;
            [(MPWindow *)window setSimulatedPointer:[mp convertPoint:NSMakePoint(480,300) toView:nil]];
        }
        if(playable) [mp cityTick];
        if(peer.observation.received && peer.observation.available) break;
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.015]];
    }
    assert(waited && !mp.expanded && [[mp valueForKey:@"citiesReady"] boolValue]);
    assert(starts==1 && peer.observation.count==2 && peer.observation.buildings[1].z==25);
    assert(peer.observation.received && peer.observation.remote.visible && !peer.session.hasStock);
    MPProbe pulse={peer.room.token,peer.room.peerToken,{.25f,.5f},1,1,{0}};
    assert(MPSend(&peer.link,&peer.session,MPObservationPacket,&pulse,sizeof pulse));
    assert(MPTick(&peer,CACurrentMediaTime(),NULL));
    // A heartbeat stays fresh for 1.6 seconds. Wait for the response
    // without adding 60 test frames after receiving it.
    double until=CACurrentMediaTime()+1.5;
    do {
        [mp cityTick];
        if([[mp valueForKey:@"showPointer"] boolValue] && [[mp valueForKey:@"showPin"] boolValue]) break;
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.005]];
    } while(CACurrentMediaTime()<until);
    assert([[mp valueForKey:@"showPointer"] boolValue] && [[mp valueForKey:@"showPin"] boolValue]);
    puts("PASS host waits then enters 3D with remote cursor, no MP click");
    pulse.point.x=6;
    assert(MPSend(&peer.link,&peer.session,MPObservationPacket,&pulse,sizeof pulse));
    assert(MPTick(&peer,CACurrentMediaTime(),NULL)); pump(mp); pump(mp);
    assert([[mp valueForKey:@"pointerAtEdge"] boolValue]);
    pulse.point.x=.25;
    assert(MPSend(&peer.link,&peer.session,MPObservationPacket,&pulse,sizeof pulse));
    assert(MPTick(&peer,CACurrentMediaTime(),NULL)); pump(mp); pump(mp);
    assert(![[mp valueForKey:@"pointerAtEdge"] boolValue] && [[mp valueForKey:@"showPointer"] boolValue]);
    assert([mp hitTest:NSMakePoint(22,490)]==mp && ![[mp valueForKey:@"pauseAllowed"] boolValue]);
    render(mp,[dir stringByAppendingPathComponent:@"host.png"].fileSystemRepresentation);
    assert(!peer.observation.remote.permit && !pauses);
    pulse.permit=99;
    assert(MPSend(&peer.link,&peer.session,MPObservationPacket,&pulse,sizeof pulse));
    assert(MPTick(&peer,CACurrentMediaTime(),NULL));
    pump(mp); pump(mp);
    assert(!pauses);
    click(mp,80,107); assert(!mp.expanded && [[mp valueForKey:@"pauseAllowed"] boolValue]);
    for(int i=0;i<5;i++) { pump(mp); assert(MPTick(&peer,CACurrentMediaTime(),NULL)); }
    assert(peer.observation.remote.permit);
    pulse.permit=peer.observation.remote.permit;
    storeInt(0xb70048,1);
    assert(MPSend(&peer.link,&peer.session,MPObservationPacket,&pulse,sizeof pulse));
    assert(MPTick(&peer,CACurrentMediaTime(),NULL)); pump(mp); pump(mp);
    assert(!pauses);
    storeInt(0xb70048,0);
    [mp setValue:@0 forKey:@"pauseCooldown"];
    for(int i=0;i<5;i++) { pump(mp); assert(MPTick(&peer,CACurrentMediaTime(),NULL)); }
    assert(peer.observation.remote.permit && pulse.permit!=peer.observation.remote.permit);
    assert(MPSend(&peer.link,&peer.session,MPObservationPacket,&pulse,sizeof pulse));
    assert(MPTick(&peer,CACurrentMediaTime(),NULL)); pump(mp); pump(mp); assert(!pauses);
    pulse.permit=peer.observation.remote.permit;
    for(int i=0;i<2;i++) {
        assert(MPSend(&peer.link,&peer.session,MPObservationPacket,&pulse,sizeof pulse));
        assert(MPTick(&peer,CACurrentMediaTime(),NULL)); pump(mp); pump(mp);
    }
    assert(pauses==1 && [receipt[@"verified"] boolValue]);
    assert(MPTick(&peer,CACurrentMediaTime(),NULL) && peer.observation.remote.paused);
    puts("PASS pause denied by default, restricted, stale, allowed once and confirmed");
    pulse.permit=0; pulse.buildPermit=524;
    assert(MPSend(&peer.link,&peer.session,MPObservationPacket,&pulse,sizeof pulse) && MPFlush(&peer.link));
    pump(mp);
    storeInt(0xb80030,1); storeInt(0xb122e0,4);
    for(int i=0;i<6;i++) { pump(mp); assert(MPTick(&peer,CACurrentMediaTime(),NULL)); }
    assert(laws==1 && peer.works.waiting==1 && peer.works.queue[0].item.guid[0]==91);
    MPBuild ack=peer.works.queue[0];
    ack.result=MPPlaced; ack.source=peer.room.token; ack.destination=peer.room.peerToken;
    assert(MPSend(&peer.link,&peer.session,MPConstruction,&ack,sizeof ack) && MPFlush(&peer.link));
    pump(mp);
    assert([[mp valueForKey:@"citiesReady"] boolValue]);
    storeInt(0xb122f4,-1);
    for(int j=0;j<5;j++) pump(mp);
    assert([[mp valueForKey:@"probeStatus"] containsString:@"Falta el otro Mac"]);
    assert(MPSend(&peer.link,&peer.session,MPWorkFinished,&ack,sizeof ack) && MPFlush(&peer.link));
    for(int j=0;j<5;j++) pump(mp);
    assert([[mp valueForKey:@"probeStatus"] containsString:@"terminada en ambos"]);
    puts("PASS host waits for independent remote construction completion");
    // Segundo solar mientras la otra ciudad permanece oculta.
    peer.holding=true; peer.session.nextPulse=0;
    assert(MPTick(&peer,CACurrentMediaTime(),NULL) && MPFlush(&peer.link));
    pump(mp);
    storeInt(0xb122e0,5); storeInt(0xb122f4,4);
    for(int j=0;j<6;j++) { pump(mp); assert(MPTick(&peer,CACurrentMediaTime(),NULL)); }
    assert(peer.works.incoming==1 && [[mp valueForKey:@"probeStatus"] containsString:@"En cola"]);
    peer.holding=false; pulse.buildPermit=525;
    assert(MPSend(&peer.link,&peer.session,MPObservationPacket,&pulse,sizeof pulse) && MPFlush(&peer.link));
    for(int j=0;j<8;j++) { pump(mp); assert(MPTick(&peer,CACurrentMediaTime(),NULL)); }
    assert(peer.works.incoming==2 && peer.works.queue[1].permit==525 && peer.works.queue[1].item.x==31);
    assert([[mp valueForKey:@"showPointer"] boolValue]);
    puts("PASS second site held, fresh permit on resume, cursor restored, exactly one send");
    storeInt(0xb80030,0);
    uint64_t end=123;
    memory[@(0x200058).stringValue]=[NSData dataWithBytes:&end length:8];
    pump(mp);
    assert(![[mp valueForKey:@"citiesReady"] boolValue]);
    MPStop(&peer.link); mp.hidden=YES;
    puts("PASS host starts once, sends building positions and resources, projects guest signal, no trade");
}

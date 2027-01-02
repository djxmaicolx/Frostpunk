- (BOOL)route:(NSString *)action {
    unsigned choice=mapChoice ?: 1;
    NSArray *out=MPMenuLua(screen ?: @"home",action,choice);
    NSArray *titles=[out[4] componentsSeparatedByString:@"|"];
    if(!out || titles.count!=3 || [out[1] unsignedIntValue]!=choice ||
       ([action isEqual:@"connected"] && ![out[0] isEqual:@"room"]) ||
       (choice>6 && ![out[2] isEqual:@(MPEndurance[choice-7].key)])) {
        fprintf(stderr,"[FFMP] LUA_MENU_UNAVAILABLE\n"); return NO;
    }
    screen=out[0]; mapChoice=choice; mapKey=out[2]; labels=titles;
    mapTitle=MPMapTitle(out[3],mapChoice,gameOptions);
    selectorHover=0;
    if(useSelector && self.expanded) [self fadeMenu:.32];
    self.needsDisplay=YES;
    return YES;
}
- (void)viewDidMoveToWindow {
    [super viewDidMoveToWindow];
    if(!self.window) {
        [self clearMenuFade];
        [self endInvitations]; [self stopSnow];
        if(menuTicker) {
            dispatch_source_cancel(menuTicker); menuTicker=nil;
            MPDetach();
            MPStop(&local.link);
        }
        return;
    }
    if(menuTicker || ![NSStringFromClass(self.superview.class) isEqual:@"FFOverlayView"]) return;
    if(!MPAttach(self)) {
        fprintf(stderr,"[FFMP] MENU_INPUT_UNAVAILABLE\n"); return;
    }
    fprintf(stderr,"[FFMP] MENU_ATTACHED\n");
    menuTicker=dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER,0,0,dispatch_get_main_queue());
    __weak FMPOverlay *weak=self;
    dispatch_source_set_timer(menuTicker,dispatch_time(DISPATCH_TIME_NOW,100*NSEC_PER_MSEC),
                              100*NSEC_PER_MSEC,12*NSEC_PER_MSEC);
    dispatch_source_set_event_handler(menuTicker,^{ @autoreleasepool { [weak menuTick]; } });
    dispatch_resume(menuTicker);
}
- (void)failRoom:(const char *)code {
    fprintf(stderr,"[FrostMultiplayer] ROOM_STOP reason=%s\n",code);
    NSString *reason=@"Sala cerrada. Revisad el escenario, la conexión y el registro.";
    if(!strcmp(code,"PEER_TIMEOUT")) reason=@"Sin respuesta. El anfitrión debe mantener la sala abierta al invitar.";
    else if(!strcmp(code,"DLC_RIFTS")) reason=@"Falta la expansión Fosas en este Mac.";
    else if(!strcmp(code,"DLC_AUTUMN")) reason=@"Falta la expansión El último otoño en este Mac.";
    else if(!strcmp(code,"DLC_EDGE")) reason=@"Falta la expansión Al límite en este Mac.";
    else if(!strcmp(code,"CITY_BAR_TIMEOUT")) reason=@"No se pudo leer la ciudad a tiempo.";
    [self stop:reason];
    if(menuActive) {
        useSelector=art.count==8;
        if(![screen isEqual:@"room"] || ![self route:@"back"]) {
            screen=@"home"; if(![self route:@"init"]) return;
        }
        [self show:Lobby];
    }
}
- (void)prepareScenario:(double)now {
    MPRoom *r=&local.room;
    if(!self.window.isKeyWindow) { [self failRoom:"FOCUS_LOST"]; return; }
    if(r->map>6) {
        if(!launchStep) {
            if(!MPOpenMenuPanel(97)) { [self failRoom:"ENDLESS_OPEN_BLOCKED"]; return; }
            launchStep=1; nextStep=now+.75; return;
        }
        if(now<nextStep) return;
        uintptr_t panel=0,mode=0,entry=0;
        if(!MPPanelOf(launchStep==1?97:98,&panel)) {
            if(r->phase!=Preparing) [self failRoom:"ENDLESS_CLOSED"];
            return;
        }
        if(!MPEndlessEntry(r->map,r->options&3,&mode,&entry) || strcmp(mapKey.UTF8String,MPEndurance[r->map-7].key)) {
            [self failRoom:"ENDLESS_MAP_OR_DLC"]; return;
        }
        bool settlements=false;
        if(!r->probe && (r->options&MPSettlements) && (!MPParameters(mode,&settlements) || !settlements)) {
            [self failRoom:"ENDLESS_SETTLEMENTS_UNAVAILABLE"]; return;
        }
        if(launchStep==1) {
            if(!MPChooseEndlessMode(panel,mode)) { [self failRoom:"ENDLESS_MODE_UNAVAILABLE"]; return; }
            launchStep=2; nextStep=now+.8; return;
        }
        if(!MPEndlessSelection(panel,mode,entry,launchStep==2)) { [self failRoom:"ENDLESS_CHANGED"]; return; }
        if(launchStep==2) { launchStep=3; nextStep=now+.6; return; }
        MPClick start=MPEndlessStart();
        if(!start || services->guard(YES)) { [self failRoom:"ENDLESS_BLOCKED"]; return; }
        if(!MPDifficulty(panel,mode,r,launchStep==3)) { [self failRoom:"ENDLESS_OPTIONS_CHANGED"]; return; }
        if(launchStep==3) {
            launchStep=4; roomMove(r,Prepared,now);
            fprintf(stderr,"[FFMP] ENDLESS_PREPARED map=%u\n",r->map); return;
        }
        if(r->phase!=Countdown || !r->startAt || now<r->startAt) return;
        if(now-r->startAt>.6) { [self failRoom:"ENDLESS_TIMEOUT"]; return; }
        roomMove(r,Loading,now); local.session.deadline=now+300;
        start((void *)panel,NULL); return;
    }
    if(!launchStep) {
        if(!MPOpenScenarios()) { [self failRoom:"OPEN_BLOCKED"]; return; }
        launchStep=1; nextStep=now+.65;
        fprintf(stderr,"[FrostMultiplayer] SCENARIOS_OPEN_REQUEST\n"); return;
    }
    if(now<nextStep) return;
    MPScenario scenario={0};
    if(!MPScenarioFind(mapKey.UTF8String,&scenario)) {
        if(r->phase!=Preparing) [self failRoom:"SCENARIO_CHANGED"];
        return;
    }
    if(launchStep==1) {
        if(!MPSelectScenario(scenario)) { [self failRoom:"SELECTION_OR_DLC_BLOCKED"]; return; }
        fprintf(stderr,"[FrostMultiplayer] SELECT_REQUEST map=%u\n",r->map);
        launchStep=2; nextStep=now+.8; return;
    }
    if(scenario.state!=1 || scenario.index!=scenario.selected) {
        if(r->phase!=Preparing) [self failRoom:"SELECTION_CHANGED"];
        return;
    }
    if(!MPDifficulty(scenario.panel,0,r,launchStep==2)) { [self failRoom:"STORY_OPTIONS_CHANGED"]; return; }
    if(launchStep==2) {
        if(!MPStartCallback() || services->guard(YES) || !MPHasContent(scenario.entry)) {
            [self failRoom:"START_UNAVAILABLE"]; return;
        }
        launchStep=3; roomMove(r,Prepared,now);
        fprintf(stderr,"[FrostMultiplayer] SCENARIO_PREPARED map=%u\n",r->map);
        return;
    }
    if(r->phase!=Countdown || !r->startAt || now<r->startAt) return;
    MPClick start=MPStartCallback();
    if(!start || services->guard(YES) || !MPHasContent(scenario.entry) || now-r->startAt>.6) {
        [self failRoom:"START_BLOCKED"]; return;
    }
    roomMove(r,Loading,now); local.session.deadline=now+300;
    fprintf(stderr,"[FrostMultiplayer] START_REQUEST map=%u\n",r->map);
    start((void *)scenario.panel,NULL);
}
- (BOOL)checkWorld:(double)now {
    bool ended=false;
    uintptr_t controller=MPActiveController(&anchor,&ended);
    if(ended) { [self stop:@"Partida finalizada."]; return NO; }
    if(!local.room.host && now>=lawNotice-.9 && MPCloseLawBook(controller)) {
        lawNotice=now+1;
        fprintf(stderr,"[FrostMultiplayer] HOST_ONLY_LAWS\n");
    }
    return YES;
}
- (void)holdWorld:(double)now {
    pausePermit=pendingPause=0; nextRead=0;
    MPStockSuspend(&local.mirror);
    if(!local.holding) {
        local.holding=true; local.session.nextPulse=0;
        fprintf(stderr,"[FFMP] CITY_HOLD pending=%u incoming=%u\n",local.works.pending,local.works.waiting);
    }
    if(!MPTick(&local,now,NULL) || !MPFlush(&local.link) || local.works.ended) [self stop:@"Sesión finalizada."];
    else if(local.room.probe) local.observation.pauseRequest=0;
    else [self receiveMessages];
}
/* El motor arbitra foco y pulsación. Un cambio de selección del botón
 * biestable abre el selector al soltar. Una lectura inicial nunca lo abre. */
- (BOOL)ownsMenuScreen {
    return pickerStage || (menuActive && (nativePage || nativeInk || menuCurtain || self.expanded));
}
- (void)observeMenuButton {
    if(hiddenMenu) {
        nativeBaseline=NO;
        if(!nativePage && menuActive) MPScreen(false,&hiddenMenu);
        return;
    }
    uint32_t flags=0;
    BOOL found=menuActive && MPNativeButton(&flags);
    if(found!=nativeButton) {
        nativeButton=found; nativeBaseline=NO; armed=0; hover=NO;
        self.needsDisplay=YES;
        if(found) fprintf(stderr,"[FFMP] NATIVE_BUTTON_READY\n");
        else if(menuActive) fprintf(stderr,"[FFMP] NATIVE_BUTTON_UNAVAILABLE\n");
    }
    if(!found || nativePage || nativeInk || menuCurtain || self.expanded || !self.window.isKeyWindow || local.room.phase) {
        nativeBaseline=NO; return;
    }
    if(flags&0x20) return;
    BOOL toggled=(flags&0x40)!=0;
    BOOL changed=nativeBaseline && toggled!=nativeSelected;
    nativeSelected=toggled; nativeBaseline=YES;
    if(changed && (flags&0x90)) {
        [self menuPress:MenuButton];
    }
}
- (void)menuTick {
    if(!self.window || !self.superview) return;
    int scene=[(id<MPFrameworkView>)self.superview scene];
    BOOL onMenu=scene==1 && !self.superview.hidden;
    if(onMenu!=menuActive || (onMenu && self.hidden)) {
        menuActive=onMenu; armed=0; hover=NO;
        [self.layer removeAnimationForKey:@"transition"];
        self.layer.contents=nil; self.needsDisplay=YES;
        if(onMenu) {
            [super setHidden:NO]; self.needsDisplay=YES;
            /* Un fallo de Lua no debe ocultar el acceso. El clic reintenta
             * la inicialización sin abrir una conexión ni tocar la partida. */
            if(!labels) [self route:@"init"];
            [self prepareSelector];
            fprintf(stderr,"[FFMP] MENU_VISIBLE lua=%s\n",labels?"READY":"UNAVAILABLE");
        } else if(scene!=3) [super setHidden:YES];
    }
    if(pickerStage) { [self tickVanilla]; return; }
    if(nativePage && !menuActive) nativeOrphan=YES;
    [self observeMenuButton];
    if(nativeInk || menuCurtain) [self tickMenuFade:CACurrentMediaTime()];
    [self tickNativePage];
    if(receiver.remove) {
        if(menuActive && (nativePage==NGuest || page==Setup)) [self inboxTick:CACurrentMediaTime()];
        else [self endInvitations];
    }
    if(menuActive && !self.expanded && !nativeButton && !nativePage) {
        NSPoint p=[self convertPoint:self.window.mouseLocationOutsideOfEventStream fromView:nil];
        BOOL hot=NSPointInRect(p,self.menuButton);
        if(hot!=hover) { [self fadeMenu:.22]; hover=hot; self.needsDisplay=YES; }
    } else if(menuActive && !nativePage && self.expanded && useSelector) {
        int tag=[self selectorTarget:[self convertPoint:self.window.mouseLocationOutsideOfEventStream fromView:nil]];
        if(tag!=selectorHover) { [self fadeMenu:tag>0?.45:.75]; selectorHover=tag; self.needsDisplay=YES; }
    }
    MPRoom *r=&local.room;
    if(!r->phase) return;
    if(!r->probe && r->phase==Arrived) {
        // The menu timer stays active when the framework removes the HUD.
        if(menuActive) [self stop:@"Vuelta al menú."];
        else if(scene!=3 || self.hidden || self.superview.hidden || !self.window.isKeyWindow ||
                !services->inCity()) [self holdWorld:CACurrentMediaTime()];
        return;
    }
    if(scene==3) {
        if(!r->probe && r->phase==Loading && (self.hidden || self.superview.hidden || !services->inCity())) {
            double at=CACurrentMediaTime();
            if(at>=r->expires) [self failRoom:"ROOM_TIMEOUT"];
            else if(!MPTick(&local,at,NULL)) [self failRoom:"LINK_FAILED"];
            return;
        }
        if(r->probe && (r->phase==Loading || r->phase==Arrived) && !self.hidden &&
           !self.superview.hidden && services->inCity()) [self cityTick];
        else if(r->probe && r->phase==Arrived && [self checkWorld:CACurrentMediaTime()])
            [self holdWorld:CACurrentMediaTime()];
        return;
    }
    double now=CACurrentMediaTime();
    if(r->probe && r->phase==Arrived) {
        if(menuActive) [self stop:@"Vuelta al menú."];
        else if([self checkWorld:now]) [self holdWorld:now];
        return;
    }
    if(r->phase<Preparing && !menuActive) { [self failRoom:"LEFT_MENU"]; return; }
    if(r->phase!=Arrived && now>=r->expires) { [self failRoom:"ROOM_TIMEOUT"]; return; }
    if(outgoingInvite) {
        if([self invitationDeclined] || now>=local.session.deadline) {
            BOOL expired=now>=local.session.deadline;
            [self stop:expired?@"La invitación ha caducado.":@"Tu compañero ha rechazado la invitación."];
            useSelector=art.count==8; screen=@"home";
            if([self route:@"init"]) [self show:Lobby];
            return;
        }
        [self sendInvite:now];
    }
    BOOL connected=local.session.connected;
    unsigned remote=r->peerPhase;
    if(!MPTick(&local,now,NULL)) {
        [self failRoom:local.event && !strcmp(local.event,"TIMEOUT")?"PEER_TIMEOUT":"LINK_FAILED"];
        return;
    }
    if(expectedRoom && r->peerToken && (r->peerToken!=expectedRoom || r->map!=mapChoice || r->options!=gameOptions)) {
        [self failRoom:"INVITE_CHANGED"]; return;
    }
    if(!local.session.connected) return;
    if(!connected) {
        if(outgoingInvite) [self endInvitations];
        local.event=NULL;
        peerName=MPName(local.session.name,@"Compañero");
        if([peerName isEqual:player]) peerName=[peerName stringByAppendingString:@" · 2"];
        if(![self route:@"connected"]) { [self failRoom:"MAP_UNAVAILABLE"]; return; }
        fprintf(stderr,"[FrostMultiplayer] LOBBY_CONNECTED\n");
    }
    if(r->map && (r->map!=mapChoice || r->options!=gameOptions)) {
        mapChoice=r->map; gameOptions=r->options;
        if(![self route:@"init"]) { [self failRoom:"MAP_UNAVAILABLE"]; return; }
    }
    if(!r->probe && r->map && !r->contentChecked) {
        const char *missing=MPMissingExpansion(r->map,r->options);
        if(missing) { [self failRoom:missing]; return; }
        r->contentChecked=true;
    }
    if(remote!=r->peerPhase || !connected) self.needsDisplay=YES;
    if(r->phase>=Preparing && r->phase<Loading) {
        // La confirmación remota puede llegar después de tickNativePage.
        // Restaurar el menú mientras el panel 88 aún pertenece al controlador.
        if(!launchStep && nativePage==NBoard) {
            if(![self leaveNative]) return;
            [self dismiss];
        }
        [self prepareScenario:now];
    }
    if(r->phase==Loading && menuActive) [self failRoom:"BACK_TO_MENU"];
}
- (BOOL)enterCity:(double)now {
    MPRoom *r=&local.room;
    if(r->phase==Loading) {
        if(!r->probe && (now>=r->expires || (r->barDeadline && now>=r->barDeadline))) {
            [self failRoom:"CITY_BAR_TIMEOUT"]; return NO;
        }
        FFTrainerSnapshot first={0};
        const char *error=MPSnapshot(&first,NO);
        if(!r->probe && error && (!strcmp(error,"RESOURCE_BAR_NOT_READY") ||
           !strcmp(error,"NO_VISIBLE_RESOURCES") || !strcmp(error,"CITY_UI_NOT_READY") ||
           !strcmp(error,"SCENARIO_NOT_READY") || !strcmp(error,"CITY_NOT_PLAYABLE") ||
           !strcmp(error,"ECONOMY_NOT_READY") || !strcmp(error,"CITY_INACTIVE"))) {
            // A scene may appear before the HUD. Maintain the connection
            // without enabling writes or announcing balances.
            if(!r->barDeadline) {
                r->barDeadline=now+15;
                fprintf(stderr,"[FFMP] CITY_WAIT reason=%s\n",error);
            }
            if(!MPTick(&local,now,NULL) || !MPFlush(&local.link)) [self failRoom:"LINK_FAILED"];
            return NO;
        }
        if(error || !mapKey || strcasecmp(first.scenarioName,mapKey.UTF8String)) {
            [self failRoom:"CITY_MISMATCH"]; return NO;
        }
        anchor=first;
        roomMove(r,Arrived,now);
        if(r->probe && menuTicker)
            dispatch_source_set_timer(menuTicker,dispatch_time(DISPATCH_TIME_NOW,33*NSEC_PER_MSEC),
                                      33*NSEC_PER_MSEC,3*NSEC_PER_MSEC);
        local.session.deadline=now+300;
        if(!r->probe) { local.context=&anchor; local.apply=MPApplyCity; }
        chatVisible=!r->probe; nextRead=0;
        [self notice:r->probe?@"Esperando al compañero…":@"Esperando la otra ciudad…" code:"CITY_MATCHED"];
    }
    if(r->phase!=Arrived || (r->peerPhase!=Arrived && now>=r->expires)) {
        [self failRoom:"CITY_NOT_EXPECTED"]; return NO;
    }
    if(!citiesReady && r->peerPhase==Arrived) {
        if(r->probe) {
            citiesReady=YES; local.session.deadline=now+45;
            local.readOnly=r->host || !MPResolve();
            fprintf(stderr,"[FFMP] HOST_STOCK_ROLE role=%s writable=%d\n",
                    r->host?"authority":"guest",!local.readOnly);
            // Al llegar el segundo, devolver el foco al 3D sin otro clic.
            if(page==Disconnect) [self dismiss];
            nextProbe=nextBuildings=nextMap=nextUIRead=0;
            [self notice:@"Una ciudad · Recursos del anfitrión" code:"WORLD_READY auto=1"];
            return YES;
        }
        local.readOnly=!MPResolve(); citiesReady=YES;
        local.session.deadline=now+60;
        [self notice:local.readOnly?@"Conectado · solo lectura":@"Las dos ciudades están listas." code:"BOTH_CITIES_READY"];
    }
    return YES;
}

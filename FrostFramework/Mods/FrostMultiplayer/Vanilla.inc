/* Únicamente estado lógico entre fotogramas. No guardar paneles ni widgets. */
- (void)pickerStep:(int)stage {
    MPListening=MPQueuedClick=0;
    pickerStage=stage; pickerClosing=NO;
    pickerDeadline=CACurrentMediaTime()+8;
    if(stage==VReady) MPListening=pickerPanel;
}
- (void)beginVanilla {
    if(pickerStage || local.link.mode || local.room.phase || ![self leaveNative]) return;
    pickerArt=useSelector;
    [self dismiss];
    pickerConfirm=pickerFailed=mapUnavailable=NO;
    pickerPanel=pickerBound=pickerState=pickerMask=0;
    if(mapChoice>6) pickerVariant=gameOptions&3;
    if(menuTicker) dispatch_source_set_timer(menuTicker,DISPATCH_TIME_NOW,33*NSEC_PER_MSEC,4*NSEC_PER_MSEC);
    [self pickerStep:VOpen];
}
- (void)pickerError:(const char *)why {
    fprintf(stderr,"[FFMP] VANILLA_FAILED %s stage=%d panel=%d map=%u\n",why,pickerStage,pickerPanel,mapChoice);
    pickerFailed=YES; pickerConfirm=NO;
    [self pickerStep:VExit];
}
- (void)finishVanilla {
    [self pickerStep:0];
    if(menuTicker) dispatch_source_set_timer(menuTicker,DISPATCH_TIME_NOW,100*NSEC_PER_MSEC,12*NSEC_PER_MSEC);
    if(![self route:pickerConfirm?@"invite":@"back"]) return;
    if(nativeFlow) [self nativeGo:pickerConfirm?NHost:NHome];
    else { useSelector=pickerArt; [self show:pickerConfirm?Setup:Lobby]; }
    mapUnavailable=pickerFailed;
    if(pickerFailed) status=@"Selector no disponible. Revisa otros mods de campaña.";
    self.needsDisplay=YES;
}
- (unsigned)pickerProfile {
    return mapChoice<=6?mapChoice-1:6+(mapChoice-7)*3+(gameOptions&3);
}
- (void)pickerMap:(unsigned)choice variant:(unsigned)variant {
    mapChoice=choice;
    if(choice>6) pickerVariant=variant;
    gameOptions=choice<=6?0:variant;
    if(![self route:@"init"]) { [self pickerError:"lua"]; return; }
    [self pickerStep:VSelect];
}
- (void)tickVanilla {
    if(!NSThread.isMainThread || services->guard(YES)) { MPQueuedClick=0; return; }
    if(!self.window.isKeyWindow) MPQueuedClick=0;
    uintptr_t panel=0,mode=0,entry=0;
    FFMenuSnapshot menu;
    MPPanelAPI api;
    bool endless=mapChoice>6;
    unsigned variant=gameOptions&3;
    if(pickerStage==VExit) {
        // Mantener desviado Comenzar hasta que el controlador haya salido de la pila.
        if(pickerPanel && MPPanel(&panel)) {
            if(pickerClosing || !MPPanelMethods(&api)) return;
            pickerClosing=YES;
            api.close((void *)panel,false);
            return;
        }
        if(!MPMain(&menu)) return;
        if(pickerBound) {
            if(!MPGetPanel(91,&panel,false) || !MPPanelMethods(&api)) return;
            if(!MPDrawMap(panel,0,0,false,0)) {
                fprintf(stderr,"[FFMP] VANILLA_RESTORE_FAILED\n");
                pickerFailed=YES; pickerConfirm=NO;
            }
            if(!MPPanelBindings(panel,&api,&pickerBound,false)) return;
        }
        if(!menuActive) return;
        pickerPanel=0;
        [self finishVanilla];
        return;
    }
    if(pickerStage!=VReady && CACurrentMediaTime()>pickerDeadline) { [self pickerError:"timeout"]; return; }
    if(pickerStage==VOpen) {
        uint8_t enabled=0;
        if(!menuActive || !MPMain(&menu) || !services->read(menu.controller+0x3e1,&enabled,1) || !enabled) return;
        if(!MPPanelMethods(&api)) {
            [self pickerError:"selector_profile_or_conflict"]; return;
        }
        if(!mapChoice || mapChoice>14 || !MPOpenScenarios()) {
            [self pickerError:"open"]; return;
        }
        pickerPanel=91;
        [self pickerStep:VBind];
    }
    if(!MPPanel(&panel)) {
        if(pickerStage!=VBind && MPMain(&menu)) [self pickerStep:VExit];
        return;
    }
    if(pickerStage==VBind) {
        if(!MPPanelMethods(&api) || !MPPanelBindings(panel,&api,&pickerBound,true)) {
            [self pickerError:"bindings"]; return;
        }
        [self pickerStep:VSelect];
        return;
    }
    int state=-1,index=-1;
    uint8_t fade=1;
    if(!services->read(panel+0x1a0,&state,4) || !services->read(panel+0x1c4,&fade,1) || fade ||
       !services->read(panel+0x1c0,&index,4)) return;
    if(state==0 && pickerStage==VReady) { [self pickerStep:VExit]; return; }
    if(state<0 || state>2) return;
    unsigned slot=[self pickerProfile];
    int change=0;
    if(pickerStage==VReady) {
        if(state!=pickerState) {
            if(!MPDrawMap(panel,mapChoice,variant,pickerLocked,state) ||
               (endless && !MPPickerAction(panel,state==2,&pickerMask,NULL))) {
                [self pickerError:"customize"]; return;
            }
            pickerState=state;
        }
        if(!self.window.isKeyWindow) return;
        if(endless) {
            if(!MPPickerAction(panel,state==2,&pickerMask,&change)) { [self pickerError:"controls"]; return; }
            if(state==2) {
                if(change==2) gameOptions=variant;
                if(!MPInlineSettings(panel,mapChoice,&gameOptions,pickerSettlements,change==2)) {
                    [self pickerError:"options"]; return;
                }
                change=0;
            }
        }
        if(!MPQueuedClick && !change) return;
    }
    // El panel conserva un escenario válido mientras presenta una ficha infinita
    // o restringida. Nunca se mezclan las dos clases de entrada del motor.
    MPScenario scenario={0};
    bool locked=false,settlements=false;
    if(endless) {
        if(!MPEndlessMap(mapChoice,variant,&mode,&entry) || !MPParameters(mode,&settlements)) {
            [self pickerError:"mode"]; return;
        }
        locked=!MPDLC(entry+0x88);
    } else {
        locked=!MPStoryAt(panel,mapKey.UTF8String,&scenario) || !MPHasContent(scenario.entry);
    }
    if(endless || locked) {
        if(!MPStoryAt(panel,"DEFAULT",&scenario) || !MPHasContent(scenario.entry)) {
            [self pickerError:"anchor"]; return;
        }
        // Reutilizar la ficha activa evita un fundido de historia al entrar en infinito.
        if(state && index>=0 && pickerState) scenario.index=index;
    }
    if(!state) {
        if(pickerStage!=VSelect) return;
        if(!MPSelectScenario(scenario)) { [self pickerError:"story"]; return; }
        [self pickerStep:VWait]; return;
    }
    if(pickerStage==VSelect && index!=scenario.index) {
        if(state!=1 || !MPPanelMethods(&api)) { [self pickerError:"arrow"]; return; }
        intptr_t event[4]={0,0,0,scenario.index-index};
        [self pickerStep:VWait];
        api.arrow((void *)panel,event);
        return;
    }
    if(index!=scenario.index) {
        if(pickerStage==VReady) [self pickerError:"selection changed"];
        return;
    }
    if(pickerStage!=VReady) {
        pickerState=state; pickerLocked=locked; pickerSettlements=settlements;
        gameOptions=(savedProfiles&(1u<<slot))?mapProfiles[slot]:variant;
        if(endless) {
            if(!MPInlineSettings(panel,mapChoice,&gameOptions,settlements,true) ||
               !MPPickerAction(panel,state==2,&pickerMask,NULL)) { [self pickerError:"inline"]; return; }
        } else if(!locked && (savedProfiles&(1u<<slot))) {
            // SelectScenario initializes the first profile. The global control
            // is optional. Per-category settings determine the game.
            MPRoom r={.map=mapChoice,.options=gameOptions};
            uintptr_t mainSlider=0;
            unsigned level=MPLevel(gameOptions,1);
            bool uniform=true;
            for(unsigned row=2;row<=5;row++)
                if(MPHasRow(mapChoice,gameOptions,row) && MPLevel(gameOptions,row)!=level) uniform=false;
            if(uniform && MPPanelWidget(panel,0x148,&mainSlider) && !MPSliderSet(mainSlider,level,false,true))
                fprintf(stderr,"[FFMP] DIFFICULTY_MAIN_UNAVAILABLE map=%u\n",mapChoice);
            if(!MPDifficulty(panel,0,&r,true)) { [self pickerError:"restore"]; return; }
        }
        if(!MPDrawMap(panel,mapChoice,variant,locked,state)) { [self pickerError:"carousel"]; return; }
        [self pickerStep:VReady];
        fprintf(stderr,"[FFMP] VANILLA_READY panel=91 map=%u mode=%u locked=%d\n",mapChoice,variant,locked);
        return;
    }
    int action=MPQueuedClick;
    MPQueuedClick=0;
    if(action==2 && (locked || pickerLocked)) return;
    unsigned options=endless?gameOptions:0;
    MPRoom current={.map=mapChoice,.options=variant};
    if(!locked && !(endless?MPInlineSettings(panel,mapChoice,&options,settlements,false):
         MPSettings(panel,0,&current,false,&options))) {
        [self pickerError:"difficulty"]; return;
    }
    if(!MPOptionsValid(mapChoice,options)) { [self pickerError:"profile"]; return; }
    if(!locked) {
        savedProfiles|=1u<<slot; mapProfiles[slot]=gameOptions=options;
        if(action==2) fprintf(stderr,"[FFMP] ROOM_SELECTION map=%u options=%u\n",mapChoice,options);
    }
    if(action==2) {
        pickerConfirm=YES;
        [self pickerStep:VExit];
    } else if(change) {
        unsigned next=(variant+3+change)%3;
        for(int i=0;i<2;i++,next=(next+change+3)%3)
            if(MPEndlessMap(mapChoice,next,&mode,&entry)) {
                [self pickerMap:mapChoice variant:next]; break;
            }
    } else if(state==1 && (action==1 || action==-1)) {
        unsigned next=(mapChoice+13+action)%14+1;
        [self pickerMap:next variant:pickerVariant];
    }
}

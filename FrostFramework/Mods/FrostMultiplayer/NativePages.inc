- (int)pointerChoice:(int)count {
    if(!self.window.isKeyWindow || self.hidden || nativeOrphan || menuCurtain || nativeInk) return 0;
    NSPoint pos=[self convertPoint:self.window.mouseLocationOutsideOfEventStream fromView:nil];
    NSRect b=self.bounds;
    CGFloat scale=MIN(NSWidth(b)/1280.,NSHeight(b)/720.);
    if(scale<=0 || !NSPointInRect(pos,b)) return 0;
    CGFloat x=(pos.x-NSMidX(b))/scale,y=(pos.y-NSMidY(b))/scale;
    CGFloat width=count==2?536:362;
    if(y< -240 || y>=280) return 0;
    for(int i=0;i<count;i++) if(fabs(x-(i-(count-1)*.5)*(width+36))<width*.5) return i+1;
    return 0;
}
/* La vista AppKit se queda cerrada mientras el menú del juego recibe el ratón.
 * El estado de la partida y los invitados siguen perteneciendo a la sala. */
- (BOOL)leaveNative { return [self closePageKeepingMenu:NO]; }
- (BOOL)closePageKeepingMenu:(BOOL)keep {
    if(!nativePage) return YES;
    if(nativePage!=NBoard) {
        MPNativePage p;
        if(MPReadPage(nativePage,&p)) MPFocus(&p,0);
    }
    if(!MPVisibility(nativePage,false)) return NO;
    if(!keep && !MPScreen(false,&hiddenMenu)) {
        fprintf(stderr,"[FFMP] MENU_RESTORE_PENDING\n");
        nativeOrphan=YES; return NO;
    }
    if(menuTicker && nativePage!=NBoard)
        dispatch_source_set_timer(menuTicker,dispatch_time(DISPATCH_TIME_NOW,100*NSEC_PER_MSEC),100*NSEC_PER_MSEC,12*NSEC_PER_MSEC);
    nativeRows=nativeFields=nil; editRow=0; boardBlocked=0;
    nativePage=NClosed; nativeBaseline=NO; nativeMask=0; armed=0;
    self.needsDisplay=YES;
    return YES;
}
- (BOOL)displayPage:(int)kind {
    if(MPScreen(true,&hiddenMenu) && MPVisibility(kind,true)) return YES;
    MPScreen(false,&hiddenMenu);
    fprintf(stderr,"[FFMP] MENU_ISOLATION_FAILED\n");
    return NO;
}
- (BOOL)presentNative:(int)kind {
    MPNativePage p;
    if(!nativeButton || self.expanded || local.link.mode || local.room.phase ||
       !self.window.isKeyWindow || !MPReadPage(kind,&p)) return NO;
    if(!MPFocus(&p,0) || (p.notice && !MPShow(p.notice,false))) return NO;
    if(p.notice) {
        // The 0.6 template aligns this notice with the Back button.
        FFUIMove move=FFUIPositionAPI(services);
        if(!move) return NO;
        move((void *)p.notice,640,625,0);
    }
    if(![self closePageKeepingMenu:YES] || ![self displayPage:kind]) return NO;
    nativePage=kind; self.needsDisplay=YES; nativeMask=0; nativeBaseline=NO;
    if(!MPReadPage(kind,&p) || !(p.flags&1)) { [self leaveNative]; return NO; }
    for(int i=0;i<4;i++) if(p.states[i]&64) nativeMask|=1u<<i;
    if(menuTicker)
        dispatch_source_set_timer(menuTicker,dispatch_time(DISPATCH_TIME_NOW,33*NSEC_PER_MSEC),33*NSEC_PER_MSEC,4*NSEC_PER_MSEC);
    fprintf(stderr,"[FFMP] NATIVE_PAGE %d\n",kind);
    return YES;
}
- (void)nativeGo:(int)kind {
    mapUnavailable=NO;
    if([self presentNative:kind]) {
        nativeFlow=YES;
        if(kind==NGuest) [self prepareContacts];
        return;
    }
    nativeFlow=NO;
    if(![self leaveNative]) return;
    fprintf(stderr,"[FFMP] NATIVE_PAGE_FALLBACK %d\n",kind);
    [self show:kind==NGuest || kind==NHost?Setup:Lobby];
}
- (BOOL)nativeMenuBack {
    if(nativeInk || menuCurtain) {
        [self clearMenuFade];
        if(!nativePage) return YES;
    }
    if(!nativePage || !menuActive) return NO;
    if(nativePage==NBoard) {
        if(local.room.phase<Preparing) [self menuPress:RoomBack];
        return YES;
    }
    int from=nativePage;
    if(![self closePageKeepingMenu:from==NHome || from==NGuest]) return YES;
    if(from==NModes) { nativeFlow=NO; return YES; }
    if(from==NHost) {
        if([self route:@"back"]) [self beginVanilla];
        return YES;
    }
    screen=from==NHome?@"modes":@"home";
    if([self route:@"init"]) [self nativeGo:from==NHome?NModes:NHome];
    return YES;
}
- (void)nativeChoose:(int)i {
    if(i==3) { [self nativeMenuBack]; return; }
    switch(nativePage) {
    case NModes:
        if(!i && !MPWorldProfile()) {
            if([self leaveNative]) { nativeFlow=NO; [self show:Lobby]; [self menuPress:OneCity]; }
            return;
        }
        probeChoice=!i;
        if([self route:i?@"two":@"one"]) [self nativeGo:NHome];
        return;
    case NHome:
        if(i) {
            if([self route:@"join"]) [self nativeGo:NGuest];
        } else if([self route:@"create"]) [self beginVanilla];
        return;
    case NHost: case NGuest: {
        BOOL guest=nativePage==NGuest;
        int target=(guest?InboxTab:FriendsTab)+i;
        if(![self leaveNative]) return;
        useSelector=art.count==8;
        [self show:Setup];
        if(target==DirectTab || steamID) [self switchSocial:target];
        else if(target!=DirectTab) [self notice:@"Steam no disponible. Usa la conexión directa." code:"STEAM_UNAVAILABLE"];
        [self openNativeBoard];
        return;
    }
    default:return;
    }
}
- (void)tickNativePage {
    if(!nativePage || !menuActive) return;
    if(nativePage==NBoard && !nativeOrphan) {
        if(!self.window.isKeyWindow) return;
        if(self.window.isKeyWindow && self.expanded && local.room.phase<Preparing &&
           [self syncBoard:NO]) return;
        if(![self leaveNative]) nativeOrphan=YES;
        return;
    }
    if(!self.window.isKeyWindow || self.expanded || local.link.mode || nativeOrphan) {
        if([self leaveNative]) nativeOrphan=NO;
        return;
    }
    MPNativePage p;
    if(!MPReadPage(nativePage,&p) || !(p.flags&1)) {
        nativeOrphan=YES; return;
    }
    int focus=[self pointerChoice:p.count];
    if(!MPFocus(&p,focus) || (p.notice && !MPShow(p.notice,mapUnavailable))) return;
    int pick=-1;
    for(int i=0;i<4;i++) {
        unsigned bit=1u<<i;
        uint32_t f=p.states[i];
        if(!f) continue;
        if(f&32) continue;
        BOOL changed=!!(f&64)!=!!(nativeMask&bit);
        if(f&64) nativeMask|=bit; else nativeMask&=~bit;
        if(changed && (f&9)==9 && (f&0x90)) pick=pick==-1?i:-2;
    }
    if(!nativeInk && !menuCurtain && pick>=0 && !services->guard(YES)) [self nativeChoose:pick];
}

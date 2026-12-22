- (BOOL)onPlan {
    return local.room.probe && !local.room.host && local.room.phase==Arrived && page==Plan;
}
- (NSRect)planRect {
    if(nativeCity && nativeKind==MPPlanUI) {
        CGFloat scale=MIN(self.bounds.size.width/1280.,self.bounds.size.height/720.);
        return NSMakeRect(NSMidX(self.bounds)-640*scale,NSMidY(self.bounds)-264*scale,1280*scale,576*scale);
    }
    return NSMakeRect(0,84,self.bounds.size.width,MAX(1,self.bounds.size.height-126));
}
- (NSRect)grantRect { return NSMakeRect(6,NSMaxY(self.badge)+6,152,25); }
- (NSRect)askRect { return NSMakeRect(self.bounds.size.width-272,12,148,28); }
- (NSRect)exitPlan { return NSMakeRect(self.bounds.size.width-114,12,98,28); }
- (MPCamera)planCamera {
    NSRect rect=self.planRect;
    double sx=2*planZoom/rect.size.width,sz=2*planZoom/rect.size.height;
    return (MPCamera){sx,0,-planCenter.x*sx,0,-sz,planCenter.y*sz,0,0,1};
}
- (void)mouseDragged:(NSEvent *)event {
    if(!self.onPlan || armed!=PlanArea) return;
    NSPoint pos=[self convertPoint:event.locationInWindow fromView:nil];
    if(!dragging && hypot(pos.x-dragOrigin.x,pos.y-dragOrigin.y)<3) return;
    dragging=YES;
    planCenter.x=MAX(-5000,MIN(5000,dragCenter.x-(pos.x-dragOrigin.x)/planZoom));
    planCenter.y=MAX(-5000,MIN(5000,dragCenter.y-(pos.y-dragOrigin.y)/planZoom));
    self.needsDisplay=YES;
}
- (void)signalAt:(NSPoint)pos {
    NSRect rect=self.planRect;
    if(dragging || !NSPointInRect(pos,rect)) return;
    pendingSignal=MPToGround(self.planCamera,(pos.x-rect.origin.x)/rect.size.width,(pos.y-rect.origin.y)/rect.size.height,
                             &signalPoint.x,&signalPoint.z);
}
// Comparar el objetivo remoto con el último inventario local comprobado.
- (NSString *)planResource:(int)i fresh:(BOOL)fresh {
    int remote=local.observation.remote.amounts[i],here=stock.stock[i];
    NSString *hostValue=fresh && remote>=0?@(remote).stringValue:@"—";
    NSString *localValue=!local.holding && here>=0?@(here).stringValue:@"—";
    return [NSString stringWithFormat:@"%@  %@ / %@",materials[i],hostValue,localValue];
}
- (void)probeTick:(double)now {
    MPRoom *r=&local.room;
    if(!r->probe || r->phase!=Arrived || r->peerPhase!=Arrived || now<nextProbe) return;
    nextProbe=now+.028;
    MPCamera camera={0};
    NSRect rect=self.onPlan?self.planRect:self.bounds;
    if(!services->inCity() || services->guard(NO)) {
        pausePermit=0; showPointer=showPin=NO; self.needsDisplay=YES; return;
    }
    BOOL valid=self.onPlan || MPReadPlane(&camera);
    if(self.onPlan) camera=self.planCamera;
    MPWorks *w=&local.works;
    bool process=w->waiting && self.window.isKeyWindow && !self.expanded;
    bool scanned=now>=nextBuildings || process;
    if(scanned) {
        nextBuildings=now+.15;
        if(!MPScanWorks(&local,now,now>=nextMap)) { [self stop:@"Error al enviar obras."]; return; }
        if(now>=nextMap) nextMap=now+1;
    }
    if(w->readable) MPRenew(w,now);
    if(process) {
        if(!MPProcessWork(&local,&anchor,now)) {
            [self stop:@"Error al confirmar la obra."]; return;
        }
    }
    if(!MPHostEconomyTick(&local,&anchor,&stock,now,scanned,
                           self.window.isKeyWindow && !self.expanded && !self.hidden && !process)) {
        [self stop:@"Se perdió el enlace de recursos."]; return;
    }
    MPProbe packet={.source=r->token,.destination=r->peerToken,.buildPermit=w->permit};
    if(r->host) {
        uint64_t request=local.observation.pauseRequest;
        local.observation.pauseRequest=0;
        uintptr_t timer=0;
        int paused=MPUserPaused(&timer);
        if(!pauseAllowed || paused!=0 || !self.window.isKeyWindow || self.expanded || now<pauseCooldown)
            pausePermit=0;
        else if(request && request==pausePermit && now<permitUntil) {
            pausePermit=0; pauseCooldown=now+3;
            if(!MPChangeClock(&anchor,true,0)) fprintf(stderr,"[FrostMultiplayer] PLAN_PAUSE_BLOCKED\n");
            paused=MPUserPaused(&timer);
        } else if(!pausePermit || now>=permitUntil) {
            pausePermit=MPNonce(); permitUntil=now+3;
        }
        if(paused>=0) packet.speed=MPReadSpeed();
        packet.paused=paused==1; packet.permit=pausePermit;
        memcpy(packet.amounts,stock.stock,sizeof packet.amounts);
    } else {
        MPObservation *obs=&local.observation;
        if(now>=w->nextStockCheck && obs->received>0 && now-obs->received<1 && !obs->held) {
            w->nextStockCheck=now+5;
            const int32_t *a=obs->remote.amounts,*b=stock.stock;
            fprintf(stderr,"[FFMP] STOCK_SAMPLE host=%d,%d,%d,%d,%d,%d local=%d,%d,%d,%d,%d,%d age_ms=%.0f\n",
                a[0],a[1],a[2],a[3],a[4],a[5],b[0],b[1],b[2],b[3],b[4],b[5],1000*(now-obs->received));
        }
        if(now>=nextClock && obs->received && now-obs->received<.6 &&
           !self.expanded && self.window.isKeyWindow) {
            nextClock=now+.2;
            uintptr_t clock=0;
            int paused=MPUserPaused(&clock);
            MPProbe ref=obs->remote;
            if(paused==0 && ref.paused) followingPause=MPChangeClock(&anchor,true,0);
            else if(paused==1 && !ref.paused && followingPause && ref.speed) {
                if(MPChangeClock(&anchor,false,0)) followingPause=NO;
            } else if(!paused && !ref.paused) {
                followingPause=NO;
                if(ref.speed && MPReadSpeed()!=ref.speed) MPChangeClock(&anchor,false,ref.speed);
            }
        }
        packet.permit=pendingPause; pendingPause=0;
    }
    NSPoint pos=[self convertPoint:self.window.mouseLocationOutsideOfEventStream fromView:nil];
    if(valid && self.window.isKeyWindow && NSPointInRect(pos,rect) &&
       (self.onPlan || (!self.expanded && ![self targetAt:pos]))) {
        packet.visible=MPToGround(camera,(pos.x-rect.origin.x)/rect.size.width,(pos.y-rect.origin.y)/rect.size.height,
                                  &packet.point.x,&packet.point.z);
    }
    if(!r->host && pendingSignal) {
        packet.point=signalPoint; packet.visible=packet.signal=1; pendingSignal=NO;
    }
    if(!MPSend(&local.link,&local.session,MPObservationPacket,&packet,sizeof packet) || !MPFlush(&local.link)) {
        [self stop:@"Se perdió el enlace de prueba."]; return;
    }
    MPObservation *obs=&local.observation;
    double u=0,v=0;
    bool edge=false;
    BOOL fresh=obs->received>0 && now-obs->received<1.6;
    showPointer=valid && fresh && obs->remote.visible &&
        (self.onPlan?MPToScreen(camera,obs->remote.point.x,obs->remote.point.z,&u,&v):
                     MPProjectPointer(camera,obs->remote.point,&u,&v,&edge));
    pointerAtEdge=showPointer && edge;
    int state=!fresh?1:!obs->remote.visible?2:!showPointer?3:edge?4:5;
    if(state!=pointerState && now>=nextPointerLog) {
        const char *names[]={"","WAITING","PEER_HIDDEN","OUT_OF_VIEW","EDGE","VISIBLE"};
        fprintf(stderr,"[FFMP] CURSOR_%s local=%u plan=%d\n",names[state],packet.visible,self.onPlan);
        pointerState=state; nextPointerLog=now+1;
    }
    if(showPointer) {
        NSPoint target=NSMakePoint(rect.origin.x+u*rect.size.width,rect.origin.y+v*rect.size.height);
        // Suavizar los pasos cortos sin arrastrar la flecha al cambiar de cámara.
        if(!self.onPlan && !edge && lastPointer && now-lastPointer<.12 &&
           hypot(target.x-pointerPoint.x,target.y-pointerPoint.y)<80) {
            double a=1-exp(-40*(now-lastPointer));
            pointerPoint.x+=a*(target.x-pointerPoint.x);
            pointerPoint.y+=a*(target.y-pointerPoint.y);
        } else pointerPoint=target;
        lastPointer=now;
    } else lastPointer=0;
    showPin=valid && obs->signaled>0 && now-obs->signaled<3 &&
        MPToScreen(camera,obs->pin.x,obs->pin.z,&u,&v);
    if(showPin) pinPoint=NSMakePoint(rect.origin.x+u*rect.size.width,rect.origin.y+v*rect.size.height);
    if(!nativeCity) self.needsDisplay=YES;
}
// El ACK y el siguiente escaneo pueden caer en fotogramas distintos.
// Durante ese intervalo también cuenta el seguimiento abierto por el ACK.
- (BOOL)watchingSite {
    MPWorks *w=&local.works;
    if(w->building || w->awaitingPeer) return YES;
    for(unsigned i=0;i<MPLimit;i++)
        if(w->sentSites[i].order.serial || w->receivedSites[i].order.serial) return YES;
    return NO;
}
- (NSString *)compactStatus {
    MPWorks *w=&local.works;
    double now=CACurrentMediaTime();
    if(!citiesReady) return @"MP · Espera";
    if(w->diverged) return @"MP · Revisar";
    if(w->pending || w->waiting || w->outgoing!=w->confirmed) return @"MP · En cola";
    if(local.observation.held) return @"MP · Menú";
    if(!local.observation.received || now-local.observation.received>3) return @"MP · Enlace";
    if(now<lawNotice) return @"MP · Leyes";
    if(self.watchingSite) return @"MP · Obra";
    if(now<w->completedUntil) return @"MP · Lista";
    return @"MP · 2/2";
}
- (NSString *)probeStatus {
    MPWorks *w=&local.works;
    double now=CACurrentMediaTime();
    if(!citiesReady) return @"Esperando al compañero…";
    if(w->diverged) {
        uint64_t n=(uint64_t)w->unverifiedSent+w->unverifiedReceived;
        if(n) return [NSString stringWithFormat:@"Sin confirmar: %llu · No repetir",(unsigned long long)n];
        return @"Revisad las obras en ambos Mac";
    }
    if(w->pending) return [NSString stringWithFormat:@"En cola · %u obras por enviar",w->pending];
    if(w->waiting || w->outgoing!=w->confirmed) return @"Esperando confirmación de obra…";
    if(local.observation.held) return @"Compañero fuera de la vista de ciudad";
    if(!w->readable) return @"Edificios no disponibles";
    if(now<lawNotice) return @"Las leyes las firma el anfitrión";
    if(w->building) return @"Obra en construcción";
    if(w->awaitingPeer) return @"Obra lista aquí · Falta el otro Mac";
    if(self.watchingSite) return @"Comprobando obra…";
    if(now<w->completedUntil) return @"Obra terminada en ambos Mac";
    if(!local.observation.received || now-local.observation.received>3) return @"Esperando datos de la ciudad…";
    return local.room.host?@"Conectado · Anfitrión":@"Conectado · Invitado";
}
- (void)drawProbe {
    if(!nativeCity && local.room.host) {
        if(citiesReady && page==Closed) {
            MPBox(self.grantRect,pauseAllowed?0xffd69a:0x152631,6);
            MPLabel(pauseAllowed?@"Quitar permiso de pausa":@"Permitir pausa al invitado",
                    self.grantRect,11,pauseAllowed?0x152631:0xffd69a,YES);
        }
    } else if(!nativeCity && citiesReady && page==Closed) {
        MPBox(self.grantRect,0x152631,6);
        MPLabel(@"Plano del anfitrión",self.grantRect,11,0x91f1ff,YES);
    }
    if(!nativeCity && page==Closed) {
        NSString *info=self.probeStatus;
        MPWorks *w=&local.works;
        NSRect banner=NSMakeRect(6,NSMaxY(self.grantRect)+4,206,20);
        MPBox(banner,0x152631,6);
        MPLabel(info,banner,11,w->diverged?0xffab8a:0xffd69a,YES);
    }
    if(showPin) {
        [MPColor(0x91f1ff) setStroke];
        NSBezierPath *ring=[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(pinPoint.x-14,pinPoint.y-14,28,28)];
        ring.lineWidth=3; [ring stroke];
    }
    if(!showPointer || (local.room.host && self.expanded)) return;
    [NSGraphicsContext saveGraphicsState];
    NSAffineTransform *t=[NSAffineTransform transform];
    [t translateXBy:pointerPoint.x yBy:pointerPoint.y]; [t concat];
    NSBezierPath *path=[NSBezierPath bezierPath];
    [path moveToPoint:NSZeroPoint];
    for(NSValue *v in @[[NSValue valueWithPoint:NSMakePoint(2,20)],
                         [NSValue valueWithPoint:NSMakePoint(7,15)],
                         [NSValue valueWithPoint:NSMakePoint(11,22)],
                         [NSValue valueWithPoint:NSMakePoint(15,20)],
                         [NSValue valueWithPoint:NSMakePoint(11,13)],
                         [NSValue valueWithPoint:NSMakePoint(18,12)]]) [path lineToPoint:v.pointValue];
    [path closePath];
    [MPColor(0x071825) setStroke]; path.lineWidth=3; path.lineJoinStyle=NSRoundLineJoinStyle; [path stroke];
    [MPColor(0xffda92) setFill]; [path fill];
    NSBezierPath *facet=[NSBezierPath bezierPath];
    [facet moveToPoint:NSMakePoint(2,3)]; [facet lineToPoint:NSMakePoint(7,13)];
    [facet lineToPoint:NSMakePoint(3,17)]; [facet closePath];
    [NSColor.whiteColor setFill]; [facet fill];
    NSRect label=NSMakeRect(pointerPoint.x+128>self.bounds.size.width?-111:17,
                            pointerPoint.y+40>self.bounds.size.height?-20:17,108,18);
    MPBox(label,0x10232d,5); MPLabel(pointerAtEdge?@"Fuera de vista":peerName,NSInsetRect(label,4,0),11,0xffe6bc,YES);
    [NSGraphicsContext restoreGraphicsState];
}
- (void)drawPlan {
    NSRect rect=self.planRect;
    CGFloat w=self.bounds.size.width;
    double now=CACurrentMediaTime();
    MPObservation *obs=&local.observation;
    BOOL fresh=obs->received>0 && now-obs->received<2;
    BOOL custom=!nativeCity || nativeKind!=MPPlanUI;
    if(custom) {
        MPBox(self.bounds,0x0b161f,0);
        MPHeading(@"PLANO   ·   ANFITRIÓN / TÚ",NSMakeRect(15,9,MIN(350,w-300),34),17,YES);
        BOOL canPause=fresh && obs->remote.permit;
        MPBox(self.askRect,canPause?0xffd69a:0x22343e,5);
        MPLabel(canPause?@"Pausar ciudad":fresh && obs->remote.paused?@"En pausa":@"Pausa deshabilitada",
                self.askRect,12,canPause?0x152631:0xb1c3ce,YES);
        MPBox(self.exitPlan,0x2a4352,5); MPLabel(@"Volver al 3D",self.exitPlan,13,0xeaf4f8,YES);
        for(int i=0;i<6;i++) {
            NSRect item=NSMakeRect(i*w/6,48,w/6,30);
            MPLabel([self planResource:i fresh:fresh],item,11,0xc0eafa,YES);
        }
    }
    [NSGraphicsContext saveGraphicsState];
    NSRectClip(rect); MPBox(rect,0x142935,0);
    [MPColor(0x25424f) setStroke];
    double step=planZoom*pow(10,round(log10(60/planZoom)));
    double ox=NSMidX(rect)-planCenter.x*planZoom,oy=NSMidY(rect)-planCenter.y*planZoom;
    NSBezierPath *grid=[NSBezierPath bezierPath];
    for(double x=fmod(ox,step);x<w;x+=step) {
        [grid moveToPoint:NSMakePoint(x,NSMinY(rect))]; [grid lineToPoint:NSMakePoint(x,NSMaxY(rect))];
    }
    for(double y=fmod(oy,step);y<NSMaxY(rect);y+=step) {
        [grid moveToPoint:NSMakePoint(0,y)]; [grid lineToPoint:NSMakePoint(w,y)];
    }
    [grid stroke];
    BOOL mapped=obs->available && now-obs->mapped<3;
    if(mapped) for(unsigned i=0;i<obs->count;i++) {
        MPPoint p=obs->buildings[i];
        double x=ox+p.x*planZoom,y=oy+p.z*planZoom;
        MPBox(NSMakeRect(x-4,y-4,8,8),0xd9eef2,2);
    }
    [self drawProbe];
    [NSGraphicsContext restoreGraphicsState];
    if(!custom) return;
    NSString *state=!fresh?@"Esperando datos…":!mapped?@"Sin posiciones":
        [NSString stringWithFormat:@"%u edificios",obs->count];
    MPLabel([NSString stringWithFormat:@"%@   ·   Arrastra para mover   ·   Rueda para acercar   ·   Clic para señalar",state],
            NSMakeRect(8,NSMaxY(rect),w-16,40),12,0xffd69a,YES);
}

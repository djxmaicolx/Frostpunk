/* Posiciones lógicas del HUD. El plano ocupa 1280 × 576 desde y=96.
 * El zoom de la cámara se expresa en puntos de la ventana por unidad de mundo. */
enum { MPGridX=70, MPGridY=34, MPSites=MPGridX+MPGridY, MPPlotCount=MPSites+MPMapLimit };

static bool MPPlotNodes(uintptr_t plot,uintptr_t *nodes) {
    uintptr_t item=0,prev=0,last=0;
    if(!plot || !services->read(plot+0x220,&item,8) || !services->read(plot+0x228,&last,8)) return false;
    for(int n=0;n<MPPlotCount;n++) {
        char name[32]={0};
        uintptr_t key=0,links[3];
        if(!item || item>UINTPTR_MAX-0x275 || !services->read(item+0x230,links,24) ||
           links[0]!=plot || links[1]!=prev || !services->read(item+0x1d8,&key,8) ||
           !key || key>UINTPTR_MAX-32 || !services->read(key,name,31)) return false;
        int i=MPIndex(name,"FF_X_",MPGridX);
        if(i<0) {
            i=MPIndex(name,"FF_Y_",MPGridY);
            if(i>=0) i+=MPGridX;
            else {
                i=MPIndex(name,"FF_SITE_",MPMapLimit);
                if(i<0) return false;
                i+=MPSites;
            }
        }
        if(!MPStoreWidget(&nodes[i],item,0x10191a270,0x10191a688)) return false;
        prev=item; item=links[2];
    }
    return !item && prev==last;
}
- (BOOL)plotMap:(MPBoard *)board move:(FFUIMove)move zoom:(double)zoom stamp:(double)stamp {
    MPObservation *obs=&local.observation;
    uintptr_t nodes[MPPlotCount]={0},root=0;
    if(obs->count>MPMapLimit || !MPPlotNodes(board->plot,nodes) ||
       !MPHRoot(MPPlanUI,&root) || root!=board->root || services->guard(YES)) return NO;
    MPVisible change=MPVisibilityAPI();
    if(!change) return NO;
    double ox=640-planCenter.x*zoom,oy=288-planCenter.y*zoom;
    double step=zoom*pow(10,round(log10(60/zoom)));
    double firstX=fmod(ox,step),firstY=fmod(oy,step);
    if(firstX<0) firstX+=step;
    if(firstY<0) firstY+=step;
    for(unsigned i=0;i<MPPlotCount;i++) {
        double x=640,y=288;
        BOOL visible=YES;
        if(i<MPGridX) x=firstX+i*step;
        else if(i<MPSites) y=firstY+(i-MPGridX)*step;
        else if(stamp>0 && i-MPSites<obs->count) {
            MPPoint p=obs->buildings[i-MPSites];
            x=ox+p.x*zoom; y=oy+p.z*zoom;
        } else visible=NO;
        visible=visible && x>=0 && x<=1280 && y>=0 && y<=576;
        uint32_t flags=0;
        uint8_t busy=1;
        if(!services->read(nodes[i]+0x270,&flags,4)) return NO;
        if(visible) {
            if(!services->read(nodes[i]+0x274,&busy,1) || busy) return NO;
            move((void *)nodes[i],x,y,0);
        }
        if(!!(flags&1)!=visible && !MPApplyVisibility(change,nodes[i],visible)) return NO;
    }
    plottedTime=stamp; plottedZoom=zoom; plottedCenter=planCenter;
    return YES;
}
- (BOOL)plotHUD:(MPBoard *)board plan:(BOOL)plan opening:(BOOL)opening at:(double)now {
    if(!board->peer || !board->pin || (plan && !board->plot)) return NO;
    MPObservation *obs=&local.observation;
    BOOL active=local.session.connected && local.room.probe && citiesReady &&
        local.room.phase==Arrived && local.room.peerPhase==Arrived;
    BOOL cursor=active && obs->received>0 && now-obs->received<1.6 && obs->remote.visible;
    BOOL signal=active && obs->signaled>0 && now-obs->signaled<3;
    CGFloat scale=MIN(NSWidth(self.bounds)/1280.,NSHeight(self.bounds)/720.);
    if(scale<=0) return NO;
    double zoom=planZoom/scale,stamp=active && obs->available && now-obs->mapped<3?obs->mapped:0;
    BOOL refresh=plan && (opening || stamp!=plottedTime || zoom!=plottedZoom ||
                          !NSEqualPoints(planCenter,plottedCenter));
    FFUIMove move=NULL;
    if((refresh || cursor || signal) && !(move=FFUIPositionAPI(services))) return NO;
    if(refresh && (!isfinite(zoom) || zoom<=0 || ![self plotMap:board move:move zoom:zoom stamp:stamp])) return NO;
    for(int i=0;i<2;i++) {
        uintptr_t item=i?board->peer:board->pin;
        BOOL visible=i?cursor:signal;
        NSPoint point=i?pointerPoint:pinPoint;
        double x=640+(point.x-NSMidX(self.bounds))/scale,y=360+(point.y-NSMidY(self.bounds))/scale;
        if(plan) {
            MPPoint p=i?obs->remote.point:obs->pin;
            x=640+(p.x-planCenter.x)*zoom; y=384+(p.z-planCenter.y)*zoom;
            visible=visible && x>=0 && x<=1280 && y>=96 && y<=672;
        } else visible=visible && (i?showPointer:showPin) && NSPointInRect(point,self.bounds);
        uint8_t busy=1;
        if(visible && (!services->read(item+0x274,&busy,1) || busy)) return NO;
        if(visible && i) {
            uintptr_t tag=0;
            if(!services->read(item+0x228,&tag,8) || !tag || tag>UINTPTR_MAX-0x275 ||
               !MPWidgetName(tag,"FF_NAME") ||
               !FFMenuType(MPRead,NULL,tag,services->slide,0x10190f728,0x10190fb40)) return NO;
            uintptr_t parent=0;
            if(!services->read(tag+0x230,&parent,8) || parent!=item ||
               !services->read(tag+0x274,&busy,1) || busy) return NO;
            NSString *name=!plan && pointerAtEdge?@"Fuera de vista":peerName.length?peerName:@"Compañero";
            if(opening || ![name isEqual:plottedName]) {
                if(!MPWidgetText(MPTextAPI(),tag,item,name)) return NO;
                plottedName=[name copy];
            }
            move((void *)tag,x>1110?-80:86,y>(plan?630:678)?-18:26,0);
        }
        if(visible) move((void *)item,x,y,0);
        if(!MPShow(item,visible)) return NO;
    }
    return YES;
}

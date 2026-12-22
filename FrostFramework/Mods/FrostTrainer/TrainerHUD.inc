enum { FFValueBase=4+4*(FFResourceCount+3) };
_Static_assert(FFValueBase<=64 && FFValueBase+FFResourceCount+3==FFHUDMax,"cityHUD v2");
/* La tarjeta nativa y la vista de reserva comparten cantidades, acciones
 * y validaciones. No se guardan referencias a widgets del motor entre ticks. */
- (BOOL)usesNativePointer { return self.native; }
- (void)hideNative
{
    FFHUDMethods api;
    if (FFHUDResolve(host,&api)) {
        for (NSString *name in @[@"FFTR_CARD",@"FFTR_TOOLS"]) {
            uintptr_t root=0;
            if (FFHUDRoot(host,FFTrainerReader,FFNamed,name.UTF8String,&root)) FFHUDShow(host,api,root,false);
        }
    }
    self.lastRows=nil; self.nativeMask=0; self.nativeBlocked=0;
}
- (NSArray *)hudRows
{
    if (!self.expanded) return @[@" "];
    NSMutableArray *rows=[NSMutableArray arrayWithObjects:@" ",FFScenarioTitle(_opened.scenarioName),@"×",self.message.stringValue,nil];
    while (rows.count<FFHUDMax) [rows addObject:@""];
    for (NSTextField *amount in self.amounts) {
        rows[4+4*amount.tag]=FFResourceLabel((unsigned)amount.tag);
        rows[FFValueBase+amount.tag]=amount.stringValue;
    }
    for (unsigned i=0;i<3;i++) {
        rows[4+4*(FFResourceCount+i)]=self.names[i].stringValue;
        rows[FFValueBase+FFResourceCount+i]=self.values[i].stringValue;
    }
    for (FFTrainerButton *b in self.steps) {
        unsigned column=b.delta<0?1:(b.delta==1 || b.delta==50)?2:3;
        if (b.enabled) rows[4+4*b.tag+column]=b;
    }
    for (unsigned i=0;i<self.actions.count;i++) {
        FFTrainerButton *b=self.actions[i];
        if (b.enabled) rows[4+4*(FFResourceCount+b.tag)+2+i%2]=b;
    }
    return rows;
}
- (BOOL)syncHUD:(FFHUDMethods)api action:(id *)pressed
{
    const char *name=self.expanded?"FFTR_CARD":"FFTR_TOOLS";
    unsigned count=self.expanded?FFHUDMax:1;
    FFHUDView view;
    uint32_t flags=0;
    if (!FFHUDRead(host,FFTrainerReader,FFNamed,name,count,&view) ||
        !host->read(view.root+0x270,&flags,4)) return NO;
    BOOL opening=!(flags&1) || self.lastRows.count!=count;
    if (opening) {
        uintptr_t sibling=0;
        if (!FFHUDRoot(host,FFTrainerReader,FFNamed,self.expanded?"FFTR_TOOLS":"FFTR_CARD",&sibling) ||
            !FFHUDShow(host,api,sibling,false)) return NO;
    }
    // El lienzo 1280 × 720 está centrado. La tuerca se ancla al borde
    // de la ventana útil, también en Retina 16:10 y pantallas ultrapanorámicas.
    NSSize size=self.bounds.size;
    CGFloat scale=MIN(size.width/1280.,size.height/720.);
    if (!isfinite(scale) || scale<=0) return NO;
    if (opening || !NSEqualSizes(size,self.hudViewport)) {
        api.move((void *)view.root,(1280-size.width/scale)/2,(720-size.height/scale)/2,0);
        self.hudViewport=size;
    }
    NSArray *rows=[self hudRows];
    unsigned visible=0,positions[FFResourceCount+3]={0};
    for (unsigned i=4;i<MIN(count,FFValueBase);i+=4)
        if ([rows[i] length]) positions[(i-4)/4]=visible++;
    int hit=-1;
    for (unsigned i=0;i<count;i++) {
        uint64_t bit=i<FFValueBase?UINT64_C(1)<<i:0;
        uint32_t state=view.flags[i];
        id item=rows[i];
        BOOL action=[item isKindOfClass:FFTrainerButton.class];
        NSString *text=action?[item title]:item;
        BOOL changed=opening || ![item isEqual:self.lastRows[i]] || !!(state&1)!=(text.length!=0);
        if (changed) {
            uintptr_t button=view.button[i],parent=0;
            if (!host->read(button+0x230,&parent,8) || parent!=view.root) return NO;
            if (text.length && i>=3) {
                static const float xs[]={203,269,317,365};
                unsigned row=i>=FFValueBase?i-FFValueBase:i==3?0:(i-4)/4;
                float x=i==3?203:i>=FFValueBase?219:xs[i%4];
                float y=i==3?120+28*visible:119+28*positions[row];
                api.move((void *)button,x,y,0);
            }
            if ((text.length && !FFHUDText(api,button,text)) || !FFHUDShow(host,api,button,text.length>0)) return NO;
            if (state&32) self.nativeBlocked|=bit;
        }
        if (!bit || (state&32)) continue;
        BOOL edge=!!(state&64)!=!!(self.nativeMask&bit);
        if (state&64) self.nativeMask|=bit; else self.nativeMask&=~bit;
        if (!changed && edge && !(self.nativeBlocked&bit) && (state&9)==9 && (state&0x90) &&
            (action || i==0 || i==2)) hit=hit==-1?(int)i:-2;
        self.nativeBlocked&=~bit;
    }
    if (!FFHUDShow(host,api,view.root,true)) return NO;
    self.lastRows=rows;
    if (hit>=0) *pressed=rows[hit];
    return YES;
}
- (void)updateNative
{
    if (!self.window.isKeyWindow || host->guard(YES) || !host->inCity()) return;
    FFHUDMethods api;
    id pressed=nil;
    if (!FFHUDResolve(host,&api) || ![self syncHUD:api action:&pressed]) {
        if (self.native) [self dismiss];
        if (!self.nextProbe) fprintf(stderr,"[FrostTrainer] HUD APPKIT_FALLBACK\n");
        self.native=NO; self.nextProbe=CACurrentMediaTime()+3; self.needsDisplay=YES;
        return;
    }
    if (!self.native) {
        self.native=YES; self.nextProbe=0; self.needsDisplay=YES;
        fprintf(stderr,"[FrostTrainer] HUD NATIVE\n");
    }
    if (!pressed || !host->inCity() || host->guard(YES)) return;
    if (!self.expanded) {
        [self hideNative];
        [self openPanel];
    } else if ([pressed isKindOfClass:FFTrainerButton.class]) {
        FFTrainerButton *button=pressed;
        if (button.action==@selector(step:)) [self step:button]; else [self cityAction:button];
    } else [self dismiss];
}

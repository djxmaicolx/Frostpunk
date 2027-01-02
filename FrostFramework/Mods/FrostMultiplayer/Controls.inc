/* La lectura del chat no captura teclado ni clics del mapa. Solo el editor
 * y los paneles abiertos activan el enrutamiento modal del framework. */
- (NSRect)side:(int)tag {
    NSRect b=self.badge;
    if(tag==Leave) return NSMakeRect(NSMaxX(b)+6,b.origin.y,124,b.size.height);
    return NSMakeRect(b.origin.x,NSMaxY(b)+(tag==Trade?5:33),72,23);
}
- (NSRect)chatFrame {
    CGFloat scale=MIN(self.bounds.size.width/1512.,self.bounds.size.height/949.);
    CGFloat w=MIN(344,MAX(230,MIN(self.bounds.size.width*.34,self.bounds.size.width-104)));
    CGFloat top=MAX(76,round(77*scale));
    if(!previewHeight && history.count) {
        previewHeight=37;
        for(NSAttributedString *line in history.reverseObjectEnumerator) {
            previewHeight+=7+ceil([line boundingRectWithSize:NSMakeSize(floor(w)-24,CGFLOAT_MAX)
                                     options:NSStringDrawingUsesLineFragmentOrigin].size.height);
            if(previewHeight>=145) { previewHeight=145; break; }
        }
    }
    CGFloat h=page==Typing?MIN(265,self.bounds.size.height-top-12):history.count?previewHeight:40;
    return NSMakeRect(floor(self.bounds.size.width-w-12),top,floor(w),h);
}
- (BOOL)showsChat {
    return local.session.connected && chatVisible &&
        (page!=Market || !NSIntersectsRect(self.chatFrame,self.panel));
}
- (NSRect)chatButton:(int)tag {
    NSRect r=self.chatFrame;
    if(tag==HideChat) return NSMakeRect(NSMaxX(r)-32,r.origin.y+5,26,26);
    if(tag==Send) return NSMakeRect(NSMaxX(r)-80,NSMaxY(r)-40,70,30);
    if(page!=Typing) return NSMakeRect(r.origin.x,r.origin.y,r.size.width-34,36);
    return NSMakeRect(r.origin.x+10,NSMaxY(r)-40,r.size.width-96,30);
}
- (void)scrollWheel:(NSEvent *)event {
    if(self.onPlan) {
        planZoom=MAX(.05,MIN(80,planZoom*exp(MAX(-.4,MIN(.4,event.scrollingDeltaY*.04)))));
        self.needsDisplay=YES; return;
    }
    if(page!=Typing || !history.count) return;
    if(event.scrollingDeltaY>0 && scroll+1<history.count) scroll++;
    if(event.scrollingDeltaY<0 && scroll) scroll--;
    self.needsDisplay=YES;
}
- (int)targetAt:(NSPoint)p {
    if(menuActive) return [self menuTarget:p];
    if(!self.multiplayerCity) return 0;
    if(self.onPlan) return [self menuTarget:p];
    if(nativeCity) return 0;
    if(NSPointInRect(p,self.badge)) return Toggle;
    MPSession *s=&local.session;
    if(s->connected && local.room.probe) {
        if(page==Disconnect && NSPointInRect(p,[self side:Leave])) return Leave;
        return citiesReady && page==Closed && NSPointInRect(p,self.grantRect)?(local.room.host?GrantPause:OpenPlan):0;
    }
    if(s->connected) {
        if(NSPointInRect(p,[self side:Trade])) return Trade;
        if(NSPointInRect(p,[self side:Chat])) return Chat;
        if(page==Disconnect && NSPointInRect(p,[self side:Leave])) return s->outgoing.id || s->accepted.id?Trade:Leave;
        if(self.showsChat && NSPointInRect(p,self.chatFrame)) {
            if(NSPointInRect(p,[self chatButton:HideChat])) return HideChat;
            if(page==Typing && NSPointInRect(p,[self chatButton:Send])) return Send;
            if(NSPointInRect(p,[self chatButton:Write])) return Write;
            return page==Typing?-1:0;
        }
    }
    if((page!=Market && page!=Setup) || !NSPointInRect(p,self.panel)) return 0;
    NSPoint q=NSMakePoint((p.x-self.panel.origin.x)/self.zoom,(p.y-self.panel.origin.y)/self.zoom);
    if(NSPointInRect(q,MPButton(Close))) return Close;
    if(page==Setup) {
        if(local.link.mode) return NSPointInRect(q,MPButton(Steam))?Leave:-1;
        if(steamID && NSPointInRect(q,MPButton(CopyID))) return CopyID;
        for(int i=Host;i<=Paste;i++) if(NSPointInRect(q,MPButton(i))) return i;
    } else if(!local.readOnly) {
        if(s->offer.id) {
            if(NSPointInRect(q,MPButton(Accept))) return Accept;
            if(NSPointInRect(q,MPButton(Refuse))) return Refuse;
        } else if(s->accepted.id) {
            if(s->pendingCredit && NSPointInRect(q,MPButton(ReturnStock))) return ReturnStock;
        } else if(s->outgoing.id) {
            if((s->stage==MPProposed || s->stage==MPAuthorized) && NSPointInRect(q,MPButton(CancelOffer))) return CancelOffer;
        } else {
            if(NSPointInRect(q,MPButton(AskAid))) return AskAid;
            if(CACurrentMediaTime()<s->aidUntil && NSPointInRect(q,MPButton(UseAid))) return UseAid;
            if(NSPointInRect(q,MPButton(Quantity))) return Quantity;
            if(NSPointInRect(q,MPButton(Pay))) return Pay;
            for(int i=Row;i<Row+6;i++) if(NSPointInRect(q,MPButton(i))) return i;
        }
    }
    return -1;
}

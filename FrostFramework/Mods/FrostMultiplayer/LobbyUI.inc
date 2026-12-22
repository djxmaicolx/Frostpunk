/* El origen vertical de la vista es la esquina superior izquierda del juego.
 * La captura de referencia mide 1512×949 puntos útiles. */
- (NSRect)menuButton {
    CGFloat w=self.bounds.size.width,h=self.bounds.size.height;
    CGFloat scale=MIN(w/1512.,h/949.);
    return NSMakeRect(round(w/2+125*scale),round(h*.485-24*scale),176*scale,48*scale);
}
static NSFont *MPHeadingFont(CGFloat size) {
    static NSFont *font;
    static dispatch_once_t once;
    dispatch_once(&once,^{
        NSString *dir=NSBundle.mainBundle.bundlePath.stringByDeletingLastPathComponent;
        NSData *bytes=[NSData dataWithContentsOfFile:[dir stringByAppendingPathComponent:
            @"FrostFramework/Developer/AppEntry/Native/JosefinSans.ttf"]];
        CGDataProviderRef data=bytes?CGDataProviderCreateWithCFData((__bridge CFDataRef)bytes):NULL;
        CGFontRef face=data?CGFontCreateWithDataProvider(data):NULL;
        CTFontRef base=face?CTFontCreateWithGraphicsFont(face,20,NULL,NULL):NULL;
        if(base) {
            NSDictionary *attrs=@{(__bridge NSString *)kCTFontVariationAttribute:@{@(0x77676874):@650}};
            CTFontDescriptorRef descriptor=CTFontDescriptorCreateWithAttributes((__bridge CFDictionaryRef)attrs);
            font=CFBridgingRelease(CTFontCreateCopyWithAttributes(base,20,NULL,descriptor));
            CFRelease(descriptor); CFRelease(base);
        }
        if(face) CGFontRelease(face);
        if(data) CGDataProviderRelease(data);
        if(!font) font=[NSFont fontWithName:@"AvenirNext-DemiBold" size:20] ?: [NSFont boldSystemFontOfSize:20];
    });
    return CFBridgingRelease(CTFontCreateCopyWithAttributes((__bridge CTFontRef)font,size,NULL,NULL));
}
static void MPHeading(NSString *text,NSRect rect,CGFloat size,BOOL gold) {
    NSShadow *shadow=[NSShadow new];
    shadow.shadowColor=NSColor.blackColor; shadow.shadowBlurRadius=3; shadow.shadowOffset=NSMakeSize(1,-2);
    NSMutableDictionary *attrs=[@{NSFontAttributeName:MPHeadingFont(size),NSShadowAttributeName:shadow,
        NSForegroundColorAttributeName:MPColor(gold?0xf9d58d:0xc2c3c0)} mutableCopy];
    NSSize actual=[text sizeWithAttributes:attrs];
    if(actual.width>rect.size.width) {
        attrs[NSFontAttributeName]=MPHeadingFont(size*rect.size.width/actual.width);
        actual=[text sizeWithAttributes:attrs];
    }
    [text drawAtPoint:NSMakePoint(NSMidX(rect)-actual.width/2,NSMidY(rect)-actual.height/2) withAttributes:attrs];
}
#include "Selector.inc"
static NSRect MPRoomButton(int tag) {
    switch(tag) {
        case OneCity: return NSMakeRect(32,77,432,92);
        case TwoCities: return NSMakeRect(32,184,432,92);
        case CreateRoom: return NSMakeRect(65,118,366,46);
        case JoinRoom: return NSMakeRect(65,179,366,46);
        case RoomStart: return NSMakeRect(95,222,306,39);
        case RoomBack: return NSMakeRect(165,300,166,35);
        default: return MPButton(tag);
    }
}
- (BOOL)canStart {
    MPRoom r=local.room;
    return r.phase==Waiting && r.map && r.peerPhase==(r.host?Accepted:Waiting);
}
- (int)menuTarget:(NSPoint)p {
    if(nativeInk || menuCurtain) return -1;
    if(nativePage) return 0;
    if(!self.expanded) {
        FFMenuSnapshot menu;
        return !nativeButton && NSPointInRect(p,self.menuButton) && MPMain(&menu)?MenuButton:0;
    }
    NSPoint q=NSMakePoint((p.x-self.panel.origin.x)/self.zoom,(p.y-self.panel.origin.y)/self.zoom);
    if(self.onPlan) {
        if(nativeCity && nativeKind==MPPlanUI) return NSPointInRect(p,self.planRect)?PlanArea:0;
        if(NSPointInRect(p,self.exitPlan)) return Close;
        if(NSPointInRect(p,self.askRect)) return AskPause;
        return NSPointInRect(p,self.planRect)?PlanArea:-1;
    }
    if(local.room.phase>=Preparing) return -1;
    if(useSelector) return [self selectorTarget:p];
    if(NSPointInRect(q,MPButton(Close))) return Close;
    if(![screen isEqual:@"modes"] && NSPointInRect(q,MPRoomButton(RoomBack))) return RoomBack;
    if(local.session.connected) {
        if(self.canStart && NSPointInRect(q,MPRoomButton(RoomStart))) return RoomStart;
    } else if(!local.link.mode) {
        if([screen isEqual:@"modes"]) {
            for(int t=OneCity;t<=TwoCities;t++) if(NSPointInRect(q,MPRoomButton(t))) return t;
        } else if([screen isEqual:@"home"]) {
            for(int t=CreateRoom;t<=JoinRoom;t++) if(NSPointInRect(q,MPRoomButton(t))) return t;
        } else {
            if(steamID && NSPointInRect(q,MPButton(CopyID))) return CopyID;
            int lan=[screen isEqual:@"host"]?Host:Join;
            if(NSPointInRect(q,MPButton(lan))) return lan;
            if(NSPointInRect(q,MPButton(Steam))) return Steam;
            if(NSPointInRect(q,MPButton(Paste))) return Paste;
        }
    }
    return -1;
}
- (void)menuPress:(int)tag {
    FFMenuSnapshot menu;
    if(!menuActive || local.room.phase>=Preparing || !MPMain(&menu)) return;
    if(nativeInk || menuCurtain) return;
    if(tag==MenuButton) {
        useSelector=art.count==8; selectorHover=0;
        probeChoice=NO; screen=@"modes"; status=@""; input=@"";
        if([self route:@"init"]) [self beginMenuFade];
        return;
    }
    if(tag==Close || (tag==RoomBack && local.link.mode)) {
        if(local.link.mode) [self stop:@"Desconectado."]; else [self dismiss];
        return;
    }
    if(page==Setup && !local.link.mode && (useSelector || nativePage==NBoard)) {
        if(tag==RoomBack && (socialTab==AddContact || socialTab==ForgetContact)) {
            [self switchSocial:FriendsTab]; return;
        }
        if(tag==Paste && socialTab==AddContact) {
            NSString *v=[[NSPasteboard.generalPasteboard stringForType:NSPasteboardTypeString]
                stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
            if(MPAccount(v)) { draftID=v; editName=YES; status=@""; }
            else status=@"El portapapeles debe contener un SteamID64.";
            self.needsDisplay=YES; return;
        }
        if(tag>=InboxTab) { [self socialPress:tag]; return; }
        if(tag==RoomBack && nativeButton && nativeFlow) {
            int target=[screen isEqual:@"host"]?NHost:NGuest;
            [self dismiss];
            useSelector=art.count==8;
            [self nativeGo:target];
            return;
        }
        if(tag==RoomBack) [self endInvitations];
    }
    if(tag==CopyID) { [self copyID:NSPasteboard.generalPasteboard]; return; }
    if(tag==Paste) { input=@""; [self append:[NSPasteboard.generalPasteboard stringForType:NSPasteboardTypeString]]; return; }
    if(tag==Host || tag==Join || tag==Steam) { [self connect:tag]; return; }
    if(tag==RoomStart) {
        if(roomAction(&local.room,CACurrentMediaTime())) {
            fprintf(stderr,"[FrostMultiplayer] ROOM_CONSENT host=%d map=%u\n",local.room.host,local.room.map);
            self.needsDisplay=YES;
        }
        return;
    }
    if(tag==OneCity || tag==TwoCities) {
        probeChoice=tag==OneCity;
        if(probeChoice && !MPWorldProfile()) {
            status=@"Perfil de cámara o edificios incompatible."; self.needsDisplay=YES; return;
        }
    }
    NSString *action=tag==OneCity?@"one":tag==TwoCities?@"two":tag==CreateRoom?@"create":tag==JoinRoom?@"join":@"back";
    if(![self route:action]) { [self dismiss]; return; }
    input=@""; status=@"";
    if([screen isEqual:@"maps"]) { [self beginVanilla]; return; }
    if([screen isEqual:@"host"] || [screen isEqual:@"guest"]) {
        [self show:Setup];
        status=useSelector?@"":@"Intercambiad los ID y pulsad Steam en ambos Mac.";
    } else page=Lobby;
}
- (void)drawLobby {
    if(nativePage) return;
    if(!self.expanded) {
        if(nativeButton) return;
        NSRect r=self.menuButton;
        CGFloat scale=r.size.width/176;
        MPHeading(@"MULTIJUGADOR",r,19*scale,hover || armed==MenuButton);
        if(!labels) MPLabel(@"Lua no disponible · Reintentar",
            NSMakeRect(NSMidX(r)-110*scale,NSMaxY(r),220*scale,24*scale),12*scale,0xffd69a,YES);
        for(int i=-24;i<=24;i++) {
            CGFloat opacity=(1-abs(i)/25.)*.85;
            [[MPColor(hover?0xf9d58d:0xe1e0db) colorWithAlphaComponent:opacity] setFill];
            NSRectFillUsingOperation(NSMakeRect(NSMidX(r)+i*2.7*scale,NSMaxY(r)-3*scale,
                MAX(.6,scale),MAX(.6,scale)),NSCompositingOperationSourceOver);
        }
        return;
    }
    if(useSelector) { [self drawSelector]; return; }
    [[NSColor colorWithWhite:0 alpha:.62] setFill]; NSRectFillUsingOperation(self.bounds,NSCompositingOperationSourceOver);
    [NSGraphicsContext saveGraphicsState];
    NSAffineTransform *t=[NSAffineTransform transform];
    [t translateXBy:self.panel.origin.x yBy:self.panel.origin.y]; [t scaleBy:self.zoom]; [t concat];
    MPBox(NSMakeRect(0,0,width,height),0x83745a,10); MPBox(NSMakeRect(1,1,width-2,height-2),0x101a21,9);
    MPHeading(probeChoice && ![screen isEqual:@"modes"]?@"UNA CIUDAD   ·   PRUEBA":labels[0],NSMakeRect(50,9,396,37),22,NO);
    MPBox(NSMakeRect(20,49,456,1),0x4c4941,0);
    if(local.room.phase<Preparing) [self button:Close text:@"×" primary:NO];
    NSString *back=@"VOLVER";
    if(local.link.mode) {
        MPRoom r=local.room;
        MPHeading(r.map?mapTitle.uppercaseString:@"ESPERANDO ESCENARIO",NSMakeRect(26,66,444,40),21,YES);
        MPLabel(player,NSMakeRect(20,124,206,28),16,0xffd69a,YES);
        MPLabel(@"◆",NSMakeRect(226,124,44,28),12,0x829ba5,YES);
        MPLabel(peerName ?: @"Esperando…",NSMakeRect(270,124,206,28),16,0xa9eef0,YES);
        NSString *hint=!local.session.connected?status:!r.peerPhase?@"Verificando la sala…":
            r.probe && r.phase>=Preparing?@"Cargando el escenario en los dos Mac…":
            r.phase>=Preparing?@"Preparando el escenario en los dos Mac…":
            r.phase==Accepted?@"Listo. Esperando al anfitrión…":
            r.host?(self.canStart?@"Los dos jugadores están listos.":@"Esperando a que tu compañero esté listo."):
            r.probe?@"Cámara propia. Solo el anfitrión decide las leyes.":
            @"Al confirmar, el anfitrión podrá iniciar una partida nueva.";
        MPLabel(hint,NSMakeRect(18,165,460,35),14,0xe6f4f9,YES);
        if(r.probe) {
            MPLabel(@"Partida nueva y autoguardado en ambos Mac.",NSMakeRect(12,104,472,19),12,0xffd69a,YES);
            MPLabel(@"Las obras del otro jugador pueden gastar tus recursos.",NSMakeRect(12,193,472,20),12,0xffd69a,YES);
        }
        if(self.canStart) {
            MPBox(MPRoomButton(RoomStart),0x374852,6);
            MPHeading(labels[r.host?1:2],MPRoomButton(RoomStart),17,YES);
        }
        back=@"CANCELAR";
    } else if([screen isEqual:@"modes"]) {
        for(int tag=OneCity;tag<=TwoCities;tag++) {
            NSRect item=MPRoomButton(tag);
            MPBox(item,armed==tag?0x9edce4:0x42545d,7);
            MPBox(NSInsetRect(item,1,1),armed==tag?0x274453:0x1b2c37,6);
            MPHeading(labels[tag-OneCity+1],NSMakeRect(42,item.origin.y+9,412,39),21,armed==tag);
            MPLabel(tag==OneCity?@"Construid juntos al calor de un mismo generador.":@"Gobernad una ciudad cada uno y comerciad entre vosotros.",
                NSMakeRect(38,item.origin.y+48,420,30),13,0xc8dbe5,YES);
        }
        MPLabel(status,NSMakeRect(12,286,472,32),13,0xffd69a,YES);
        back=@"";
    } else if([screen isEqual:@"home"]) {
        MPHeading(labels[1],MPRoomButton(CreateRoom),22,armed==CreateRoom);
        MPBox(NSMakeRect(160,171,176,1),0x665b49,0);
        MPHeading(labels[2],MPRoomButton(JoinRoom),22,armed==JoinRoom);
        MPLabel(status.length?status:probeChoice?@"Leyes del anfitrión. Las simulaciones pueden diferir.":@"Dos jugadores  ·  Dos ciudades",NSMakeRect(18,258,460,35),13,0xffd69a,YES);
    } else {
        BOOL host=[screen isEqual:@"host"];
        MPLabel(player,NSMakeRect(20,54,270,24),14,0xa9eef0,NO);
        MPLabel(host?mapTitle:@"Invitado",NSMakeRect(292,54,184,24),13,0xffd69a,YES);
        MPLabel(@"TU RED",NSMakeRect(20,80,103,23),11,0x97bbc8,NO);
        MPLabel(addresses,NSMakeRect(129,80,347,23),13,0xe6f4f9,NO);
        MPLabel(@"TU STEAM ID",NSMakeRect(20,107,103,23),11,0x97bbc8,NO);
        MPLabel(steamID ?: @"No disponible",NSMakeRect(129,107,250,23),13,0xe6f4f9,NO);
        if(steamID) [self button:CopyID text:@"Copiar" primary:NO];
        MPLabel(host?@"ID O IP DEL INVITADO":@"ID O IP DEL ANFITRIÓN",NSMakeRect(20,148,456,25),11,0x97bbc8,NO);
        [self field:NSMakeRect(20,180,359,34) hint:@"SteamID64 o IPv4 privada"];
        [self button:Paste text:@"Pegar" primary:NO];
        [self button:host?Host:Join text:host?@"Crear LAN":@"Unirse LAN" primary:NO];
        [self button:Steam text:host?@"Steam · Crear":@"Steam · Unirse" primary:YES];
        MPLabel(status,NSMakeRect(14,266,468,29),13,0xffd69a,YES);
        back=labels[2];
    }
    if(local.room.phase<Preparing && back.length) MPHeading(back,MPRoomButton(RoomBack),15,NO);
    [NSGraphicsContext restoreGraphicsState];
}

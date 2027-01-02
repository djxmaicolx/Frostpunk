- (void)drawSetup {
    MPLabel(@"TU NOMBRE",NSMakeRect(20,54,103,23),11,0x97bbc8,NO);
    MPLabel(player,NSMakeRect(129,54,347,23),14,0xa9eef0,NO);
    MPLabel(@"TU RED",NSMakeRect(20,80,103,23),11,0x97bbc8,NO);
    MPLabel(addresses,NSMakeRect(129,80,347,23),13,0xe6f4f9,NO);
    MPLabel(@"TU STEAM ID",NSMakeRect(20,107,103,23),11,0x97bbc8,NO);
    MPLabel(steamID ?: @"No disponible",NSMakeRect(129,107,250,23),13,0xe6f4f9,NO);
    if(steamID && !local.link.mode) [self button:CopyID text:@"Copiar" primary:NO];
    MPBox(NSMakeRect(20,140,456,1),0x354957,0);
    MPLabel(@"DIRECCIÓN DEL OTRO JUGADOR",NSMakeRect(20,148,456,25),11,0x97bbc8,NO);
    if(!local.link.mode) {
        [self field:NSMakeRect(20,180,359,34) hint:@"Escribe su IPv4 privada o SteamID64"];
        [self button:Paste text:@"Pegar" primary:NO];
        [self button:Host text:@"Crear LAN" primary:YES]; [self button:Join text:@"Unirse LAN" primary:NO];
        [self button:Steam text:@"Steam · Mac" primary:NO];
        MPLabel(@"LAN  ·  Escribid la IP del otro. Uno crea la partida y el otro se une.",
            NSMakeRect(20,269,456,24),13,0xb6ccd6,NO);
    } else {
        MPLabel(@"Esperando al otro jugador…",NSMakeRect(20,182,456,30),15,0xe6f4f9,NO);
        [self button:Steam text:@"Cancelar" primary:NO];
    }
}
- (void)drawMarket {
    MPSession *s=&local.session;
    BOOL fresh=s->hasStock && CACurrentMediaTime()-s->lastCity<=5;
    MPLabel(@"RECURSO",NSMakeRect(30,54,145,30),11,0x97bbc8,NO);
    MPLabel(player,NSMakeRect(180,54,144,30),13,0xffd69a,YES);
    MPLabel(peerName,NSMakeRect(328,54,144,30),13,0xa9eef0,YES);
    for(int i=0;i<6;i++) {
        NSRect r=MPButton(Row+i);
        BOOL active=!local.readOnly && (s->offer.id?s->offer.kind:selected)==i;
        MPBox(r,active?0x284958:i%2?0x152531:0x192c39,4);
        MPLabel(materials[i],NSInsetRect(r,10,0),13,0xe6f4f9,NO);
        MPLabel(stock.stock[i]<0?@"—":@(stock.stock[i]).stringValue,NSMakeRect(180,r.origin.y,144,26),13,0xe6f4f9,YES);
        MPLabel(!fresh || s->stock.stock[i]<0?@"—":@(s->stock.stock[i]).stringValue,
                NSMakeRect(328,r.origin.y,144,26),13,0x9edce4,YES);
    }
    if(s->offer.id) {
        MPLabel([NSString stringWithFormat:@"Recibir %d · %@",s->offer.amount,materials[s->offer.kind]],
            NSMakeRect(20,264,285,32),14,0xffd18c,NO);
        [self button:Accept text:@"Aceptar" primary:YES]; [self button:Refuse text:@"Rechazar" primary:NO];
    } else if(s->accepted.id || s->outgoing.id) {
        MPTrade active=s->accepted.id?s->accepted:s->outgoing;
        MPLabel([NSString stringWithFormat:@"%@ · %d de %@",s->accepted.id?@"Recibir":@"Enviar",active.amount,materials[active.kind]],
                NSMakeRect(20,264,295,32),14,0xffd18c,NO);
        if(s->pendingCredit) [self button:ReturnStock text:@"Devolver resto" primary:NO];
        else if(s->stage==MPProposed || s->stage==MPAuthorized) [self button:CancelOffer text:@"Cancelar oferta" primary:NO];
    } else if(!local.readOnly) {
        [self button:AskAid text:@"Pedir SOS" primary:NO];
        if(CACurrentMediaTime()<s->aidUntil) [self button:UseAid text:@"Atender" primary:NO];
        [self button:Quantity text:[NSString stringWithFormat:@"%d  ↻",quantity] primary:NO];
        [self button:Pay text:@"Enviar recurso" primary:YES];
    } else MPLabel(local.readOnly?@"Solo lectura":@"Esperando respuesta…",NSMakeRect(20,264,456,32),13,0xffd18c,NO);
}
- (void)drawChat {
    NSRect r=self.chatFrame;
    BOOL editing=page==Typing;
    [[MPColor(0x091823) colorWithAlphaComponent:editing?.88:.67] setFill];
    [[NSBezierPath bezierPathWithRoundedRect:r xRadius:10 yRadius:10] fill];
    MPLabel(editing?@"CHAT":@"CHAT    ·    Escribir",NSMakeRect(r.origin.x+12,r.origin.y+4,r.size.width-52,28),
        12,0xb6e5ec,NO);
    MPLabel(@"×",[self chatButton:HideChat],17,0xe8f1f5,YES);
    if(editing) {
        [self field:[self chatButton:Write] hint:@"Escribe un mensaje…"];
        NSRect send=[self chatButton:Send];
        MPBox(send,armed==Send?0xcde1ed:0x9edce4,6);
        MPLabel(@"Enviar",send,13,0x0d2630,YES);
    }
    if(!history.count) return;
    CGFloat y=NSMaxY(r)-(editing?49:8);
    NSRect lines=NSMakeRect(r.origin.x+12,r.origin.y+36,r.size.width-24,y-r.origin.y-36);
    [NSGraphicsContext saveGraphicsState];
    NSRectClip(lines);
    NSInteger i=(NSInteger)history.count-1-(editing?(NSInteger)scroll:0);
    for(;i>=0 && y>NSMinY(lines);--i) {
        NSAttributedString *line=history[i];
        CGFloat h=ceil([line boundingRectWithSize:NSMakeSize(lines.size.width,CGFLOAT_MAX)
                                options:NSStringDrawingUsesLineFragmentOrigin].size.height);
        if(h>lines.size.height && y==NSMaxY(lines)) h=lines.size.height;
        if(y-h<NSMinY(lines)) break;
        y-=h;
        [line drawWithRect:NSMakeRect(lines.origin.x,y,lines.size.width,h)
                   options:NSStringDrawingUsesLineFragmentOrigin|NSStringDrawingTruncatesLastVisibleLine];
        y-=7;
    }
    [NSGraphicsContext restoreGraphicsState];
}
- (void)drawRect:(NSRect)dirty {
    NSRectFillUsingOperation(dirty,NSCompositingOperationClear);
    if(!menuActive && (nativeCity || !self.multiplayerCity)) return;
    if(self.onPlan) { [self drawPlan]; return; }
    if(menuActive) {
        FFMenuSnapshot menu;
        if([(id<MPFrameworkView>)self.superview scene]==1 && MPMain(&menu)) [self drawLobby];
        return;
    }
    BOOL online=local.session.connected;
    MPBox(self.badge,online?0x9edce4:0x162935,8);
    MPLabel(@"MP",self.badge,13,online?0x10232d:0xc0eafa,YES);
    if(online) {
        BOOL offer=local.session.offer.id || local.session.pendingCredit || local.session.refund || CACurrentMediaTime()<local.session.aidUntil;
        if(local.room.probe) [self drawProbe];
        else for(int tag=Trade;tag<=Chat;tag++) {
            NSRect r=[self side:tag];
            BOOL alert=tag==Trade?offer:unread>0;
            BOOL active=page==(tag==Trade?Market:Typing) || armed==tag;
            MPBox(r,alert?0xffd18c:active?0x9edce4:0x162935,6);
            NSString *title=tag==Trade?(offer?@"Comercio !":@"Comercio"):
                (unread?[NSString stringWithFormat:@"Chat · %lu",(unsigned long)unread]:@"Chat");
            MPLabel(title,r,11,alert || active?0x10232d:0xc0eafa,YES);
        }
        if(page==Disconnect) {
            NSRect r=[self side:Leave];
            MPBox(r,armed==Leave?0x3e555f:0x172b38,6);
            MPLabel(local.session.outgoing.id || local.session.accepted.id?@"Ver comercio":@"Desconectar",r,13,0xffd18c,YES);
        }
        if(self.showsChat) [self drawChat];
    }
    if(page!=Setup && page!=Market) return;
    [NSGraphicsContext saveGraphicsState];
    NSAffineTransform *t=[NSAffineTransform transform];
    [t translateXBy:self.panel.origin.x yBy:self.panel.origin.y]; [t scaleBy:self.zoom]; [t concat];
    MPBox(NSMakeRect(0,0,width,height),0x486573,12);
    MPBox(NSMakeRect(1,1,width-2,height-2),0x101e29,11);
    NSString *title=page==Setup?@"MULTIJUGADOR   /   ALFA  0.17.0":
        local.link.mode==MPP2P?@"COMERCIO   /   STEAM":@"COMERCIO   /   LAN";
    MPLabel(title,NSMakeRect(20,8,388,34),15,0xe6f4f9,NO);
    [self button:Close text:@"×" primary:NO];
    MPBox(NSMakeRect(20,48,456,1),0x354957,0);
    if(page==Setup) [self drawSetup]; else [self drawMarket];
    MPLabel(page==Market?self.marketStatus:status,NSMakeRect(20,303,456,33),13,0xffd18c,NO);
    [NSGraphicsContext restoreGraphicsState];
}

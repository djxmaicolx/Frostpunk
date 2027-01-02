/* Las acciones de red y comercio siguen la misma ruta de validación que
 * los botones de compatibilidad. Ningún texto recibido se ejecuta. */
enum { OlderMessages=151, NewerMessages };
- (NSArray *)cityRows:(int)kind {
    MPSession *session=&local.session;
    if(kind==MPPlanUI) {
        MPObservation *obs=&local.observation;
        double now=CACurrentMediaTime();
        BOOL fresh=obs->received>0 && now-obs->received<2;
        BOOL allowed=fresh && now-obs->received<1 && obs->remote.permit;
        NSMutableArray *plan=[NSMutableArray arrayWithArray:@[
            @[@0,@"PLANO   ·   ANFITRIÓN / TÚ"],
            @[@(allowed?AskPause:0),allowed?@"PAUSAR CIUDAD":fresh && obs->remote.paused?@"EN PAUSA":@"PAUSA DESHABILITADA"],
            @[@(Close),@"VOLVER AL 3D"]]];
        for(int i=0;i<6;i++) {
            [plan addObject:@[@0,[self planResource:i fresh:fresh]]];
        }
        NSString *state=!fresh?@"Esperando datos…":!obs->available || now-obs->mapped>=3?@"Sin posiciones":
            [NSString stringWithFormat:@"%u edificios",obs->count];
        [plan addObject:@[@0,[NSString stringWithFormat:@"%@   ·   Arrastra para mover   ·   Rueda para acercar   ·   Clic para señalar",state]]];
        return plan;
    }
    if(kind==MPToolsUI) {
        NSArray *none=@[@0,@""],*trade=none,*chat=none,*preview=none;
        if(session->connected && local.room.probe) {
            return @[@[@(Toggle),self.compactStatus],none,none,none];
        } else if(session->connected) {
            trade=@[@(Trade),session->offer.id?@"COMERCIO   ·   OFERTA":
                session->pendingCredit || session->refund?@"COMERCIO   ·   ALMACÉN":
                CACurrentMediaTime()<session->aidUntil?@"COMERCIO   ·   SOS":@"COMERCIO"];
            chat=@[@(Chat),unread?[NSString stringWithFormat:@"CHAT   ·   %lu",(unsigned long)unread]:@"CHAT"];
            if(chatVisible && history.count) preview=@[@(Chat),history.lastObject.string];
        }
        return @[@[@(Toggle),@"MP"],trade,chat,preview];
    }
    NSMutableArray *rows=[NSMutableArray array];
    for(int i=0;i<MPBoardRows;i++) [rows addObject:@[@0,@""]];
    void (^put)(int,int,NSString *)=^(int i,int tag,NSString *text) { rows[i]=@[@(tag),text ?: @""]; };
    put(14,Close,@"VOLVER"); put(13,0,status);
    if(page==Setup) {
        put(0,0,@"MULTIJUGADOR"); put(1,0,player);
        put(2,0,addresses);
        if(steamID) put(3,local.link.mode?0:CopyID,[NSString stringWithFormat:@"SteamID   ·   %@   ·   Copiar",steamID]);
        if(local.link.mode) {
            put(5,0,@"Esperando al otro jugador…"); put(14,Leave,@"CANCELAR");
        } else {
            put(6,0,@"Introduce la IPv4 privada o el ID de Steam de tu compañero.");
            put(8,Write,@" "); put(9,Paste,@"PEGAR");
            put(10,Host,@"CREAR LAN"); put(11,Join,@"UNIRSE LAN");
            if(steamID) put(12,Steam,@"STEAM");
        }
    } else if(page==Disconnect) {
        put(0,0,@"CONEXIÓN"); put(1,0,peerName);
        if(local.room.probe) {
            MPHostStock *m=&local.mirror;
            BOOL recent=m->lastReceipt>0 && CACurrentMediaTime()-m->lastReceipt<3;
            put(3,0,m->uncertain || (recent && m->status==StockUncertain)?@"Recursos · Revisar inventario":
                !recent?@"Recursos · Vuelve al 3D para actualizar":
                m->status==StockEqual?@"Recursos del anfitrión · Al día":
                m->status==StockProgress?@"Recursos del anfitrión · Aplicando":@"Recursos · Sin aplicar");
            put(5,0,self.probeStatus);
            if(citiesReady) put(7,local.room.host?GrantPause:OpenPlan,local.room.host?
                (pauseAllowed?@"RETIRAR PAUSA":@"PERMITIR PAUSA"):@"VER PLANO");
        }
        if(!local.room.probe) {
            BOOL fresh=session->hasStock && CACurrentMediaTime()-session->lastCity<=5;
            put(3,0,session->peerHidden?@"Tu compañero está en otra vista":fresh?@"Ciudad conectada":@"Esperando datos…");
            if(fresh && session->stock.stock[0]>=0 && session->stock.stock[5]>=0)
                put(4,0,[NSString stringWithFormat:@"Su ciudad   ·   Carbón %d   ·   Raciones %d",session->stock.stock[0],session->stock.stock[5]]);
            put(7,Trade,@"ABRIR COMERCIO");
        }
        if(session->outgoing.id || session->accepted.id) put(5,0,self.marketStatus);
        else put(11,Leave,@"DESCONECTAR");
    } else if(page==Typing) {
        put(0,0,@"CHAT"); put(1,0,peerName);
        NSMutableArray *lines=[NSMutableArray array];
        for(NSAttributedString *line in history) {
            NSString *rest=line.string;
            while(rest.length>82) {
                NSUInteger n=[rest rangeOfComposedCharacterSequenceAtIndex:81].location;
                if(!n) break;
                [lines addObject:[rest substringToIndex:n]];
                rest=[rest substringFromIndex:n];
            }
            [lines addObject:rest];
        }
        NSInteger end=MAX(0,(NSInteger)lines.count-(NSInteger)scroll);
        for(int i=0;i<6 && i<end;i++) put(7-i,0,lines[end-i-1]);
        if(end>6) put(10,OlderMessages,@"ANTERIORES");
        if(scroll) put(12,NewerMessages,@"RECIENTES");
        put(8,Write,@" "); put(11,Send,@"ENVIAR"); put(14,HideChat,@"OCULTAR CHAT");
        put(13,0,@"Intro para enviar   ·   Esc para volver a la ciudad");
    } else if(page==Market) {
        BOOL fresh=session->hasStock && CACurrentMediaTime()-session->lastCity<=5;
        BOOL can=!local.readOnly && !session->outgoing.id && !session->accepted.id;
        put(13,0,self.marketStatus);
        put(0,0,@"COMERCIO"); put(1,0,[NSString stringWithFormat:@"%@   ·   %@",player,peerName]);
        for(int i=0;i<6;i++) {
            NSString *a=stock.stock[i]<0?@"—":@(stock.stock[i]).stringValue;
            NSString *b=!fresh || session->stock.stock[i]<0?@"—":@(session->stock.stock[i]).stringValue;
            NSString *mark=(session->offer.id?session->offer.kind:selected)==i?@"  •  ":@"";
            put(i+2,can && !session->offer.id?Row+i:0,
                [NSString stringWithFormat:@"%@%@     ·     %@     /     %@",mark,materials[i],a,b]);
        }
        if(session->offer.id && session->offer.kind<6) {
            put(9,0,[NSString stringWithFormat:@"Recibir %d   ·   %@",session->offer.amount,materials[session->offer.kind]]);
            if(can) {
                rows[10]=@[@(Accept),@"ACEPTAR",@(session->offer.id)];
                rows[12]=@[@(Refuse),@"RECHAZAR",@(session->offer.id)];
            }
        } else if(session->accepted.id || session->outgoing.id) {
            MPTrade t=session->accepted.id?session->accepted:session->outgoing;
            put(9,0,[NSString stringWithFormat:@"%@ %d   ·   %@",session->accepted.id?@"Recibir":@"Enviar",t.amount,materials[t.kind]]);
            if(session->pendingCredit) rows[12]=@[@(ReturnStock),@"DEVOLVER RESTO",@(t.id)];
            else if(session->stage==MPProposed || session->stage==MPAuthorized)
                rows[12]=@[@(CancelOffer),@"CANCELAR OFERTA",@(t.id)];
        } else if(can) {
            if(CACurrentMediaTime()<session->aidUntil)
                rows[9]=@[@(UseAid),[NSString stringWithFormat:@"ATENDER SOS   ·   %d de %@",session->aid.amount,materials[session->aid.kind]],@(session->aid.id)];
            put(11,AskAid,[NSString stringWithFormat:@"PEDIR SOS   ·   %@",materials[selected]]);
            put(10,Quantity,[NSString stringWithFormat:@"CANTIDAD   ·   %d",quantity]);
            put(12,Pay,[NSString stringWithFormat:@"ENVIAR   ·   %@",materials[selected]]);
        } else put(9,0,local.readOnly?@"Solo lectura":@"Esperando respuesta…");
    }
    return rows;
}
- (void)hideCityUI {
    uintptr_t root=0;
    if(nativeKind && MPHRoot(nativeKind,&root)) MPShow(root,false);
    plottedName=nil; plottedTime=plottedZoom=0;
    nativeCity=NO; nativeKind=0; nativeRows=nativeFields=nil;
    nativeMask=boardBlocked=0; editRow=0;
    self.needsDisplay=YES;
}
- (void)updateCityUI {
    if(!self.multiplayerCity || !self.window.isKeyWindow || services->guard(YES)) return;
    double now=CACurrentMediaTime();
    if(now<nextHud && !nativeCity) return;
    int kind=self.onPlan?MPPlanUI:self.expanded?MPCityUI:MPToolsUI;
    if(nativeKind && nativeKind!=kind) [self hideCityUI];
    MPBoard board;
    int tag=0;
    BOOL ok=MPBoardRead(&board,kind);
    uint32_t flags=0;
    if(ok) ok=services->read(board.root+0x270,&flags,4);
    BOOL opening=!nativeCity || !(flags&1);
    if(ok) ok=[self applyRows:[self cityRows:kind] board:&board kind:kind opening:opening action:&tag];
    if(ok && (kind==MPPlanUI || kind==MPToolsUI)) {
        ok=[self plotHUD:&board plan:kind==MPPlanUI opening:opening at:now];
        if(!ok && !nextHud) fprintf(stderr,"[FFMP] PLOT_UNAVAILABLE kind=%d\n",kind);
    }
    if(!ok || !MPShow(board.root,true)) {
        if(nativeCity) [self hideCityUI];
        if(!nextHud) fprintf(stderr,"[FFMP] CITY_UI_FALLBACK\n");
        nextHud=now+3; return;
    }
    if(opening) {
        nativeCity=YES; nativeKind=kind; self.needsDisplay=YES;
        fprintf(stderr,"[FFMP] CITY_UI_READY kind=%d\n",kind);
    }
    nextHud=0;
    if(tag<=0 || !services->inCity() || services->guard(YES)) return;
    if(tag==OlderMessages) scroll+=6;
    else if(tag==NewerMessages) scroll=scroll<6?0:scroll-6;
    else if(tag==Write) editRow=0;
    else {
        if(tag==Paste || tag==Send) editRow=0;
        [self cityAction:tag];
    }
}

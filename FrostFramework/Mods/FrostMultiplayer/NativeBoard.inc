- (BOOL)usesNativePointer { return nativePage==NBoard || (nativeCity && !menuActive); }
- (NSArray *)boardRows {
    NSMutableArray *rows=[NSMutableArray arrayWithCapacity:MPBoardRows];
    for(int i=0;i<MPBoardRows;i++) [rows addObject:@[@0,@""]];
    void (^put)(int,int,NSString *)=^(int index,int action,NSString *label) {
        rows[index]=@[@(action),label ?: @""];
    };
    BOOL guest=[screen isEqual:@"guest"];
    put(14,RoomBack,@"VOLVER");
    put(13,0,status);
    NSString *mode=probeChoice?@"Una ciudad":@"Dos ciudades";
    NSString *context=guest?mode:[NSString stringWithFormat:@"%@   ·   %@",mode,mapTitle ?: @""];
    put(1,0,context);
    if(local.link.mode) {
        MPRoom r=local.room;
        put(0,0,@"SALA MULTIJUGADOR");
        if(!r.map) put(1,0,@"Esperando escenario");
        else {
            unsigned level=MPLevel(r.options,1);
            for(unsigned n=2;n<=5;n++)
                if(MPHasRow(r.map,r.options,n) && MPLevel(r.options,n)!=level) level=4;
            NSString *name=@[@"Fácil",@"Media",@"Difícil",@"Extrema",@"Personalizada"][level];
            put(1,0,[NSString stringWithFormat:@"%@   ·   %@   ·   %@",mode,mapTitle,name]);
        }
        put(2,0,[NSString stringWithFormat:@"%@   ·   %@",r.host?@"Anfitrión":@"Invitado",player ?: @"Local"]);
        put(4,0,[NSString stringWithFormat:@"%@   ·   %@",r.host?@"Invitado":@"Anfitrión",peerName ?: @"Esperando…"]);
        if(!local.session.connected && local.link.mode==MPP2P)
            put(6,0,r.host?@"Mantén la sala abierta. Tu compañero debe entrar en Unirse.":@"Esperando al anfitrión. Debe invitarte desde Crear sala.");
        if(local.session.connected) {
            put(6,0,r.phase>=Preparing?@"Preparando el escenario…":r.phase==Accepted?@"Listo. Esperando al anfitrión…":
                !self.canStart?@"Esperando al otro jugador…":r.host?@"Ambos jugadores listos":@"Confirma para que el anfitrión pueda iniciar.");
            put(8,0,@"Se iniciará una partida nueva con autoguardado.");
            put(13,0,r.probe?@"Solo el anfitrión firma leyes. Las obras del compañero pueden gastar tus recursos.":@"Cada ciudad conserva su partida.");
        }
        if(self.canStart) put(11,RoomStart,r.host?@"CREAR PARTIDA":@"ESTOY LISTO");
        put(14,r.phase<Preparing?RoomBack:0,r.phase<Preparing?@"CANCELAR":@"");
    } else if(socialTab==DirectTab) {
        if(guest && offers.count) put(5,InboxTab,@"VER INVITACIONES");
        put(0,0,guest?@"UNIRSE A UNA PARTIDA":@"INVITAR A LA PARTIDA");
        put(2,0,steamID?[NSString stringWithFormat:@"Mi ID de Steam   ·   %@",steamID]:@"Steam sin conexión");
        if(steamID) put(3,CopyID,@"COPIAR");
        put(4,0,addresses);
        put(6,0,@"Escribe el ID de Steam o la IPv4 privada de tu compañero");
        put(8,Write,@" ");
        put(9,Paste,@"PEGAR");
        put(10,guest?Join:Host,guest?@"UNIRSE POR LAN":@"CREAR POR LAN");
        if(steamID) put(12,Steam,guest?@"UNIRSE POR STEAM":@"INVITAR POR STEAM");
    } else if(socialTab==AddContact) {
        put(0,0,@"AÑADIR AMIGO");
        put(2,EditID,@" ");
        put(3,Paste,@"PEGAR");
        put(4,EditAlias,@" ");
        put(11,ConfirmContact,@"GUARDAR AMIGO");
    } else if(socialTab==ForgetContact) {
        put(0,0,@"QUITAR AMIGO");
        put(4,0,book[removing]);
        put(6,0,removing);
        put(11,ForgetContact,@"CONFIRMAR");
    } else {
        BOOL inbox=socialTab==InboxTab;
        NSArray *keys=self.socialKeys;
        put(0,0,inbox?@"INVITACIONES":@"MIS AMIGOS");
        if(guest && !inbox && receiver.remove)
            put(1,InboxTab,offers.count?@"VER INVITACIONES PENDIENTES":@"VER INVITACIONES");
        if(!keys.count) put(4,0,inbox?receiver.remove?@"Aún no tienes invitaciones.":@"No se pudo abrir la bandeja de Steam.":@"No hay contactos guardados.");
        for(int i=0;i<4 && friendsPage*4+i<keys.count;i++) {
            NSString *key=keys[friendsPage*4+i];
            NSDictionary *offer=inbox?offers[key]:nil;
            NSString *name=inbox?offer[@"title"]:book[key];
            NSString *detail=inbox?[NSString stringWithFormat:@"%@ · %@",[offer[@"mode"] intValue]==1?@"Una ciudad":@"Dos ciudades",offer[@"story"]]:key;
            NSString *action=inbox?@"ACEPTAR":offers[key]?@"VER INVITACIÓN":guest?@"UNIRSE":@"INVITAR";
            // Identidad y token invalidan una pulsación si cambia el contenido de la fila.
            rows[2+i*2]=@[@(PickFriend+i),[NSString stringWithFormat:@"%@   ·   %@   ·   %@",name,detail,action],key,offer[@"token"] ?: @0];
            rows[3+i*2]=@[@(RemoveFriend+i),inbox?@"RECHAZAR":@"QUITAR",key,offer[@"token"] ?: @0];
        }
        if(friendsPage) put(10,PrevFriends,@"ANTERIOR");
        if(!inbox && book) put(11,AddContact,@"AÑADIR AMIGO");
        if((friendsPage+1)*4<keys.count) put(12,NextFriends,@"SIGUIENTE");
    }
    return rows;
}
/* El control del motor conserva texto y cursor. La política de validación
 * y los atajos pertenecen al mod y usan el teclado modal de FrostFramework. */
- (int)focusedRow {
    if(menuActive) {
        if(nativePage!=NBoard || local.link.mode) return 0;
        if(socialTab==AddContact) return editName?4:2;
        return socialTab==DirectTab?8:0;
    }
    return nativeCity && (page==Typing || (page==Setup && !local.link.mode))?8:0;
}
- (NSString *)valueAtRow:(int)i {
    return (i==2?draftID:i==4?draftName:input) ?: @"";
}
- (void)fieldKey:(NSEvent *)event row:(int)row {
    int code=event.keyCode;
    if(code==48 || code==36 || code==76) {
        if(event.isARepeat) return;
        if(row==2 || row==4) {
            if(code==48 || row==2) editName=!editName;
            else [self socialPress:ConfirmContact];
            editRow=0;
        } else if(page==Typing && code!=48) { [self sendText]; editRow=0; }
        return;
    }
    NSString *v=[self valueAtRow:row];
    NSUInteger pos=editRow==row?MIN(editCursor,v.length):v.length;
    BOOL cmd=(event.modifierFlags & NSEventModifierFlagCommand)!=0;
    NSUInteger prev=pos?[v rangeOfComposedCharacterSequenceAtIndex:pos-1].location:0;
    NSUInteger next=pos<v.length?NSMaxRange([v rangeOfComposedCharacterSequenceAtIndex:pos]):v.length;
    if(code==123 || code==115) pos=cmd || code==115?0:prev;
    else if(code==124 || code==119) pos=cmd || code==119?v.length:next;
    else if(code==51 || code==117) {
        NSRange range=code==51?NSMakeRange(prev,pos-prev):NSMakeRange(pos,next-pos);
        v=[v stringByReplacingCharactersInRange:range withString:@""];
        pos=range.location;
    } else {
        NSString *s=nil;
        if(cmd && code==9) s=[NSPasteboard.generalPasteboard stringForType:NSPasteboardTypeString];
        else if(!cmd && !(event.modifierFlags & (NSEventModifierFlagControl|NSEventModifierFlagFunction))) s=event.characters;
        if(!s.length || !s.UTF8String || s.length>MPTextLimit) return;
        s=MPText(s.UTF8String);
        NSString *candidate=[v stringByReplacingCharactersInRange:NSMakeRange(pos,0) withString:s];
        if([candidate lengthOfBytesUsingEncoding:NSUTF8StringEncoding]>(page==Typing?MPTextLimit:32)) return;
        v=candidate;
        pos+=s.length;
        if(pos && pos<v.length) pos=NSMaxRange([v rangeOfComposedCharacterSequenceAtIndex:pos-1]);
    }
    if(row==2) draftID=v; else if(row==4) draftName=v; else input=v;
    editRow=row; editCursor=pos;
}
- (NSArray *)fieldValues:(int)kind {
    NSMutableArray *values=[NSMutableArray array];
    BOOL city=kind==MPCityUI;
    for(int i=0;i<MPBoardRows;i++) {
        BOOL active=city?i==8 && (page==Typing || (page==Setup && !local.link.mode)):
            !local.link.mode && (socialTab==AddContact?(i==2 || i==4):socialTab==DirectTab && i==8);
        BOOL focused=active && (i==8 || editName==(i==4));
        NSString *text=active?[self valueAtRow:i]:@"";
        NSUInteger pos=focused && editRow==i?MIN(editCursor,text.length):text.length;
        // Desplazar la ventana del chat sin cortar pares ni cambiar lo que se envía.
        if(text.length>52) {
            NSUInteger start=pos>48?pos-48:0;
            if(start) start=[text rangeOfComposedCharacterSequenceAtIndex:start].location;
            NSUInteger end=MIN(start+52,text.length);
            if(end<text.length) end=[text rangeOfComposedCharacterSequenceAtIndex:end].location;
            text=[text substringWithRange:NSMakeRange(start,end-start)];
            pos=MIN(pos-start,text.length);
        }
        [values addObject:active?@[text,@(pos),@(focused)]:@[]];
    }
    return values;
}
- (BOOL)applyFields:(MPBoard *)board kind:(int)kind opening:(BOOL)opening {
    NSArray *values=[self fieldValues:kind];
    for(int i=0;i<MPBoardRows;i++) {
        if(!board->field[i]) continue;
        NSArray *value=values[i],*before=nativeFields[i];
        if(!opening && [value isEqual:before]) continue;
        BOOL active=value.count>0,focused=active && [value[2] boolValue];
        BOOL old=before.count && [before[2] boolValue];
        if(!MPShow(board->field[i],active) || !MPShow(board->caption[i],active) ||
           !MPShow(board->focus[i],focused)) return NO;
        if(!FFUIEdit(services,MPRead,board->field[i],board->root,kind==MPCityUI?240:32,
                     active?value[0]:@"",active?[value[1] intValue]:0,focused,opening || old!=focused)) return NO;
    }
    nativeFields=values;
    return YES;
}
- (BOOL)applyRows:(NSArray *)rows board:(MPBoard *)board kind:(int)kind opening:(BOOL)opening action:(int *)tag {
    BOOL changed=opening || ![rows isEqual:nativeRows];
    MPButtonText set=changed?MPTextAPI():NULL;
    if(changed && !set) return NO;
    for(int i=0;i<(int)rows.count;i++) {
        NSArray *row=rows[i];
        if(changed && (opening || ![nativeRows[i][1] isEqual:row[1]])) {
            uintptr_t owner=0;
            if(!(kind==MPLobbyUI?MPPageRoot(NBoard,&owner):MPHRoot(kind,&owner)) || owner!=board->root ||
                !MPWidgetText(set,board->button[i],owner,row[1]) ||
                !MPShow(board->button[i],[row[1] length]>0)) return NO;
        }
        uint32_t flags=board->flags[i],bit=1u<<i;
        if(changed && (flags&32)) boardBlocked|=bit;
        if(flags&32) continue;
        BOOL edge=!!(flags&64)!=!!(nativeMask&bit);
        if(flags&64) nativeMask|=bit; else nativeMask&=~bit;
        if(!changed && edge && !(boardBlocked&bit) && (flags&9)==9 && (flags&0x90) && [row[0] intValue])
            *tag=*tag?-1:[row[0] intValue];
        boardBlocked&=~bit;
    }
    nativeRows=rows;
    return kind==MPToolsUI || kind==MPPlanUI || [self applyFields:board kind:kind opening:opening];
}
- (BOOL)syncBoard:(BOOL)opening {
    MPBoard board;
    int tag=0;
    if(!MPBoardRead(&board,MPLobbyUI) ||
       ![self applyRows:self.boardRows board:&board kind:MPLobbyUI opening:opening action:&tag]) return NO;
    if(tag>0 && !services->guard(YES)) {
        if(tag==EditID || tag==EditAlias || tag==Paste || tag==Write) editRow=0;
        if(tag!=Write) [self menuPress:tag];
    }
    return YES;
}
- (void)openNativeBoard {
    if(!nativeButton || !menuActive || nativePage || page!=Setup || ![self syncBoard:YES]) {
        nativeRows=nativeFields=nil; editRow=0;
        fprintf(stderr,"[FFMP] BOARD_FALLBACK\n"); return;
    }
    if(![self displayPage:NBoard]) { nativeRows=nativeFields=nil; return; }
    nativePage=NBoard;
    [self stopSnow]; [self.layer removeAnimationForKey:@"transition"];
    self.needsDisplay=YES;
    fprintf(stderr,"[FFMP] NATIVE_BOARD_READY frostui=3\n");
}

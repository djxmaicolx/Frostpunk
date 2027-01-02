- (void)endInvitations {
    if(receiver.remove) {
        for(NSString *key in allowedPeers)
            receiver.net.closeChannel(receiver.net.net,key.longLongValue,MPInviteChannel);
        MPUnlisten(&receiver);
    }
    allowedPeers=nil; pendingPeers=nil; offers=nil;
    if(outgoingInvite && local.link.mode==MPP2P)
        local.link.steam.closeChannel(local.link.steam.net,local.link.steam.peer,MPInviteChannel);
    outgoingInvite=0; expectedRoom=0; nextInvite=0;
}
- (void)prepareContacts {
    addresses=MPAddresses();
    MPSteam api={0};
    NSString *name=nil;
    steamID=MPFindSteam(&api,&name)?@(api.user).stringValue:nil;
    player=name ?: @"Jugador local";
    if(!menuActive) return;
    if(receiver.remove && receiver.net.user==api.user && [screen isEqual:@"guest"]) return;
    [self openContacts];
}
- (void)openContacts {
    [self endInvitations];
    BOOL guest=[screen isEqual:@"guest"];
    if(!friendsRoot) {
        NSString *base=NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory,NSUserDomainMask,YES).firstObject;
        friendsRoot=[base stringByAppendingPathComponent:@"FrostMultiplayer"];
    }
    book=MPReadBook(MPBookPath(friendsRoot,steamID),steamID);
    friendsPage=0; draftID=@""; draftName=@""; editName=NO; removing=nil;
    offers=[NSMutableDictionary dictionary];
    if(![mutedOwner isEqual:steamID]) { muted=[NSMutableDictionary dictionary]; mutedOwner=steamID; }
    allowedPeers=[NSMutableSet set];
    pendingPeers=[NSMutableDictionary dictionary];
    if(guest && (useSelector || nativeFlow) && MPAccount(steamID)) {
        BOOL ready=MPListenInvites(&receiver,steamID.longLongValue);
        fprintf(stderr,"[FFMP] INBOX_%s\n",ready?"READY":"UNAVAILABLE");
    }
    socialTab=!steamID || !(useSelector || nativeFlow)?DirectTab:guest?InboxTab:book.count?FriendsTab:DirectTab;
    nextCheck=0;
}
- (NSArray<NSString *> *)socialKeys {
    if(socialTab==InboxTab) return [offers.allKeys sortedArrayUsingSelector:@selector(compare:)];
    return [book.allKeys sortedArrayUsingComparator:^NSComparisonResult(NSString *a,NSString *b){
        NSComparisonResult order=[self->book[a] localizedCaseInsensitiveCompare:self->book[b]];
        return order==NSOrderedSame?[a compare:b]:order;
    }];
}
- (BOOL)trustedPeer:(NSString *)peer {
    if(!MPAccount(peer) || [steamID isEqual:peer]) return NO;
    if(book[peer]) return YES;
    return receiver.friends && receiver.relationship &&
           receiver.relationship(receiver.friends,peer.longLongValue)==3;
}
- (void)inboxTick:(double)now {
    if(!receiver.remove || now<nextCheck) return;
    nextCheck=now+.25;
    MPSteam current={0};
    if(!MPFindSteam(&current,NULL) || current.user!=receiver.net.user) {
        [self endInvitations]; book=nil; steamID=nil; socialTab=DirectTab;
        [self notice:@"La cuenta de Steam ha cambiado. Vuelve a abrir la sala." code:"ACCOUNT_CHANGED"];
        return;
    }
    uint64_t ids[16];
    unsigned count=MPDrainRequests(ids);
    for(unsigned i=0;i<count;i++) {
        NSString *key=@(ids[i]).stringValue;
        if(pendingPeers.count<16 && !pendingPeers[key]) pendingPeers[key]=@(now+12);
    }
    // Steam puede notificar una sola vez mientras se guarda el contacto.
    // Revalidar la confianza antes de cada intento, sin aceptar desconocidos.
    for(NSString *key in pendingPeers.allKeys) {
        if(pendingPeers[key].doubleValue<=now) { [pendingPeers removeObjectForKey:key]; continue; }
        if(allowedPeers.count>=32 || ![self trustedPeer:key]) continue;
        if(current.accept(current.net,key.longLongValue)) {
            [allowedPeers addObject:key];
            [pendingPeers removeObjectForKey:key];
            fprintf(stderr,"[FFMP] INVITE_TRANSPORT_READY\n");
        }
    }
    BOOL changed=NO;
    uint64_t wall=MPWall();
    for(NSString *key in muted.allKeys)
        if([muted[key][@"expires"] unsignedLongLongValue]<=wall) [muted removeObjectForKey:key];
    for(NSString *key in offers.allKeys) {
        NSDictionary *row=offers[key];
        if([row[@"until"] doubleValue]<=now || [row[@"expires"] unsignedLongLongValue]<=wall ||
           ![self trustedPeer:key]) {
            [offers removeObjectForKey:key]; changed=YES;
        }
    }
    for(NSString *key in allowedPeers.allObjects) {
        if([self trustedPeer:key]) continue;
        current.closeChannel(current.net,key.longLongValue,MPInviteChannel);
        [allowedPeers removeObject:key];
    }
    for(int i=0;i<8;i++) {
        uint32_t n=0; uint64_t sender=0;
        if(!current.available(current.net,&n,MPInviteChannel)) break;
        unsigned char bytes[256];
        if(!current.read(current.net,bytes,sizeof bytes,&n,&sender,MPInviteChannel)) break;
        if(n!=sizeof(MPInvitation)) continue;
        MPInvitation m; memcpy(&m,bytes,sizeof m);
        NSString *key=@(sender).stringValue;
        if(!MPValidOffer(m,current.user,wall) || ![self trustedPeer:key] ||
           [muted[key][@"token"] isEqual:@(m.token)] || (!offers[key] && offers.count>=32)) continue;
        NSDictionary *priorOffer=offers[key];
        if([priorOffer[@"token"] isEqual:@(m.token)]) {
            // Retransmitting an offer may refresh its presence but must never
            // change the terms the guest is about to accept.
            if([priorOffer[@"mode"] unsignedIntValue]!=m.mode || [priorOffer[@"map"] unsignedIntValue]!=m.map ||
               [priorOffer[@"options"] unsignedIntValue]!=(m.reserved>>1) ||
               [priorOffer[@"expires"] unsignedLongLongValue]!=m.expires) continue;
            NSMutableDictionary *repeat=priorOffer.mutableCopy;
            repeat[@"until"]=@(now+8); offers[key]=repeat.copy;
            continue;
        }
        NSString *alias=book[key];
        if(!alias && receiver.friends && receiver.name)
            alias=MPName(receiver.name(receiver.friends,sender),nil);
        NSArray *item=MPMenuLua(@"maps",@"init",m.map);
        if(item.count!=5) continue;
        [allowedPeers addObject:key];
        changed=YES;
        fprintf(stderr,"[FFMP] INVITE_RECEIVED\n");
        offers[key]=@{@"title":alias ?: @"Amigo de Steam", @"map":@(m.map),@"story":MPMapTitle(item[3],m.map,m.reserved>>1),@"options":@(m.reserved>>1),
            @"mode":@(m.mode),@"expires":@(m.expires),@"token":@(m.token),@"until":@(now+8)};
    }
    if(changed) {
        armed=0; selectorHover=0;
        if(socialTab==InboxTab && friendsPage*4>=offers.count) friendsPage=0;
        self.needsDisplay=YES;
    }
}
- (BOOL)invitationDeclined {
    MPSteam *api=&local.link.steam;
    if(local.link.mode!=MPP2P || local.session.connected) return NO;
    for(int i=0;i<8;i++) {
        uint32_t n=0; uint64_t from=0;
        unsigned char raw[256];
        if(!api->available(api->net,&n,MPInviteChannel) ||
           !api->read(api->net,raw,sizeof raw,&n,&from,MPInviteChannel)) break;
        if(n!=sizeof(MPInvitation) || from!=api->peer) continue;
        MPInvitation m; memcpy(&m,raw,sizeof m);
        if(m.reserved!=1 || m.token!=local.room.token || m.expires!=outgoingInvite ||
           m.map!=local.room.map || m.mode!=(local.room.probe?1u:2u)) continue;
        m.reserved=0;
        if(MPValidOffer(m,api->user,MPWall())) return YES;
    }
    return NO;
}
- (void)sendInvite:(double)now {
    if(!outgoingInvite || now<nextInvite || local.link.mode!=MPP2P || local.session.connected) return;
    MPSteam *api=&local.link.steam;
    MPInvitation m={MPInviteMagic,local.room.probe?1:2,local.room.map,local.room.options<<1,
                    api->peer,local.room.token,outgoingInvite};
    BOOL ok=api->send(api->net,api->peer,&m,sizeof m,2,MPInviteChannel);
    if(!nextInvite || !ok) fprintf(stderr,"[FFMP] INVITE_REQUEST queued=%d\n",ok);
    nextInvite=now+2.5;
    status=ok?@"Invitación enviada. Esperando a que tu compañero acepte…":@"No se pudo enviar la invitación. Reintentando…";
    self.needsDisplay=YES;
}
- (void)switchSocial:(int)tab {
    editRow=0; socialTab=tab; friendsPage=0; selectorHover=0; removing=nil; status=@"";
    editName=NO; draftName=@""; draftID=@"";
    [self fadeMenu:.22]; self.needsDisplay=YES;
}
- (void)saveContacts:(NSMutableDictionary *)next {
    if(!MPWriteBook(MPBookPath(friendsRoot,steamID),steamID,book,next)) {
        [self notice:@"No se pudo guardar la lista. Revisa el archivo o vuelve a entrar." code:"BOOK_UNAVAILABLE"];
        return;
    }
    book=next.copy; [self switchSocial:FriendsTab];
    [self notice:@"Lista de amigos actualizada." code:"BOOK_UPDATED"];
}
- (void)socialPress:(int)tag {
    if(tag==FriendsTab || tag==InboxTab || tag==DirectTab) { [self switchSocial:tag]; return; }
    if(tag==PrevFriends || tag==NextFriends) {
        if(tag==PrevFriends && friendsPage) friendsPage--;
        if(tag==NextFriends && (friendsPage+1)*4<self.socialKeys.count) friendsPage++;
        self.needsDisplay=YES; return;
    }
    if(tag==AddContact) {
        [self switchSocial:AddContact];
        if(MPAccount(input)) { draftID=input; editName=YES; }
        return;
    }
    if(tag==EditAlias || tag==EditID) { editName=tag==EditAlias; self.needsDisplay=YES; return; }
    MPSteam current={0};
    if(!steamID || !MPFindSteam(&current,NULL) || current.user!=(uint64_t)steamID.longLongValue) {
        [self notice:@"Vuelve a entrar con tu cuenta de Steam." code:"ACCOUNT_UNAVAILABLE"]; return;
    }
    if(tag==ConfirmContact) {
        NSString *key=[draftID stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if(!MPAccount(key) || [key isEqual:steamID]) {
            [self notice:@"Escribe el SteamID64 de otra persona (17 cifras)." code:"INVALID_ID"]; return;
        }
        if(!MPAlias(draftName)) { editName=YES; [self notice:@"Escribe un nombre para tu amigo." code:"NAME_REQUIRED"]; return; }
        NSMutableDictionary *next=book.mutableCopy;
        next[key]=MPAlias(draftName);
        [self saveContacts:next]; return;
    }
    if(tag==ForgetContact && removing && book[removing]) {
        NSMutableDictionary *next=book.mutableCopy;
        [next removeObjectForKey:removing];
        [self saveContacts:next]; return;
    }
    BOOL remove=tag>=RemoveFriend;
    NSUInteger index=friendsPage*4+tag-(remove?RemoveFriend:PickFriend);
    NSArray *keys=self.socialKeys;
    if(index>=keys.count) return;
    NSString *key=keys[index];
    NSDictionary *offer=socialTab==InboxTab?offers[key]:nil;
    if(!remove && !offer && offers[key]) {
        [self switchSocial:InboxTab];
        friendsPage=[self.socialKeys indexOfObject:key]/4;
        return;
    }
    if(remove) {
        if(offer) {
            MPInvitation reply={MPInviteMagic,[offer[@"mode"] unsignedIntValue],[offer[@"map"] unsignedIntValue],
                1,(uint64_t)key.longLongValue,[offer[@"token"] unsignedLongLongValue],[offer[@"expires"] unsignedLongLongValue]};
            current.send(current.net,key.longLongValue,&reply,sizeof reply,2,MPInviteChannel);
            fprintf(stderr,"[FFMP] INVITE_DECLINED\n");
            muted[key]=offer; [offers removeObjectForKey:key];
            if(friendsPage*4>=offers.count) friendsPage=0;
            self.needsDisplay=YES;
        } else { [self switchSocial:ForgetContact]; removing=key; }
        return;
    }
    if(offer) {
        if(![self trustedPeer:key] || [offer[@"expires"] unsignedLongLongValue]<=MPWall() ||
           [offer[@"until"] doubleValue]<=CACurrentMediaTime()) {
            [offers removeObjectForKey:key]; self.needsDisplay=YES; return;
        }
        BOOL one=[offer[@"mode"] intValue]==1;
        if(one!=probeChoice) {
            [self notice:one?@"Invitación de Una ciudad. Vuelve y elige ese modo para aceptarla.":
                           @"Invitación de Dos ciudades. Vuelve y elige ese modo para aceptarla."
                     code:"INVITE_MODE_MISMATCH"];
            return;
        }
        if(one && !MPWorldProfile()) { [self notice:@"Perfil de Una ciudad incompatible." code:"PROFILE_UNAVAILABLE"]; return; }
        gameOptions=[offer[@"options"] unsignedIntValue]; mapChoice=[offer[@"map"] unsignedIntValue];
        if(![self route:@"init"]) { [self dismiss]; return; }
    }
    input=key;
    [self connect:Steam];
    if(local.link.mode==MPP2P && offer) {
        expectedRoom=[offer[@"token"] unsignedLongLongValue];
        fprintf(stderr,"[FFMP] INVITE_ACCEPTED\n");
    }
}

static NSRect MPSocialRect(int tag,BOOL guest) {
    switch(tag) {
        case InboxTab: return NSMakeRect(240,149,264,47);
        case FriendsTab: return NSMakeRect(guest?510:359,149,260,47);
        case DirectTab: return NSMakeRect(guest?776:661,149,264,47);
        case AddContact: return NSMakeRect(477,510,326,59);
        case ForgetContact: case ConfirmContact: return NSMakeRect(465,509,350,62);
        case PrevFriends: return NSMakeRect(277,509,100,62);
        case NextFriends: return NSMakeRect(903,509,100,62);
        case EditID: return NSMakeRect(353,291,452,49);
        case EditAlias: return NSMakeRect(353,397,574,49);
        case Paste: return NSMakeRect(814,291,113,49);
    }
    BOOL remove=tag>=RemoveFriend;
    int i=tag-(remove?RemoveFriend:PickFriend);
    return NSMakeRect(remove?900:244,247+62*i,remove?137:651,59);
}
- (int)socialTarget:(NSPoint)q {
    BOOL guest=[screen isEqual:@"guest"];
    for(int tag=guest?InboxTab:FriendsTab;tag<=DirectTab;tag++)
        if(NSPointInRect(q,MPSocialRect(tag,guest))) return tag;
    if(socialTab==DirectTab) return 0;
    if(socialTab==AddContact) {
        for(NSNumber *n in @[@(EditID),@(EditAlias),@(Paste),@(ConfirmContact)])
            if(NSPointInRect(q,MPSocialRect(n.intValue,guest))) return n.intValue;
        return -1;
    }
    if(socialTab==ForgetContact) return NSPointInRect(q,MPSocialRect(ForgetContact,guest))?ForgetContact:-1;
    NSUInteger count=socialTab==InboxTab?offers.count:book.count;
    if(socialTab==FriendsTab && book && NSPointInRect(q,MPSocialRect(AddContact,guest))) return AddContact;
    if(friendsPage && NSPointInRect(q,MPSocialRect(PrevFriends,guest))) return PrevFriends;
    if((friendsPage+1)*4<count && NSPointInRect(q,MPSocialRect(NextFriends,guest))) return NextFriends;
    for(int i=0;i<4 && friendsPage*4+i<count;i++) {
        if(q.x>=748 && NSPointInRect(q,MPSocialRect(PickFriend+i,guest))) return PickFriend+i;
        if(NSPointInRect(q,MPSocialRect(RemoveFriend+i,guest))) return RemoveFriend+i;
    }
    return -1;
}
- (void)drawSocialTabs:(int)hot {
    BOOL guest=[screen isEqual:@"guest"];
    for(int tag=guest?InboxTab:FriendsTab;tag<=DirectTab;tag++) {
        NSRect r=MPSocialRect(tag,guest);
        BOOL isChosen=tag==socialTab || (tag==FriendsTab && socialTab>=AddContact);
        NSString *caption=tag==InboxTab?(offers.count?[NSString stringWithFormat:@"INVITACIONES  ·  %lu",(unsigned long)offers.count]:@"INVITACIONES"):
            tag==FriendsTab?@"MIS AMIGOS":@"ID O IP";
        MPHeading(caption,r,18,hot==tag || isChosen);
        if(isChosen) MPBox(NSMakeRect(NSMidX(r)-88,194,176,1),0xdab680,0);
    }
}
- (void)drawSocial:(int)hot {
    BOOL guest=[screen isEqual:@"guest"],inbox=socialTab==InboxTab;
    NSString *hint=nil;
    if(socialTab==AddContact) {
        MPHeading(@"STEAM ID DEL AMIGO",NSMakeRect(330,248,620,37),16,NO);
        MPHeading(@"NOMBRE EN TU LISTA",NSMakeRect(330,355,620,37),16,NO);
        for(int tag=EditAlias;tag<=EditID;tag++) {
            NSRect r=MPSocialRect(tag,guest);
            BOOL name=tag==EditAlias,focus=name==editName;
            NSString *value=name?draftName:draftID;
            MPBox(r,0x0b1219,2);
            MPLabel(value.length?[value stringByAppendingString:focus?@" ▏":@""]:name?@"Nombre o apodo":@"17 cifras",
                    NSInsetRect(r,12,0),18,value.length?0xffe6be:0xa2b4c3,NO);
            MPBox(NSMakeRect(r.origin.x,NSMaxY(r),r.size.width,1),focus?0xf9d58d:0x758396,0);
        }
        MPHeading(@"PEGAR",MPSocialRect(Paste,guest),17,hot==Paste);
        [self inscription:@"Guardar amigo" x:640 y:540 width:332 hot:hot==ConfirmContact];
        hint=@"Si el ID ya está guardado, se actualizará el nombre.";
    } else if(socialTab==ForgetContact) {
        MPSerif(@"¿Quitar de tu lista?",640,295,31,MPColor(0xffe5b3));
        MPLabel(book[removing],NSMakeRect(230,325,820,60),22,0xe5eaec,YES);
        MPLabel(removing,NSMakeRect(230,383,820,42),17,0xb7c9d2,YES);
        [self inscription:@"Quitar amigo" x:640 y:540 width:332 hot:hot==ForgetContact];
        hint=@"Tu lista de amigos de Steam se mantendrá intacta.";
    } else {
        NSArray *keys=self.socialKeys;
        NSString *headline=inbox?@"INVITACIONES RECIBIDAS":guest?@"ELIGE AL ANFITRIÓN":mapTitle.uppercaseString;
        MPHeading(headline,NSMakeRect(265,202,750,39),18,YES);
        if(!keys.count) {
            MPArt(art[6],640,295,90,25,.86);
            MPSerif(inbox?@"Sin invitaciones":@"Tu lista de amigos",640,350,28,MPColor(0xeee7d8));
            NSString *empty=inbox?@"Las invitaciones aparecerán aquí mientras estés en Unirse.":
                @"Añade el Steam ID de tu compañero una sola vez.";
            MPLabel(empty,NSMakeRect(164,381,952,50),17,0xc3d3de,YES);
        }
        for(int i=0;i<4 && friendsPage*4+i<keys.count;i++) {
            NSString *key=keys[friendsPage*4+i];
            NSDictionary *row=inbox?offers[key]:nil;
            NSRect r=MPSocialRect(PickFriend+i,guest);
            CGFloat y=NSMinY(r);
            BOOL focus=hot==PickFriend+i;
            MPBox(NSMakeRect(248,y+59,784,1),focus?0xd4b777:0x37434b,0);
            MPLabel(inbox?row[@"title"]:book[key],NSMakeRect(257,y,230,59),19,focus?0xffdd97:0xe9ebea,NO);
            if(inbox) {
                MPLabel([row[@"mode"] intValue]==1?@"Una ciudad":@"Dos ciudades",NSMakeRect(493,y+4,255,25),14,0xffd69a,NO);
                MPLabel(row[@"story"],NSMakeRect(493,y+28,255,25),14,0xbecdd4,NO);
            } else MPLabel(key,NSMakeRect(493,y,255,59),15,0xb7cbd7,NO);
            MPHeading(inbox?@"ACEPTAR":guest?@"UNIRSE":@"INVITAR",NSMakeRect(748,y,147,59),17,focus);
            MPHeading(inbox?@"RECHAZAR":@"QUITAR",MPSocialRect(RemoveFriend+i,guest),14,hot==RemoveFriend+i);
        }
        if(!inbox && book) [self inscription:@"Añadir amigo" x:640 y:540 width:315 hot:hot==AddContact];
        if(friendsPage) MPHeading(@"‹",MPSocialRect(PrevFriends,guest),44,hot==PrevFriends);
        if((friendsPage+1)*4<keys.count) MPHeading(@"›",MPSocialRect(NextFriends,guest),44,hot==NextFriends);
        hint=inbox?receiver.remove?@"Solo de amigos guardados o de Steam. Aceptar te lleva a la sala.":
            @"Invitaciones no disponibles. Usa Mis amigos o ID o IP.":
            !steamID?@"Conéctate a Steam y vuelve a entrar para ver tus amigos.":
            !book?@"No se pudo leer la lista. Se conserva el archivo original.":
            guest?@"Elige a un amigo que ya haya creado una sala.":@"Tu compañero podrá aceptar desde Unirse.";
    }
    MPLabel(status.length?status:hint,NSMakeRect(115,580,1050,50),16,status.length?0xffce89:0xbecdd4,YES);
}

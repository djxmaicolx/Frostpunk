#import <Cocoa/Cocoa.h>
#import <QuartzCore/QuartzCore.h>
#include "Session.h"
#include "Economy.h"
#include "ProbeReader.h"
#include "Pause.h"
#include "LobbyLua.h"
#include "Scenario.h"
#include "NativeButton.h"
#include "Endless.h"
#include "Difficulty.h"
#include "NativePages.h"
#include "Vanilla.h"
#include "NativeBoard.h"
#include "MenuInput.h"
#include "SelectorAssets.h"
#include "Placement.h"
#include "WorkSync.h"
#include "HostEconomy.h"
#include <ifaddrs.h>
#include "Friends.h"

static NSString *const materials[]={@"Carbón",@"Madera",@"Acero",@"Núcleos de vapor",@"Comida cruda",@"Raciones"};
static NSString *MPAddresses(void) {
    struct ifaddrs *list=NULL;
    NSMutableOrderedSet *ips=[NSMutableOrderedSet orderedSet];
    if(!getifaddrs(&list)) {
        for(struct ifaddrs *p=list;p;p=p->ifa_next) {
            if(!p->ifa_addr || p->ifa_addr->sa_family!=AF_INET) continue;
            struct in_addr a=((struct sockaddr_in *)p->ifa_addr)->sin_addr;
            char text[INET_ADDRSTRLEN];
            if(MPPrivate(a) && ntohl(a.s_addr)!=INADDR_LOOPBACK && inet_ntop(AF_INET,&a,text,sizeof text))
                [ips addObject:@(text)];
        }
        freeifaddrs(list);
    }
    return ips.count?[ips.array componentsJoinedByString:@" · "]:@"Sin IPv4 privada";
}
static NSString *MPText(const char *text);
static NSString *MPName(const char *raw,NSString *fallback) {
    if(!raw || !raw[0] || ![NSString stringWithUTF8String:raw]) return fallback;
    NSString *name=[MPText(raw) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    /* El saludo FBP1 conserva 63 bytes y el terminador. No cortar un grafema UTF-8. */
    while(name.length && [name lengthOfBytesUsingEncoding:NSUTF8StringEncoding]>63)
        name=[name substringToIndex:[name rangeOfComposedCharacterSequenceAtIndex:name.length-1].location];
    return name.length?name:fallback;
}
static BOOL MPFindSteam(MPSteam *steam,NSString **persona) {
    NSString *path=[NSBundle.mainBundle.executablePath.stringByDeletingLastPathComponent
                    stringByAppendingPathComponent:@"libsteam_api.dylib"];
    void *handle=dlopen(path.fileSystemRepresentation,RTLD_NOLOAD|RTLD_LOCAL|RTLD_LAZY);
    if(!handle) return NO;
    BOOL ok=MPSteamLoad(steam,handle,true);
    if(ok && persona) {
        void *(*friends)(void)=dlsym(handle,"SteamAPI_SteamFriends_v017");
        const char *(*name)(void *)=dlsym(handle,"SteamAPI_ISteamFriends_GetPersonaName");
        void *api=friends?friends():NULL;
        if(api && name) *persona=MPName(name(api),nil);
    }
    dlclose(handle);
    return ok;
}
static NSString *MPText(const char *text) {
    NSString *s=[NSString stringWithUTF8String:text] ?: @"?";
    NSMutableCharacterSet *bad=[NSCharacterSet.controlCharacterSet mutableCopy];
    [bad formUnionWithCharacterSet:NSCharacterSet.newlineCharacterSet];
    return [[s componentsSeparatedByCharactersInSet:bad] componentsJoinedByString:@" "];
}
static NSColor *MPColor(unsigned rgb) {
    return [NSColor colorWithSRGBRed:(rgb>>16)/255. green:((rgb>>8)&255)/255. blue:(rgb&255)/255. alpha:1];
}
static void MPBox(NSRect r,unsigned rgb,CGFloat radius) {
    [MPColor(rgb) setFill];
    [[NSBezierPath bezierPathWithRoundedRect:r xRadius:radius yRadius:radius] fill];
}
static void MPLabel(NSString *text,NSRect r,CGFloat size,unsigned rgb,BOOL center) {
    NSMutableParagraphStyle *style=[NSMutableParagraphStyle new];
    style.alignment=center?NSTextAlignmentCenter:NSTextAlignmentLeft;
    style.lineBreakMode=NSLineBreakByTruncatingTail;
    r.origin.y+=floor((r.size.height-size-3)/2);
    [text drawInRect:r withAttributes:@{NSParagraphStyleAttributeName:style,
        NSFontAttributeName:[NSFont systemFontOfSize:size weight:NSFontWeightMedium],
        NSForegroundColorAttributeName:MPColor(rgb)}];
}
enum { Toggle=1,Close,CopyID,Host,Join,Steam,Paste,Leave,Send,Pay,Accept,Refuse,Quantity,
       Trade,Chat,Write,HideChat,AskAid,CancelOffer,Row=20,ReturnStock=26,UseAid };
enum { Closed,Setup,Disconnect,Market,Typing,Lobby,Plan };
enum { MenuButton=40,CreateRoom,JoinRoom,RoomBack=46,RoomStart,OneCity,TwoCities,PlanArea,GrantPause,AskPause,OpenPlan };

static const CGFloat width=496,height=348;
static NSRect MPButton(int tag) {
    switch(tag) {
        case Close: return NSMakeRect(446,10,30,28);
        case CopyID: return NSMakeRect(387,105,89,27);
        case Host: return NSMakeRect(20,224,142,34);
        case Join: return NSMakeRect(170,224,142,34);
        case Steam: return NSMakeRect(320,224,156,34);
        case Paste: return NSMakeRect(387,180,89,34);
        case AskAid: return NSMakeRect(20,264,103,32);
        case UseAid: return NSMakeRect(129,264,104,32);
        case ReturnStock: case CancelOffer: return NSMakeRect(317,264,159,32);
        case Pay: return NSMakeRect(337,264,139,32);
        case Accept: return NSMakeRect(315,264,78,32);
        case Refuse: return NSMakeRect(398,264,78,32);
        case Quantity: return NSMakeRect(239,264,90,32);
        default: return NSMakeRect(20,91+(tag-Row)*27,456,26);
    }
}
static NSString *MPMapTitle(NSString *name,unsigned map,unsigned options) {
    if(map<=6) return name;
    NSString *variant=@[@"Resistencia",@"Constructores",@"Apacible"][options&3];
    return [NSString stringWithFormat:@"%@ · %@",variant,name];
}
@interface FMPOverlay : NSView <FFCityMod> {
    MPNode local;
    NSString *friendsRoot,*draftName,*draftID,*removing,*mutedOwner;
    NSDictionary<NSString *,NSString *> *book;
    NSMutableDictionary<NSString *,NSDictionary *> *offers,*muted;
    NSMutableSet<NSString *> *allowedPeers;
    NSMutableDictionary<NSString *,NSNumber *> *pendingPeers;
    int socialTab;
    NSUInteger friendsPage;
    BOOL editName;
    MPReceiver receiver;
    uint64_t outgoingInvite,expectedRoom;
    double nextInvite,nextCheck;
    BOOL probeChoice,showPointer,showPin,dragging,pendingSignal;
    int pointerState;
    double nextPointerLog;
    BOOL pointerAtEdge;
    double nextProbe,nextBuildings,nextMap,planZoom,lastTick,lawNotice;
    NSPoint pointerPoint,pinPoint,planCenter,dragOrigin,dragCenter;
    MPPoint signalPoint;
    BOOL pauseAllowed,followingPause;
    double nextClock,lastPointer;
    uint64_t pausePermit,pendingPause;
    double permitUntil,pauseCooldown;
    dispatch_source_t menuTicker;
    NSString *screen,*mapKey,*mapTitle;
    NSArray<NSString *> *labels;
    unsigned mapChoice,launchStep,gameOptions;
    unsigned mapProfiles[30],savedProfiles;
    int pickerStage,pickerPanel,pickerMask,pickerBound,pickerState;
    BOOL pickerLocked,pickerSettlements;
    unsigned pickerVariant;
    double pickerDeadline;
    BOOL pickerConfirm,pickerFailed,pickerArt,pickerClosing,mapUnavailable;
    double nextStep;
    BOOL menuActive,hover,citiesReady,nativeButton,nativeFlow,nativeBaseline,nativeSelected;
    BOOL selectorLoading,useSelector;
    int selectorHover;
    NSArray<NSImage *> *stories;
    CAEmitterLayer *snow;
    CALayer *menuCurtain;
    BOOL nativeInk;
    double curtainDeadline;
    BOOL revealingMenu;
    BOOL nativeOrphan;
    int nativePage;
    unsigned hiddenMenu;
    double plottedTime,plottedZoom;
    NSPoint plottedCenter;
    NSString *plottedName;
    unsigned nativeMask,boardBlocked;
    NSArray *nativeRows,*nativeFields;
    BOOL nativeCity;
    int nativeKind,editRow;
    NSUInteger editCursor;
    double nextHud,nextUIRead;
    NSArray<NSImage *> *art;
    FFTrainerSnapshot anchor;
    MPStock stock;
    double nextRead;
    uint32_t lastAid,armedTrade;
    int armed,selected,quantity;
    int page;
    BOOL chatVisible;
    NSUInteger unread,scroll;
    CGFloat previewHeight;
    NSString *input,*status,*addresses,*steamID,*player,*peerName;
    NSMutableArray<NSAttributedString *> *history;
    __weak NSResponder *previous;
}
- (void)show:(int)next;
- (void)sendText;
- (void)cityAction:(int)t;
- (void)receiveMessages;
- (void)holdWorld:(double)now;
- (NSString *)marketStatus;
- (void)hideCityUI;
- (void)updateCityUI;
- (void)beginVanilla;
- (void)menuTick;
- (void)switchSocial:(int)tab;
- (BOOL)leaveNative;
- (void)nativeGo:(int)kind;
- (NSArray<NSString *> *)socialKeys;
- (void)probeTick:(double)now;
- (BOOL)showsChat;
- (int)targetAt:(NSPoint)p;
- (NSRect)menuButton;
- (int)menuTarget:(NSPoint)p;
- (void)menuPress:(int)tag;
- (void)drawLobby;
- (void)prepareSelector;
- (void)connect:(int)action;
- (void)prepareContacts;
- (void)openContacts;
- (void)endInvitations;
- (void)drawSocial:(int)hot;
- (int)socialTarget:(NSPoint)q;
- (BOOL)route:(NSString *)action;
- (BOOL)canStart;
- (void)startSnow;
- (void)stopSnow;
- (void)fadeMenu:(CFTimeInterval)duration;
- (void)clearMenuFade;
- (void)tickMenuFade:(double)now;
- (int)selectorTarget:(NSPoint)p;
- (void)stop:(NSString *)reason;
- (void)notice:(NSString *)message code:(const char *)code;
@end
@implementation FMPOverlay
- (BOOL)expanded { return page!=Closed; }
/* Una campaña y un mapa infinito pueden jugarse en ambos modos.
 * Esperar a que enterCity valide la ciudad de la sala. El transporte
 * directo sin sala solo cuenta mientras exista un enlace. */
- (BOOL)multiplayerCity {
    return local.link.mode && (!local.room.phase || local.room.phase==Arrived);
}
- (BOOL)isFlipped { return YES; }
- (BOOL)acceptsFirstResponder { return YES; }
- (NSString *)unavailableReason { return nil; }
- (instancetype)initWithFrame:(NSRect)frame {
    if((self=[super initWithFrame:frame])) {
        self.hidden=YES; self.wantsLayer=YES;
        self.layer.backgroundColor=NSColor.clearColor.CGColor;
        self.autoresizingMask=NSViewWidthSizable|NSViewHeightSizable;
        input=@""; status=@"Ambos jugadores debéis pulsar Steam para conectar."; quantity=1;
        history=[NSMutableArray array];
        [self setAccessibilityLabel:@"Multijugador"];
    }
    return self;
}
- (NSRect)badge {
    CGFloat scale=MIN(self.bounds.size.width/1512.,self.bounds.size.height/949.);
    return NSMakeRect(6,round(37*scale)+15+round(MAX(26,MIN(42,32*scale))),48,27);
}
- (CGFloat)zoom { return MAX(.1,MIN(1,MIN((self.bounds.size.width-16)/width,(self.bounds.size.height-16)/height))); }
- (NSRect)panel {
    CGFloat z=self.zoom;
    return NSMakeRect(floor((self.bounds.size.width-width*z)/2),floor((self.bounds.size.height-height*z)/2),width*z,height*z);
}
- (void)resizeSubviewsWithOldSize:(NSSize)oldSize {
    [super resizeSubviewsWithOldSize:oldSize]; if(snow) [self startSnow]; previewHeight=0; self.needsDisplay=YES;
}
- (void)notice:(NSString *)message code:(const char *)code {
    status=message; self.needsDisplay=YES;
    fprintf(stderr,"[FrostMultiplayer] %s\n",code);
}
- (void)stop:(NSString *)reason {
    if(local.room.host && local.room.probe && local.room.phase==Arrived && local.room.peerPhase==Arrived) {
        uint64_t tokens[]={local.room.token,local.room.peerToken};
        if(MPSend(&local.link,&local.session,MPEnd,tokens,sizeof tokens)) MPFlush(&local.link);
    }
    if(local.room.probe && menuTicker)
        dispatch_source_set_timer(menuTicker,dispatch_time(DISPATCH_TIME_NOW,100*NSEC_PER_MSEC),
                                  100*NSEC_PER_MSEC,12*NSEC_PER_MSEC);
    if(local.link.mode==MPP2P && !local.session.connected)
        fprintf(stderr,"[FFMP] CONNECT_END host=%d manual=%d\n",local.room.host,[reason isEqual:@"Desconectado."]);
    MPSession *s=&local.session;
    if(local.link.mode && MPReadyPair(&local) && !(local.event && !strcmp(local.event,"LEFT"))) {
        if(MPSend(&local.link,s,MPGoodbye,&s->remoteStart,sizeof s->remoteStart)) MPFlush(&local.link);
    }
    BOOL unknown=s->stage==MPDebited || s->pendingCredit || s->refund ||
        (local.event && !strcmp(local.event,"UNKNOWN"));
    if(unknown) fprintf(stderr,"[FFMP] CHECK_BALANCE tx=%u stage=%d credit=%d refund=%d\n",
        s->outgoing.id?:s->accepted.id,s->stage,s->pendingCredit,s->refund);
    lastAid=armedTrade=0;
    if(nativeCity) [self hideCityUI];
    nextUIRead=nextHud=0; armed=0;
    [self dismiss];
    MPStop(&local.link);
    local=(MPNode){0}; nextRead=0; launchStep=0; citiesReady=NO;
    pauseAllowed=followingPause=pendingSignal=showPointer=showPin=NO;
    pausePermit=pendingPause=0; pointerState=0;
    [history removeAllObjects]; unread=scroll=0; chatVisible=NO; peerName=nil;
    input=@""; selected=0; quantity=1;
    [self notice:unknown?@"Saldo sin confirmar. Revisa ambas ciudades.":reason code:unknown?"UNKNOWN":"DISCONNECTED"];
}
- (void)setHidden:(BOOL)hidden {
    if(hidden && nativeCity) [self hideCityUI];
    if(hidden || self.hidden || menuActive) {
        [self.layer removeAnimationForKey:@"transition"];
        self.layer.contents=nil;
        self.needsDisplay=YES;
    }
    [super setHidden:hidden];
    if(hidden) { [self clearMenuFade]; [self stopSnow]; }
    if(!hidden) menuActive=NO;
    if(hidden && local.room.phase==Arrived) {
        if(!local.room.probe) {
            armed=0; nextRead=nextUIRead=0;
            local.session.nextPulse=0;
            return;
        }
        pausePermit=pendingPause=0; local.observation.pauseRequest=0;
        if(pointerState) fprintf(stderr,"[FFMP] CURSOR_SUSPENDED scene=hidden\n");
        pointerState=0; lastPointer=nextProbe=nextUIRead=0;
        showPin=showPointer=pendingSignal=NO; nextRead=0; armed=0;
        return;
    }
    if(hidden && local.link.mode && (!local.room.phase || local.room.phase==Arrived)) [self stop:@"La ciudad dejó de estar activa."];
}
- (void)dealloc { if(receiver.remove) MPUnlisten(&receiver); MPStop(&local.link); }
- (void)dismiss {
    [self clearMenuFade];
    if(nativePage && ![self leaveNative]) nativeOrphan=YES;
    [self endInvitations];
    [self stopSnow]; [self.layer removeAnimationForKey:@"transition"];
    if(!self.expanded) return;
    if(local.room.phase && local.room.phase<Preparing) {
        MPStop(&local.link); local=(MPNode){0}; peerName=nil;
    }
    editRow=0; page=Closed; armed=0; useSelector=NO; selectorHover=0;
    if(self.window.firstResponder==self) [self.window makeFirstResponder:previous];
    previous=nil;
    self.needsDisplay=YES;
}
- (void)show:(int)next {
    if(page==next) { [self dismiss]; return; }
    if(!self.expanded) previous=self.window.firstResponder;
    editRow=0; page=next; armed=0;
    if(menuActive && useSelector && !nativeFlow && !snow) { [self startSnow]; [self fadeMenu:.5]; }
    [self.window makeFirstResponder:self];
    if(page==Setup && !local.link.mode) {
        [self prepareContacts];
    }

    if(page==Typing) { chatVisible=YES; unread=scroll=0; }
    self.needsDisplay=YES;
    fprintf(stderr,"[FrostMultiplayer] PANEL_OPEN page=%d\n",page);
}
- (void)copyID:(NSPasteboard *)board {
    if(steamID.length!=17) return;
    [board clearContents];
    BOOL ok=[board setString:steamID forType:NSPasteboardTypeString];
    [self notice:ok?@"Steam ID copiado al portapapeles.":@"No se pudo copiar el Steam ID."
             code:ok?"ID_COPIED":"COPY_FAILED"];
}
- (void)connect:(int)action {
    const char *error=menuActive?NULL:MPSnapshot(&anchor,NO);
    if(error) { [self notice:@"Ciudad no disponible. Prueba de nuevo." code:error]; return; }
    double now=CACurrentMediaTime();
    uint64_t me=MPNonce(),peer=0;
    NSString *address=[input stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if(action==Steam) {
        MPSteam api={0};
        NSString *name=nil;
        if(!MPFindSteam(&api,&name)) { [self notice:@"No se detecta Steam en línea." code:"STEAM_UNAVAILABLE"]; return; }
        if(menuActive && api.user!=(uint64_t)steamID.longLongValue) {
            [self notice:@"La cuenta ha cambiado. Vuelve a abrir la sala." code:"ACCOUNT_CHANGED"]; return;
        }
        peer=strtoull(address.UTF8String,NULL,10);
        if(!MPAccount(address) || peer==api.user) {
            [self notice:@"Escribe el SteamID64 del otro jugador." code:"INVALID_ID"]; return;
        }
        player=name ?: @"Jugador local";
        me=api.user; api.peer=peer; local.link.steam=api; local.link.mode=MPP2P;
    } else if(!MPLan(&local.link,address.UTF8String,action==Host,MPPort)) {
        [self notice:@"Revisa la IPv4 privada y el puerto 27020." code:"LAN_FAILED"]; return;
    }
    if(menuActive) [self endInvitations];
    MPBegin(&local.session,me,peer,now);
    if(menuActive) {
        roomInit(&local.room,[screen isEqual:@"host"],mapChoice,now);
        local.room.probe=probeChoice;
        if(local.room.host) local.room.options=gameOptions;
        if(action==Steam && local.room.host) outgoingInvite=MPWall()+45000;
        planCenter=NSZeroPoint; planZoom=2;
        nextClock=0; followingPause=pauseAllowed=NO; pausePermit=pendingPause=0; permitUntil=pauseCooldown=0;
        nextPointerLog=0; pointerState=0; pointerAtEdge=NO;
        nextProbe=nextBuildings=nextMap=lastTick=lawNotice=0; showPointer=showPin=pendingSignal=dragging=NO;
        local.readOnly=YES;
    } else {
        local.context=&anchor; local.apply=MPApplyCity; local.readOnly=!MPResolve();
    }
    snprintf(local.player,sizeof local.player,"%s",[player isEqual:@"Jugador local"]?"Mac":player.UTF8String);
    input=@""; stock=MPExport(&anchor);
    [self notice:action==Host?@"Esperando a la IP indicada…":@"Conectando…"
        code:action==Host?"LISTEN":action==Join?"JOIN":"STEAM"];
}
- (void)line:(NSString *)message incoming:(BOOL)incoming {
    NSString *author=incoming?peerName:player;
    NSMutableAttributedString *line=[[NSMutableAttributedString alloc] initWithString:
        [author stringByAppendingString:@"   "] attributes:@{
        NSFontAttributeName:[NSFont boldSystemFontOfSize:13],
        NSForegroundColorAttributeName:MPColor(incoming?0xa9eef0:0xffd69a)}];
    [line appendAttributedString:[[NSAttributedString alloc] initWithString:message attributes:@{
        NSFontAttributeName:[NSFont systemFontOfSize:13 weight:NSFontWeightMedium],
        NSForegroundColorAttributeName:MPColor(0xf5fbff)}]];
    [history addObject:line]; previewHeight=0;
    if(history.count>48) [history removeObjectAtIndex:0];
    if(incoming && !chatVisible) unread=MIN(99,unread+1);
    if(incoming && scroll) scroll=MIN(history.count-1,scroll+1);
    if(!incoming) scroll=0;
    self.needsDisplay=YES;
}
- (void)events {
    if(local.event) {
        NSString *code=@(local.event);
        NSDictionary *messages=@{@"CONNECTED":
            local.readOnly?@"Conectado · solo lectura":@"Conectado · selecciona un recurso para enviar.",
            @"OFFER":@"Puedes aceptar o rechazar el envío.",@"REJECTED":@"Envío rechazado. No se ha cobrado.",
            @"APPROVED":@"Aceptado. Esperando al emisor.",@"IN_TRANSIT":@"Descontado. Esperando entrega.",
            @"CANCELLING":@"Cancelando oferta…",@"CANCELLED":@"Oferta cancelada sin cobro.",
            @"RETURNING":@"Recuperando el resto…",@"DOCK":@"Falta espacio. Libera almacén o devuelve el resto.",
            @"REFUND_WAIT":@"Libera espacio para recuperar el resto.",
            @"RECEIVED":@"Recurso recibido.",@"SENDING":@"Oferta enviada. Aún no se ha cobrado.",@"SENT":@"Entrega confirmada.",
            @"PARTIAL":@"Entrega parcial. Comprueba los saldos.",@"REFUNDED":@"Resto recuperado en tu almacén.",
            @"NO_DEBIT":@"No se pudo descontar. Comprueba el saldo.",@"UNAVAILABLE":@"Recurso no disponible."};
        [self notice:messages[code] ?: code code:local.event];
        local.event=NULL; nextRead=0;
    }
}
- (void)receiveMessages {
    if(!peerName) peerName=MPName(local.session.name,@"Compañero");
    for(unsigned i=0;i<local.count;i++) [self line:MPText(local.inbox[i]) incoming:YES];
    if(local.count) fprintf(stderr,"[FrostMultiplayer] CHAT_RECEIVED count=%u\n",local.count);
    MPTrade aid=local.session.aid;
    if(aid.id && aid.id!=lastAid) {
        lastAid=aid.id;
        NSString *text=[NSString stringWithFormat:@"SOS · Necesito %d de %@",aid.amount,materials[aid.kind]];
        [self line:text incoming:YES];
        [self notice:text code:"AID_RECEIVED"];
    }
    [self events];
}
- (NSString *)marketStatus {
    MPSession *s=&local.session;
    if(s->pendingCredit) return [NSString stringWithFormat:@"Falta espacio para %d de %@.",s->pendingCredit,materials[s->accepted.kind]];
    if(s->refund) return [NSString stringWithFormat:@"Libera espacio para recuperar %d de %@.",s->refund,materials[s->outgoing.kind]];
    if(s->stage==MPDebited) return @"En tránsito. Espera la confirmación antes de salir.";
    if(s->accepted.id) return @"Aceptado. Esperando al emisor.";
    if(s->offer.id) return @"La oferta se conserva mientras sigáis conectados.";
    if(s->peerHidden) return @"Tu compañero está fuera de la vista de ciudad.";
    if(!s->hasStock || CACurrentMediaTime()-s->lastCity>5) return @"Esperando saldos actuales…";
    if(!s->outgoing.id && CACurrentMediaTime()<s->aidUntil)
        return [NSString stringWithFormat:@"SOS · Solicita %d de %@. Pulsa Atender para preparar.",s->aid.amount,materials[s->aid.kind]];
    return status;
}
#include "ProbeView.inc"
#include "Friends.inc"
#include "NativeBoard.inc"
#include "NativePages.inc"
#include "NativePlot.inc"
#include "NativeCity.inc"
#include "Vanilla.inc"
#include "Lobby.inc"
- (void)cityTick {
    if(!local.link.mode) return;
    double now=CACurrentMediaTime();
    if(local.room.probe) {
        if(now-lastTick<.016) return;
        lastTick=now;
        if(local.room.phase==Arrived && ![self checkWorld:now]) return;
    }
    if(local.room.phase && ![self enterCity:now]) return;
    if(!local.room.probe && local.room.phase==Arrived &&
       (self.hidden || menuActive || self.superview.hidden || !self.window.isKeyWindow || !services->inCity())) {
        [self holdWorld:now]; return;
    }
    if(!self.hidden && !menuActive && self.window && now>=nextUIRead && services->inCity()) {
        [self updateCityUI];
        nextUIRead=local.room.probe?now+.03:0;
        if(!local.link.mode) return; // Desconexión desde el panel nativo.
    }
    BOOL refreshed=now>=nextRead;
    if(refreshed) {
        FFTrainerSnapshot snap;
        const char *error=MPSnapshot(&snap,NO);
        if(error && local.room.phase==Arrived) { [self holdWorld:now]; return; }
        if(!error && local.room.phase==Arrived && anchor.layout!=snap.layout) {
            /* El HUD se reconstruye al salir de algunos paneles. Solo
             * renovar la barra si el estado y la economía son los mismos. */
            FFTrainerSnapshot replacement=anchor;
            replacement.layout=snap.layout;
            if(MPSameCity(&replacement,&snap)) anchor=snap;
        }
        if(error || !MPSameCity(&anchor,&snap)) {
            fprintf(stderr,"[FrostMultiplayer] %s\n",error?:"CITY_CHANGED");
            [self stop:@"Ciudad no disponible o modificada."]; return;
        }
        // Responder solo con una lectura posterior a la petición, incluso tras volver de un panel.
        if(local.room.probe && local.room.host && MPStockFresh(&local.mirror,now))
            local.mirror.ready=true;
        stock=MPExport(&snap); nextRead=now+(local.room.probe?.5:1);
    }
    if(local.holding) {
        local.holding=false; local.session.nextPulse=local.session.nextCity=0; nextProbe=nextBuildings=nextClock=nextMap=0;
        fprintf(stderr,"[FFMP] CITY_RESUME pending=%u incoming=%u\n",local.works.pending,local.works.waiting);
    }
    BOOL hadStock=local.session.hasStock;
    double last=local.session.lastCity;
    BOOL connected=local.session.connected;
    if(!MPTick(&local,now,&stock)) {
        BOOL timeout=local.event && !strcmp(local.event,"TIMEOUT");
        fprintf(stderr,"[FrostMultiplayer] %s\n",timeout?"TIMEOUT":"LINK_FAILED");
        [self stop:timeout?@"Tiempo de conexión agotado.":@"Conexión cerrada. Comprueba la red y la versión."];
        return;
    }
    if(local.room.probe) {
        if(local.works.ended) { [self stop:@"El anfitrión terminó la sesión."]; return; }
        // El anuncio Arrived puede haber llegado en este mismo lote.
        if(!citiesReady && local.room.peerPhase==Arrived && ![self enterCity:now]) return;
        if(citiesReady) [self probeTick:now];
        return;
    }
    if(!connected && local.session.connected) {
        peerName=MPName(local.session.name,@"Compañero");
        if([peerName isEqual:@"Mac"]) peerName=@"Compañero";
        if([peerName isEqual:player]) peerName=[peerName stringByAppendingString:@" · 2"];
        [self dismiss]; chatVisible=YES;
    }
    [self receiveMessages];
    if(!hadStock && local.session.hasStock) fprintf(stderr,"[FrostMultiplayer] SNAPSHOT_RECEIVED\n");
    if(last!=local.session.lastCity || refreshed) self.needsDisplay=YES;
}
#include "Controls.inc"
- (NSView *)hitTest:(NSPoint)point {
    return !self.hidden && [self targetAt:[self convertPoint:point fromView:self.superview]]?self:nil;
}
- (void)sendText {
    if(!local.session.connected || !input.length) return;
    NSData *utf=[input dataUsingEncoding:NSUTF8StringEncoding];
    if(!utf.length || utf.length>MPTextLimit) return;
    if(!MPSend(&local.link,&local.session,MPChat,utf.bytes,(uint32_t)utf.length)) {
        [self stop:@"Error al enviar."]; return;
    }
    [self line:input incoming:NO]; input=@"";
}
- (void)append:(NSString *)text {
    if(!text.length || !text.UTF8String || text.length>MPTextLimit || (local.link.mode && !local.session.connected)) return;
    NSString *clean=MPText(text.UTF8String);
    NSString *next=[input stringByAppendingString:clean];
    if([next lengthOfBytesUsingEncoding:NSUTF8StringEncoding]<=(local.link.mode?MPTextLimit:32)) input=next;
    self.needsDisplay=YES;
}
- (void)keyDown:(NSEvent *)event {
    if(page!=Typing && (page!=Setup || local.link.mode)) return;
    int focused=self.focusedRow;
    if(focused) { [self fieldKey:event row:focused]; return; }
    if(menuActive && (useSelector || nativePage==NBoard) && socialTab==AddContact) {
        if(event.keyCode==48) editName=!editName;
        else if(event.keyCode==36 || event.keyCode==76) {
            if(editName) [self socialPress:ConfirmContact]; else editName=YES;
        } else {
            NSString *v=editName?draftName:draftID;
            if(event.keyCode==51 || event.keyCode==117) {
                if(v.length) v=[v substringToIndex:[v rangeOfComposedCharacterSequenceAtIndex:v.length-1].location];
            } else {
                NSString *extra=nil;
                if(event.modifierFlags & NSEventModifierFlagCommand) {
                    if(event.keyCode==9) extra=[NSPasteboard.generalPasteboard stringForType:NSPasteboardTypeString];
                } else if(!(event.modifierFlags & (NSEventModifierFlagControl|NSEventModifierFlagFunction))) extra=event.characters;
                if(extra.length && extra.length<=64) {
                    NSString *next=[v stringByAppendingString:MPText(extra.UTF8String)];
                    if([next lengthOfBytesUsingEncoding:NSUTF8StringEncoding]<=32) v=next;
                }
            }
            if(editName) draftName=v; else draftID=v;
        }
        self.needsDisplay=YES; return;
    }
    if(menuActive && (useSelector || nativePage==NBoard) && socialTab!=DirectTab) return;
    if(event.keyCode==36 || event.keyCode==76) [self sendText];
    else if(event.keyCode==51 || event.keyCode==117) {
        if(input.length) input=[input substringToIndex:[input rangeOfComposedCharacterSequenceAtIndex:input.length-1].location];
    } else if(event.modifierFlags & NSEventModifierFlagCommand) {
        if(event.keyCode==9) [self append:[NSPasteboard.generalPasteboard stringForType:NSPasteboardTypeString]];
    } else if(!(event.modifierFlags & (NSEventModifierFlagControl|NSEventModifierFlagFunction))) [self append:event.characters];
    self.needsDisplay=YES;
}
- (void)keyUp:(NSEvent *)event { (void)event; }
- (void)mouseDown:(NSEvent *)event {
    NSPoint pos=[self convertPoint:event.locationInWindow fromView:nil];
    armed=[self targetAt:pos];
    armedTrade=armed==CancelOffer?local.session.outgoing.id:armed==ReturnStock?local.session.accepted.id:
        armed==UseAid?local.session.aid.id:local.session.offer.id;
    if(armed==PlanArea) { dragging=NO; dragOrigin=pos; dragCenter=planCenter; }
    self.needsDisplay=YES;
}
- (void)mouseUp:(NSEvent *)event {
    int t=armed; armed=0; self.needsDisplay=YES;
    if(self.hidden || t<=0 || t!=[self targetAt:[self convertPoint:event.locationInWindow fromView:nil]]) return;
    if((t==UseAid && armedTrade!=local.session.aid.id) ||
       (t==CancelOffer && armedTrade!=local.session.outgoing.id) ||
       (t==ReturnStock && armedTrade!=local.session.accepted.id) ||
       ((t==Accept || t==Refuse) && armedTrade!=local.session.offer.id)) return;
    if(self.onPlan && t==PlanArea) { [self signalAt:[self convertPoint:event.locationInWindow fromView:nil]]; return; }
    [self cityAction:t];
}
- (void)cityAction:(int)t {
    if(t==GrantPause && local.room.probe && local.room.host && citiesReady) {
        pauseAllowed=!pauseAllowed; pausePermit=0; return;
    }
    if(t==OpenPlan && !local.room.host && local.room.probe) { [self show:Plan]; return; }
    if(t==AskPause && self.onPlan) {
        MPObservation *obs=&local.observation;
        if(CACurrentMediaTime()-obs->received<1 && obs->remote.permit) pendingPause=obs->remote.permit;
        return;
    }
    if(menuActive) { [self menuPress:t]; return; }
    if(t==Toggle) { [self show:local.session.connected?Disconnect:Setup]; return; }
    if(t==Trade) { [self show:Market]; return; }
    if(t==HideChat || (t==Chat && page==Typing)) {
        chatVisible=NO;
        if(page==Typing) [self dismiss];
        self.needsDisplay=YES; return;
    }
    if(t==Chat || t==Write) { if(page!=Typing) [self show:Typing]; return; }
    if(!self.expanded) return;
    if(t==Close) { [self dismiss]; return; }
    if(t>=Host && t<=Steam) [self connect:t];
    else if(t==CopyID) [self copyID:NSPasteboard.generalPasteboard];
    else if(t==Paste) { input=@""; [self append:[NSPasteboard.generalPasteboard stringForType:NSPasteboardTypeString]]; }
    else if(t==Leave) [self stop:@"Desconectado."];
    else if(t==Send) [self sendText];
    else if(t>=Row && t<Row+6) selected=t-Row;
    else if(page==Market && t==UseAid && CACurrentMediaTime()<local.session.aidUntil) {
        selected=local.session.aid.kind; quantity=local.session.aid.amount; local.session.aidUntil=0;
        [self notice:@"Revisa la cantidad y pulsa Enviar para ofrecerla." code:"AID_SELECTED"];
    } else if(page==Market && t==AskAid) {
        MPSession *s=&local.session;
        double now=CACurrentMediaTime();
        if(!MPReadyPair(&local) || local.holding || !s->hasStock || now-s->lastCity>5 ||
           stock.stock[selected]<0 || s->stock.stock[selected]<0 || MPTradeBusy(s)) {
            [self notice:@"Recurso no disponible." code:"UNAVAILABLE"]; return;
        }
        if(now<s->nextAid) { [self notice:@"Espera unos segundos para pedir más ayuda." code:"AID_LIMIT"]; return; }
        MPTrade aid={++s->aidID,selected,quantity};
        if(!MPTradeSend(&local,MPAid,aid)) { [self stop:@"Error al pedir ayuda."]; return; }
        s->nextAid=now+5;
        [self line:[NSString stringWithFormat:@"SOS · Necesito %d de %@",quantity,materials[selected]] incoming:NO];
        [self notice:@"Solicitud enviada por el chat." code:"AID_SENT"];
    }
    else if(t==Quantity) quantity=quantity==1?10:quantity==10?50:1;
    else if(t==Accept || t==Refuse || t==Pay || t==CancelOffer || t==ReturnStock) {
        uint64_t session=local.session.challenge;
        uint32_t offer=local.session.offer.id,outgoing=local.session.outgoing.id,accepted=local.session.accepted.id;
        int kind=selected,amount=quantity;
        dispatch_async(dispatch_get_main_queue(), ^{
            if(self->page!=Market || !self.window.isKeyWindow || self.hidden || self->local.session.challenge!=session ||
               self->local.session.offer.id!=offer || self->local.session.outgoing.id!=outgoing ||
               self->local.session.accepted.id!=accepted || self->local.holding || !services->inCity()) return;
            double now=CACurrentMediaTime();
            BOOL ok=t==CancelOffer?MPCancelTrade(&self->local,now):
                t==ReturnStock?MPReturnRemainder(&self->local):t==Pay?MPPay(&self->local,kind,amount,now):MPDecide(&self->local,t==Accept,now);
            if(!ok) [self stop:@"Se perdió la conexión."];
            else [self events];
        });
    }
}
- (void)button:(int)tag text:(NSString *)text primary:(BOOL)primary {
    NSRect r=MPButton(tag);
    MPBox(r,armed==tag?0xcde1ed:primary?0x9edce4:0x283e4c,6);
    MPLabel(text,r,13,(armed==tag || primary)?0x0d2630:0xe8f1f5,YES);
}
- (void)field:(NSRect)r hint:(NSString *)hint {
    MPBox(r,0x354e60,6); MPBox(NSInsetRect(r,1,1),0x09131b,5);
    if(!input.length) { MPLabel(hint,NSInsetRect(r,10,0),13,0x93aebd,NO); return; }
    NSMutableParagraphStyle *style=[NSMutableParagraphStyle new];
    style.lineBreakMode=NSLineBreakByTruncatingHead;
    [[input stringByAppendingString:@"▏"] drawInRect:NSInsetRect(r,10,(r.size.height-17)/2)
        withAttributes:@{NSParagraphStyleAttributeName:style,NSFontAttributeName:[NSFont systemFontOfSize:13],
                         NSForegroundColorAttributeName:MPColor(0xeaf6fa)}];
}
#include "LobbyUI.inc"
#include "Panels.inc"
@end
NSView<FFCityMod> *FrostCreateModV1(const FFModHostV1 *host,NSRect bounds) {
    if(!host || host->version!=1 || services) return nil;
    services=host;
    return [[FMPOverlay alloc] initWithFrame:bounds];
}

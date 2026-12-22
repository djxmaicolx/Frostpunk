/* Selector experimental. Coordenadas compartidas entre dibujo y ratón. */
- (void)prepareSelector {
    if(selectorLoading || art) return;
    selectorLoading=YES;
    NSString *root=NSBundle.mainBundle.resourcePath;
    __weak FMPOverlay *weak=self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{
        @autoreleasepool {
            NSArray *pixels=MPLoadArt(root,menuTextures,sizeof menuTextures/sizeof *menuTextures);
            dispatch_async(dispatch_get_main_queue(),^{
                FMPOverlay *view=weak;
                if(!view) return;
                view->art=MPImages(pixels,menuTextures);
                view->selectorLoading=NO;
                fprintf(stderr,"[FFMP] SELECTOR_%s\n",view->art?"READY":"FALLBACK");
            });
            if(!pixels) return;
            NSArray *storyPixels=MPLoadArt(root,storyTextures,sizeof storyTextures/sizeof *storyTextures);
            dispatch_async(dispatch_get_main_queue(),^{
                FMPOverlay *view=weak;
                if(!view) return;
                NSArray *tiles=MPImages(storyPixels,storyTextures);
                if(tiles.count==10)
                    view->stories=@[tiles[0],tiles[1],tiles[2],tiles[3],tiles[4],tiles[5],tiles[6],
                                    tiles[3],tiles[2],tiles[1],tiles[7],tiles[8],tiles[9],tiles[0]];
                view.needsDisplay=YES;
                fprintf(stderr,"[FFMP] STORY_ART count=%lu\n",(unsigned long)view->stories.count);
            });
        }
    });
}
- (CGFloat)selectorScale {
    return MAX(.01,MIN(self.bounds.size.width/1280.,self.bounds.size.height/760.));
}
static void MPArt(NSImage *image,CGFloat x,CGFloat y,CGFloat w,CGFloat h,CGFloat alpha) {
    if(alpha<=0) return;
    [image drawInRect:NSMakeRect(x-w/2,y-h/2,w,h) fromRect:NSZeroRect
        operation:NSCompositingOperationSourceOver fraction:alpha respectFlipped:YES hints:nil];
}
/* Solo para la vista de compatibilidad. La página nativa usa UIPicture.
 * Reutilizar el plano de color firmado, sin mantener otra copia de los PNG. */
static void MPHands(int focus,CGFloat left,CGFloat right) {
    static NSArray<NSImage *> *hands;
    static dispatch_once_t once;
    dispatch_once(&once,^{
        const unsigned char *src[]={FFUI_create,FFUI_join};
        MPTexture sizes[2]={0};
        NSMutableArray *images=[NSMutableArray array];
        for(int i=0;i<2;i++) {
            sizes[i]=(MPTexture){.w=512,.h=512,.cols=1,.rows=1,.step=1};
            NSMutableData *data=[NSMutableData dataWithLength:512*512*4];
            unsigned char *dst=data.mutableBytes;
            for(int j=0;j<512*512*4;j+=4) {
                unsigned a=src[i][j+3];
                for(int c=0;c<3;c++) dst[j+c]=(src[i][j+2-c]*a+127)/255;
                dst[j+3]=a;
            }
            [images addObject:data];
        }
        hands=MPImages(images,sizes);
    });
    if(hands.count!=2) return;
    for(int i=0;i<2;i++) MPArt(hands[i],i?right:left,i?320:283,274,274,focus==i+1?1:(focus?.48:.76));
}
static void MPSerif(NSString *text,CGFloat x,CGFloat y,CGFloat size,NSColor *color) {
    NSFont *font=[NSFont fontWithName:@"Baskerville" size:size] ?: [NSFont systemFontOfSize:size];
    NSShadow *shadow=[NSShadow new];
    shadow.shadowColor=NSColor.blackColor; shadow.shadowBlurRadius=4; shadow.shadowOffset=NSMakeSize(0,-1);
    NSDictionary *attrs=@{NSFontAttributeName:font,NSForegroundColorAttributeName:color,NSShadowAttributeName:shadow};
    NSSize actual=[text sizeWithAttributes:attrs];
    [text drawAtPoint:NSMakePoint(x-actual.width/2,y-actual.height/2) withAttributes:attrs];
}
static NSImage *MPSelectorMask(BOOL glow) {
    NSBitmapImageRep *bitmap=[[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
        pixelsWide:256 pixelsHigh:256 bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES
        isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:1024 bitsPerPixel:32];
    unsigned char *data=bitmap.bitmapData;
    for(int y=0;y<256;y++) for(int x=0;x<256;x++) {
        double dx=(x-127.5)/128,dy=(y-127.5)/128,t=y/255.;
        double a=glow?pow(MAX(0,1-dx*dx-dy*dy),4):t*t*(3-2*t);
        *data++=glow?255*a:0; *data++=glow?207*a:0; *data++=glow?123*a:0; *data++=255*a;
    }
    NSImage *image=[[NSImage alloc] initWithSize:NSMakeSize(256,256)];
    [image addRepresentation:bitmap];
    return image;
}
#include "MenuMotion.inc"
/* Todos los rectángulos se expresan en el mismo espacio de 1280 × 760.
 * El contenido de la ilustración tiene la proporción de la receta, no del DDS. */
static NSRect MPZone(int tag) {
    switch(tag) {
        case Close: case RoomBack: return NSMakeRect(523,657,234,64);
        case OneCity: case CreateRoom: return NSMakeRect(66,163,535,487);
        case TwoCities: case JoinRoom: return NSMakeRect(679,163,535,487);
        case RoomStart: return NSMakeRect(460,514,360,61);
        case CopyID: return NSMakeRect(819,297,138,46);
        case Paste: return NSMakeRect(819,397,138,54);
        case Host: case Join: return NSMakeRect(315,490,308,66);
        case Steam: return NSMakeRect(657,490,308,66);
        default: return NSZeroRect;
    }
}
- (int)selectorTarget:(NSPoint)p {
    CGFloat s=self.selectorScale;
    NSPoint q=NSMakePoint((p.x-NSMidX(self.bounds))/s+640,(p.y-NSMidY(self.bounds))/s+380);
    if(local.room.phase>=Preparing) return -1;
    BOOL modes=[screen isEqual:@"modes"] && !local.link.mode;
    if(NSPointInRect(q,MPZone(RoomBack))) return modes?Close:RoomBack;
    if(local.link.mode) return self.canStart && NSPointInRect(q,MPZone(RoomStart))?RoomStart:-1;
    if(modes || [screen isEqual:@"home"]) {
        int first=modes?OneCity:CreateRoom;
        if(NSPointInRect(q,MPZone(first))) return first;
        if(NSPointInRect(q,MPZone(first+1))) return first+1;
    } else if([screen isEqual:@"guest"] || [screen isEqual:@"host"]) {
        int social=[self socialTarget:q];
        if(social) return social;
        if(steamID && NSPointInRect(q,MPZone(CopyID))) return CopyID;
        if(NSPointInRect(q,MPZone(Paste))) return Paste;
        if(NSPointInRect(q,MPZone(Steam))) return Steam;
        if(NSPointInRect(q,MPZone(Host))) return [screen isEqual:@"host"]?Host:Join;
    }
    return -1;
}
static void MPDots(CGFloat y,CGFloat half) {
    for(int i=-34;i<=34;i++) if(abs(i)>2) {
        [[NSColor colorWithWhite:.86 alpha:.46*(1-pow(i/35.,4))] setFill];
        NSRectFillUsingOperation(NSMakeRect(640+i*half/34.,y,1,1),NSCompositingOperationSourceOver);
    }
}
- (void)inscription:(NSString *)title x:(CGFloat)x y:(CGFloat)y width:(CGFloat)w hot:(BOOL)focus {
    static NSImage *glow; static dispatch_once_t once;
    dispatch_once(&once,^{ glow=MPSelectorMask(YES); });
    if(focus) MPArt(glow,x,y,w*1.65,144,.37);
    MPArt(art[4],x,y,w,49,focus?1:.75);
    for(int dx=-1;dx<=1;dx+=2) for(int dy=-1;dy<=1;dy+=2) {
        [NSGraphicsContext saveGraphicsState];
        NSAffineTransform *mirror=[NSAffineTransform transform];
        [mirror translateXBy:x+dx*(w*.39) yBy:y+dy*22];
        [mirror scaleXBy:dx yBy:dy]; [mirror rotateByDegrees:180]; [mirror concat];
        MPArt(art[5],0,0,45,22,focus?1:.75);
        [NSGraphicsContext restoreGraphicsState];
    }
    MPSerif(title,x,y-1,w>=300?25:22,MPColor(focus?0xffe6a5:0xe1e1dc));
}
- (void)drawChoices:(int)hot modes:(BOOL)modes {
    for(int i=0;i<2;i++) {
        int tag=(modes?OneCity:CreateRoom)+i;
        CGFloat x=NSMidX(MPZone(tag)),y=528+(armed==tag?2:0);
        BOOL focus=hot==tag;
        NSString *title=labels[i+1].lowercaseString;
        if(title.length) title=[[[title substringToIndex:1] uppercaseString] stringByAppendingString:[title substringFromIndex:1]];
        [self inscription:title x:x y:y width:318 hot:focus];
        NSString *sub=modes?(i?@"Aliados en el hielo":@"Un mismo generador"):(i?@"Como invitado":@"Como anfitrión");
        MPSerif(sub,x,y+41,18,MPColor(focus?0xfff2d4:0xd9dddf));
        NSString *line1=modes?(i?@"Cada uno gobierna su ciudad. Intercambiad":@"Mientras uno construye viviendas, el otro"):
            (i?@"Acepta una invitación, elige a un amigo":@"Elige el escenario y comparte");
        NSString *line2=modes?(i?@"comida y madera para superar el invierno.":@"puede levantar una cocina o un taller."):
            (i?@"o usa el ID o la red local.":@"tu invitación con otro jugador.");
        MPLabel(line1,NSMakeRect(x-190,y+53,380,21),12,focus?0xa9e4ed:0x84b6c1,YES);
        MPLabel(line2,NSMakeRect(x-190,y+70,380,21),12,focus?0xa9e4ed:0x84b6c1,YES);
        MPArt(art[6],x,y+100,64,18,.85);
    }
    NSString *note=status.length?status:!modes && probeChoice?@"Prueba · El anfitrión firma las leyes. Las simulaciones pueden diferir.":@"";
    MPLabel(note,NSMakeRect(175,629,930,26),13,0xffd69a,YES);
}
#include "FriendsUI.inc"
- (void)drawInvitation:(int)hot {
    [self drawSocialTabs:hot];
    if(socialTab!=DirectTab) { [self drawSocial:hot]; return; }
    BOOL host=[screen isEqual:@"host"];
    MPHeading(host?mapTitle.uppercaseString:player,NSMakeRect(215,206,850,40),20,YES);
    MPHeading(@"RED LOCAL",NSMakeRect(320,251,154,42),15,NO);
    MPLabel(addresses,NSMakeRect(490,251,460,42),17,0xe5e8eb,NO);
    MPHeading(@"TU STEAM ID",NSMakeRect(320,299,154,42),15,NO);
    MPLabel(steamID ?: @"No disponible",NSMakeRect(490,299,309,42),17,0xe5e8eb,NO);
    if(steamID) MPHeading(@"COPIAR",MPZone(CopyID),16,hot==CopyID);
    MPArt(art[6],640,353,72,19,.9);
    MPHeading(host?@"ID O IP DEL INVITADO":@"ID O IP DEL ANFITRIÓN",NSMakeRect(231,365,818,35),16,NO);
    NSRect field=NSMakeRect(332,407,470,40);
    [[NSColor colorWithWhite:0 alpha:.65] setFill]; NSRectFillUsingOperation(field,NSCompositingOperationSourceOver);
    MPLabel(input.length?[input stringByAppendingString:@" ▏"]:@"Escribe el SteamID64 o la IPv4 privada",
            NSInsetRect(field,9,0),17,input.length?0xffdf9f:0x9caebd,NO);
    MPBox(NSMakeRect(332,447,470,1),0xbca375,0);
    MPHeading(@"PEGAR",MPZone(Paste),16,hot==Paste);
    [self inscription:host?@"Crear por LAN":@"Unirse por LAN" x:469 y:523 width:293 hot:hot==Host || hot==Join];
    [self inscription:host?@"Invitar por Steam":@"Unirse por Steam" x:811 y:523 width:293 hot:hot==Steam];
    MPLabel(status.length?status:host?@"Tu compañero recibirá la invitación en Unirse.":@"También puedes elegir a un amigo o aceptar una invitación.",
            NSMakeRect(110,579,1060,46),16,0xe8c993,YES);
}
- (void)drawWaiting:(int)hot {
    MPRoom r=local.room;
    MPSerif(r.map?mapTitle:@"Esperando escenario",640,227,37,MPColor(0xffe3ab));
    MPHeading(r.host?@"ANFITRIÓN":@"INVITADO",NSMakeRect(225,290,370,38),17,NO);
    MPHeading(r.host?@"INVITADO":@"ANFITRIÓN",NSMakeRect(685,290,370,38),17,NO);
    MPLabel(player,NSMakeRect(222,327,376,43),21,0xffe6b7,YES);
    MPLabel(peerName ?: @"Esperando…",NSMakeRect(682,327,376,43),21,0xd3e3ed,YES);
    MPArt(art[6],640,347,70,19,.95);
    NSString *hint=!local.session.connected?status:!r.peerPhase?@"Verificando la sala…":
        r.phase>=Preparing?@"Preparando el escenario en los dos Mac…":
        r.phase==Accepted?@"Listo. Esperando al anfitrión…":
        r.host?(self.canStart?@"Los dos jugadores están listos.":@"Esperando a que tu compañero esté listo."):
        @"Al confirmar, el anfitrión podrá iniciar una partida nueva.";
    MPLabel(hint,NSMakeRect(136,399,1008,42),18,0xe4e9ec,YES);
    if(r.probe) {
        MPLabel(@"Partida nueva y autoguardado en ambos Mac. Solo el anfitrión firma las leyes.",
            NSMakeRect(135,449,1010,31),15,0xffd094,YES);
        MPLabel(@"Las obras del otro jugador pueden gastar tus recursos.",NSMakeRect(135,476,1010,26),15,0xffd094,YES);
    }
    if(self.canStart) [self inscription:r.host?@"Crear partida":@"Estoy listo" x:640 y:545 width:348 hot:hot==RoomStart];
}
- (void)drawSelector {
    [NSGraphicsContext saveGraphicsState];
    [NSColor.blackColor setFill]; NSRectFill(self.bounds);
    NSAffineTransform *t=[NSAffineTransform transform];
    [t translateXBy:NSMidX(self.bounds) yBy:NSMidY(self.bounds)];
    [t scaleBy:self.selectorScale]; [t translateXBy:-640 yBy:-380]; [t concat];
    NSGraphicsContext.currentContext.imageInterpolation=NSImageInterpolationHigh;
    BOOL room=local.link.mode!=0,modes=!room && [screen isEqual:@"modes"];
    BOOL home=!room && [screen isEqual:@"home"];
    int hot=armed>0?armed:selectorHover;
    static NSImage *shade,*glow;
    static dispatch_once_t once;
    dispatch_once(&once,^{ shade=MPSelectorMask(NO); glow=MPSelectorMask(YES); });
    BOOL story=room && mapChoice>=1 && mapChoice<=stories.count && local.room.map;
    if(story) {
        MPArt(stories[mapChoice-1],640,346,1072,603,.48);
        [NSGraphicsContext saveGraphicsState];
        NSAffineTransform *flip=[NSAffineTransform transform];
        [flip translateXBy:0 yBy:280]; [flip scaleXBy:1 yBy:-1]; [flip concat];
        MPArt(shade,640,125,1336,253,1);
        [NSGraphicsContext restoreGraphicsState];
        for(int side=-1;side<=1;side+=2) {
            [NSGraphicsContext saveGraphicsState];
            NSAffineTransform *edge=[NSAffineTransform transform];
            [edge translateXBy:640+side*424 yBy:346];
            [edge rotateByDegrees:-side*90]; [edge concat];
            MPArt(shade,0,0,740,240,1);
            [NSGraphicsContext restoreGraphicsState];
        }
        MPArt(shade,640,465,1340,374,1);
    } else {
        if(home) MPHands(hot==CreateRoom?1:hot==JoinRoom?2:0,NSMidX(MPZone(CreateRoom)),NSMidX(MPZone(JoinRoom)));
        else MPArt(art[0],640,382,1209,1006,modes?.97:.45);
        if(modes) for(int i=0;i<2;i++)
            if(hot==(modes?OneCity:CreateRoom)+i) MPArt(art[i+1],640,382,1209,1006,.98);
        MPArt(shade,640,580,1300,385,1);
        if(!modes && !home) {
            [[NSColor colorWithWhite:0 alpha:.49] setFill];
            NSRectFillUsingOperation(NSMakeRect(0,-180,1280,1200),NSCompositingOperationSourceOver);
        }
    }
    MPArt(glow,583,98,496,313,.38);
    NSString *title=modes?labels[0]:home?(probeChoice?@"UNA CIUDAD":@"DOS CIUDADES"):
        room?@"SALA MULTIJUGADOR":labels[0];
    MPHeading(title,NSMakeRect(185,74,910,52),32,YES);
    MPArt(art[3],640,127,374,21,.84); MPDots(124,150);
    if(modes || home) [self drawChoices:hot modes:modes];
    else if(room) [self drawWaiting:hot];
    else [self drawInvitation:hot];
    if(local.room.phase<Preparing) {
        MPArt(art[7],640,660,290,22,.86); MPDots(659,118);
        MPHeading(room?@"CANCELAR":@"VOLVER",NSMakeRect(523,665,234,42),17,hot==Close || hot==RoomBack);
    }
    [NSGraphicsContext restoreGraphicsState];
}

/* En Retina, componer las texturas en RGBA8 una vez por cambio de vista.
 * AppKit puede elegir un destino RGBAf16 muy costoso bajo Rosetta. La nieve
 * vive en una subcapa independiente y no vuelve a pintar esta superficie. */
- (BOOL)wantsUpdateLayer {
    return !nativePage && menuActive && useSelector && self.expanded && !self.onPlan;
}
- (void)updateLayer {
    NSSize size=self.bounds.size;
    if(size.width<=0 || size.height<=0) return;
    CGFloat scale=MIN(MAX(1,self.window.backingScaleFactor),MIN(3200./size.width,2160./size.height));
    size_t width=ceil(scale*size.width),height=ceil(scale*size.height);
    CGColorSpaceRef space=CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef ctx=CGBitmapContextCreate(NULL,width,height,8,0,space,kCGImageAlphaNoneSkipFirst|kCGBitmapByteOrder32Little);
    CGColorSpaceRelease(space);
    if(!ctx) { [self dismiss]; return; }
    CGContextTranslateCTM(ctx,0,height);
    CGContextScaleCTM(ctx,scale,-scale);
    [NSGraphicsContext saveGraphicsState];
    NSGraphicsContext.currentContext=[NSGraphicsContext graphicsContextWithCGContext:ctx flipped:YES];
    [self drawSelector];
    [NSGraphicsContext restoreGraphicsState];
    CGImageRef frame=CGBitmapContextCreateImage(ctx);
    CGContextRelease(ctx);
    if(!frame) { [self dismiss]; return; }
    self.layer.contents=(__bridge id)frame;
    CGImageRelease(frame);
}


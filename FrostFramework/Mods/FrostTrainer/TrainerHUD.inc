enum { FFValueBase=4+4*(FFResourceCount+3) };
enum { FFCityHeading=5+4*FFResourceCount };
_Static_assert(FFValueBase<=64 && FFValueBase+FFResourceCount+3==FFHUDMax,"cityHUD v3");
// Las teclas propias de la fila 48 se dibujan después de su fondo.
// Nunca reutilizar una tecla de material debajo de esa franja.
enum { FFPrimary5=FFCityHeading+1, FFWinter5=5+4*3, FFWinter10=5+4*6 };

// La ficha conserva los nueve cortes del atlas original de selección y
// sus ocho bordes. Los colores y el alfa proceden de templates/b30fcbf7.
typedef void (*FFPaintNode)(void *,float,float,float,float);
#include "TrainerHammer.h"
static bool FFStyleRow(uintptr_t row,FFPaintNode paint,bool primary,bool motivation)
{
    uintptr_t node=0,previous=0;
    if (!host->read(row+0x220,&node,8)) return false;
    for (unsigned i=0;node && i<32;i++) {
        uintptr_t links[3]={0};
        if (node>UINTPTR_MAX-0x275 || !host->read(node+0x230,links,sizeof links) ||
            links[0]!=row || links[1]!=previous) return false;
        char name[8]={0}; uintptr_t text=0;
        if (!host->read(node+0x1d8,&text,8) || !text || text>UINTPTR_MAX-sizeof name) return false;
        bool icon=primary && FFNamed(node,"ICON");
        bool piece=host->read(text,name,7) && !name[6] && name[4]>='0' && name[4]<='2'
            && name[5]>='0' && name[5]<='2';
        bool base=piece && !memcmp(name,"INK_",4), rim=piece && !memcmp(name,"RIM_",4);
        if (base || rim || icon) {
            if (!FFMenuType(FFTrainerReader,NULL,node,host->slide,0x10191a270,0x10191a688)) return false;
            if (base) paint((void *)node,0,0,0,177.f/255);
            if (rim) paint((void *)node,1,1,1,126.f/255);
            // Icons[2,13] ya tiene RGB 255,227,0. Evitar el tinte cian.
            if (icon) paint((void *)node,1,motivation?198.f/227:1,1,1);
        }
        previous=node; node=links[2];
    }
    return !node;
}

// Conservar el fondo y los iconos de cada recurso. Eliminar únicamente
// la miniatura y los rótulos decorativos de la ficha de edificio.
static bool FFPlainRow(FFHUDMethods api,uintptr_t row,BOOL heading)
{
    uintptr_t node=0;
    if (!host->read(row+0x220,&node,8)) return false;
    for (unsigned i=0;node && i<32;i++) {
        uintptr_t links[3]={0};
        if (node>UINTPTR_MAX-0x275 || !host->read(node+0x230,links,sizeof links) || links[0]!=row) return false;
        BOOL hide=heading?(FFNamed(node,"FACTORY") || FFNamed(node,"RIBBON_0") ||
                           FFNamed(node,"RIBBON_1") || FFNamed(node,"RIBBON_2")):
                          (FFNamed(node,"DIVIDER_0") || FFNamed(node,"DIVIDER_1") || FFNamed(node,"DIVIDER_2"));
        if (hide && !FFHUDShow(host,api,node,false)) return false;
        if (FFNamed(node,"TEXT")) api.move((void *)node,heading?230:146,heading?125:13,0);
        node=links[2];
    }
    return !node;
}

/* El UIButton es transparente. Su bit visible no garantiza que se dibujen
 * las tres piezas del fondo, el borde o el rótulo. Revisar sólo los
 * botones de ánimo y no alterar las luces de pulsación de la receta. */
static bool FFCheckMoraleKey(FFHUDMethods api,uintptr_t button,BOOL *restored)
{
    static const char *const parts[]={"BASE0","BASE1","BASE2","EDGE0","EDGE1","EDGE2",
                                     "LIGHT0","LIGHT1","LIGHT2","TEXT"};
    uintptr_t child=0,previous=0,last=0,hidden[7];
    unsigned count=0;
    if (!host->read(button+0x220,&child,8) || !host->read(button+0x228,&last,8)) return false;
    for (unsigned i=0;i<10;i++) {
        uintptr_t links[3]; uint32_t flags=0;
        if (!child || child>UINTPTR_MAX-0x275 || !host->read(child+0x230,links,24) ||
            links[0]!=button || links[1]!=previous || !host->read(child+0x270,&flags,4)) return false;
        if ((i<6 || i==9) && !(flags&1)) {
            if (!FFNamed(child,parts[i]) ||
                !FFMenuType(FFTrainerReader,NULL,child,host->slide,
                            i==9?0x1019268e0:0x10191a270,i==9?0x101926d10:0x10191a688)) return false;
            hidden[count++]=child;
        }
        previous=child; child=links[2];
    }
    if (previous!=last || child) return false;
    for (unsigned i=0;i<count;i++)
        if (!FFHUDShow(host,api,hidden[i],true)) return false;
    *restored=count>0;
    return true;
}
/* La tarjeta nativa y la vista de reserva comparten cantidades, acciones
 * y validaciones. No se guardan referencias a widgets del motor entre ticks. */
- (BOOL)usesNativePointer { return self.native; }
// El martillo pertenece a la ciudad. El panel tiene su propio ciclo de vida.
- (void)setHidden:(BOOL)hidden
{
    if (hidden && !self.hidden && self.native) [self hideNativeIncludingHammer:YES];
    [super setHidden:hidden];
}
- (void)hideNativeIncludingHammer:(BOOL)leavingCity
{
    FFHUDMethods api;
    if (FFHUDResolve(host,&api)) {
        if (leavingCity && self.settingsHammer) {
            uintptr_t tool=FFSettingsHammer();
            if (tool) FFHUDShow(host,api,tool,false);
            self.hammerCheck=0;
        }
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
    NSMutableArray *rows=[NSMutableArray arrayWithObjects:@" ",self.scenarioTitle,@"X",self.message.stringValue,nil];
    while (rows.count<FFHUDMax) [rows addObject:@""];
    if (self.names.count>FFWinterMotivation)
        rows[FFCityHeading]=[NSString stringWithFormat:@"%@   %@",self.names[FFWinterMotivation].stringValue,
                             self.values[FFWinterMotivation].stringValue];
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
    unsigned pair=FFPrimary5;
    for (unsigned i=0;i<self.actions.count;i++) {
        FFTrainerButton *b=self.actions[i];
        unsigned slot=4+4*(FFResourceCount+b.tag)+2+i%2;
        if (b.tag==FFHope) slot=pair+(b.delta==10);
        if (b.tag==FFWinterMotivation) slot=b.delta==5?FFWinter5:FFWinter10;
        BOOL known=(b.tag==FFHope || b.tag==FFWinterMotivation) &&
                   ![self.values[b.tag].stringValue isEqual:@"—"];
        if (b.enabled || known) rows[slot]=b;
    }
    return rows;
}
- (BOOL)syncHUD:(FFHUDMethods)api action:(id *)pressed
{
    const char *name=self.expanded?"FFTR_CARD":"FFTR_TOOLS";
    unsigned count=self.expanded?FFHUDMax:1;
    FFHUDView view;
    uint32_t flags=0;
    if (!FFHUDReadCard(host,FFTrainerReader,FFNamed,name,count,&view,true) ||
        !host->read(view.root+0x270,&flags,4)) return NO;
    BOOL opening=!(flags&1) || self.lastRows.count!=count;
    if (opening) {
        uintptr_t sibling=0;
        if (!FFHUDRoot(host,FFTrainerReader,FFNamed,self.expanded?"FFTR_TOOLS":"FFTR_CARD",&sibling) ||
            !FFHUDShow(host,api,sibling,false)) return NO;
    }
    uintptr_t tool=FFSettingsHammer();
    if (tool) {
        // El control del menú sustituye al índice 0 del panel solo durante
        // esta lectura. Su posición y escala pertenecen por completo a Liquid.
        if (!host->read(tool+0x270,&view.flags[0],4) || !(view.flags[0]&512) ||
            !FFHUDShow(host,api,view.button[0],false)) return NO;
        view.button[0]=tool;
    } else if (self.settingsHammer && !opening) {
        return NO;
    }
    self.settingsHammer=tool!=0;
    NSSize size=self.bounds.size;
    CGFloat scale=MIN(size.width/1280.,size.height/720.);
    if (!isfinite(scale) || scale<=0) return NO;
    NSPoint origin=NSMakePoint((1280-size.width/scale)/2,(720-size.height/scale)/2);
    if (opening || !NSEqualPoints(origin,self.hudOrigin)) {
        api.move((void *)view.root,origin.x,origin.y,0);
        self.hudOrigin=origin;
        fprintf(stderr,"[FrostTrainer] HAMMER parent=%s template=%s\n",
                tool?"TOP_LEFT_BUTTONS":"FFTR",tool?"INGAME_MENU_BUTTON":"legacy");
    }
    NSArray *rows=[self hudRows];
    unsigned pair=FFPrimary5;
    BOOL split=self.names.count>FFWinterMotivation;
    uint64_t muted=0;
    for (unsigned i=0;i<MIN(count,FFValueBase);i++)
        if ([rows[i] isKindOfClass:FFTrainerButton.class] && ![rows[i] isEnabled])
            muted|=UINT64_C(1)<<i;
    FFPaintNode paint=NULL;
    if (opening || muted!=self.mutedKeys || (self.expanded && ![rows[48] isEqual:self.lastRows[48]])) {
        if (!host->verifyCode(0x100e116f0,336,"3996bf9a2769c4e8f91985894f3dccde750174e2ecd11892f33597f93c48d433")) return NO;
        paint=(FFPaintNode)host->resolve("_ZN9UIElement8SetColorEffff",0x100e116f0);
        if (!paint) return NO;
    }
    if (!tool && opening && !FFStyleHammer(view.button[0],.67f,paint)) return NO;
    if (self.expanded && paint) {
        BOOL motivation=[rows[48] isEqual:FFText(@"Motivation")];
        for (unsigned i=1;i<FFValueBase;i++) {
            if (i!=1 && i!=3 && i!=FFCityHeading && i%4) continue;
            if (!FFStyleRow(view.button[i],paint,i==48,motivation)) return NO;
        }
    }
    if (self.expanded && (opening || !self.ticks)) {
        if (!FFPlainRow(api,view.button[1],YES) || !FFPlainRow(api,view.button[FFCityHeading],NO)) return NO;
    }
    // Saltar recursos ocultos antes de situar textos, valores y botones.
    unsigned materials=(unsigned)self.amounts.count,positions[FFResourceCount+3]={0};
    unsigned visible=0;
    for (unsigned i=4;i<MIN(count,FFValueBase);i+=4) {
        unsigned row=(i-4)/4;
        if ([rows[i] length]) {
            positions[row]=visible+(split && row>FFResourceCount);
            visible++;
        }
    }
    int hit=-1;
    for (unsigned i=0;i<count;i++) {
        uint64_t bit=i<FFValueBase?UINT64_C(1)<<i:0;
        uint32_t state=view.flags[i];
        id item=rows[i];
        BOOL action=[item isKindOfClass:FFTrainerButton.class];
        NSString *text=action?[item title]:item;
        BOOL changed=opening || ![item isEqual:self.lastRows[i]] || !!(state&1)!=(text.length!=0);
        BOOL winterKey=action && (i==FFWinter5 || i==FFWinter10);
        BOOL morale=action && (i==pair || i==pair+1 || winterKey);
        BOOL recolor=morale && (opening || ((muted^self.mutedKeys)&bit));
        if (recolor) paint((void *)view.button[i],1,1,1,(muted&bit)?.42f:1.f);
        if (changed && i==0 && tool) {
            if (!FFHUDShow(host,api,tool,true)) return NO;
            if (state&32) self.nativeBlocked|=bit;
        } else if (changed) {
            uintptr_t button=view.button[i],parent=0;
            if (!host->read(button+0x230,&parent,8) || parent!=view.root) return NO;
            if (text.length && i>=3) {
                static const float xs[]={230,296,347,398};
                unsigned row=i>=FFValueBase?i-FFValueBase:i==3?0:(i-4)/4;
                float x=i==3 || i==FFCityHeading?230:i>=FFValueBase?238:xs[i%4];
                if (morale) x=(i==pair || i==FFWinter5)?347:398;
                unsigned line=i==FFCityHeading || winterKey?materials+1:morale?materials:positions[row];
                float y=i==3?227+26*(visible+split):219+26*line;
                api.move((void *)button,x,y,0);
            }
            if (action && [text hasPrefix:@"−"]) text=[@"-" stringByAppendingString:[text substringFromIndex:1]];
            if ((text.length && !FFHUDText(api,button,text)) || !FFHUDShow(host,api,button,text.length>0)) return NO;
            if (state&32) self.nativeBlocked|=bit;
        }
        if (!bit || (state&32)) continue;
        BOOL edge=!!(state&64)!=!!(self.nativeMask&bit);
        if (state&64) self.nativeMask|=bit; else self.nativeMask&=~bit;
        if (!changed && !recolor && !(muted&bit) && edge && !(self.nativeBlocked&bit) && (state&9)==9 && (state&0x90) &&
            (action || i==0 || i==2)) hit=hit==-1?(int)i:-2;
        self.nativeBlocked&=~bit;
    }
    if (!FFHUDShow(host,api,view.root,true)) return NO;
    // Revisar también el dibujo del botón, incluso con la ficha cerrada.
    if (tool && (opening || !(view.flags[0]&1) || !self.hammerCheck)) {
        unsigned repaired=FFRestoreHammerParts(api,tool);
        if (opening || repaired || !(view.flags[0]&1))
            fprintf(stderr,"[FrostTrainer] HAMMER_CHECK panel=%d restored=%u\n",self.expanded,repaired);
        self.hammerCheck=10;
    }
    if (self.hammerCheck) self.hammerCheck--;
    // Revisar el contenido después de revelar la ficha. No volver a ocultar
    // el padre visible durante la apertura ni enviar dos transiciones seguidas.
    if (self.expanded && (opening || !self.ticks)) {
        const unsigned keys[]={pair,pair+1,FFWinter5,FFWinter10};
        for (unsigned k=0;k<4;k++) {
            unsigned i=keys[k];
            if (![rows[i] isKindOfClass:FFTrainerButton.class] || (view.flags[i]&32)) continue;
            BOOL restored=NO;
            if (!FFCheckMoraleKey(api,view.button[i],&restored)) return NO;
            if (restored) {
                api.move((void *)view.button[i],(i==pair || i==FFWinter5)?347:398,
                         219+26*(materials+(k>=2)),0);
                if (!FFHUDText(api,view.button[i],[rows[i] title])) return NO;
                fprintf(stderr,"[FrostTrainer] MORALE_KEY_RESTORED row=%u\n",i);
            }
        }
    }
    if (opening && self.expanded)
        fprintf(stderr,"[FrostTrainer] MORALE_HUD value=%s plus5=%d plus10=%d split=%d rows=%u,%u,17,29\n",
                self.values[FFHope].stringValue.UTF8String,self.actions[0].enabled,self.actions[1].enabled,split,pair,pair+1);
    self.mutedKeys=muted; self.lastRows=rows;
    if (hit>=0) *pressed=rows[hit];
    return YES;
}
- (void)updateNative
{
    if (!self.window.isKeyWindow || host->guard(YES) || !host->inCity()) return;
    FFHUDMethods api;
    id pressed=nil;
    if (!FFHUDResolve(host,&api) || ![self syncHUD:api action:&pressed]) {
        if (self.native) {
            [self dismiss];
            [self hideNativeIncludingHammer:YES];
        }
        if (!self.nextProbe) fprintf(stderr,"[FrostTrainer] HUD APPKIT_FALLBACK\n");
        self.native=NO; self.nextProbe=CACurrentMediaTime()+3; self.needsDisplay=YES;
        return;
    }
    if (!self.native) {
        self.native=YES; self.nextProbe=0; self.needsDisplay=YES;
        fprintf(stderr,"[FrostTrainer] HUD NATIVE cityHUD=3\n");
    }
    if (!pressed || !host->inCity() || host->guard(YES)) return;
    if (!self.expanded) {
        // syncHUD cambia de contenedor sin desmontar el acceso de Ajustes.
        [self openPanel];
    } else if ([pressed isKindOfClass:FFTrainerButton.class]) {
        FFTrainerButton *button=pressed;
        if (button.action==@selector(step:)) [self step:button]; else [self cityAction:button];
    } else [self dismiss];
}

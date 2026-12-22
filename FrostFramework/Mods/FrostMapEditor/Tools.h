#ifndef FF_MAP_TOOLS_H
#define FF_MAP_TOOLS_H
#import <Cocoa/Cocoa.h>
#include <math.h>
#include "BrushRange.h"

static inline NSString *MECompactLabel(NSString *text,NSUInteger limit) {
    if(![text isKindOfClass:NSString.class]) return @"";
    if(text.length<=limit) return text;
    NSRange range=[text rangeOfComposedCharacterSequencesForRange:NSMakeRange(0,limit-1)];
    return [[text substringWithRange:range] stringByAppendingString:@"…"];
}

// Este objeto conserva los valores del inspector. Toda la presentación,
// también la de precisión, usa los rótulos y botones propios de Liquid.
enum { FFMapX, FFMapZ, FFMapRadius, FFMapHeight, FFMapCount, FFMapFields };
@interface FFMapTools : NSObject {
    void (^submit)(NSDictionary *);
    NSString *state,*message,*fields[FFMapFields],*input;
    NSInteger objectSlot,precision,material,speed;
    BOOL replaceInput,confirming;
    BOOL canChoose,story,fixedCenter;
    NSString *paintMode;
    NSArray *origin;
    NSInteger projectSlot;
    NSArray<NSDictionary *> *projectRows;
    NSArray<NSDictionary *> *items;
    NSString *selection, *pending, *buildKey, *buildName;
    NSNumber *revision;
    BOOL dirty, saved, canUndo, loadingGame;
    NSUInteger confirmation;
}
- (instancetype)initWithSurface:(NSView *)surface send:(void (^)(NSDictionary *cmd))send;
- (void)receive:(NSDictionary *)reply;
- (void)selectBuild:(NSString *)key name:(NSString *)name;
- (BOOL)building;
- (void)action:(NSString *)key;
- (void)slide:(NSString *)key fraction:(double)f;
- (NSDictionary *)labels;
- (NSString *)brushMode;
- (void)paint:(NSArray *)rays;
- (NSDictionary *)stroke:(NSArray *)rays;
- (void)cancelBrush;
- (void)configure:(NSDictionary *)map;
- (NSNumber *)currentRevision;
- (float)cameraSpeed;
- (void)drop:(NSString *)key ray:(NSArray *)ray;
- (BOOL)editingText;
- (void)precisionKey:(unsigned short)code text:(NSString *)text;
- (BOOL)busy;
- (BOOL)dirty;
- (void)notice:(NSString *)text warning:(BOOL)warning;
- (void)pickRay:(NSArray *)ray;
@end

@implementation FFMapTools
- (BOOL)editingText { return precision>=0; }
- (BOOL)busy { return pending!=nil; }
- (BOOL)dirty { return dirty; }
- (instancetype)initWithSurface:(NSView *)surface send:(void (^)(NSDictionary *cmd))send {
    (void)surface;
    if(!(self=[super init])) return nil;
    submit=[send copy];
    pending=@"list";
    precision=-1; speed=1; objectSlot=-1;
    fields[FFMapX]=fields[FFMapZ]=@"0";
    fields[FFMapRadius]=@"5"; fields[FFMapHeight]=@"0,5"; fields[FFMapCount]=@"1";
    state=@"Abriendo…"; message=@"Leyendo el proyecto…";
    return self;
}
- (void)notice:(NSString *)text warning:(BOOL)warning {
    (void)warning;
    message=text;
}
- (void)endInput:(id)sender { (void)sender; precision=-1; input=nil; }
- (NSNumber *)readField:(NSInteger)i {
    NSString *raw=[fields[i] stringByReplacingOccurrencesOfString:@"," withString:@"."];
    NSScanner *scanner=[NSScanner scannerWithString:raw];
    double v=0;
    BOOL valid=raw.length<=32 && [scanner scanDouble:&v] && scanner.isAtEnd && isfinite(v);
    if(i==FFMapCount) valid=valid && v==floor(v) && v>=1 && v<=1000000;
    else if(i==FFMapRadius || i==FFMapHeight) valid=valid && v>0 && v<=64;
    else valid=valid && fabs(v)<=10000;
    if(valid) return i==FFMapCount?@((NSInteger)v):@(v);
    [self notice:i==FFMapCount ? @"La cantidad debe ser un entero entre 1 y 1 000 000." :
           i<=FFMapZ ? @"Escribe una coordenada de −10 000 a 10 000." :
           @"Usa un valor mayor que 0 y hasta 64 metros." warning:YES];
    return nil;
}
- (void)focusPrecision:(NSInteger)field {
    precision=(field+FFMapFields+1)%(FFMapFields+1);
    input=precision<FFMapFields?fields[precision]:nil;
    replaceInput=YES;
}
- (BOOL)acceptField {
    if(precision<0 || precision>=FFMapFields) return YES;
    NSString *previous=fields[precision];
    fields[precision]=input;
    NSNumber *n=[self readField:precision];
    if(!n) {
        fields[precision]=previous; replaceInput=YES;
        return NO;
    }
    fields[precision]=n.stringValue;
    return YES;
}
- (NSString *)prompt {
    if(precision<0) return message;
    if(precision==FFMapFields) {
        NSString *kind=@[@"Madera",@"Carbón",@"Acero",@"Núcleo de vapor"][material];
        return [NSString stringWithFormat:@"‹ %@ ›   ×%@    X %@   Z %@     Flechas para elegir   ·   Intro para colocar   ·   Esc",
                kind,fields[FFMapCount],fields[FFMapX],fields[FFMapZ]];
    }
    NSString *name=@[@"X",@"Z",@"Radio",@"Altura",@"Cantidad"][precision];
    return [NSString stringWithFormat:@"%@   %@▏    Escribe un valor   ·   Tab siguiente   ·   Intro aplicar   ·   Esc",name,input];
}
- (void)precisionKey:(unsigned short)code text:(NSString *)text {
    if(precision<0) return;
    if(code==53) { [self endInput:nil]; [self notice:@"Edición de precisión cerrada." warning:NO]; return; }
    if(code==48) {
        if([self acceptField]) [self focusPrecision:precision+1];
        else [self endInput:nil];
        return;
    }
    if(code==36 || code==76) {
        BOOL place=precision==FFMapFields;
        if(![self acceptField]) { [self endInput:nil]; return; }
        [self endInput:nil];
        if(place) [self performTool:@"resource"];
        else [self notice:@"Valor aplicado." warning:NO];
        return;
    }
    if(precision==FFMapFields) {
        if(code==123 || code==124) material=(material+(code==124?1:3))%4;
        return;
    }
    if(code==51 || code==117) {
        if(input.length) input=[input substringToIndex:input.length-1];
        replaceInput=NO; return;
    }
    if(text.length!=1 || [@"0123456789.,-" rangeOfString:text].location==NSNotFound) return;
    if(replaceInput) input=@"";
    replaceInput=NO;
    if(input.length<16) input=[input stringByAppendingString:text];
}
- (void)copyPoint:(NSArray *)point {
    if(![point isKindOfClass:NSArray.class] || point.count!=2) return;
    fields[FFMapX]=[NSString stringWithFormat:@"%.2f",[point[0] doubleValue]];
    fields[FFMapZ]=[NSString stringWithFormat:@"%.2f",[point[1] doubleValue]];
}
- (void)selectObject:(id)sender {
    (void)sender;
    [self endInput:nil];
    NSInteger index=objectSlot;
    NSDictionary *obj=index>=0 && (NSUInteger)index<items.count?items[index]:nil;
    selection=obj[@"id"];
    [self copyPoint:obj[@"pos"]];
}
- (void)reloadItems:(NSArray *)list {
    items=list;
    objectSlot=-1;
    for(NSUInteger i=0;i<items.count;i++) {
        if([items[i][@"id"] isEqual:selection]) { objectSlot=i; return; }
    }
    selection=nil;
}
- (void)clearConfirmation {
    confirmation++;
    confirming=NO;
}
- (void)cancelConfirmation {
    [self clearConfirmation];
    [self notice:@"Operación cancelada. El proyecto sigue abierto." warning:NO];
}
- (void)chooseProject {
    if(projectSlot<1 || (NSUInteger)projectSlot>projectRows.count) return;
    NSString *key=projectRows[projectSlot-1][@"key"];
    if(!key || pending || !revision || loadingGame || !canChoose) return;
    if(confirming) [self cancelConfirmation];
    [self endInput:nil]; pending=@"list";
    [self notice:@"Abriendo diseño…" warning:NO];
    submit(@{@"op":@"choose",@"revision":revision,@"key":key});
}
- (void)fillProjects:(NSArray *)rows title:(NSString *)title current:(NSString *)current {
    (void)title;
    NSString *prior=projectSlot>0 && (NSUInteger)projectSlot<=projectRows.count?projectRows[projectSlot-1][@"key"]:nil;
    projectRows=[rows copy];
    projectSlot=rows.count?1:0;
    for(NSUInteger i=0;i<rows.count;i++) if([(current?:prior) isEqual:rows[i][@"key"]]) projectSlot=i+1;
}
- (void)configure:(NSDictionary *)map {
    origin=map[@"center"];
    story=[map[@"scene"] isEqual:@"0d8ed6c5"]?NO:YES;
    fixedCenter=[map[@"fixed"] boolValue];
    [self copyPoint:origin];
}
- (NSString *)brushMode { return paintMode; }
- (void)cancelBrush {
    if(paintMode) [self notice:@"Navegación activa. Arrastra para mover la cámara." warning:NO];
    paintMode=nil;
}
- (NSDictionary *)stroke:(NSArray *)rays {
    if(!paintMode || !rays.count || !revision || pending || loadingGame) return nil;
    NSNumber *r=[self readField:FFMapRadius], *h=[self readField:FFMapHeight];
    if(!r || !h) return nil;
    return @{@"op":@"stroke",@"revision":revision,@"tool":paintMode,@"radius":r,@"strength":h,@"rays":rays};
}
- (void)paint:(NSArray *)rays {
    NSDictionary *cmd=[self stroke:rays];
    if(!cmd) return;
    pending=@"stroke";
    [self notice:@"Aplicando el trazo…" warning:NO];
    submit(cmd);
}
- (NSDictionary *)labels {
    NSInteger index=objectSlot;
    NSString *object=@"Sin objetos";
    if(index>=0 && (NSUInteger)index<items.count)
        object=[NSString stringWithFormat:@"%ld/%lu  %@",(long)index+1,(unsigned long)items.count,items[index][@"name"]];
    else if(items.count) object=[NSString stringWithFormat:@"%lu objetos",(unsigned long)items.count];
    NSInteger illustration=-1;
    NSString *project=@"Sin mapas guardados", *scenario=@"", *details=@"", *stamp=@"";
    if(projectSlot>0 && (NSUInteger)projectSlot<=projectRows.count) {
        NSDictionary *row=projectRows[projectSlot-1];
        project=MECompactLabel(row[@"title"]?:row[@"name"],46);
        if(row[@"scenario"]) scenario=[NSString stringWithFormat:@"Base · %@",row[@"scenario"]];
        NSUInteger scene=[@[@"0d8ed6c5",@"13c36b98",@"06a7bdeb",@"814a3248",@"f3b88360",@"5c086a66"]
                           indexOfObject:row[@"scene"]?:@""];
        if(scene!=NSNotFound) illustration=(NSInteger)scene;
        NSString *rev=[row[@"revision"] isKindOfClass:NSNumber.class]?
            [NSString stringWithFormat:@"Rev. %@   ·   ",row[@"revision"]]:@"";
        stamp=[NSString stringWithFormat:@"%@%@",rev,row[@"modified"]?:@""];
        NSUInteger count=[row[@"objects"] unsignedIntegerValue];
        details=[NSString stringWithFormat:@"%lu %@   ·   %@",(unsigned long)count,count==1?@"objeto":@"objetos",
                 [row[@"terrain"] boolValue]?@"Relieve editado":@"Relieve original"];
    }
    NSString *indexLabel=[NSString stringWithFormat:@"%ld / %lu",(long)projectSlot,(unsigned long)projectRows.count];
    NSString *r=[fields[FFMapRadius] stringByReplacingOccurrencesOfString:@"," withString:@"."];
    NSString *h=[fields[FFMapHeight] stringByReplacingOccurrencesOfString:@"," withString:@"."];
    NSString *rLabel=[r stringByReplacingOccurrencesOfString:@"." withString:@","];
    NSString *hLabel=[h stringByReplacingOccurrencesOfString:@"." withString:@","];
    return @{@"PROJECT_ART":@(illustration),@"PROJECT":project,@"PROJECT_SCENE":scenario,@"PROJECT_WHEN":stamp,@"PROJECT_INFO":details,
             @"PROJECT_INDEX":indexLabel,@"STATUS":[NSString stringWithFormat:@"%@   ·   Rev. %@",state,revision?:@"—"],
             @"MESSAGE":[self prompt],@"OBJECT":MECompactLabel(object,34),
             @"RADIUS":[NSString stringWithFormat:@"Radio   %@ m",rLabel],
             @"POWER":[NSString stringWithFormat:@"Altura   %@ m",hLabel],
             @"RADIUS_TRACK":@(MEBrushToTrack(true,r.doubleValue)),
             @"POWER_TRACK":@(MEBrushToTrack(false,h.doubleValue))};
}
- (void)slide:(NSString *)key fraction:(double)f {
    BOOL radius=[key isEqual:@"RADIUS_TRACK"];
    if(!isfinite(f) || (!radius && ![key isEqual:@"POWER_TRACK"]) || pending || !revision || loadingGame) return;
    fields[radius?FFMapRadius:FFMapHeight]=@(MEBrushFromTrack(radius,f)).stringValue;
}
- (void)action:(NSString *)key {
    if(!revision || pending || loadingGame) return;
    if([key isEqual:@"PROJECTS"]) {
        if(precision<0) [self focusPrecision:0];
        else [self precisionKey:36 text:@""];
        return;
    }
    [self endInput:nil];
    if([key hasPrefix:@"PROJECT_"]) {
        NSInteger count=(NSInteger)projectRows.count;
        if(count<1) { [self notice:@"Todavía no hay mapas compatibles." warning:YES]; return; }
        if([key isEqual:@"PROJECT_OPEN"]) {
            if(!canChoose) { [self notice:@"Guarda los cambios antes de abrir otro diseño." warning:YES]; return; }
            [self chooseProject];
        } else projectSlot=1+(projectSlot-1+count+([key isEqual:@"PROJECT_NEXT"]?1:-1))%count;
        return;
    }
    if([key isEqual:@"SPEED"]) {
        speed=(speed+1)%5;
        [self notice:@[@"Cámara ×0,5",@"Cámara ×1",@"Cámara ×1,5",@"Cámara ×2",@"Cámara ×3"][speed] warning:NO];
        return;
    }
    if([key isEqual:@"PAN"]) { [self cancelBrush]; return; }
    NSDictionary *names=@{@"RAISE":@"Elevar",@"LOWER":@"Hundir",@"LEVEL":@"Nivelar",@"SMOOTH":@"Alisar"};
    if(names[key]) {
        [self endInput:nil];
        if([paintMode isEqual:key.lowercaseString]) { [self cancelBrush]; return; }
        paintMode=key.lowercaseString;
        [self notice:[NSString stringWithFormat:@"%@ · Arrastra sobre el terreno. Esc vuelve a navegar.",names[key]] warning:NO];
        return;
    }
    if([@[@"SMALLER",@"BIGGER",@"WEAKER",@"STRONGER"] containsObject:key]) {
        BOOL radius=[key isEqual:@"SMALLER"] || [key isEqual:@"BIGGER"];
        BOOL up=[key isEqual:@"BIGGER"] || [key isEqual:@"STRONGER"];
        int idx=radius?FFMapRadius:FFMapHeight;
        NSNumber *n=[self readField:idx];
        if(!n) return;
        double step=radius?.5:.05;
        fields[idx]=@(fmax(step,fmin(64,round((n.doubleValue+(up?step:-step))*100.)/100.))).stringValue;
        return;
    }
    if([key isEqual:@"PREV"] || [key isEqual:@"NEXT"]) {
        if(!items.count) { [self notice:@"Usa el martillo para añadir objetos." warning:NO]; return; }
        NSInteger count=(NSInteger)items.count;
        NSInteger i=objectSlot;
        if(i<0) i=[key isEqual:@"PREV"]?count-1:0;
        else i=(i+count+([key isEqual:@"PREV"]?-1:1))%count;
        objectSlot=i;
        [self selectObject:nil];
        [self notice:@"Elige un punto en el mapa y pulsa Mover, o retira el objeto con Borrar." warning:NO];
        return;
    }
    if([key isEqual:@"TEST"] && (story || dirty || !saved)) {
        [self notice:story?@"La prueba jugable está disponible en El último otoño.":@"Guarda el proyecto antes de probarlo." warning:YES];
        return;
    }
    if([key isEqual:@"UNDO"] && !canUndo) { [self notice:@"No quedan cambios que deshacer." warning:NO]; return; }
    if([key isEqual:@"REOPEN"] && !saved) { [self notice:@"Guarda tu primera revisión para poder reabrirla." warning:NO]; return; }
    if(([key isEqual:@"MOVE"] || [key isEqual:@"REMOVE"]) && !selection) {
        [self notice:@"Selecciona un objeto con las flechas." warning:YES]; return;
    }
    NSString *op=@{@"CENTER":@"origin",@"REFRESH":@"list"}[key]?:key.lowercaseString;
    [self performTool:op];
}
- (BOOL)building { return buildKey.length>0; }
- (float)cameraSpeed {
    static const float options[]={.5,1,1.5,2,3};
    NSUInteger index=speed;
    return index<5?options[index]:1;
}
- (NSNumber *)currentRevision { return revision; }
- (void)drop:(NSString *)key ray:(NSArray *)ray {
    if(!key || !ray || !revision || loadingGame || pending) return;
    if(confirming) [self clearConfirmation];
    [self endInput:nil];
    pending=@"structure";
    submit(@{@"op":@"drop",@"key":key,@"revision":revision,@"ray":ray});
}
- (void)selectBuild:(NSString *)key name:(NSString *)name {
    if(key) paintMode=nil;
    buildKey=key;
    buildName=name;
    [self endInput:nil];
    if(confirming) [self clearConfirmation];
    [self notice:key?[NSString stringWithFormat:@"%@ · Haz clic en el terreno para colocar. Esc para cancelar.",name]:
        @"Colocación cancelada. Elige otro objeto o usa las herramientas." warning:NO];
}
- (void)pickRay:(NSArray *)ray {
    if(pending || !revision || loadingGame) return;
    if(confirming) [self cancelConfirmation];
    [self endInput:nil];
    pending=@"pick";
    submit(@{@"op":pending,@"revision":revision,@"ray":ray});
}
- (void)performTool:(NSString *)op {
    if(pending || loadingGame || !revision) return;
    [self endInput:nil];
    if([op isEqual:@"origin"]) {
        [self copyPoint:origin?:@[@0,@0]];
        op=@"generator";
    }
    if(fixedCenter && [op isEqual:@"generator"]) { [self notice:@"Este escenario tiene el centro fijo." warning:YES]; return; }
    BOOL discard=[op isEqual:@"reopen"] && dirty;
    if([op isEqual:@"test"] && (!saved || dirty)) return;
    if(discard && !confirming) {
        [self clearConfirmation];
        confirming=YES;
        [self notice:@"¿Descartar cambios y reabrir el último guardado? Vuelve a pulsar para confirmar." warning:YES];
        NSUInteger token=++confirmation;
        __weak FFMapTools *weak=self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,6*NSEC_PER_SEC),dispatch_get_main_queue(),^{
            FFMapTools *panel=weak;
            if(panel && panel->confirmation==token) [panel cancelConfirmation];
        });
        return;
    }
    if(confirming) [self clearConfirmation];
    NSMutableDictionary *cmd=[@{@"op":op,@"revision":revision} mutableCopy];
    if(discard) cmd[@"discard"]=@YES;
    BOOL brush=[@[@"raise",@"lower",@"level"] containsObject:op];
    if(brush || [@[@"generator",@"resource",@"move"] containsObject:op]) {
        if(!(cmd[@"x"]=[self readField:FFMapX]) || !(cmd[@"z"]=[self readField:FFMapZ])) return;
    }
    if(brush) {
        cmd[@"op"]=@"brush";
        cmd[@"tool"]=op;
        if(!(cmd[@"radius"]=[self readField:FFMapRadius])) return;
        if(![op isEqual:@"level"] && !(cmd[@"strength"]=[self readField:FFMapHeight])) return;
    } else if([op isEqual:@"resource"]) {
        cmd[@"kind"]=@[@"Wood",@"Coal",@"Steel",@"Steam Cores"][material];
        if(!(cmd[@"amount"]=[self readField:FFMapCount])) return;
    } else if([op isEqual:@"move"] || [op isEqual:@"remove"]) {
        if(!selection) return;
        cmd[@"id"]=selection;
    }
    pending=cmd[@"op"];
    [self notice:[op isEqual:@"test"]?@"Preparando tu ciudad con las reglas iniciales de El último otoño…":@"Actualizando el proyecto…" warning:NO];
    submit([cmd copy]);
}
- (void)receive:(NSDictionary *)reply {
    NSString *op=reply[@"op"];
    BOOL ok=[reply[@"ok"] boolValue];
    NSNumber *rev=reply[@"revision"];
    if(ok && (pending && ![op isEqual:pending])) return;
    if(ok && (![rev isKindOfClass:NSNumber.class] || (revision && [rev compare:revision]==NSOrderedAscending))) return;
    BOOL first=revision==nil;
    if(confirming) [self clearConfirmation];
    pending=nil;
    if([rev isKindOfClass:NSNumber.class]) {
        revision=rev;
        dirty=![reply[@"dirty"] isEqual:@NO];
        saved=[reply[@"saved"] isEqual:@YES];
        canUndo=[reply[@"canUndo"] boolValue];
        if(reply[@"designs"]) {
            [self fillProjects:reply[@"designs"] title:reply[@"title"] current:reply[@"currentDesign"]];
            canChoose=[reply[@"canChoose"] boolValue];
        } else if(!dirty || canUndo) canChoose=!dirty;
        state=dirty?@"Sin guardar":@"Guardado";
    }
    if(!ok) {
        NSDictionary *errors=@{@"EDITOR_CENTER_IN_USE":@"Las calles o los edificios ya dependen de este centro.",
            @"EDITOR_FIXED_CENTER":@"El centro de este mapa es fijo.",
            @"EDITOR_USE_GENERATOR":@"Usa «Fijar centro» para mover el generador.",
            @"EDITOR_BRUSH_OUTSIDE":@"El pincel queda fuera del terreno. Revisa X y Z.",
            @"EDITOR_BRUSH_NO_CHANGE":@"El pincel no cambió la altura en este punto.",
            @"EDITOR_PICK_OUTSIDE":@"El clic queda fuera del terreno.",
            @"EDITOR_SAVE_FIRST":@"Guarda el proyecto antes de continuar.",
            @"EDITOR_PROJECT_EXISTS":@"Ya existe otro proyecto. Se conserva el original.",
            @"EDITOR_PROJECT_CHANGED":@"El archivo cambió fuera del editor.",
            @"EDITOR_STALE_REVISION":@"El documento ha cambiado. Revisa la selección.",
            @"EDITOR_NO_UNDO":@"No quedan cambios que deshacer.",
            @"PLAY_STORY_SLOTS":@"Tras abrir los mapas de nieve queda espacio para una sola prueba distinta por sesión.",
            @"PLAY_SLOT_LIMIT":@"Se han probado dos versiones distintas. Puedes repetir una de ellas o guardar para la siguiente sesión.",
            @"EDITOR_GENERATOR_REQUIRED":@"Pulsa «Origen» para fijar el generador y vuelve a colocar el edificio.",
            @"EDITOR_GENERATOR_ORIGIN":@"Los edificios de este lienzo requieren el centro en el origen.",
            @"MAP_POLAR_BLOCKED":@"La parcela está ocupada o queda fuera del área de construcción.",
            @"PLAY_GENERATOR_REQUIRED":@"Fija el generador en X 0 y Z 0 para probar El último otoño.",
            @"PLAY_GENERATOR_ORIGIN":@"La obra de El último otoño exige el centro en X 0 y Z 0.",
            @"EDITOR_OTHER_UNSAVED":@"El proyecto personalizado tiene cambios. Vuelve a él y guárdalo antes de cambiar.",
            @"EDITOR_UNSAVED":@"Guarda los cambios antes de abrir otro diseño.",
            @"PLAY_STORY_PENDING":@"La prueba jugable está disponible en El último otoño.",
            @"EDITOR_IO":@"No se pudo leer o escribir el proyecto.",
            @"MAP_POLAR_RESERVED_OR_DEPTH":@"El objeto queda fuera de los anillos disponibles."};
        NSString *code=reply[@"error"]?:@"EDITOR_IO";
        [self notice:errors[code]?:[NSString stringWithFormat:@"No se aplicó la orden. %@",code] warning:YES];
    } else if([op isEqual:@"list"]) {
        if([reply[@"selected"] boolValue]) {
            selection=nil;
            [self notice:@"Diseño abierto. El terreno y los objetos están listos." warning:NO];
        }
        [self reloadItems:reply[@"items"]];
        if(first || [message isEqual:@"Actualizando el proyecto…"])
            [self notice:@"Pulsa B para construir. Arrastra una ficha al terreno o elige un punto para editar." warning:NO];
    } else if([op isEqual:@"pick"]) {
        [self copyPoint:reply[@"pos"]];
        if(buildKey) {
            NSArray *point=reply[@"pos"];
            pending=@"structure";
                submit(@{@"op":pending,@"key":buildKey,@"revision":revision,@"x":point[0],@"z":point[1]});
            return;
        }
        [self notice:[NSString stringWithFormat:@"Punto elegido    X %@    Z %@",fields[FFMapX],fields[FFMapZ]] warning:NO];
    } else if([op isEqual:@"test"] && [reply[@"launch"] isEqual:@YES]) {
        loadingGame=YES;
        [self notice:@"Cargando la ciudad privada. Sal al menú principal para volver al editor." warning:NO];
    } else {
        if(reply[@"id"]) selection=reply[@"id"];
        if([op isEqual:@"move"] || [op isEqual:@"structure"]) [self copyPoint:reply[@"pos"]];
        if([op isEqual:@"reopen"]) selection=nil;
        if(reply[@"items"]) [self reloadItems:reply[@"items"]];
        NSDictionary *notes=@{@"save":@"Proyecto guardado.",@"reopen":@"Se abrió el último guardado.",
            @"structure":buildKey?@"Objeto colocado. Repite con otro clic o pulsa Esc para terminar.":@"Objeto colocado. Puedes arrastrar otra ficha al mapa.",@"undo":@"Cambio deshecho.",@"resource":@"Recurso añadido.",@"move":@"Objeto movido.",
            @"remove":@"Objeto retirado.",@"stroke":@"Trazo aplicado. Arrastra para continuar o pulsa Esc para navegar.",@"brush":@"Relieve modificado.",@"generator":@"Generador fijado."};
        if(notes[op]) [self notice:notes[op] warning:NO];
    }
}
@end
#endif

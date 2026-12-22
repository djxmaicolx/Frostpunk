#pragma once
#import "NativeBuild.h"
#import "NativeTools.h"
#import "DockText.h"

typedef void (^MEPickModel)(NSString *key, NSString *name);

static NSRect MEPanelBounds(NSArray *parts) {
    if(parts.count!=4) return NSZeroRect;
    NSRect rect=NSMakeRect([parts[0] doubleValue],[parts[1] doubleValue],
                           [parts[2] doubleValue],[parts[3] doubleValue]);
    return isfinite(NSMaxX(rect)+NSMaxY(rect))?rect:NSZeroRect;
}

@interface MEBuilder : NSObject {
    MENativeBuild hud;
    BOOL native,expanded,dirtySelection,labelFailure;
    NSDictionary *frames,*buttons,*clockTools;
    NSUInteger attempts, generation;
    double nextCheck;
    NSNumber *goods;
    NSString *summary;
    NSArray *toolNames;
    double settledAt;
    double retry,waiting;
    NSSet *marked;
    NSMutableDictionary *texts;
    NSInteger page;
    NSArray *pages,*tabs,*rows;
    NSString *choice;
    __weak NSView *surface;
    MEPickModel selectModel;

    NSDictionary *rectangles;
    NSSize lastSize;
}
- (instancetype)initIn:(NSView *)view engine:(MELiquid *)api select:(MEPickModel)select;
- (void)close:(MELiquid *)api;
- (void)resources:(MELiquid *)api;
- (void)reload:(MELiquid *)api;
- (void)total:(NSNumber *)count engine:(MELiquid *)api;
- (BOOL)expanded;
- (BOOL)native;
- (void)clear;
- (void)toggle:(MELiquid *)api;
- (void)refresh:(MELiquid *)api;
- (void)updateLabels:(NSDictionary *)values selected:(NSSet *)pressed engine:(MELiquid *)api;
- (BOOL)labelFailure;
- (NSDictionary *)hit:(NSPoint)point;
- (void)click:(NSDictionary *)hit engine:(MELiquid *)api;
- (void)scroll:(NSInteger)delta engine:(MELiquid *)api;
@end

@implementation MEBuilder
- (BOOL)expanded { return expanded; }
- (BOOL)native { return native; }
- (BOOL)labelFailure { return labelFailure; }
- (instancetype)initIn:(NSView *)view engine:(MELiquid *)api select:(MEPickModel)select {
    if(!(self=[super init])) return nil;
    surface=view;
    selectModel=[select copy];
    NSDictionary *manifest=[NSJSONSerialization JSONObjectWithData:[@ME_NATIVE_BUILD dataUsingEncoding:NSUTF8StringEncoding]
                                                             options:0 error:NULL];
    toolNames=manifest[@"tools"];
    frames=manifest[@"frames"]; buttons=manifest[@"buttons"]; clockTools=manifest[@"clockTools"];
    goods=manifest[@"goods"];
    tabs=manifest[@"tabs"];
    pages=manifest[@"pages"];
    rows=[NSJSONSerialization JSONObjectWithData:[@ME_CATALOG dataUsingEncoding:NSUTF8StringEncoding] options:0 error:NULL];
    if(!pages.count || !tabs.count || !rows.count) return nil;
    [self reload:api];
    return self;
}
- (void)reload:(MELiquid *)api {
    // Solo se reemplaza la pantalla privada. El controlador y las poses,
    // cámara, historial, trazo confirmado y revisión permanecen en la escena.
    double now=NSProcessInfo.processInfo.systemUptime;
    if(!api || !MEIsIdle(api,ME_NONE) || !MERequestsDone(api)) return;
    if(native && !MENativeHide(api,&hud)) {
        if(!MENativeDetached(api,&hud)) { retry=now+.25; return; }
        hud=(MENativeBuild){0};
    }
    native=NO; rectangles=nil; marked=nil; texts=nil; labelFailure=NO;
    dirtySelection=YES; generation++; retry=waiting=0;
    if(MENativeShow(api,&hud)) {
        native=YES;
        if(expanded && !MENativePage(api,&hud,(unsigned)page)) expanded=NO;
        settledAt=buttons.count?now+(expanded?.65:.55):0;
        nextCheck=now+.5;
        fprintf(stderr,"[FFME] CONSTRUCTION LIQUID items=%lu page=%ld generation=%lu\n",
                (unsigned long)rows.count,(long)(expanded?page:-1),(unsigned long)generation);
    } else {
        retry=now+MIN(5.,.25*(1u<<MIN(attempts,4u)));
        fprintf(stderr,"[FFME] HUD_RETRY attempt=%lu\n",(unsigned long)attempts+1);
    }
    attempts++;
}
- (void)clear {
    if(choice) {
        choice=nil; dirtySelection=YES;
        selectModel(nil,nil);
    }
}
- (void)close:(MELiquid *)api {
    if(native && !MENativeHide(api,&hud))
        fprintf(stderr,"[FFME] CONSTRUCTION_REMOVE_FAILED\n");
    rectangles=nil; native=expanded=NO;
}
- (void)setPage:(NSInteger)target engine:(MELiquid *)api {
    if(target>=0 && (NSUInteger)target>=pages.count) return;
    if(!api || !MEIsIdle(api,ME_NONE) || !MERequestsDone(api)) return;
    if(!native || !MENativePage(api,&hud,target<0?UINT_MAX:(unsigned)target)) {
        expanded=target>=0;
        if(expanded) page=target;
        [self clear]; [self reload:api];
        return;
    }
    [self clear];
    if(buttons.count && expanded!=(target>=0)) settledAt=NSProcessInfo.processInfo.systemUptime+.64;
    expanded=target>=0;
    generation++;
    if(expanded) page=target;
    rectangles=nil; dirtySelection=YES; retry=waiting=0;
}
- (void)total:(NSNumber *)count engine:(MELiquid *)api {
    if(!count) return;
    summary=[NSString stringWithFormat:@"%@ %@",count,count.integerValue==1?@"objeto":@"objetos"];
    if(native && !expanded) MEDockText(api,&hud,summary);
}
- (void)resources:(MELiquid *)api {
    if([goods isKindOfClass:NSNumber.class] && goods.unsignedIntegerValue<tabs.count)
        [self setPage:[tabs[goods.unsignedIntegerValue] integerValue] engine:api];
}
- (void)toggle:(MELiquid *)api { [self setPage:expanded?-1:page engine:api]; }
- (NSInteger)group {
    NSInteger group=0;
    for(NSNumber *index in tabs) if(index.integerValue<=page) group++; else break;
    return MAX(0,group-1);
}
- (void)scroll:(NSInteger)delta engine:(MELiquid *)api {
    if(!native || !expanded || !delta) return;
    NSInteger group=self.group;
    NSInteger end=(NSUInteger)(group+1)<tabs.count?[tabs[group+1] integerValue]:(NSInteger)pages.count;
    NSInteger dest=page+delta;
    if(dest>=[tabs[group] integerValue] && dest<end) [self setPage:dest engine:api];
}
- (void)updateLabels:(NSDictionary *)values selected:(NSSet *)pressed engine:(MELiquid *)api {
    if(!native || !rectangles) return;
    if(!texts) texts=[NSMutableDictionary dictionary];
    for(NSString *key in values) {
        if([values[key] isEqual:texts[key]]) continue;
        if([key hasSuffix:@"_TRACK"]) {
            if(METoolThumb(api,&hud,key,[values[key] doubleValue])) texts[key]=values[key];
            continue;
        }
        if([key hasSuffix:@"_ART"]) {
            if(METoolArt(api,&hud,[key isEqual:@"NIGHT_ART"],[values[key] integerValue])) texts[key]=values[key];
            continue;
        }
        if(METoolText(api,&hud,key,values[key])) texts[key]=values[key];
        else if(!labelFailure) {
            labelFailure=YES;
            fprintf(stderr,"[FFME] HUD_TEXT_UNAVAILABLE %s\n",key.UTF8String);
        }
    }
    if(![pressed isEqual:marked]) {
        for(NSString *key in toolNames) if([marked containsObject:key]!=[pressed containsObject:key])
            METoolSelect(api,&hud,key,[pressed containsObject:key]);
        marked=[pressed copy];
    }
}
- (void)refresh:(MELiquid *)api {
    if(!surface || !MEIsIdle(api,ME_NONE) || !MERequestsDone(api)) return;
    double now=NSProcessInfo.processInfo.systemUptime;
    if(now<retry) return;
    if(!native) { [self reload:api]; return; }
    if(now>=nextCheck) {
        nextCheck=now+.5;
        if(MENativeDetached(api,&hud)) { [self reload:api]; return; }
    }
    NSSize size=[surface convertSizeToBacking:surface.bounds.size];
    if(dirtySelection && expanded) {
        unsigned slot=UINT_MAX,i=0;
        for(NSNumber *n in pages[page]) {
            if([rows[n.unsignedIntegerValue][@"key"] isEqual:choice]) slot=i;
            i++;
        }
        dirtySelection=!MENativeSelection(api,&hud,(unsigned)self.group,slot);
    }
    if(settledAt) {
        if(NSProcessInfo.processInfo.systemUptime<settledAt) return;
        settledAt=0; rectangles=nil;
    }
    if(rectangles && !waiting && NSEqualSizes(size,lastSize)) return;
    if(size.width<=0 || size.height<=0) return;
    rectangles=nil;
    NSMutableArray *names=[NSMutableArray array];
    if(expanded) {
        [names addObjectsFromArray:@[@"FFME_CANCEL",@"FFME_PREV",@"FFME_NEXT"]];
        for(NSUInteger i=0;i<tabs.count;i++) [names addObject:[NSString stringWithFormat:@"FFME_TAB_%lu",(unsigned long)i]];
        for(NSUInteger i=0;i<[pages[page] count];i++) [names addObject:[NSString stringWithFormat:@"FFME_PICK_%lu",(unsigned long)i]];
        [names addObject:@"FFME_BUILD"];
    } else [names addObjectsFromArray:@[@"FFME_HAMMER",@"FFME_GOODS"]];
    NSMutableDictionary *table=[NSMutableDictionary dictionary];
    for(NSString *key in names) {
        NSRect rect=NSZeroRect;
        if(!MENativeRect(api,&hud,key.UTF8String,(unsigned)size.width,(unsigned)size.height,&rect) ||
           NSIsEmptyRect(rect) || !isfinite(rect.origin.x+rect.origin.y+rect.size.width+rect.size.height)) continue;
        table[key]=[NSValue valueWithRect:rect];
    }
    for(NSString *key in toolNames) {
        NSRect rect=NSZeroRect;
        if(METoolRect(api,&hud,key,(unsigned)size.width,(unsigned)size.height,&rect) && !NSIsEmptyRect(rect))
            table[[@"tool_" stringByAppendingString:key]]=[NSValue valueWithRect:rect];
    }
    // El lienzo de Liquid está centrado. La barra del reloj, en cambio,
    // está anclada arriba incluso con las proporciones de un MacBook.
    NSRect clock=NSZeroRect;
    NSRect source=MEPanelBounds(frames[@"FFME_B_CLOCK"]);
    if(clockTools.count && !NSIsEmptyRect(source) && MENativeProject(api,&hud,source,size,&clock)) {
        CGFloat sx=NSWidth(clock)/NSWidth(source), sy=NSHeight(clock)/NSHeight(source);
        clock.origin.y=0;
        // La proyección de un botón de la propia barra también refleja
        // márgenes de pantalla y el anclaje real del motor.
        for(NSString *key in @[@"AM",@"PAUSE",@"NOON",@"THREE"]) {
            NSValue *actual=table[[@"tool_" stringByAppendingString:key]];
            NSRect bounds=MEPanelBounds(clockTools[key]);
            if(!actual || NSIsEmptyRect(bounds)) continue;
            CGFloat y=NSMidY(actual.rectValue)-(NSMidY(bounds)-NSMinY(source))*sy;
            if(isfinite(y) && y>=-2 && y+NSHeight(clock)<=size.height)
                clock.origin.y=MAX(0,y);
            break;
        }
        for(NSString *key in clockTools) {
            NSString *identity=[@"tool_" stringByAppendingString:key];
            if(table[identity] || !METoolVisible(api,&hud,key)) continue;
            NSRect bounds=MEPanelBounds(clockTools[key]);
            if(NSIsEmptyRect(bounds) || !NSContainsRect(source,bounds)) continue;
            NSRect rect=NSMakeRect(NSMinX(clock)+(NSMinX(bounds)-NSMinX(source))*sx,
                NSMinY(clock)+(NSMinY(bounds)-NSMinY(source))*sy,NSWidth(bounds)*sx,NSHeight(bounds)*sy);
            if(NSContainsRect(clock,rect)) table[identity]=[NSValue valueWithRect:rect];
        }
    }
    NSRect bar=[table[@"FFME_BUILD"] rectValue];
    NSUInteger restored=0;
    if(expanded && !NSIsEmptyRect(bar)) {
        for(NSUInteger i=0;i<[pages[page] count];i++) {
            NSString *key=[NSString stringWithFormat:@"FFME_PICK_%lu",(unsigned long)i];
            if(table[key] || !MENativeCard(api,&hud,(unsigned)page,(unsigned)i)) continue;
            NSString *idKey=[NSString stringWithFormat:@"FFME_PICK_%ld_%lu",(long)page,(unsigned long)i];
            NSRect r=MEPanelBounds(buttons[idKey]);
            if(NSIsEmptyRect(r)) continue;
            NSRect onScreen=NSMakeRect(NSMinX(bar)+NSMinX(r)*NSWidth(bar)/1264,
                NSMinY(bar)+NSMinY(r)*NSHeight(bar)/168,
                NSWidth(r)*NSWidth(bar)/1264,NSHeight(r)*NSHeight(bar)/168);
            if(!NSContainsRect(bar,onScreen)) continue;
            table[key]=[NSValue valueWithRect:onScreen];
            restored++;
        }
    }
    if(table.count!=names.count+toolNames.count) {
        if(!waiting) {
            waiting=now;
            NSMutableArray *missing=[NSMutableArray array];
            for(NSString *key in names) if(!table[key]) [missing addObject:key];
            for(NSString *key in toolNames) if(!table[[@"tool_" stringByAppendingString:key]]) [missing addObject:key];
            fprintf(stderr,"[FFME] HUD_WAIT page=%ld missing=%s\n",(long)page,[missing componentsJoinedByString:@","].UTF8String);
        }
        retry=now+.1;
        if(now-waiting>1.2 && attempts<3) { [self reload:api]; return; }
        if(now-waiting<=1.2) return;
        // Conservar los controles disponibles. Volver a consultar los ausentes
        // y admitir una recarga manual sin desmontar en bucle.
        retry=now+.5;
    } else {
        if(restored) fprintf(stderr,"[FFME] HUD_PROJECTED page=%ld count=%lu\n",(long)page,(unsigned long)restored);
        waiting=retry=0; attempts=0;
    }
    for(NSString *key in frames) {
        NSRect r;
        if([key isEqual:@"FFME_B_CLOCK"] && !NSIsEmptyRect(clock))
            table[key]=[NSValue valueWithRect:clock];
        else if(MENativeProject(api,&hud,MEPanelBounds(frames[key]),size,&r))
            table[key]=[NSValue valueWithRect:r];
    }
    rectangles=table; lastSize=size;
    if(expanded) MEPageText(api,&hud,rows,tabs,pages);
    else MEDockText(api,&hud,summary?:@"");
}
- (NSDictionary *)hit:(NSPoint)point {
    if(!native || !rectangles) return @{};
    NSPoint pixel=[surface convertPointToBacking:point];
    if(!surface.isFlipped) pixel.y=lastSize.height-pixel.y;
    for(NSString *key in rectangles) {
        if([key hasPrefix:@"FFME_B_"] || [key isEqual:@"FFME_BUILD"] || !NSPointInRect(pixel,[rectangles[key] rectValue])) continue;
        if([key hasPrefix:@"tool_"]) {
            NSString *tool=[key substringFromIndex:5];
            return [tool hasSuffix:@"_TRACK"]?@{@"tool":tool,@"track":rectangles[key]}:@{@"tool":tool};
        }
        if([key hasPrefix:@"FFME_PICK_"]) {
            NSUInteger i=[[key substringFromIndex:10] integerValue];
            if(i>=[pages[page] count]) continue;
            NSUInteger index=[pages[page][i] unsignedIntegerValue];
            if(index<rows.count) return @{@"row":rows[index],@"generation":@(generation)};
        } else return @{@"control":key,@"generation":@(generation)};
    }
    for(NSString *key in frames)
        if(NSPointInRect(pixel,[rectangles[key] rectValue])) return @{};
    return expanded && NSPointInRect(pixel,[rectangles[@"FFME_BUILD"] rectValue])?@{}:nil;
}
- (void)click:(NSDictionary *)hit engine:(MELiquid *)api {
    if(!native || ![hit[@"generation"] isEqual:@(generation)]) return;
    NSDictionary *row=hit[@"row"];
    if(row) {
        if([choice isEqual:row[@"key"]]) [self clear];
        else { dirtySelection=YES; choice=row[@"key"]; selectModel(choice,row[@"name"]); }
        return;
    }
    NSString *key=hit[@"control"];
    if([key isEqual:@"FFME_HAMMER"] || [key isEqual:@"FFME_CANCEL"]) [self toggle:api];
    else if([key isEqual:@"FFME_GOODS"]) [self resources:api];
    else if([key isEqual:@"FFME_NEXT"]) [self scroll:1 engine:api];
    else if([key isEqual:@"FFME_PREV"]) [self scroll:-1 engine:api];
    else if([key hasPrefix:@"FFME_TAB_"]) {
        NSUInteger i=[[key substringFromIndex:9] integerValue];
        if(i<tabs.count) [self setPage:[tabs[i] integerValue] engine:api];
    }
}
@end

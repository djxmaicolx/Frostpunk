#pragma once
#import "NativeBuild.h"

/* Sin controladores 67/68 ni sistemas de ciudad. Solo se conserva la selección
 * de lectura de la pantalla privada. Se recuperan los nodos por nombre, con
 * comprobación de la raíz, el propietario y el tipo en cada operación. */
@interface MEReferenceTrees : NSObject {
    NSDictionary *profiles, *bounds;
    NSArray *pages, *refs, *branch, *starting;
    NSArray<NSString *> *visibleGroups;
    NSUInteger tab, slot, generation;
    NSSize lastSize;
    double retry, waiting;
}
@property(nonatomic,readonly) BOOL open;
- (instancetype)initWithCatalog:(NSDictionary *)catalog;
- (void)show:(NSString *)kind scene:(NSString *)scene engine:(MELiquid *)a hud:(MENativeBuild *)h;
- (void)hide:(MELiquid *)a hud:(MENativeBuild *)h;
- (void)refresh:(MELiquid *)a hud:(MENativeBuild *)h size:(NSSize)size;
- (NSDictionary *)hit:(NSPoint)pixel;
- (void)click:(NSDictionary *)hit engine:(MELiquid *)a hud:(MENativeBuild *)h;
- (void)scroll:(NSInteger)delta engine:(MELiquid *)a hud:(MENativeBuild *)h;
@end

static BOOL METreeRoot(MELiquid *a,MENativeBuild *h,MENativeNode *pane) {
    return NSThread.isMainThread && a && a->host && a->name && a->releaseName &&
        h && h->find && h->visible && MENativeAttached(a,h) && !a->host->guard(YES) &&
        MENativeGet(a,h,h->screen,"FFME_TREES",false,pane);
}

static NSString *METreeName(char prefix,NSUInteger index) {
    return [NSString stringWithFormat:@"%c%lu",prefix,(unsigned long)index];
}

static BOOL METreeNumbers(NSArray *items,NSUInteger maximum,NSUInteger limit) {
    if(![items isKindOfClass:NSArray.class] || items.count>maximum) return NO;
    for(NSNumber *n in items)
        if(![n isKindOfClass:NSNumber.class] || n.unsignedIntegerValue>=limit ||
           ![n isEqualToNumber:@(n.unsignedIntegerValue)]) return NO;
    return YES;
}

@implementation MEReferenceTrees
- (instancetype)initWithCatalog:(NSDictionary *)catalog {
    if(!(self=[super init]) || ![catalog isKindOfClass:NSDictionary.class]) return nil;
    profiles=catalog[@"scenes"]; pages=catalog[@"pages"]; refs=catalog[@"refs"];
    if(![profiles isKindOfClass:NSDictionary.class] || ![pages isKindOfClass:NSArray.class] ||
       ![refs isKindOfClass:NSArray.class] || refs.count>1024 || pages.count>64) return nil;
    for(NSArray *list in refs)
        if(!METreeNumbers(list,2,refs.count)) return nil;
    for(NSArray *page in pages) {
        if(!METreeNumbers(page,64,refs.count) || !page.count) return nil;
        for(NSNumber *node in page) for(NSNumber *link in refs[node.unsignedIntegerValue])
            if(![page containsObject:link]) return nil;
    }
    for(NSDictionary *profile in profiles.allValues) {
        if(![profile isKindOfClass:NSDictionary.class] || !METreeNumbers(profile[@"start"],refs.count,refs.count))
            return nil;
        for(NSString *key in @[@"laws",@"tech"]) {
            NSArray *items=profile[key];
            NSUInteger count=[key isEqual:@"laws"]?3:5;
            if(!METreeNumbers(items,count,64) || items.count!=count) return nil;
            for(NSUInteger i=1;i<count;i++) if([items[i] unsignedIntegerValue]>=pages.count) return nil;
        }
    }
    visibleGroups=@[];
    return self;
}
- (BOOL)open { return branch!=nil; }
- (NSArray *)page:(NSUInteger)index { return pages[[branch[index+1] unsignedIntegerValue]]; }

/* Al cambiar de pestaña se ocultan juntos el grafo y su ficha. Conservar
 * el conjunto efectivo para poder limpiar incluso tras un cambio parcial. */
- (BOOL)display:(NSArray *)wanted root:(uintptr_t)root engine:(MELiquid *)a hud:(MENativeBuild *)h {
    NSMutableArray *actual=[visibleGroups mutableCopy];
    for(NSString *key in [visibleGroups arrayByAddingObjectsFromArray:wanted]) {
        BOOL show=[wanted containsObject:key];
        if([actual containsObject:key]==show) continue;
        MENativeNode node;
        if(!MENativeGet(a,h,root,key.UTF8String,false,&node) || a->host->guard(YES) ||
           !MENativeVisible(a,h,node.item,show)) return NO;
        if(show) [actual addObject:key];
        else [actual removeObject:key];
        visibleGroups=[actual copy];
    }
    visibleGroups=[wanted copy];
    return YES;
}
- (BOOL)present:(NSUInteger)index node:(NSUInteger)pos engine:(MELiquid *)a hud:(MENativeBuild *)h {
    MENativeNode pane;
    if(!self.open || index>=branch.count-1 || pos>=[self page:index].count || !METreeRoot(a,h,&pane)) return NO;
    NSNumber *entry=[self page:index][pos];
    NSMutableArray *next=[NSMutableArray arrayWithObjects:METreeName('H',[branch[0] unsignedIntegerValue]),
        METreeName('P',[branch[index+1] unsignedIntegerValue]),METreeName('D',entry.unsignedIntegerValue),nil];
    if([starting containsObject:entry]) [next addObject:@"START"];
    if(![self display:next root:pane.item engine:a hud:h]) return NO;
    tab=index; slot=pos; generation++;
    bounds=nil; retry=waiting=0;
    return YES;
}
- (void)show:(NSString *)kind scene:(NSString *)scene engine:(MELiquid *)a hud:(MENativeBuild *)h {
    MENativeNode pane;
    if(self.open || !scene || !([kind isEqual:@"tech"] || [kind isEqual:@"laws"]) ||
       !profiles[scene] || !METreeRoot(a,h,&pane) || !MEZero(a,pane.item+0x274,1)) return;
    branch=profiles[scene][kind];
    starting=profiles[scene][@"start"];
    if(![self present:0 node:0 engine:a hud:h] || !MENativeIdentity(a,pane,h->screen,false) || a->host->guard(YES)) {
        [self hide:a hud:h];
        return;
    }
    // SetVisible con transición para el evento OnShow de TREE_PANEL.
    h->visible((void *)pane.item,true,false,false);
    unsigned flags;
    if(!MERead(a,pane.item+0x270,&flags,4) || !(flags&1)) [self hide:a hud:h];
    else fprintf(stderr,"[FFME] TREE %s scene=%s tabs=%lu\n",kind.UTF8String,scene.UTF8String,(unsigned long)branch.count-1);
}
- (void)hide:(MELiquid *)a hud:(MENativeBuild *)h {
    MENativeNode pane;
    if(!self.open || !METreeRoot(a,h,&pane) || !MENativeVisible(a,h,pane.item,false)) return;
    [self display:@[] root:pane.item engine:a hud:h];
    branch=starting=nil; bounds=nil;
    generation++;
}
- (NSDictionary *)geometry:(MELiquid *)a hud:(MENativeBuild *)h size:(NSSize)size {
    MENativeNode pane;
    if(!METreeRoot(a,h,&pane)) return nil;
    NSNumber *entry=[self page:tab][slot];
    NSUInteger lengths[]={1,branch.count-1,[self page:tab].count,[refs[entry.unsignedIntegerValue] count]};
    NSMutableDictionary *rects=[NSMutableDictionary dictionary];
    for(unsigned group=0;group<4;group++) {
        MENativeNode owner=pane;
        if(group && !MENativeGet(a,h,pane.item,visibleGroups[group-1].UTF8String,false,&owner)) return nil;
        for(NSUInteger i=0;i<lengths[group];i++) {
            NSString *key=group?METreeName("-TNR"[group],i):@"CLOSE";
            MENativeNode button;
            unsigned flags;
            NSRect r;
            if(!MENativeGet(a,h,owner.item,key.UTF8String,true,&button) ||
               !MERead(a,button.item+0x270,&flags,4) || (flags&0x201)!=0x201 ||
               !MENativeBounds(a,h,button.uid,(unsigned)size.width,(unsigned)size.height,&r))
                return nil;
            BOOL selected=(group==1 && i==tab) || (group==2 && i==slot);
            if(h->select && !!(flags&0x40)!=selected && !a->host->guard(YES))
                h->select((void *)button.item,selected,true,0xffff,0xffff);
            rects[key]=[NSValue valueWithRect:r];
        }
    }
    return rects;
}
- (void)refresh:(MELiquid *)a hud:(MENativeBuild *)h size:(NSSize)size {
    if(!self.open || (bounds && NSEqualSizes(size,lastSize)) ||
       !(size.width>=1 && size.height>=1 && size.width<=32768 && size.height<=32768)) return;
    double now=NSProcessInfo.processInfo.systemUptime;
    if(now<retry) return;
    if(!waiting) waiting=now;
    bounds=[self geometry:a hud:h size:size];
    if(bounds) {
        lastSize=size;
        waiting=retry=0;
        return;
    }
    retry=now+.08;
    if(now-waiting>2.) {
        [self hide:a hud:h];
        if(!self.open) fprintf(stderr,"[FFME] TREE_LAYOUT_UNAVAILABLE\n");
    }
}
- (NSDictionary *)hit:(NSPoint)pixel {
    for(NSString *key in bounds)
        if(NSPointInRect(pixel,[bounds[key] rectValue])) return @{@"tree":key,@"generation":@(generation)};
    return nil;
}
- (void)click:(NSDictionary *)hit engine:(MELiquid *)a hud:(MENativeBuild *)h {
    NSString *key=hit[@"tree"];
    if(!self.open || ![hit[@"generation"] isEqual:@(generation)] || !key || !bounds[key]) return;
    if([key isEqual:@"CLOSE"]) { [self hide:a hud:h]; return; }
    NSUInteger index=tab, pos=[[key substringFromIndex:1] integerValue];
    if([key hasPrefix:@"T"]) { index=pos; pos=0; }
    else if([key hasPrefix:@"R"]) {
        NSArray *page=[self page:tab];
        NSNumber *node=page[slot];
        pos=[page indexOfObject:refs[node.unsignedIntegerValue][pos]];
    }
    if(![self present:index node:pos engine:a hud:h]) [self hide:a hud:h];
}
- (void)scroll:(NSInteger)delta engine:(MELiquid *)a hud:(MENativeBuild *)h {
    if(!self.open || !delta || !bounds) return;
    NSUInteger count=branch.count-1,index=(tab+(delta>0?1:count-1))%count;
    if(![self present:index node:0 engine:a hud:h]) [self hide:a hud:h];
}
@end

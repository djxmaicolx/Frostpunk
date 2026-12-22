#ifndef FF_MAP_BUILD_BAR_H
#define FF_MAP_BUILD_BAR_H
#import <Cocoa/Cocoa.h>
#include <math.h>

/* La escena del editor carece de economía y de herramientas de campaña.
 * La barra usa el catálogo local y comunica solo la clave elegida. */
typedef void (^MEPickModel)(NSString *key, NSString *name);

@interface MEConstructionBar : NSView
- (instancetype)initWithSurface:(NSView *)surface pick:(MEPickModel)pick;
- (void)clearSelection;
- (NSDictionary *)modelAt:(NSPoint)location;
- (void)choose:(NSDictionary *)row;
@end

static NSColor *MEBarWhite(CGFloat a) { return [NSColor colorWithWhite:1 alpha:a]; }
static NSColor *MEBarAmber(void) { return [NSColor colorWithSRGBRed:1 green:.81 blue:.51 alpha:1]; }
static NSFont *MEBarFont(CGFloat pt) {
    return [NSFont fontWithName:@"RobotoSlab-Regular" size:pt] ?:
           [NSFont fontWithName:@"Georgia" size:pt] ?: [NSFont systemFontOfSize:pt];
}
static void MEBarCaption(NSString *text,NSRect rect,NSColor *ink,CGFloat pt,BOOL twoLines) {
    NSMutableParagraphStyle *style=[NSMutableParagraphStyle new];
    style.alignment=NSTextAlignmentCenter;
    style.lineBreakMode=twoLines?NSLineBreakByWordWrapping:NSLineBreakByTruncatingTail;
    NSShadow *shadow=[NSShadow new];
    shadow.shadowColor=[NSColor colorWithWhite:0 alpha:.75];
    shadow.shadowOffset=NSMakeSize(0,-1);
    NSDictionary *attrs=@{NSFontAttributeName:MEBarFont(pt), NSForegroundColorAttributeName:ink,
                            NSParagraphStyleAttributeName:style, NSShadowAttributeName:shadow};
    NSStringDrawingOptions opts=NSStringDrawingUsesLineFragmentOrigin|NSStringDrawingTruncatesLastVisibleLine;
    CGFloat h=ceil([text boundingRectWithSize:rect.size options:opts attributes:attrs].size.height);
    rect.origin.y+=MAX(0,floor((NSHeight(rect)-h)/2));
    [text drawWithRect:rect options:opts attributes:attrs];
}

/* El resto de los objetos de escena no tiene una ficha en BuildingsConfig.
 * Usar un pictograma de su categoría y conservar el número de variante. */
static void MEBarSymbol(NSString *category,NSRect rect,NSColor *ink) {
    [NSGraphicsContext saveGraphicsState];
    NSAffineTransform *t=[NSAffineTransform transform];
    [t translateXBy:NSMinX(rect) yBy:NSMinY(rect)];
    [t scaleBy:NSWidth(rect)/64];
    [t concat];
    NSBezierPath *path=[NSBezierPath bezierPath];
    path.lineWidth=2;
    path.lineJoinStyle=NSLineJoinStyleRound;
    path.lineCapStyle=NSLineCapStyleRound;
#define ME_FROM(x,y) [path moveToPoint:NSMakePoint((x),(y))]
#define ME_TO(x,y) [path lineToPoint:NSMakePoint((x),(y))]
    if([category isEqual:@"Vegetación"]) {
        ME_FROM(32,5); ME_TO(20,24); ME_TO(26,23); ME_TO(15,37); ME_TO(23,35);
        ME_TO(10,51); ME_TO(32,47); ME_TO(54,51); ME_TO(41,35); ME_TO(49,37);
        ME_TO(38,23); ME_TO(44,24); [path closePath];
        ME_FROM(32,58); ME_TO(32,26); ME_FROM(25,35); ME_TO(32,39); ME_TO(39,35);
    } else if([category isEqual:@"Relieve"]) {
        ME_FROM(4,51); ME_TO(26,12); ME_TO(39,33); ME_TO(46,23); ME_TO(60,51); [path closePath];
        ME_FROM(16,30); ME_TO(23,28); ME_TO(26,32); ME_TO(31,26); ME_TO(36,28);
        ME_FROM(39,33); ME_TO(29,51); ME_FROM(43,39); ME_TO(48,33);
    } else if([category isEqual:@"Infraestructura"]) {
        ME_FROM(6,54); ME_TO(58,54); ME_FROM(14,53); ME_TO(22,9); ME_TO(28,53);
        ME_FROM(11,20); ME_TO(22,9); ME_TO(57,20); [path closePath];
        ME_FROM(46,20); ME_TO(46,38); ME_TO(42,38); ME_FROM(18,30); ME_TO(26,41);
        ME_TO(16,49);
    } else if([category isEqual:@"Yacimientos"]) {
        ME_FROM(9,43); ME_TO(10,24); ME_TO(21,17); ME_TO(27,30); ME_TO(33,8);
        ME_TO(47,4); ME_TO(45,34); ME_TO(57,27); ME_TO(55,46); ME_TO(33,58);
        [path closePath]; ME_FROM(27,30); ME_TO(33,58); ME_TO(45,34);
        ME_FROM(33,8); ME_TO(38,17); ME_TO(47,4); ME_FROM(38,17); ME_TO(33,58);
    } else if([category isEqual:@"Ruinas"]) {
        ME_FROM(6,53); ME_TO(58,53); ME_FROM(12,53); ME_TO(12,24); ME_TO(24,16);
        ME_TO(30,26); ME_TO(25,33); ME_TO(39,42); ME_TO(43,14); ME_TO(51,14);
        ME_TO(53,53); ME_FROM(21,53); ME_TO(21,41); ME_TO(28,41); ME_TO(28,53);
    } else {
        ME_FROM(7,19); ME_TO(32,6); ME_TO(57,19); ME_TO(57,45); ME_TO(32,58);
        ME_TO(7,45); [path closePath]; ME_FROM(7,19); ME_TO(32,32); ME_TO(57,19);
        ME_FROM(32,32); ME_TO(32,58); ME_FROM(20,13); ME_TO(44,26);
    }
#undef ME_TO
#undef ME_FROM
    [ink setStroke]; [path stroke];
    [NSGraphicsContext restoreGraphicsState];
}

enum { MEBarModel, MEBarTab, MEBarPrev, MEBarNext, MEBarPrevTab, MEBarNextTab, MEBarCancel };

@interface MEConstructionChoice : NSButton
@property NSInteger kind;
@property BOOL chosen;
@property BOOL hovered;
@property (copy) NSString *category;
@property (strong) NSImage *atlas;
@property NSRect cellRect;
@end
@implementation MEConstructionChoice
- (BOOL)isFlipped { return YES; }
- (void)mouseEntered:(NSEvent *)event { (void)event; self.hovered=YES; self.needsDisplay=YES; }
- (void)mouseExited:(NSEvent *)event { (void)event; self.hovered=NO; self.needsDisplay=YES; }
- (void)scrollWheel:(NSEvent *)event { [self.superview scrollWheel:event]; }
- (void)drawRect:(NSRect)dirty {
    (void)dirty;
    NSRect b=self.bounds;
    CGFloat w=NSWidth(b), h=NSHeight(b);
    BOOL hot=self.hovered || self.highlighted;
    NSColor *ink=self.chosen?MEBarAmber():MEBarWhite(!self.enabled?.24:hot?1:self.kind==MEBarTab?.72:.91);
    if(self.enabled && (self.chosen || hot)) {
        NSColor *color=self.chosen?MEBarAmber():MEBarWhite(1);
        NSGradient *wash=[[NSGradient alloc] initWithStartingColor:[color colorWithAlphaComponent:.22]
                                                        endingColor:[color colorWithAlphaComponent:.03]];
        [wash drawInRect:NSInsetRect(b,1,0) angle:90];
        [color setFill];
        NSRectFillUsingOperation(NSMakeRect(1,0,w-2,2),NSCompositingOperationSourceOver);
    }
    if(self.kind==MEBarModel) {
        CGFloat side=MIN(MIN(w-8,h-33),80);
        NSRect image=NSMakeRect(floor((w-side)/2),3,side,side);
        if(self.atlas && !NSIsEmptyRect(self.cellRect))
            [self.atlas drawInRect:image fromRect:self.cellRect operation:NSCompositingOperationSourceOver
                          fraction:1 respectFlipped:YES hints:@{NSImageHintInterpolation:@(NSImageInterpolationHigh)}];
        else MEBarSymbol(self.category,NSInsetRect(image,5,5),ink);
        MEBarCaption(self.title,NSMakeRect(3,h-31,w-6,29),ink,w<96?11:12,YES);
        [MEBarWhite(.16) setFill];
        NSRectFillUsingOperation(NSMakeRect(w-1,12,1,h-24),NSCompositingOperationSourceOver);
    } else if(self.kind==MEBarTab) {
        MEBarCaption(self.title,NSInsetRect(b,2,0),ink,12,NO);
    } else {
        NSBezierPath *mark=[NSBezierPath bezierPath];
        mark.lineWidth=1.6;
        if(self.kind==MEBarCancel) {
            [mark moveToPoint:NSMakePoint(w/2-5,h/2-5)]; [mark lineToPoint:NSMakePoint(w/2+5,h/2+5)];
            [mark moveToPoint:NSMakePoint(w/2+5,h/2-5)]; [mark lineToPoint:NSMakePoint(w/2-5,h/2+5)];
        } else {
            CGFloat d=(self.kind==MEBarPrev || self.kind==MEBarPrevTab)?-1:1;
            CGFloat r=self.kind>=MEBarPrevTab?4:6;
            [mark moveToPoint:NSMakePoint(w/2-d*r/2,h/2-r)];
            [mark lineToPoint:NSMakePoint(w/2+d*r/2,h/2)];
            [mark lineToPoint:NSMakePoint(w/2-d*r/2,h/2+r)];
        }
        [ink setStroke]; [mark stroke];
    }
}
@end

@implementation MEConstructionBar {
    MEPickModel selectModel;
    NSArray<NSString *> *categories;
    NSMutableArray<NSNumber *> *titleWidths;
    CGFloat totalWidth;
    NSDictionary<NSString *,NSArray<NSDictionary *> *> *groups;
    NSImage *atlas;
    NSDictionary *tiles;
    NSString *selection;
    NSInteger tab, start, capacity;
    NSTimeInterval lastScroll;
}
- (BOOL)isFlipped { return YES; }
- (instancetype)initWithSurface:(NSView *)surface pick:(MEPickModel)pick {
    if(!surface || !NSThread.isMainThread || !pick) return nil;
    self=[super initWithFrame:NSZeroRect];
    if(!self) return nil;
    NSArray *rows=[NSJSONSerialization JSONObjectWithData:[@(ME_CATALOG) dataUsingEncoding:NSUTF8StringEncoding]
                                                 options:0 error:NULL];
    NSDictionary *icons=[NSJSONSerialization JSONObjectWithData:[@(ME_ICONS) dataUsingEncoding:NSUTF8StringEncoding]
                                                        options:0 error:NULL];
    if(![rows isKindOfClass:NSArray.class] || !rows.count || ![icons isKindOfClass:NSDictionary.class]) return nil;
    NSMutableDictionary *byCategory=[NSMutableDictionary dictionary];
    NSMutableArray *order=[NSMutableArray array];
    for(NSDictionary *item in rows) {
        NSString *group=item[@"category"];
        if(!group.length || ![item[@"name"] length] || ![item[@"key"] length]) return nil;
        if(!byCategory[group]) {
            [order addObject:group];
            byCategory[group]=[NSMutableArray array];
        }
        [byCategory[group] addObject:item];
    }
    if(byCategory[@"Edificios"]) {
        [order removeObject:@"Edificios"];
        [order insertObject:@"Edificios" atIndex:0];
    }
    groups=byCategory; categories=order;
    titleWidths=[NSMutableArray array];
    for(NSString *name in categories) {
        CGFloat width=ceil([name sizeWithAttributes:@{NSFontAttributeName:MEBarFont(12)}].width)+10;
        totalWidth+=width;
        [titleWidths addObject:@(width)];
    }
    tiles=icons[@"tiles"];
    if([icons[@"png"] isKindOfClass:NSString.class]) {
        NSData *bytes=[[NSData alloc] initWithBase64EncodedString:icons[@"png"] options:0];
        if(bytes) atlas=[[NSImage alloc] initWithData:bytes];
        atlas.size=NSMakeSize(1024,512);
    }
    selectModel=[pick copy];
    self.autoresizingMask=NSViewWidthSizable|NSViewMinYMargin;
    self.wantsLayer=YES;
    [surface addSubview:self];
    [self resizeWithOldSuperviewSize:NSZeroSize];
    return self;
}
- (void)drawRect:(NSRect)dirty {
    (void)dirty;
    NSRect b=self.bounds;
    NSGradient *shade=[[NSGradient alloc]
        initWithStartingColor:[NSColor colorWithSRGBRed:.095 green:.15 blue:.19 alpha:.96]
        endingColor:[NSColor colorWithSRGBRed:.025 green:.044 blue:.062 alpha:.96]];
    [shade drawInRect:b angle:90];
    [[NSColor colorWithWhite:0 alpha:.38] setFill];
    NSRectFillUsingOperation(NSMakeRect(0,0,NSWidth(b),31),NSCompositingOperationSourceOver);
    [MEBarWhite(.4) setFill];
    for(NSNumber *y in @[@0,@31,@(NSHeight(b)-2)])
        NSRectFillUsingOperation(NSMakeRect(0,y.doubleValue,NSWidth(b),1),NSCompositingOperationSourceOver);
}
- (void)resizeWithOldSuperviewSize:(NSSize)oldSize {
    (void)oldSize;
    NSView *surface=self.superview;
    if(!surface) return;
    CGFloat width=NSWidth(surface.bounds), height=NSHeight(surface.bounds);
    CGFloat available=MAX(0,width-422-14);
    CGFloat w=MIN(1390,available), h=height>=800?158:141;
    self.frame=NSMakeRect(422+floor((available-w)/2),surface.isFlipped?height-48-h:48,w,h);
    [self refresh];
}
- (MEConstructionChoice *)button:(NSInteger)kind title:(NSString *)title frame:(NSRect)frame {
    MEConstructionChoice *b=[[MEConstructionChoice alloc] initWithFrame:frame];
    b.title=title; b.toolTip=title; b.accessibilityLabel=title;
    b.kind=kind; b.target=self; b.action=@selector(activate:);
    b.bordered=NO;
    b.focusRingType=NSFocusRingTypeNone;
    [b addTrackingArea:[[NSTrackingArea alloc] initWithRect:NSZeroRect
        options:NSTrackingActiveInKeyWindow|NSTrackingInVisibleRect|NSTrackingMouseEnteredAndExited
        owner:b userInfo:nil]];
    [self addSubview:b];
    return b;
}
- (void)refresh {
    CGFloat w=NSWidth(self.bounds), h=NSHeight(self.bounds);
    self.subviews=@[];
    if(w<150) return;
    NSInteger total=(NSInteger)categories.count;
    BOOL compact=totalWidth>w-33;
    CGFloat left=compact?25:1, right=w-(compact?56:32);
    NSInteger slots=compact?MAX(1,(NSInteger)floor((right-left)/100)):total;
    slots=MIN(slots,total);
    NSInteger first=MAX(0,MIN(tab-slots/2,total-slots));
    CGFloat stripWidth=MIN(slots*105,right-left);
    left+=floor((right-left-stripWidth)/2);
    for(NSInteger n=0;n<slots;n++) {
        CGFloat tabWidth=compact?stripWidth/slots:titleWidths[n].doubleValue+(stripWidth-totalWidth)/slots;
        MEConstructionChoice *b=[self button:MEBarTab title:categories[first+n]
                                      frame:NSMakeRect(round(left),1,round(left+tabWidth)-round(left),30)];
        left+=tabWidth;
        b.tag=first+n; b.chosen=tab==b.tag;
    }
    if(compact) {
        [self button:MEBarPrevTab title:@"Categoría anterior" frame:NSMakeRect(0,1,25,30)].enabled=tab>0;
        [self button:MEBarNextTab title:@"Categoría siguiente" frame:NSMakeRect(w-56,1,25,30)].enabled=tab+1<total;
    }
    [self button:MEBarCancel title:@"Cancelar colocación" frame:NSMakeRect(w-31,1,31,30)].enabled=selection!=nil;
    NSArray *rows=groups[categories[tab]];
    NSInteger count=(NSInteger)rows.count;
    capacity=MAX(1,(NSInteger)floor((w-62)/100));
    CGFloat itemWidth=MIN(110,floor((w-62)/capacity));
    start=MAX(0,MIN(start,count-capacity));
    CGFloat origin=floor((w-MIN(capacity,count)*itemWidth)/2);
    for(NSInteger i=0;i<capacity && i+start<count;i++) {
        NSDictionary *row=rows[i+start];
        MEConstructionChoice *b=[self button:MEBarModel title:row[@"name"]
                                      frame:NSMakeRect(origin+i*itemWidth,34,itemWidth,h-38)];
        b.tag=i+start; b.category=categories[tab];
        b.chosen=[selection isEqual:row[@"key"]];
        NSArray *tile=tiles[row[@"key"]] ?: tiles[row[@"asset"] ?: @""] ?: tiles[row[@"template"] ?: @""];
        if(tile.count==2) {
            b.atlas=atlas;
            b.cellRect=NSMakeRect([tile[0] integerValue]*64,(7-[tile[1] integerValue])*64,64,64);
        }
    }
    [self button:MEBarPrev title:@"Objetos anteriores" frame:NSMakeRect(0,34,31,h-38)].enabled=start>0;
    [self button:MEBarNext title:@"Objetos siguientes" frame:NSMakeRect(w-31,34,31,h-38)].enabled=start+capacity<count;
    self.needsDisplay=YES;
}
- (NSDictionary *)modelAt:(NSPoint)location {
    if(self.isHiddenOrHasHiddenAncestor) return nil;
    for(MEConstructionChoice *b in self.subviews)
        if(b.kind==MEBarModel && b.enabled && NSPointInRect(location,b.frame))
            return groups[categories[tab]][b.tag];
    return nil;
}
- (void)choose:(NSDictionary *)row {
    if([selection isEqual:row[@"key"]]) { [self clearSelection]; return; }
    selection=row[@"key"];
    [self refresh];
    selectModel(selection,row[@"name"]);
}
- (void)clearSelection {
    if(!selection) return;
    selection=nil;
    [self refresh];
    selectModel(nil,nil);
}
- (void)movePage:(NSInteger)delta {
    NSInteger count=(NSInteger)groups[categories[tab]].count;
    NSInteger next=MAX(0,MIN(start+delta,count-capacity));
    if(next!=start) { start=next; [self refresh]; }
}
- (void)scrollWheel:(NSEvent *)event {
    CGFloat x=event.scrollingDeltaX, y=event.scrollingDeltaY;
    CGFloat delta=fabs(x)>fabs(y)?x:y;
    if(delta==0 || event.momentumPhase!=NSEventPhaseNone) return;
    if(event.hasPreciseScrollingDeltas && event.timestamp-lastScroll<.12) return;
    lastScroll=event.timestamp;
    [self movePage:delta<0?1:-1];
}
- (void)activate:(MEConstructionChoice *)sender {
    if(!sender.enabled || self.isHiddenOrHasHiddenAncestor) return;
    [self.window makeFirstResponder:nil];
    switch(sender.kind) {
        case MEBarCancel: [self clearSelection]; return;
        case MEBarPrev: [self movePage:-capacity]; return;
        case MEBarNext: [self movePage:capacity]; return;
        case MEBarPrevTab: case MEBarNextTab: case MEBarTab: {
            NSInteger i=sender.kind==MEBarTab?sender.tag:tab+(sender.kind==MEBarPrevTab?-1:1);
            if(i==tab || i<0 || i>=(NSInteger)categories.count) return;
            tab=i; start=0;
            if(selection) [self clearSelection]; else [self refresh];
            return;
        }
        case MEBarModel: {
            NSDictionary *row=groups[categories[tab]][sender.tag];
            [self choose:row];
            return;
        }
    }
}
@end

static MEConstructionBar *MECreateBuildBar(NSView *parent,MEPickModel pick) {
    return [[MEConstructionBar alloc] initWithSurface:parent pick:pick];
}
#endif

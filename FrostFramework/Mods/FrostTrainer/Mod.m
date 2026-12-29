/* Interfaz de ciudad nativa de FrostUI. AppKit aporta la vista de reserva.
 * El motor conserva el control de la economía, las barras y la simulación. */
#import <Cocoa/Cocoa.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#define FF_CUSTOM_SCENARIO_READER
#include "TrainerGate.h"
#undef FF_CUSTOM_SCENARIO_READER
#include "ModAPI.h"
#include "../../../sdk/CityHUD.h"
#include "TrainerLanguage.h"
#include "TrainerArt.h"
#include "TrainerIcons.h"
#include <unistd.h>
static const FFModHostV1 *host;
typedef int32_t (*FFChangeResourceFn)(void *,const void *,int32_t,int32_t);
static FFChangeResourceFn FFChangeResource;
static unsigned FFActionSequence;
static BOOL FFTrainerBusy;
static const char *FFTrainerSetupReason;
static NSString *FFResourceLabel(unsigned i)
{
    static NSString *const en[]={@"Coal",@"Wood",@"Steel",@"Steam Cores",@"Raw Food",@"Food Rations",
        @"Structural Profiles",@"Steel Composites",@"Steam Exchangers",@"Prostheses",@"Bodies"};
    return FFText(en[i]);
}
#include "TrainerScenario.h"

static bool FFTrainerReader(void *ctx,uintptr_t address,void *target,size_t size)
{ (void)ctx; return host->read(address,target,size)!=NO; }


#include "TrainerCity.h"
#include "TrainerWinter.h"

static bool FFNamed(uintptr_t widget,const char *name)
{
    uintptr_t p=0; char label[32];
    size_t n=strlen(name)+1;
    return n<=sizeof label && host->read(widget+0x1d8,&p,8) && p && p<=UINTPTR_MAX-n &&
        host->read(p,label,n) && !memcmp(name,label,n);
}
static bool FFEndlessName(FFMenuReader read,void *ctx,uintptr_t custom,char *name)
{
    uint64_t world[2];
    if (!custom || custom>UINTPTR_MAX-0x60 || !read(ctx,custom+0x50,world,16) || !(world[0]|world[1])) return false;
    strcpy(name,"ENDLESS");
    return true;
}
static const char *FFTrainerCode(void)
{
    FFChangeResource=(FFChangeResourceFn)host->resolve(
        "_ZN16FrostpunkEconomy14ChangeResourceEPK22FrostpunkResourceEntryi19eResourceChangeType",0x100103674);
    if (!FFChangeResource) return "RESOURCE_SYMBOL_MISMATCH";
    if (!host->verifyCode(0x100103674,18,"9afb38cedf56dadc4ea7d67e6a0524645af1df815eb86bb7e1bed99669fb4864") ||
        !host->verifyCode(0x100103686,736,"73ecbe192dc0068030a9fba1f0f93eb814c5fe9e326f9911866995bb17845edd"))
        return "RESOURCE_CODE_MISMATCH";
    return NULL;
}
static const char *FFTrainerContext(FFTrainerSnapshot *s,BOOL checkLua)
{
    const char *reason=host->guard(checkLua);
    if (!reason) reason=FFTrainerRead(FFTrainerReader,NULL,host->slide,s);
    if (reason && !strcmp(reason,"SCENARIO_NOT_READY") && !s->scenario)
        return FFTrainerReadAt(FFTrainerReader,NULL,host->slide,s,0x80,FFEndlessName);
    return reason;
}

/* Controles dibujados por esta extensión: no crean bucles de tracking SDL/AppKit. */
@interface FFTrainerButton : NSControl
@property(copy) NSString *title;
@property BOOL armed;
@property int32_t delta;
@property(copy) NSString *spoken;
@end
@implementation FFTrainerButton
- (void)setEnabled:(BOOL)enabled { [super setEnabled:enabled]; self.needsDisplay=YES; }
- (void)drawRect:(NSRect)dirty
{
    (void)dirty;
    BOOL close=self.action==@selector(closePressed:);
    BOOL active=self.enabled && self.armed;
    NSBezierPath *path=FFFacet(NSInsetRect(self.bounds,1.5,2.5),close?8:6);
    NSColor *accent=self.delta>0 ? FFIce(1) : FFSilver(1);
    [(active?accent:(self.enabled?FFInk(.52):FFInk(.15))) setFill]; [path fill];
    FFStroke(path,[accent colorWithAlphaComponent:self.enabled?.74:.22],.9);
    NSColor *ink=active?FFInk(1):(self.enabled?accent:FFSilver(.42));
    NSDictionary *attributes=@{NSFontAttributeName:[NSFont monospacedDigitSystemFontOfSize:close?17:12
        weight:NSFontWeightSemibold], NSForegroundColorAttributeName:ink};
    NSSize size=[self.title sizeWithAttributes:attributes];
    [self.title drawAtPoint:NSMakePoint((self.bounds.size.width-size.width)/2,(self.bounds.size.height-size.height)/2)
        withAttributes:attributes];
}
- (void)mouseDown:(NSEvent *)event { (void)event; self.armed=self.enabled; self.needsDisplay=YES; }
- (void)mouseDragged:(NSEvent *)event {
    self.armed=self.enabled && NSPointInRect([self convertPoint:event.locationInWindow fromView:nil],self.bounds);
    self.needsDisplay=YES;
}
- (void)mouseUp:(NSEvent *)event {
    BOOL apply=self.enabled && self.armed && NSPointInRect([self convertPoint:event.locationInWindow fromView:nil],self.bounds);
    self.armed=NO; self.needsDisplay=YES;
    if (apply) [self sendAction:self.action to:self.target];
}
- (NSString *)accessibilityRole { return NSAccessibilityButtonRole; }
- (NSString *)accessibilityLabel { return self.spoken ?: self.title; }
- (BOOL)accessibilityPerformPress { return self.enabled && [self sendAction:self.action to:self.target]; }
@end
@interface FFTrainerCard : NSView
@property BOOL motivation;
@property(nonatomic,copy) NSArray *resourceMasks,*hudMasks;
- (void)prepareIcons;
@property(copy) NSArray<NSTextField *> *amounts;
@end
@implementation FFTrainerCard
- (void)prepareIcons {
    NSString *root=NSBundle.mainBundle.resourcePath;
    __weak FFTrainerCard *weakCard=self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{
        @autoreleasepool {
            NSArray *masks=FFResourceMasks(root),*hud=FFHudMasks(root);
            dispatch_async(dispatch_get_main_queue(),^{
                FFTrainerCard *card=weakCard;
                if (!card) return;
                card.resourceMasks=masks ?: @[]; card.hudMasks=hud; card.superview.needsDisplay=YES;
                card.needsDisplay=YES;
                fprintf(stderr,"[FrostTrainer] ICONS %s\n",masks?"RESOURCES_ICOS":"VECTOR_FALLBACK");
            });
        }
    });
}
- (void)drawRect:(NSRect)dirty {
    (void)dirty;
    unsigned cityRows=(unsigned)((NSHeight(self.bounds)-101)/32)-self.amounts.count;
    FFDrawCard(self.bounds,self.amounts.count+cityRows);
    if (self.hudMasks) for (unsigned i=0;i<cityRows;i++)
        FFTintMask(self.hudMasks[FFRiseMask+(i==3?0:i)],NSMakeRect(16,51+(cityRows-1-i)*32,18,18),
                   (i==FFWinterMotivation || (!i && self.motivation)) ?
                   [NSColor colorWithRed:1 green:198./255 blue:0 alpha:1] : FFIce(1));
    CGContextRef ctx=NSGraphicsContext.currentContext.CGContext;
    for (NSTextField *amount in self.amounts) {
        unsigned i=(unsigned)amount.tag;
        CGFloat center=NSMidY(amount.frame)+1;
        if (i>=self.resourceMasks.count) {
            FFDrawResource(i,16,center-9);
            continue;
        }
        CGRect rect=CGRectMake(14,center-11,22,22);
        CGContextSaveGState(ctx);
        CGContextSetInterpolationQuality(ctx,kCGInterpolationHigh);
        CGContextClipToMask(ctx,rect,(__bridge CGImageRef)self.resourceMasks[i]);
        CGContextSetRGBFillColor(ctx,1,.81,.32,1);
        CGContextFillRect(ctx,rect);
        CGContextRestoreGState(ctx);
    }
}
@end

@interface FFMaterialOverlay : NSView <FFCityMod>
@property(nonatomic) BOOL expanded;
@property(strong) FFTrainerCard *card;
@property(readonly) NSArray<NSTextField *> *amounts;
@property(strong) NSArray<FFTrainerButton *> *steps,*actions;
@property(strong) NSArray<NSTextField *> *names,*values;
@property FFTrainerSnapshot gatherCity;
@property uintptr_t gatherSystem;
@property unsigned gatherTick;
@property BOOL native;
@property double nextProbe;
@property uint64_t nativeMask,nativeBlocked,mutedKeys;
@property(strong) NSArray *lastRows;
@property(strong) NSTextField *message;
@property NSPoint hudOrigin;
@property BOOL settingsHammer;
@property unsigned hammerCheck;
@property(copy) NSString *scenarioTitle;
@property NSUInteger generation;
@property unsigned ticks;
@property FFTrainerSnapshot opened;
- (NSRect)hammerRect;
- (void)step:(FFTrainerButton *)sender;
@end
static NSTextField *FFLabel(NSString *text,NSRect frame,CGFloat size,NSColor *color)
{
    NSTextField *label=[[NSTextField alloc] initWithFrame:frame];
    label.stringValue=text; label.editable=NO; label.selectable=NO;
    label.bezeled=NO; label.drawsBackground=NO; label.textColor=color;
    label.font=[NSFont systemFontOfSize:size]; return label;
}
static FFTrainerButton *FFButton(NSString *title,NSRect frame,id target,SEL action)
{
    FFTrainerButton *button=[[FFTrainerButton alloc] initWithFrame:frame];
    button.title=title; button.enabled=YES;
    button.target=target; button.action=action; return button;
}

@implementation FFMaterialOverlay
- (BOOL)isFlipped { return NO; }
- (BOOL)acceptsFirstResponder { return NO; }
- (BOOL)allowsCityCamera { return YES; }
- (NSArray<NSTextField *> *)amounts { return self.card.amounts; }
- (NSRect)hammerFace {
    CGFloat scale=MIN(NSWidth(self.bounds)/1280.,NSHeight(self.bounds)/720.);
    CGFloat radius=12*scale;
    return NSMakeRect(FFGearX*scale-radius,NSHeight(self.bounds)-FFHammerY*scale-radius,2*radius,2*radius);
}
- (NSRect)hammerRect {
    // Conservar un blanco de 26 puntos en ventanas pequeñas sin cubrir el engranaje.
    NSRect face=self.hammerFace;
    CGFloat extra=MAX(0,26-NSWidth(face));
    return NSMakeRect(MAX(4,NSMinX(face)-extra/2),NSMinY(face)-extra,
                      NSWidth(face)+extra,NSHeight(face)+extra);
}
- (void)setExpanded:(BOOL)expanded {
    _expanded=expanded;
    NSRect face=self.hammerFace;
    [self setNeedsDisplayInRect:NSInsetRect(face,-NSWidth(face)/3,-1)];
}
- (instancetype)initWithFrame:(NSRect)frame
{
    if ((self=[super initWithFrame:frame])) {
        self.hidden=YES;
        self.autoresizingMask=NSViewWidthSizable|NSViewHeightSizable;
        self.wantsLayer=YES;
        self.layer.backgroundColor=NSColor.clearColor.CGColor;
        self.card=[[FFTrainerCard alloc] initWithFrame:NSZeroRect];
        self.card.hidden=YES; [self addSubview:self.card];
        [self.card prepareIcons];
        [self setAccessibilityLabel:FFText(@"CITY")];
    }
    return self;
}
- (void)positionCard
{
    NSRect hammer=self.hammerRect;
    NSSize size=self.card.bounds.size;
    CGFloat scale=MIN(1,MIN((NSWidth(self.bounds)-NSMinX(hammer)-5)/size.width,(NSMinY(hammer)-11)/size.height));
    if (scale<.65) { [self dismiss]; return; }
    NSRect frame=NSMakeRect(0,0,size.width*scale,size.height*scale);
    frame.origin=NSMakePoint(NSMinX(hammer),NSMinY(hammer)-6-frame.size.height);
    self.card.frame=frame; self.card.bounds=NSMakeRect(0,0,size.width,size.height);
    if (NSMaxX(frame)>self.bounds.size.width-4 || NSMinY(frame)<4) [self dismiss];
}
- (void)resizeSubviewsWithOldSize:(NSSize)oldSize
{
    [super resizeSubviewsWithOldSize:oldSize];
    self.needsDisplay=YES;
    if (self.expanded && !self.native) [self positionCard];
}
- (NSView *)hitTest:(NSPoint)point
{
    NSPoint local=[self convertPoint:point fromView:self.superview];
    if (self.native || self.hidden || !NSPointInRect(local,self.bounds)) return nil;
    if (self.expanded && NSPointInRect(local,self.card.frame)) return [super hitTest:point];
    return NSPointInRect(local,self.hammerRect) ? self : nil;
}
- (void)drawRect:(NSRect)dirty
{
    NSRectFillUsingOperation(dirty,NSCompositingOperationClear);
    if (self.native) return;
    if (self.card.hudMasks) {
        NSRect rect=self.hammerFace;
        [FFInk(.65) setFill]; [[NSBezierPath bezierPathWithOvalInRect:rect] fill];
        FFTintMask(self.card.hudMasks[FFRingMask],NSInsetRect(rect,1,1),FFSilver(.25));
        FFTintMask(self.card.hudMasks[FFHammerMask],NSInsetRect(rect,NSWidth(rect)/4,NSHeight(rect)/4),FFSilver(.62));
    } else FFDrawHammer(self.hammerFace,self.expanded);
}
- (void)showAmounts:(const FFTrainerSnapshot *)s
{
    for (NSTextField *amount in self.amounts)
        amount.stringValue=[NSString stringWithFormat:@"%d",s->amount[amount.tag]];
    for (FFTrainerButton *button in self.steps) {
        int32_t target;
        button.enabled=FFMaterialTarget(s,(unsigned)button.tag,button.delta,&target);
    }
    FFMorale m={0};
    BOOL split=self.names.count>FFWinterMotivation;
    int winter=FFWinterValue(s);
    BOOL available=winter!=-2 && split==(winter>=0) && FFReadMorale(s,&m) && FFHopeFunction()!=NULL;
    BOOL motivation=available?m.motivation:
        (!strcasecmp(s->scenarioName,"BUILDERS") || !strcasecmp(s->scenarioName,"SITE113_WHATIF"));
    self.card.motivation=!split && motivation;
    self.names[FFHope].stringValue=FFText(!split && motivation?@"Motivation":@"Hope");
    self.values[FFHope].stringValue=available?[NSString stringWithFormat:@"%.0f%%",100*m.average]:@"—";
    for (int i=0;i<2;i++) self.actions[i].enabled=available && m.average<.99999f;
    if (split) {
        self.values[FFWinterMotivation].stringValue=winter>=0?[NSString stringWithFormat:@"%d%%",winter]:@"—";
        for (int i=0;i<2;i++) self.actions[2*FFWinterMotivation+i].enabled=winter>=0 && winter<100;
    }
    for (unsigned kind=FFResearch;kind<=FFGathering;kind++) {
        FFRates rates;
        BOOL ok=FFRateFunction() && FFCollectRates(kind,&rates);
        BOOL pending=kind==FFGathering && self.gatherCity.state && [self gatheringMatches:s];
        BOOL active=ok && (rates.boosted || pending);
        BOOL mixed=active && rates.boosted<rates.count;
        self.values[kind].stringValue=ok?(mixed?@"×1 / ×2":active?@"×2":@"×1"):@"—";
        self.actions[kind*2].enabled=ok && active;
        self.actions[kind*2+1].enabled=ok && (!active || mixed);
    }
    for (FFTrainerButton *b in self.actions)
        b.spoken=[NSString stringWithFormat:@"%@ %@",self.names[b.tag].stringValue,b.title];
}
- (void)buildCard:(const FFTrainerSnapshot *)s
{
    self.card.subviews=@[];
    unsigned count=0;
    for (unsigned i=0;i<FFResourceCount;i++) if (s->resource[i]) count++;
    unsigned controls=3+(FFWinterValue(s)>=0);
    CGFloat height=101+(count+controls)*32;
    [self.card setFrameSize:NSMakeSize(424,height)]; self.card.bounds=NSMakeRect(0,0,424,height);
    NSTextField *title=FFLabel(@"Frost Trainer",NSMakeRect(135,height-38,154,24),17,FFSilver(1));
    NSMutableParagraphStyle *center=[[NSMutableParagraphStyle alloc] init];
    center.alignment=NSTextAlignmentCenter;
    title.attributedStringValue=[[NSAttributedString alloc] initWithString:title.stringValue attributes:@{
        NSFontAttributeName:[NSFont fontWithName:@"Rockwell" size:17] ?: [NSFont fontWithName:@"Georgia" size:17] ?: title.font,
        NSParagraphStyleAttributeName:center, NSKernAttributeName:@1.35, NSForegroundColorAttributeName:FFSilver(1)}];
    [self.card addSubview:title];
    self.scenarioTitle=FFScenarioTitle(s);
    NSTextField *scenario=FFLabel(self.scenarioTitle,NSMakeRect(20,height-52,384,18),12,FFIce(1));
    scenario.alignment=NSTextAlignmentCenter;
    [self.card addSubview:scenario];
    FFTrainerButton *close=FFButton(@"×",NSMakeRect(381,height-36,30,28),self,@selector(closePressed:));
    close.spoken=FFText(@"Close");
    [self.card addSubview:close];
    NSMutableArray *amounts=[NSMutableArray array],*steps=[NSMutableArray array];
    NSMutableArray *names=[NSMutableArray array],*values=[NSMutableArray array],*actions=[NSMutableArray array];
    CGFloat y=height-88;
    for (unsigned i=0;i<FFResourceCount+controls;i++) {
        BOOL resource=i<FFResourceCount;
        if (resource && !s->resource[i]) continue;
        unsigned index=resource?i:i-FFResourceCount;
        NSString *name=resource?FFResourceLabel(i):FFText((@[@"Hope",@"Research",@"Gathering",@"Motivation"])[index]);
        NSTextField *label=FFLabel(name,NSMakeRect(39,y+4,162,18),12,resource?FFSilver(1):FFIce(1));
        [self.card addSubview:label];
        NSTextField *amount=FFLabel(@"",NSMakeRect(197,y+4,61,18),12,FFSilver(1));
        amount.font=[NSFont monospacedDigitSystemFontOfSize:12 weight:NSFontWeightMedium];
        amount.alignment=NSTextAlignmentRight; amount.tag=index;
        [self.card addSubview:amount];
        if (resource) [amounts addObject:amount];
        else { [names addObject:label]; [values addObject:amount]; }
        BOOL morale=!resource && (index==FFHope || index==FFWinterMotivation);
        NSArray *deltas=resource?(FFSmallSteps(i)?@[@1,@5]:@[@-50,@50,@100]):
            (morale?@[@5,@10]:@[@1,@2]);
        for (unsigned j=0;j<deltas.count;j++) {
            int delta=[deltas[j] intValue];
            NSString *text=[NSString stringWithFormat:@"%@%d",!resource && !morale?@"×":delta>0?@"+":@"−",abs(delta)];
            FFTrainerButton *button=FFButton(text,NSMakeRect(260+(3-deltas.count+j)*51,y,50,28),self,
                resource?@selector(step:):@selector(cityAction:));
            button.tag=index; button.delta=delta;
            button.spoken=[NSString stringWithFormat:@"%@ %@",name,text];
            [self.card addSubview:button]; [(resource?steps:actions) addObject:button];
        }
        y-=32;
    }
    self.message=FFLabel([@"Esc  ·  " stringByAppendingString:close.spoken],
        NSMakeRect(14,4,396,24),11,FFSilver(.95));
    self.message.alignment=NSTextAlignmentCenter;
    [self.card addSubview:self.message];
    self.card.amounts=amounts; self.card.needsDisplay=YES;
    self.steps=steps; self.actions=actions; self.names=names; self.values=values; self.opened=*s;
    [self showAmounts:s]; if (!self.native) [self positionCard];
}
- (void)mouseDown:(NSEvent *)event
{
    if (self.hidden || self.native || !NSPointInRect([self convertPoint:event.locationInWindow fromView:nil],self.hammerRect)) return;
    if (self.expanded) [self dismiss]; else [self openPanel];
}
- (void)openPanel
{
    FFTrainerSnapshot snapshot={0};
    const char *reason=FFTrainerSetupReason ?: FFTrainerContext(&snapshot,NO);
    if (reason) snapshot=(FFTrainerSnapshot){0};
    self.expanded=YES; self.ticks=0;
    [self buildCard:&snapshot];
    if (!self.expanded) return;
    if (reason) {
        self.message.stringValue=FFText(@"Resources unavailable in this city.");
        fprintf(stderr,"[FrostTrainer] REFRESH_BLOCKED reason=%s\n",reason);
    }
    self.card.hidden=self.native;
    fprintf(stderr,"[FrostTrainer] PANEL_OPEN scenario=%s rows=%lu\n",snapshot.scenarioName,(unsigned long)self.amounts.count);
}
- (void)closePressed:(id)sender { (void)sender; [self dismiss]; }
- (void)dismiss
{
    if (!self.expanded) return;
    if (self.native) [self hideNativeIncludingHammer:NO];
    self.expanded=NO; self.generation++;
    self.card.hidden=YES;
    self.opened=(FFTrainerSnapshot){0};
    fprintf(stderr,"[FrostTrainer] PANEL_CLOSED run=%s\n",host->run);
}
- (NSString *)unavailableReason { return FFTrainerSetupReason ? @(FFTrainerSetupReason) : nil; }
- (BOOL)sameCity:(const FFTrainerSnapshot *)s
{
    return s->state==_opened.state && s->economy==_opened.economy && s->scenario==_opened.scenario &&
           s->layout==_opened.layout;
}
- (BOOL)gatheringMatches:(const FFTrainerSnapshot *)s
{
    return s->state==_gatherCity.state && s->scenario==_gatherCity.scenario &&
        s->economy==_gatherCity.economy && s->entries==_gatherCity.entries && s->layout==_gatherCity.layout;
}
- (void)cityTick
{
    if (FFTrainerBusy || self.hidden) return;
    if (self.gatherCity.state && ++self.gatherTick>=3) {
        self.gatherTick=0;
        FFTrainerSnapshot now;
        FFRates rates;
        if (!FFTrainerContext(&now,YES) && host->inCity() &&
            (![self gatheringMatches:&now] || !FFCollectRates(FFGathering,&rates) ||
             rates.system!=self.gatherSystem ||
             (rates.boosted<rates.count && !FFSetRates(FFGathering,true)))) {
            self.gatherCity=(FFTrainerSnapshot){0};
            self.message.stringValue=FFText(@"Change unconfirmed.");
            fprintf(stderr,"[FrostTrainer] GATHERING_WATCH_STOPPED\n");
        }
    }
    if (self.expanded && _opened.state && ++self.ticks>=10) {
        self.ticks=0;
        FFTrainerSnapshot now;
        if (FFTrainerContext(&now,NO) || ![self sameCity:&now]) { [self dismiss]; return; }
        if (memcmp(_opened.resource,now.resource,sizeof(now.resource)) ||
            (self.names.count>FFWinterMotivation)!=(FFWinterValue(&now)>=0)) {
            self.generation++; self.lastRows=nil;
            [self buildCard:&now];
        } else [self showAmounts:&now];
    }
    if (self.native || (!self.expanded && self.nextProbe<=CACurrentMediaTime())) [self updateNative];
}
- (void)cityAction:(FFTrainerButton *)sender
{
    if (FFTrainerBusy || self.hidden || !self.expanded || !sender.enabled || ![self.actions containsObject:sender]) return;
    NSUInteger generation=self.generation;
    unsigned kind=(unsigned)sender.tag;
    int delta=sender.delta;
    FFTrainerBusy=YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        BOOL waiting=NO;
        FFTrainerSnapshot before={0},after={0};
        BOOL ok=NO;
        if (!self.hidden && self.expanded && self.generation==generation && self.window.isKeyWindow &&
            host->inCity() && !FFTrainerContext(&before,YES) && [self sameCity:&before]) {
            int winter=FFWinterValue(&before);
            if (kind==FFHope && winter!=-2 && (self.names.count>FFWinterMotivation)==(winter>=0)) {
                FFMorale result;
                ok=FFIncreaseMorale(&before,delta,&result);
            } else if (kind==FFWinterMotivation && self.names.count>FFWinterMotivation) {
                ok=FFWIncrease(&before,delta);
            } else if ((kind==FFResearch || kind==FFGathering) && (delta==1 || delta==2)) {
                if (kind==FFGathering) self.gatherCity=(FFTrainerSnapshot){0};
                ok=FFSetRates(kind,delta==2);
            }
            if (FFTrainerContext(&after,NO) || ![self sameCity:&after]) ok=NO;
            else {
                if (ok && kind==FFGathering && delta==2) {
                    FFRates rates;
                    ok=FFCollectRates(kind,&rates);
                    if (ok) { self.gatherSystem=rates.system; self.gatherCity=after; waiting=!rates.count; }
                }
                [self showAmounts:&after];
            }
        }
        fprintf(stderr,"[FrostTrainer] CITY kind=%u value=%d result=%s\n",kind,delta,ok?"APPLIED":"UNCONFIRMED");
        if (self.expanded && self.generation==generation) {
            self.message.stringValue=waiting?FFText(@"Waiting for gathering to start"):ok?[NSString stringWithFormat:@"%@  ·  %@",self.names[kind].stringValue,
                self.values[kind].stringValue]:FFText(@"Change unconfirmed.");
        }
        FFTrainerBusy=NO;
    });
}
#include "TrainerHUD.inc"
- (void)step:(FFTrainerButton *)sender
{
    NSInteger tag=sender.tag;
    if (FFTrainerBusy || !self.expanded || self.hidden || !sender.enabled || ![self.steps containsObject:sender] ||
        tag<0 || tag>=FFResourceCount) return;
    unsigned i=(unsigned)tag;
    int32_t delta=sender.delta;
    NSUInteger generation=self.generation;
    FFTrainerBusy=YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        @autoreleasepool {
            FFTrainerSnapshot before={0},after={0};
            int32_t wanted=0,changed=0;
            const char *reason=FFTrainerSetupReason ?: FFTrainerCode();
            if (!reason && (!self.expanded || self.hidden || self.generation!=generation ||
                !self.window.isKeyWindow || !host->inCity())) reason="PANEL_NOT_ACTIVE";
            if (!reason) reason=FFTrainerContext(&before,YES);
            if (!reason && (![self sameCity:&before] || !before.resource[i] ||
                before.resource[i]!=self->_opened.resource[i])) reason="RESOURCE_CHANGED";
            if (!reason && !FFMaterialTarget(&before,i,delta,&wanted)) reason="STEP_OUT_OF_RANGE";
            char label[32]; snprintf(label,sizeof(label),"TrainerAction-%06u",++FFActionSequence);
            if (!reason) reason=host->claim(label);
            BOOL called=NO,observed=NO;
            if (!reason) {
                called=YES;
                changed=FFChangeResource((void *)before.economy,(const void *)before.resource[i],delta,0);
                reason=FFTrainerContext(&after,NO);
                if (!reason && (![self sameCity:&after] || after.resource[i]!=before.resource[i]))
                    reason="CITY_CHANGED_AFTER_ACTION";
                observed=reason==NULL;
                if (!reason && after.capacity[i]!=before.capacity[i]) reason="CAPACITY_CHANGED_DURING_ACTION";
                if (!reason && (after.amount[i]!=wanted || changed!=delta)) reason="EXACT_AMOUNT_NOT_CONFIRMED";
            }
            NSDictionary *record=@{@"schema":@1,@"kind":@"FROST_MATERIAL_ACTION",@"run":@(host->run),
                @"pid":@(getpid()),@"resource":@(FFResourceNames[i]),@"requested":@(wanted),@"delta":@(delta),
                @"scenario":([NSString stringWithUTF8String:before.scenarioName] ?: @""),@"before":@(before.amount[i]),@"after":observed?@(after.amount[i]):(id)NSNull.null,
                @"capacity_before":@(before.capacity[i]),@"capacity_after":observed?@(after.capacity[i]):(id)NSNull.null,
                @"native_called":called?@YES:@NO,@"returned_delta":@(changed),@"automatic_retry":@NO,
                @"status":reason?@"UNCONFIRMED":@"APPLIED",@"reason":reason?@(reason):@"EXACT_AMOUNT_READ_BACK"};
            const char *publication=NULL; (void)host->publish(record,label,&publication);
            if (self.expanded && self.generation==generation) {
                if (!reason) [self showAmounts:&after];
                self.message.stringValue=reason ? FFText(@"Change unconfirmed. Check your stock.") :
                    [NSString stringWithFormat:@"%@  ·  %d %@ %d = %d",FFResourceLabel(i),before.amount[i],
                        delta<0?@"-":@"+",abs(delta),after.amount[i]];
            }
            fprintf(stderr,"[FrostTrainer] ACTION resource=%s delta=%d called=%d result=%s receipt=%s\n",
                FFResourceNames[i],delta,called!=NO,reason?:"APPLIED",publication?:"FAILED");
            FFTrainerBusy=NO;
        }
    });
}
@end

NSView<FFCityMod> *FrostCreateModV1(const FFModHostV1 *services, NSRect bounds)
{
    if (!services || services->version!=1 || host) return nil;
    host=services;
    NSString *language=FFTrainerLanguage(host->run);
    FFTrainerSetLanguage(language);
    fprintf(stderr,"[FrostTrainer] Language %s\n",language.UTF8String);
    FFTrainerSetupReason=FFTrainerCode();
    return [[FFMaterialOverlay alloc] initWithFrame:bounds];
}

/* Superficie local, no crea una ventana ni enlaza bibliotecas del juego. */
#import <Cocoa/Cocoa.h>
#include <limits.h>
#include <assert.h>
#include "Pointer.h"
#define ME_CATALOG "[{\"key\":\"a\",\"name\":\"Casa\",\"category\":\"Edificios\"},{\"key\":\"b\",\"name\":\"Tienda\",\"category\":\"Edificios\"},{\"key\":\"c\",\"name\":\"Árbol\",\"category\":\"Vegetación\"}]"
#define ME_NATIVE_BUILD "{\"tabs\": [0, 2], \"pages\": [[0], [1], [2]], \"goods\": 1, \"frames\": {\"FFME_B_SIDE\": [10, 8, 246, 508], \"FFME_B_PROJECTS\": [1024, 8, 246, 292], \"FFME_B_CLOCK\": [264, 0, 752, 110], \"FFME_B_MESSAGE\": [352, 504, 576, 40]}, \"clockTools\": {\"AM\": [708, 26.5, 50, 25], \"DAWN\": [658, 26.5, 50, 25]}, \"tools\": [\"RAISE\", \"DAWN\", \"AM\", \"PROJECT_OPEN\", \"RADIUS_TRACK\", \"POWER_TRACK\"], \"buttons\": {\"FFME_PICK_2_0\": [512, 40, 96, 120]}}"
typedef struct { bool idle; } MELiquid;
typedef struct { unsigned page; } MENativeBuild;
enum { ME_NONE=5 };
static bool MEIsIdle(MELiquid *api,int state) { return api->idle && state==ME_NONE; }
static bool MERequestsDone(MELiquid *api) { return api->idle; }
static int mounts;
static bool missing,failed,detached;
static bool MENativeShow(MELiquid *api,MENativeBuild *hud) { mounts++; detached=false; hud->page=UINT_MAX; return api->idle; }
static bool MENativeHide(MELiquid *api,MENativeBuild *hud) { (void)hud; return api->idle; }
static bool MENativePage(MELiquid *api,MENativeBuild *hud,unsigned page) {
    hud->page=page;
    return api->idle;
}
static unsigned selectedSlot;
static bool MENativeSelection(MELiquid *a,MENativeBuild *h,unsigned tab,unsigned slot) {
    (void)a; (void)h; (void)tab; selectedSlot=slot; return true;
}
static bool METoolRect(MELiquid *a,MENativeBuild *b,NSString *name,unsigned w,unsigned h,NSRect *dest) {
    (void)a; (void)b;
    assert(w==1280 && h==720);
    if([name isEqual:@"RAISE"]) *dest=NSMakeRect(27,93.5,68,25);
    else if([name isEqual:@"AM"]) *dest=NSMakeRect(708,26.5,50,25);
    else if([name isEqual:@"PROJECT_OPEN"]) *dest=NSMakeRect(1074,260.5,146,25);
    else if([name isEqual:@"RADIUS_TRACK"]) *dest=NSMakeRect(59,163,148,24);
    else if([name isEqual:@"POWER_TRACK"]) *dest=NSMakeRect(59,203,148,24);
    else return false;
    return true;
}
#define METoolVisible(a,b,c) [(c) isEqual:@"DAWN"]
#define METoolText(a,b,c,d) ((void)a,true)
#define METoolSelect(a,b,c,d) ((void)a)
#define METoolThumb(a,b,c,d) ((void)a,true)
#define METoolArt(a,b,c,d) ((void)a,true)
static bool MENativeRect(MELiquid *api,MENativeBuild *hud,const char *name,unsigned w,unsigned h,NSRect *rect) {
    (void)api; (void)w; (void)h;
    if(failed) return false;
    if(hud->page==UINT_MAX && !strcmp(name,"FFME_HAMMER")) *rect=NSMakeRect(480,615,70,70);
    else if(!strcmp(name,"FFME_GOODS")) *rect=NSMakeRect(860,625,60,60);
    else if(!missing && !strcmp(name,"FFME_PICK_0")) *rect=NSMakeRect(520,590,96,120);
    else if(!strcmp(name,"FFME_TAB_0")) *rect=NSMakeRect(460,550,110,30);
    else if(!strcmp(name,"FFME_TAB_1")) *rect=NSMakeRect(570,550,110,30);
    else if(!strcmp(name,"FFME_BUILD")) *rect=NSMakeRect(8,550,1264,168);
    else if(!strcmp(name,"FFME_PREV")) *rect=NSMakeRect(8,610,44,50);
    else if(!strcmp(name,"FFME_NEXT")) *rect=NSMakeRect(1220,610,44,50);
    else if(!strcmp(name,"FFME_CANCEL")) *rect=NSMakeRect(1220,550,48,30);
    else return false;
    return true;
}
#define MEDockText(a,b,c) ((void)a)
#define MEPageText(a,b,c,d,e) ((void)a)
#define MENativeCard(api,h,p,i) ((api)->idle && (h)->page==(p) && (i)==0)
#define MENativeProject(a,h,r,s,d) ((void)a,*(d)=(r),true)
#define MENativeDetached(a,h) (detached)
#include "Construction.h"

@interface MESurface : NSView
@end
@implementation MESurface
- (NSSize)convertSizeToBacking:(NSSize)size { return NSMakeSize(size.width*2,size.height*2); }
- (NSPoint)convertPointToBacking:(NSPoint)p { return NSMakePoint(p.x*2,p.y*2); }
@end

int main(void) {
    @autoreleasepool {
        float x=0,y=0;
        MEGrab grab={.from={44,77}};
        assert(!METhreshold(&grab,NSMakePoint(46,78)));
        assert(METhreshold(&grab,NSMakePoint(47,81)));
        assert(METhreshold(&grab,grab.from));
        NSRect bounds=NSMakeRect(0,0,640,360);
        assert(MEMapPoint(NSMakePoint(160,90),bounds,NO,&x,&y) && x==.25f && y==.75f);
        assert(MEMapPoint(NSMakePoint(160,90),bounds,YES,&x,&y) && x==.25f && y==.25f);
        assert(!MEMapPoint(NSMakePoint(-1,180),bounds,NO,&x,&y));
        NSView *surface=[[MESurface alloc] initWithFrame:bounds];
        MELiquid api={true};
        __block NSString *selected=nil;
        MEBuilder *bar=[[MEBuilder alloc] initIn:surface engine:&api select:^(NSString *key,NSString *name){
            (void)name; selected=key;
        }];
        [bar setValue:@0 forKey:@"settledAt"]; [bar refresh:&api];
        assert(bar.native && !bar.expanded && ![bar hit:NSMakePoint(260,300)]);
        [bar click:[bar hit:NSMakePoint(254,30)] engine:&api];
        assert(bar.expanded);
        [bar setValue:@0 forKey:@"settledAt"]; [bar refresh:&api];
        assert(![bar hit:NSMakePoint(150,300)]);
        assert([bar hit:NSMakePoint(100,300)]);
        assert([bar hit:NSMakePoint(550,299)]);
        assert(![bar hit:NSMakePoint(550,180)]);
        assert([bar hit:NSMakePoint(320,330)]);
        assert([[[bar hit:NSMakePoint(341,341)] objectForKey:@"tool"] isEqual:@"DAWN"]);
        assert([[[bar hit:NSMakePoint(366,341)] objectForKey:@"tool"] isEqual:@"AM"]);
        assert([bar hit:NSMakePoint(320,98)]);
        NSDictionary *radius=[bar hit:NSMakePoint(66.5,272.5)], *power=[bar hit:NSMakePoint(66.5,252.5)];
        assert([radius[@"tool"] isEqual:@"RADIUS_TRACK"] && [power[@"tool"] isEqual:@"POWER_TRACK"]);
        assert(NSEqualRects([radius[@"track"] rectValue],NSMakeRect(59,163,148,24)));
        assert(NSEqualRects([power[@"track"] rectValue],NSMakeRect(59,203,148,24)));
        NSPoint tile=NSMakePoint(275,34);
        NSDictionary *first=[bar hit:tile];
        assert([first[@"row"][@"key"] isEqual:@"a"]);
        [bar click:first engine:&api];
        [bar refresh:&api]; assert(selectedSlot==0 && [selected isEqual:@"a"]);
        [bar scroll:1 engine:&api]; [bar refresh:&api];
        assert(!selected && [[bar hit:tile][@"row"][@"key"] isEqual:@"b"]);
        [bar scroll:1 engine:&api]; [bar refresh:&api];
        assert([[bar hit:tile][@"row"][@"key"] isEqual:@"b"]);
        missing=true;
        [bar click:[bar hit:NSMakePoint(310,79)] engine:&api]; [bar refresh:&api];
        assert([[bar hit:tile][@"row"][@"key"] isEqual:@"c"]);
        // Sin candidatos para las fichas, la vista proyecta el botón real.
        assert(mounts==1);
        NSDictionary *old=[bar hit:tile];
        [bar click:old engine:&api];
        assert([selected isEqual:@"c"]);
        failed=true; [bar setValue:nil forKey:@"rectangles"];
        [bar refresh:&api]; [bar setValue:@1 forKey:@"waiting"];
        [bar setValue:@0 forKey:@"retry"]; [bar refresh:&api];
        assert(mounts==2 && bar.native && bar.expanded && [selected isEqual:@"c"]);
        failed=false; [bar setValue:@0 forKey:@"settledAt"]; [bar refresh:&api];
        assert([[bar hit:tile][@"row"][@"key"] isEqual:@"c"]);
        [bar click:old engine:&api]; assert([selected isEqual:@"c"]);
        detached=true; [bar setValue:@0 forKey:@"nextCheck"]; [bar refresh:&api];
        assert(mounts==3 && bar.native && bar.expanded);
        [bar setValue:@0 forKey:@"settledAt"]; [bar refresh:&api];
        [bar click:[bar hit:NSMakePoint(620,79)] engine:&api]; [bar refresh:&api];
        assert(!bar.expanded);
        api.idle=false;
        [bar toggle:&api];
        assert(!bar.expanded);
        api.idle=true;
        [bar close:&api];
    }
    return 0;
}

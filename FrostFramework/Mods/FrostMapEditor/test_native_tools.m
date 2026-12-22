#define main liquid_fixture_main
#include "test_liquid.m"
#undef main
#define ME_NATIVE_BUILD "{}"
#include "NativeTools.h"
#include "BrushRange.h"

enum { Root=0x200000, Button=0x210000, Label=0x220000, Thumb=0x230000, Family=0x240000,
       First=0x250000, Next=0x260000 };
static unsigned slides,swaps;
static float newPosition;
static void slide(void *node,float x,float y,float z) {
    CHECK((uintptr_t)node==Thumb && y==6 && z==0);
    newPosition=x;
    ++slides;
}
static void swap(void *node,bool show,bool instant,bool cascade) {
    CHECK(((uintptr_t)node==First || (uintptr_t)node==Next) && instant && !cascade);
    word((uintptr_t)node+0x270,show);
    ++swaps;
}
static BOOL verifySlider(uintptr_t at,size_t size,const char *sha) {
    return sim.signature!=at && at==0x100e10790 && size==256 &&
          !strcmp(sha,"212e7194c1d2c76e479f22bf973483dda6b28a396671a1c8cfeea311cc7486d8");
}
static void makeElement(uintptr_t object,uintptr_t parent,unsigned uid,unsigned show) {
    typed(object,0x1019057c0,0x101906018);
    word(object+0x230,parent); word(object+0x1e4,uid); word(object+0x270,show);
}
static void brushValues(void) {
    for(unsigned scale=1;scale<=3;scale++) {
        NSRect rect=NSMakeRect(59*scale,163*scale,148*scale,24*scale);
        CHECK(MEBrushPointer(rect,0)==0 && MEBrushPointer(rect,10000)==1);
        CHECK(MEBrushPointer(rect,133*scale)==.5);
        CHECK(isnan(MEBrushPointer(rect,NAN)));
        CHECK(isnan(MEBrushPointer(NSZeroRect,0)));
        for(int radius=0;radius<2;radius++) {
            double previous=0;
            CHECK(MEBrushFromTrack(radius,0)==(radius?.5:.05) && MEBrushFromTrack(radius,1)==64.);
            for(int i=0;i<=124;i++) {
                double position=MEBrushPointer(rect,(71+i)*scale);
                CHECK(fabs(position-(double)i/124.)<.00001);
                double meters=MEBrushFromTrack(radius,position);
                CHECK(meters>=previous && MEBrushFromTrack(radius,MEBrushToTrack(radius,meters))==meters);
                previous=meters;
            }
        }
    }
}
static unsigned changes,updates;
static NSString *result;

static void makeName(void *p,const char *name) { *(const char **)p=name; }
static void dropName(void *p) { *(uintptr_t *)p=0; }
static void *child(void *p,const void *token) {
    const char *name=*(const char *const *)token;
    if((uintptr_t)p==Button && !strcmp(name,"DRAG_ELEMENT")) return (void *)Thumb;
    if((uintptr_t)p==Family && !strcmp(name,"Background_DAY")) return (void *)First;
    if((uintptr_t)p==Family && !strcmp(name,"Background_NIGHT")) return (void *)Next;
    CHECK((uintptr_t)p==Root);
    if(!strcmp(name,"FFME_T_RADIUS_TRACK") || !strcmp(name,"FFME_T_POWER_TRACK")) return (void *)Button;
    if(!strcmp(name,"FFME_B_CLOCK")) return (void *)Family;
    if(!strcmp(name,"FFME_T_PAUSE")) return (void *)Button;
    if(!strcmp(name,"FFME_L_CLOCK")) return (void *)Label;
    return NULL;
}
static void toggle(void *p,bool active,bool instant,unsigned x,unsigned y) {
    CHECK((uintptr_t)p==Button && instant && x==0xffff && y==0xffff);
    word(Button+0x270,active?0x241:0x201);
    ++changes;
}
static void label(void *p,const unsigned short *s,const void *params) {
    CHECK((uintptr_t)p==Label && (uintptr_t)params==address(0x1015b3264));
    size_t n=0;
    while(n<513 && s[n]) n++;
    CHECK(n<=512);
    result=[NSString stringWithCharacters:s length:n];
    ++updates;
}
static void *toolResolve(const char *sym,uintptr_t at) {
    if(at==sim.missing) return NULL;
    if(at==0x100e10790 && !strcmp(sym,"_ZN9UIElement11SetPositionEfff")) return slide;
    if(at==0x10101ce90 && !strcmp(sym,"_ZN10UITextBase7SetTextEPKtRK12UITextParams")) return label;
    if(at==0x1015b3264 && !strcmp(sym,"_ZN12UITextParams7DEFAULTE")) return (void *)address(at);
    return NULL;
}
int main(void) {
    @autoreleasepool {
        (void)MENativePage; (void)MENativeShow; (void)MENativeHide; (void)MENativeRect;
        load();
        host.resolve=toolResolve;
        api.name=makeName; api.releaseName=dropName;
        MENativeBuild hud={.screen=Root,.safe=0x300000,.find=child,.select=toggle};
        MENativeArray stack={0x301000,1,1},bounds={0x302000,1,1};
        MENativeCandidate quad={.uid=73,.corner={{0,0},{.5,0},{.5,-.5},{0,-.5}}};
        put((uintptr_t)api.game+0x2f0,&stack,sizeof stack);
        word(stack.data,hud.safe); word(hud.safe,Root);
        typed(Root,0x101921488,0x101921930);
        put(Root+0x2f0,&bounds,sizeof bounds);
        put(bounds.data,&quad,sizeof quad);
        typed(Button,0x10190f728,0x10190fb40);
        word(Button+0x230,Root); word(Button+0x1e4,73); word(Button+0x270,0x201);
        typed(Label,0x101902be0,0x101903010);
        word(Label+0x230,Root); word(Label+0x40e,0);
        NSRect r;
        CHECK(METoolRect(&api,&hud,@"PAUSE",1280,720,&r));
        CHECK(NSEqualRects(r,NSMakeRect(640,360,320,180)));
        CHECK(!METoolRect(&api,&hud,@"PAUSE",0,720,&r));
        CHECK(!METoolRect(&api,&hud,@"CLOCK",1280,720,&r));
        CHECK(!METoolRect(&api,&hud,@"../PAUSE",1280,720,&r));
        CHECK(METoolSelect(&api,&hud,@"PAUSE",true) && changes==1);
        CHECK(METoolSelect(&api,&hud,@"PAUSE",true) && changes==1);
        CHECK(METoolSelect(&api,&hud,@"PAUSE",false) && changes==2);
        word(Button+0x270,1);
        CHECK(!METoolSelect(&api,&hud,@"PAUSE",true));
        word(Button+0x230,Label);
        CHECK(!METoolRect(&api,&hud,@"PAUSE",1280,720,&r));
        CHECK(METoolText(&api,&hud,@"CLOCK",@"Mañana 07:00"));
        CHECK([result isEqual:@"Mañana 07:00"]);
        typed(Label,0x1019268e0,0x101926d10);
        CHECK(METoolText(&api,&hud,@"CLOCK",@"<17>	Otoño"));
        CHECK([result isEqual:@"‹17› Otoño"]);
        CHECK(METoolText(&api,&hud,@"CLOCK",@"") && !result.length);
        sim.missing=0x1015b3264;
        CHECK(!METoolText(&api,&hud,@"CLOCK",@"bad"));
        sim.missing=0;
        sim.luaGuard=true;
        CHECK(!METoolText(&api,&hud,@"CLOCK",@"bad"));
        sim.luaGuard=false;
        word(Label+0x40e,1);
        CHECK(!METoolText(&api,&hud,@"CLOCK",@"bad"));
        word(Label+0x40e,0); word(Label+0x230,Button);
        CHECK(!METoolText(&api,&hud,@"CLOCK",@"bad"));
        word(Label+0x230,Root); typed(Label,0x10190f728,0x10190fb40);
        CHECK(!METoolText(&api,&hud,@"CLOCK",@"bad"));
        CHECK(updates==3 && changes==2);
        brushValues();
        host.verifyCode=verifySlider;
        hud.visible=swap;
        word(Button+0x230,Root);
        makeElement(Thumb,Button,91,1);
        makeElement(Family,Root,92,1);
        makeElement(First,Family,93,1); makeElement(Next,Family,94,0);
        CHECK(METoolThumb(&api,&hud,@"RADIUS_TRACK",.5) && newPosition==56);
        CHECK(METoolThumb(&api,&hud,@"POWER_TRACK",1.) && newPosition==118);
        CHECK(!METoolThumb(&api,&hud,@"RADIUS_TRACK",-.1));
        CHECK(!METoolThumb(&api,&hud,@"POWER_TRACK",NAN));
        CHECK(!METoolThumb(&api,&hud,@"PAUSE",1));
        sim.signature=0x100e10790;
        CHECK(!METoolThumb(&api,&hud,@"RADIUS_TRACK",0));
        sim.signature=0;
        word(Thumb+0x230,Root);
        CHECK(!METoolThumb(&api,&hud,@"POWER_TRACK",1) && slides==2);
        CHECK(METoolArt(&api,&hud,true,1) && swaps==2);
        CHECK(METoolArt(&api,&hud,true,1) && swaps==2);
        CHECK(METoolArt(&api,&hud,true,0) && swaps==4);
        CHECK(!METoolArt(&api,&hud,true,2) && !METoolArt(&api,&hud,false,6));
        word(Next+0x230,Root);
        CHECK(!METoolArt(&api,&hud,true,1) && swaps==4);
    }
    return 0;
}

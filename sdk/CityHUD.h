#pragma once
#include "ObjectReader.h"
#include "ModAPI.h"
/* El panel 54 guarda un SafePtr al hijo de HUD/TOP. Renovar la ruta en cada lectura.
 * Solo se puede ocultar una rama privada durante la salida de la ciudad. */
static bool FFHUDRoot(const FFModHostV1 *services,FFMenuReader read,bool (*named)(uintptr_t,const char *),const char *name,uintptr_t *target) {
    uintptr_t game=FFMenuAddress(0x102dbcc60,services->slide),state=0,controller=0,panel=0;
    uintptr_t safe=0,res=0,top=0,hud=0,child=0,last=0,prev=0,found=0,check=0;
    unsigned char states[44],again[44]; int index=-1,phase=-1,id=-1;
    if(!NSThread.isMainThread || !game || !FFMenuType(read,NULL,game,services->slide,0x101808b28,0x101808ae0) ||
       !services->read(game+0x410,states,44)) return false;
    memcpy(&index,states+40,4);
    if(index<0 || index>=5) return false;
    memcpy(&state,states+8*index,8);
    if(state>UINTPTR_MAX-0x54 || !FFMenuType(read,NULL,state,services->slide,0x1017cf188,0x1017cf228) ||
       !services->read(state+0x50,&phase,4) || phase!=3 || !services->read(state+0x18,&controller,8) ||
       controller>UINTPTR_MAX-0x848 || !FFMenuType(read,NULL,controller,services->slide,0x101815bd0,0x101815d78) ||
       !services->read(controller+0x70+54*8,&panel,8) || panel>UINTPTR_MAX-0xcc ||
       !FFMenuType(read,NULL,panel,services->slide,0x1018d80d0,0x1018d8258) ||
       !services->read(panel+0xc8,&id,4) || id!=54 || !services->read(panel+0xa8,&safe,8) ||
       !safe || safe>UINTPTR_MAX-8 || !services->read(safe,&res,8) || res>UINTPTR_MAX-0x275 ||
       !FFMenuType(read,NULL,res,services->slide,0x1019057c0,0x101906018) ||
       !named(res,"EXT_RESOURCES_PANEL") || !services->read(res+0x230,&top,8) ||
       top>UINTPTR_MAX-0x275 || !FFMenuType(read,NULL,top,services->slide,0x1019057c0,0x101906018) ||
       !named(top,"TOP") || !services->read(top+0x230,&hud,8) || hud>UINTPTR_MAX-0x275 ||
       !FFMenuType(read,NULL,hud,services->slide,0x1019057c0,0x101906018) || !named(hud,"HUD") ||
       !services->read(hud+0x220,&child,8) || !services->read(hud+0x228,&last,8)) return false;
    bool sawTop=false;
    for(int n=0;child && n<96;n++) {
        uintptr_t links[3];
        if(child>UINTPTR_MAX-0x275 || !services->read(child+0x230,links,24) ||
           links[0]!=hud || links[1]!=prev) return false;
        if(child==top) sawTop=true;
        if(named(child,name)) {
            if(found || !FFMenuType(read,NULL,child,services->slide,0x1019057c0,0x101906018)) return false;
            found=child;
        }
        prev=child; child=links[2];
    }
    if(!sawTop || child || !found || prev!=last || !services->read(safe,&check,8) || check!=res ||
       !services->read(panel+0xa8,&check,8) || check!=safe ||
       !services->read(controller+0x70+54*8,&check,8) || check!=panel ||
       !services->read(game+0x410,again,44) || memcmp(states,again,44)) return false;
    *target=found; return true;
}
/* Una captura solo dura la actualización actual. Los hijos directos de la
 * tarjeta son botones biestables, incluidos los rótulos sin foco. */
enum { FFHUDMax=74 };
typedef struct {
    uintptr_t root,button[FFHUDMax];
    uint32_t flags[FFHUDMax];
} FFHUDView;
typedef struct {
    void (*visible)(void *,bool,bool,bool);
    void (*text)(void *,const uint16_t *);
    void (*move)(void *,float,float,float);
} FFHUDMethods;
static inline bool FFHUDResolve(const FFModHostV1 *h,FFHUDMethods *api) {
    if (!NSThread.isMainThread || h->guard(YES) ||
        !h->verifyCode(0x100c36530,465,"68a5fce2963848f9c24d905c362aa58797ab50ae353df2d2c1b82629fe7b0c23") ||
        !h->verifyCode(0x100f10610,208,"8d0700951bfda63af20c260023b742882cd8379f942a1421dce2d751c8ad20fd") ||
        !h->verifyCode(0x100e10790,256,"212e7194c1d2c76e479f22bf973483dda6b28a396671a1c8cfeea311cc7486d8"))
        return false;
    *api=(FFHUDMethods){h->resolve("_ZN9UIElement10SetVisibleEbbb",0x100c36530),
        h->resolve("_ZN8UIButton7SetTextEPKt",0x100f10610),
        h->resolve("_ZN9UIElement11SetPositionEfff",0x100e10790)};
    return api->visible && api->text && api->move;
}
static inline bool FFHUDShow(const FFModHostV1 *h,FFHUDMethods api,uintptr_t item,bool show) {
    uint32_t flags=0; uint8_t busy=1;
    if (!h->read(item+0x270,&flags,4)) return false;
    if (!!(flags&1)==show) return true;
    if (!h->read(item+0x274,&busy,1) || busy) return false;
    api.visible((void *)item,show,false,false);
    return h->read(item+0x270,&flags,4) && !!(flags&1)==show;
}
static inline bool FFHUDReadControls(const FFModHostV1 *h,FFMenuReader read,bool (*named)(uintptr_t,const char *),
                             unsigned count,FFHUDView *view,bool textLast) {
    uintptr_t item=0,last=0,previous=0;
    if (!count || count>FFHUDMax || !view->root ||
        !h->read(view->root+0x220,&item,8) || !h->read(view->root+0x228,&last,8)) return false;
    for (unsigned i=0;i<count;i++) {
        char key[24]; snprintf(key,sizeof key,"FF_ROW_%u",i);
        uintptr_t links[3],text=0,parent=0;
        if (!item || item>UINTPTR_MAX-0x275 || !h->read(item+0x230,links,24) ||
            links[0]!=view->root || links[1]!=previous || !named(item,key) ||
            !FFMenuType(read,NULL,item,h->slide,0x10190f728,0x10190fb40) ||
            !h->read(item+0x270,&view->flags[i],4) || !(view->flags[i]&512) ||
            // v1/v2 ponen TEXT primero. Las fichas v3 lo dibujan al final,
            // después de los adornos, como BUTTON_SELECT_ALL del juego.
            !h->read(item+(textLast?0x228:0x220),&text,8) || !text || text>UINTPTR_MAX-0x275 ||
            !FFMenuType(read,NULL,text,h->slide,0x1019268e0,0x101926d10) ||
            !named(text,"TEXT") || !h->read(text+0x230,&parent,8) || parent!=item) return false;
        view->button[i]=previous=item;
        item=links[2];
    }
    return !item && previous==last;
}
static inline bool FFHUDReadRows(const FFModHostV1 *h,FFMenuReader read,bool (*named)(uintptr_t,const char *),
                             unsigned count,FFHUDView *view) {
    return FFHUDReadControls(h,read,named,count,view,false);
}
static inline bool FFHUDReadCard(const FFModHostV1 *h,FFMenuReader read,bool (*named)(uintptr_t,const char *),
                             const char *name,unsigned count,FFHUDView *view,bool textLast) {
    uintptr_t again=0;
    return FFHUDRoot(h,read,named,name,&view->root) && FFHUDReadControls(h,read,named,count,view,textLast) &&
           FFHUDRoot(h,read,named,name,&again) && again==view->root;
}
static inline bool FFHUDRead(const FFModHostV1 *h,FFMenuReader read,bool (*named)(uintptr_t,const char *),
                             const char *name,unsigned count,FFHUDView *view) {
    return FFHUDReadCard(h,read,named,name,count,view,false);
}
static inline bool FFHUDText(FFHUDMethods api,uintptr_t button,NSString *string) {
    uint16_t units[129]={0};
    if (!string.length || string.length>128) return false;
    [string getCharacters:units range:NSMakeRange(0,string.length)];
    for (NSUInteger i=0;i<string.length;i++)
        if (units[i]<32 || units[i]=='<' || units[i]=='>' || units[i]=='[' || units[i]==']') return false;
    api.text((void *)button,units);
    return true;
}

#pragma once
#import "Liquid.h"
#include <limits.h>

/* La receta privada de native_build.py contiene solo UIScreen, UIElement,
 * UIButton y sus dibujos. No crear un controlador de ciudad en ME_NONE.
 * F2 100ed0b90 añade una pantalla y 100f9de40 retira la suya sin vaciar
 * la pila. El SafePtrNode de la pila sirve de comprobante de propiedad. */
typedef struct { uintptr_t item; unsigned uid; } MENativeNode;
typedef struct {
    void *properties;
    void *(*create)(const char *,void *);
    void (*append)(void *,void *);
    void (*visible)(void *,bool,bool,bool);
    void (*select)(void *,bool,bool,unsigned,unsigned);
    void (*release)(void *);
    void (*cleanup)(void *);
    void *(*find)(void *,const void *);
    void (*project)(void *,const float *,unsigned,unsigned,float *);
    uintptr_t safe,screen;
    unsigned page,count,groups,items[32];
    MENativeNode dock,actions[2],bar,tabs[8],buttons[3],picks[32][12];
} MENativeBuild;

static const char *const meDockButtons[]={"FFME_HAMMER","FFME_GOODS"};
static const char *const meNativeButtons[]={"FFME_PREV","FFME_NEXT","FFME_CANCEL"};
typedef struct { uintptr_t data; unsigned count,capacity; } MENativeArray;

static bool MENativeStack(MELiquid *a,MENativeArray *s) {
    return MERead(a,(uintptr_t)a->game+0x2f0,s,sizeof *s) &&
        s->count<=s->capacity && s->capacity<=1024 &&
        (!s->capacity || (s->data && s->data<=UINTPTR_MAX-s->capacity*8));
}
static bool MENativeScreen(MELiquid *a,uintptr_t screen) {
    return screen && screen<=UINTPTR_MAX-0x3c0 &&
        FFMenuType(MERead,a,screen,a->host->slide,0x101921488,0x101921930);
}
static bool MENativeAttached(MELiquid *a,const MENativeBuild *h) {
    MENativeArray stack;
    if(!h->safe || !MEIsIdle(a,ME_NONE) || !MERequestsDone(a) || !MENativeStack(a,&stack))
        return false;
    for(unsigned i=stack.count;i>0;i--) {
        uintptr_t node=0,obj=0;
        if(!MERead(a,stack.data+(i-1)*8,&node,8)) return false;
        if(node==h->safe)
            return MERead(a,node,&obj,8) && obj==h->screen && MENativeScreen(a,obj);
    }
    return false;
}
static bool MENativeIdentity(MELiquid *a,MENativeNode n,uintptr_t parent,bool button) {
    uintptr_t owner=0;
    unsigned uid=0;
    return n.item && n.item<=UINTPTR_MAX-0x275 &&
        MERead(a,n.item+0x230,&owner,8) && owner==parent &&
        MERead(a,n.item+0x1e4,&uid,4) && uid==n.uid &&
        (button ? FFMenuType(MERead,a,n.item,a->host->slide,0x10190f728,0x10190fb40) :
                  FFMenuType(MERead,a,n.item,a->host->slide,0x1019057c0,0x101906018));
}
static bool MENativeGet(MELiquid *a,MENativeBuild *h,uintptr_t parent,const char *name,
                        bool button,MENativeNode *result) {
    uintptr_t key=0;
    a->name(&key,name);
    if(!key) return false;
    result->item=(uintptr_t)h->find((void *)parent,&key);
    a->releaseName(&key);
    return result->item && result->item<=UINTPTR_MAX-0x275 &&
        MERead(a,result->item+0x1e4,&result->uid,4) && MENativeIdentity(a,*result,parent,button);
}
static bool MENativeTree(MELiquid *a,MENativeBuild *h) {
    if(!MENativeGet(a,h,h->screen,"FFME_DOCK",false,&h->dock) ||
       !MENativeGet(a,h,h->screen,"FFME_BUILD",false,&h->bar)) return false;
    for(unsigned i=0;i<2;i++)
        if(!MENativeGet(a,h,h->dock.item,meDockButtons[i],true,&h->actions[i])) return false;
    for(unsigned i=0;i<3;i++)
        if(!MENativeGet(a,h,h->bar.item,meNativeButtons[i],true,&h->buttons[i])) return false;
    char name[32];
    for(unsigned i=0;i<h->groups;i++) {
        snprintf(name,sizeof name,"FFME_TAB_%u",i);
        if(!MENativeGet(a,h,h->bar.item,name,true,&h->tabs[i])) return false;
    }
    for(unsigned i=0;i<h->count;i++) {
        for(unsigned j=0;j<h->items[i];j++) {
            snprintf(name,sizeof name,"FFME_PICK_%u_%u",i,j);
            if(!MENativeGet(a,h,h->bar.item,name,true,&h->picks[i][j])) return false;
        }
    }
    return true;
}
static bool MENativeVisible(MELiquid *a,MENativeBuild *h,uintptr_t item,bool show) {
    unsigned flags=0;
    if(!MERead(a,item+0x270,&flags,4) || !MEZero(a,item+0x274,1)) return false;
    /* SetVisible en el perfil 381A9DB7 envía los eventos 16/17. No
     * saltar la animación de las dos ramas cuando la pantalla ya está montada. */
    bool instant=!h->safe || (item!=h->bar.item && item!=h->dock.item);
    if(!!(flags&1)!=show) h->visible((void *)item,show,instant,false);
    return MERead(a,item+0x270,&flags,4) && !!(flags&1)==show;
}
static bool MENativePanels(MELiquid *a,MENativeBuild *h,unsigned page) {
    if(!MENativeIdentity(a,h->dock,h->screen,false) ||
       !MENativeIdentity(a,h->bar,h->screen,false)) return false;
    if(page==UINT_MAX && !MENativeVisible(a,h,h->bar.item,false)) return false;
    if(!MENativeVisible(a,h,h->dock.item,page==UINT_MAX)) return false;
    for(unsigned i=0;i<h->count;i++) for(unsigned j=0;j<h->items[i];j++) {
        MENativeNode node=h->picks[i][j];
        if(!MENativeIdentity(a,node,h->bar.item,true) ||
           !MENativeVisible(a,h,node.item,i==page)) return false;
    }
    return page==UINT_MAX || MENativeVisible(a,h,h->bar.item,true);
}
static bool MENativePage(MELiquid *a,MENativeBuild *h,unsigned page) {
    if((page>=h->count && page!=UINT_MAX) || !MENativeAttached(a,h) || a->host->guard(YES))
        return false;
    if(!MENativePanels(a,h,page)) {
        MENativePanels(a,h,h->page);
        return false;
    }
    h->page=page;
    return true;
}
/* SetSelect comprueba Bi-state (0x200) y cambia 0x40. Los identificadores
 * de entrada 0xffff indican un cambio desde código, sin simular un clic. */
static inline bool MENativeSelection(MELiquid *a,MENativeBuild *h,unsigned tab,unsigned slot) {
    if(!h->select || !MENativeAttached(a,h) || a->host->guard(YES) ||
       (tab!=UINT_MAX && tab>=h->groups)) return false;
    bool open=h->page<h->count;
    unsigned count=open?h->items[h->page]:0;
    if((!open && tab!=UINT_MAX) || (slot!=UINT_MAX && slot>=count)) return false;
    for(unsigned i=0;i<h->groups+count;i++) {
        bool isTab=i<h->groups;
        MENativeNode node=isTab?h->tabs[i]:h->picks[h->page][i-h->groups];
        uintptr_t parent=h->bar.item;
        bool selected=isTab?i==tab:i-h->groups==slot;
        unsigned flags=0;
        if(!MENativeIdentity(a,node,parent,true) || !MERead(a,node.item+0x270,&flags,4) ||
           !(flags&0x200)) return false;
        if(!!(flags&0x40)==selected) continue;
        h->select((void *)node.item,selected,true,0xffff,0xffff);
        if(!MERead(a,node.item+0x270,&flags,4) || !!(flags&0x40)!=selected) return false;
    }
    return true;
}
static bool MENativeHide(MELiquid *a,MENativeBuild *h) {
    if(!h->screen) return true;
    if(!MENativeAttached(a,h) || a->host->guard(YES) || !MENativeVisible(a,h,h->screen,false))
        return false;
    h->release((void *)h->screen);
    h->cleanup((unsigned char *)a->game+0x2f0);
    *h=(MENativeBuild){0};
    return true;
}
static bool MENativeShow(MELiquid *a,MENativeBuild *out) {
    MENativeArray stack;
    if(out->screen || !MEIsIdle(a,ME_NONE) || !MERequestsDone(a) || !MENativeStack(a,&stack) ||
       !a->name || !a->releaseName || a->host->guard(YES)) return false;
    NSDictionary *manifest=[NSJSONSerialization JSONObjectWithData:
        [@ME_NATIVE_BUILD dataUsingEncoding:NSUTF8StringEncoding] options:0 error:NULL];
    if(![manifest isKindOfClass:NSDictionary.class] ||
       ![manifest[@"path"] isEqual:@"Graphics/FFMEConstruction"] ||
       ![manifest[@"root"] isEqual:@"FFME_BUILD"]) return false;
    NSArray *pages=manifest[@"pages"], *tabs=manifest[@"tabs"];
    if(![pages isKindOfClass:NSArray.class] || !pages.count || pages.count>32 ||
       ![tabs isKindOfClass:NSArray.class] || !tabs.count || tabs.count>8) return false;
    MENativeBuild h={.count=(unsigned)pages.count,.groups=(unsigned)tabs.count,.page=UINT_MAX};
    for(unsigned i=0;i<h.count;i++) {
        NSArray *items=pages[i];
        if(![items isKindOfClass:NSArray.class] || !items.count || items.count>12) return false;
        h.items[i]=(unsigned)items.count;
    }
#define ME_HUD_BIND(field,symbol,address) if(!(h.field=a->host->resolve(symbol,address))) return false
    ME_HUD_BIND(properties,"gUIProperties",0x102dc9c10);
    ME_HUD_BIND(create,"_ZN8UIScreen22CreateScreenFromRecipeEPKcP12UIProperties",0x10108b520);
    ME_HUD_BIND(append,"_ZN4Game14AppendUIScreenEP8UIScreen",0x100ed0b90);
    ME_HUD_BIND(visible,"_ZN9UIElement10SetVisibleEbbb",0x100c36530);
    ME_HUD_BIND(find,"_ZN9UIElement17FindElementByNameERK10NameString",0x100e0f3a0);
    ME_HUD_BIND(release,"_ZN9UIElement7ReleaseEv",0x100e0d8c0);
    ME_HUD_BIND(cleanup,"_ZN13UIScreenStack7CleanUpEv",0x100d8c910);
    ME_HUD_BIND(project,"_ZNK8UIScreen20UIPointToScreenPointERK6VectorjjRS0_",0x10108e030);
#undef ME_HUD_BIND
    h.select=a->host->resolve("_ZN9UIElement9SetSelectEbbjj",0x100c359a0);
    if(!a->host->verifyCode(0x100c36530,465,"68a5fce2963848f9c24d905c362aa58797ab50ae353df2d2c1b82629fe7b0c23"))
        return false;
    h.screen=(uintptr_t)h.create("Graphics/FFMEConstruction",h.properties);
    if(!MENativeScreen(a,h.screen)) return false;
    if(!MENativeTree(a,&h) || !MENativePanels(a,&h,UINT_MAX)) {
        h.release((void *)h.screen);
        return false;
    }
    h.append(a->game,(void *)h.screen);
    if(!MENativeStack(a,&stack) || !stack.count ||
       !MERead(a,stack.data+(stack.count-1)*8,&h.safe,8) || !MENativeAttached(a,&h)) {
        h.release((void *)h.screen);
        h.cleanup((unsigned char *)a->game+0x2f0);
        return false;
    }
    h.visible((void *)h.screen,true,true,true);
    h.visible((void *)h.dock.item,true,false,true);
    *out=h;
    return true;
}

/* UIScreen::GetElementSelectionIndex (10108d620) y
 * GetSelectionCandidateOnScreenPositionSlow (10108d940). Liquid publica
 * los cuatro vértices después del render, ya ajustados al aspecto y al
 * anclaje. Consultar por id evita depender del foco y de la página previa. */
typedef struct { float corner[4][4]; unsigned uid,other[3]; } MENativeCandidate;
_Static_assert(sizeof(MENativeCandidate)==0x50,"UIScreenElementBoundary");
static bool MENativeBounds(MELiquid *a,MENativeBuild *h,unsigned uid,unsigned w,unsigned height,NSRect *r) {
    MENativeArray array,check;
    if(!MERead(a,h->screen+0x2f0,&array,sizeof array) || !array.data || !array.count ||
       array.count>array.capacity || array.count>1024 || array.data>UINTPTR_MAX-array.count*0x50)
        return false;
    for(unsigned i=0;i<array.count;i++) {
        MENativeCandidate candidate;
        if(!MERead(a,array.data+i*0x50,&candidate,sizeof candidate)) return false;
        if(candidate.uid!=uid) continue;
        if(!MERead(a,h->screen+0x2f0,&check,sizeof check) || memcmp(&array,&check,sizeof array)) return false;
        CGFloat left=w,top=height,right=0,bottom=0;
        for(unsigned j=0;j<4;j++) {
            CGFloat x=(.5+.5*candidate.corner[j][0])*w;
            CGFloat y=(.5-.5*candidate.corner[j][1])*height;
            if(!isfinite(x) || !isfinite(y) || fabs(x)>2.*w || fabs(y)>2.*height) return false;
            left=MIN(left,x); right=MAX(right,x); top=MIN(top,y); bottom=MAX(bottom,y);
        }
        *r=NSIntersectionRect(NSMakeRect(left,top,right-left,bottom-top),NSMakeRect(0,0,w,height));
        return !NSIsEmptyRect(*r);
    }
    return false;
}
static bool MENativeRect(MELiquid *a,MENativeBuild *h,const char *name,unsigned w,unsigned height,NSRect *r) {
    if(!name || !r || !w || !height || w>32768 || height>32768 || !MENativeAttached(a,h)) return false;
    MENativeNode n={0};
    uintptr_t owner=h->bar.item;
    if(h->page==UINT_MAX) {
        if(!MENativeIdentity(a,h->dock,h->screen,false)) return false;
        owner=h->dock.item;
        for(unsigned i=0;i<2;i++) if(!strcmp(name,meDockButtons[i])) n=h->actions[i];
    } else if(!strcmp(name,"FFME_BUILD")) {
        /* El fondo transparente no participa en la selección. Esta capa es
         * hija directa de UIScreen, sin rotación y a escala 1. */
        float pos[2],pivot[2],size[2];
        uintptr_t bar=h->bar.item;
        if(!MENativeIdentity(a,h->bar,h->screen,false) || !MERead(a,bar+0xc0,pos,8) ||
           !MERead(a,bar+0xd0,pivot,8) || !MERead(a,bar+0x100,size,8) ||
           !(size[0]>0 && size[1]>0)) return false;
        float p[4] __attribute__((aligned(16)))={pos[0]+pivot[0],pos[1]+pivot[1],0,1};
        float v[2][4] __attribute__((aligned(16)))={0};
        h->project((void *)h->screen,p,w,height,v[0]);
        p[0]+=size[0]; p[1]+=size[1];
        h->project((void *)h->screen,p,w,height,v[1]);
        if(!isfinite(v[0][0]+v[0][1]+v[1][0]+v[1][1])) return false;
        *r=NSIntersectionRect(NSMakeRect(v[0][0]*w,v[0][1]*height,
            (v[1][0]-v[0][0])*w,(v[1][1]-v[0][1])*height),NSMakeRect(0,0,w,height));
        return !NSIsEmptyRect(*r);
    } else {
        char key[32];
        for(unsigned i=0;i<3;i++) if(!strcmp(name,meNativeButtons[i])) n=h->buttons[i];
        for(unsigned i=0;i<h->groups;i++) {
            snprintf(key,sizeof key,"FFME_TAB_%u",i);
            if(!strcmp(name,key)) n=h->tabs[i];
        }
        for(unsigned i=0;i<h->items[h->page];i++) {
            snprintf(key,sizeof key,"FFME_PICK_%u",i);
            if(!strcmp(name,key)) n=h->picks[h->page][i];
        }
    }
    unsigned flags;
    return MENativeIdentity(a,n,owner,true) && MERead(a,n.item+0x270,&flags,4) &&
        (flags&1) && MENativeBounds(a,h,n.uid,w,height,r);
}


/* La caja de SelectionCandidate puede estar ausente un fotograma al cambiar
 * de pestaña. Proyectar exclusivamente el botón visible de la página vigente
 * a través de su marco de Liquid, nunca reutilizar el id de la página anterior. */
static inline bool MENativeCard(MELiquid *a,MENativeBuild *h,unsigned page,unsigned slot) {
    unsigned flags;
    if(page!=h->page || page>=h->count || slot>=h->items[page] || !MENativeAttached(a,h) ||
       a->host->guard(YES) || !MENativeIdentity(a,h->bar,h->screen,false) ||
       !MERead(a,h->bar.item+0x270,&flags,4) || !(flags&1)) return false;
    MENativeNode node=h->picks[page][slot];
    return MENativeIdentity(a,node,h->bar.item,true) && MERead(a,node.item+0x270,&flags,4) &&
           (flags&0x201)==0x201;
}
static inline bool MENativeProject(MELiquid *a,MENativeBuild *h,NSRect source,NSSize size,NSRect *r) {
    if(!h->project || !MENativeAttached(a,h) || a->host->guard(YES) || NSIsEmptyRect(source) ||
       size.width<=0 || size.height<=0 || size.width>32768 || size.height>32768) return false;
    float p[4] __attribute__((aligned(16)))={NSMinX(source),NSMinY(source),0,1};
    float v[2][4] __attribute__((aligned(16)))={0};
    h->project((void *)h->screen,p,(unsigned)size.width,(unsigned)size.height,v[0]);
    p[0]=NSMaxX(source); p[1]=NSMaxY(source);
    h->project((void *)h->screen,p,(unsigned)size.width,(unsigned)size.height,v[1]);
    if(!isfinite(v[0][0]+v[0][1]+v[1][0]+v[1][1])) return false;
    *r=NSIntersectionRect(NSMakeRect(v[0][0]*size.width,v[0][1]*size.height,
        (v[1][0]-v[0][0])*size.width,(v[1][1]-v[0][1])*size.height),NSMakeRect(0,0,size.width,size.height));
    return !NSIsEmptyRect(*r);
}

static inline bool MENativeDetached(MELiquid *a,MENativeBuild *h) {
    MENativeArray stack;
    if(!h->safe || !MEIsIdle(a,ME_NONE) || !MERequestsDone(a) ||
       a->host->guard(YES) || !MENativeStack(a,&stack)) return false;
    for(unsigned i=0;i<stack.count;i++) {
        uintptr_t token;
        if(!MERead(a,stack.data+8*i,&token,8) || token==h->safe) return false;
    }
    return true;
}

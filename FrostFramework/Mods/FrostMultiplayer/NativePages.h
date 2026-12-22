#pragma once
#include "FrostUI.h"
/* Solo las ramas privadas de FFMP. Las acciones conservan la selección al soltar.
 * No se retienen direcciones de elementos ni del panel al volver al run loop. */
enum { NClosed, NModes, NHome, NGuest, NHost, NBoard, NInk };
typedef struct {
    uintptr_t root, notice, buttons[4], lights[3],idle[3],hot[3];
    uint32_t flags, states[4];
    int count;
    FFUIArtwork art;
    bool illustrated;
} MPNativePage;

static bool MPPageRoot(int kind,uintptr_t *target) {
    static const char *names[]={"","FFMP_MODES","FFMP_HOME","FFMP_GUEST","FFMP_HOST","FFMP_BOARD","FFMP_INK"};
    if(kind<NModes || kind>NInk) return false;
    FFMenuSnapshot menu;
    uintptr_t safe=0,root=0,item=0,prev=0,found=0,check=0;
    uint32_t flags=0;
    if(!MPMain(&menu) || menu.panel>UINTPTR_MAX-0xb0 ||
       !services->read(menu.panel+0xa8,&safe,8) || !safe || safe>UINTPTR_MAX-8 ||
       !services->read(safe,&root,8) || root>UINTPTR_MAX-0x274 ||
       !FFMenuType(MPRead,NULL,root,services->slide,0x1019057c0,0x101906018) ||
       !MPWidgetName(root,"EXT_MAIN_MENU_PANEL") ||
       !services->read(root+0x270,&flags,4) || (flags&9)!=9 ||
       !services->read(root+0x220,&item,8)) return false;
    for(int i=0;item && i<48;i++) {
        uintptr_t links[3];
        if(item>UINTPTR_MAX-0x275 || !services->read(item+0x230,links,24) ||
           links[0]!=root || links[1]!=prev) return false;
        if(MPWidgetName(item,names[kind])) {
            if(found || !FFMenuType(MPRead,NULL,item,services->slide,kind==NInk?0x101905be8:0x1019057c0,kind==NInk?0x101906050:0x101906018)) return false;
            found=item;
        }
        prev=item; item=links[2];
    }
    if(!found || item || !services->read(root+0x228,&check,8) || check!=prev ||
       !services->read(safe,&check,8) || check!=root ||
       !services->read(menu.panel+0xa8,&check,8) || check!=safe) return false;
    *target=found; return true;
}

/* Wrap text o Line breaking hacen que UITextRecipe cree UITextBox.
 * En el esquema 4 se activan en títulos, variantes y etiquetas de la sala. */
#define MP_TEXTBOX_VPTR 0x1019268e0
#define MP_TEXTBOX_TYPE 0x101926d10
static bool MPStoreWidget(uintptr_t *out,uintptr_t item,uintptr_t vt,uintptr_t ti) {
    if(*out || !FFMenuType(MPRead,NULL,item,services->slide,vt,ti)) return false;
    *out=item;
    return true;
}
static int MPIndex(const char *name,const char *prefix,int limit) {
    size_t n=strlen(prefix);
    if(strncmp(name,prefix,n) || !name[n]) return -1;
    int index=0;
    for(const char *c=name+n;*c;c++) {
        if(*c<'0' || *c>'9') return -1;
        index=index*10+(*c-'0');
        if(index>=limit) return -1;
    }
    return index;
}
/* Recorrer solo ramas conocidas de la plantilla privada. Los layouts pueden
 * reordenar elementos. Los nombres, tipos y vínculos deben seguir coincidiendo. */
static bool MPCollect(MPNativePage *p,uintptr_t parent,unsigned *budget) {
    uintptr_t item=0,prev=0,last=0;
    if(!services->read(parent+0x220,&item,8) || !services->read(parent+0x228,&last,8)) return false;
    while(item) {
        uintptr_t links[3],ref=0;
        char name[32]={0};
        if(!*budget || item>UINTPTR_MAX-0x275 || !services->read(item+0x230,links,24) ||
           links[0]!=parent || links[1]!=prev || !services->read(item+0x1d8,&ref,8) ||
           (ref && (ref>UINTPTR_MAX-32 || !services->read(ref,name,31)))) return false;
        --*budget;
        int n=MPIndex(name,"FF_ACTION_",3);
        if(!strcmp(name,"FF_BACK")) n=3;
        uintptr_t *out=NULL,vt=0x1019057c0,ti=0x101906018;
        if(!strncmp(name,"FF_ART_",7)) {
            if(!p->illustrated || !FFUIReadPicture(&p->art,name,p->count,item,MPRead,NULL,services->slide)) return false;
        } else if(!strcmp(name,"FF_NOTICE")) {
            out=&p->notice; vt=MP_TEXTBOX_VPTR; ti=MP_TEXTBOX_TYPE;
        } else if(n>=0) {
            out=&p->buttons[n]; vt=0x10190f728; ti=0x10190fb40;
            if(!services->read(item+0x270,&p->states[n],4) || !(p->states[n]&512)) return false;
        } else if((n=MPIndex(name,"FF_LIGHT_",3))>=0) {
            out=&p->lights[n]; vt=0x10191a270; ti=0x10191a688;
        } else if((n=MPIndex(name,"FF_IDLE_",3))>=0) out=&p->idle[n];
        else if((n=MPIndex(name,"FF_HOT_",3))>=0) out=&p->hot[n];
        if(out && !MPStoreWidget(out,item,vt,ti)) return false;
        prev=item; item=links[2];
    }
    return prev==last;
}
static bool MPReadPage(int kind,MPNativePage *p) {
    *p=(MPNativePage){.count=kind==NGuest?3:2,.illustrated=kind==NHome};
    unsigned budget=192;
    if(!MPPageRoot(kind,&p->root) || !services->read(p->root+0x270,&p->flags,4) ||
       !MPCollect(p,p->root,&budget) || !p->buttons[3] || (kind==NHome && !p->notice)) return false;
    for(int i=0;i<p->count;i++) if(!p->buttons[i]) return false;
    for(int i=0;i<p->count;i++)
        if(!p->idle[i] || !p->hot[i] || (kind!=NHome && !p->lights[i])) return false;
    return true;
}

/* SetVisible(bool,bool,bool) de macOS 1.6.1. Solo cambia visibilidad por el
 * método del juego. Comprobar el tipo, la rama y el estado antes de actuar. */
typedef void (*MPVisible)(void *,bool,bool,bool);
static MPVisible MPVisibilityAPI(void) {
    if(![NSThread isMainThread] || services->guard(YES)) return NULL;
    MPVisible visible=services->resolve("_ZN9UIElement10SetVisibleEbbb",0x100c36530);
    if(!visible || !services->verifyCode(0x100c36530,465,"68a5fce2963848f9c24d905c362aa58797ab50ae353df2d2c1b82629fe7b0c23")) return NULL;
    return visible;
}
static bool MPApplyVisibility(MPVisible visible,uintptr_t item,bool show) {
    if(!visible) return false;
    uint32_t state=0; uint8_t busy=1;
    if(!services->read(item+0x270,&state,4) || !services->read(item+0x274,&busy,1) || busy) return false;
    if((bool)(state&1)==show) return true;
    visible((void *)item,show,false,false);
    return services->read(item+0x270,&state,4) && (bool)(state&1)==show;
}

static bool MPVisibility(int kind,bool show) {
    uintptr_t item=0;
    return MPPageRoot(kind,&item) && MPApplyVisibility(MPVisibilityAPI(),item,show);
}
static bool MPShow(uintptr_t item,bool show) {
    uint32_t flags=0;
    return services->read(item+0x270,&flags,4) && (!!(flags&1)==show || MPApplyVisibility(MPVisibilityAPI(),item,show));
}
static bool MPFocus(const MPNativePage *p,int focus) {
    if(p->illustrated && !FFUIFocus(&p->art,p->count,focus,MPShow)) return false;
    for(int i=0;i<p->count;i++) if(i+1!=focus) {
        if((p->lights[i] && !MPShow(p->lights[i],false)) ||
           !MPShow(p->hot[i],false) || !MPShow(p->idle[i],true)) return false;
    }
    int j=focus-1;
    return !focus || ((!p->lights[j] || MPShow(p->lights[j],true)) &&
                      MPShow(p->idle[j],false) && MPShow(p->hot[j],true));
}

/* Los enlaces y la luz pertenecen al padre de EXT_MAIN_MENU_PANEL.
 * Validar ambas listas antes de cambiar nada. Conservar solo los bits de
 * las ramas que ocultamos. Un cierre parcial se reintenta en el menú. */
static bool MPScreen(bool enter,unsigned *mask) {
    if(!enter && !*mask) return true;
    if(enter && *mask) return true;
    static const struct { const char *name; uintptr_t table,type; } parts[]={
        {"BACKGROUND",0x1019057c0,0x101906018},
        {"WATERMARK",0x10190f728,0x10190fb40},
        {"TERMS_CONTAINER",0x1019277e8,0x101927c00},
        {"INK_PANEL",0x1019057c0,0x101906018},
        {"FFMP_LOBBY_BUTTON",0x10190f728,0x10190fb40}
    };
    uintptr_t nodes[5]={0},page=0,panel=0,scene=0,check=0;
    if(!NSThread.isMainThread || !MPPageRoot(NModes,&page) ||
       !services->read(page+0x230,&panel,8) || !panel || panel>UINTPTR_MAX-0x275 ||
       !MPWidgetName(panel,"EXT_MAIN_MENU_PANEL") ||
       !services->read(panel+0x230,&scene,8) || !scene || scene>UINTPTR_MAX-0x275) return false;
    for(int branch=0;branch<2;branch++) {
        uintptr_t owner=branch?panel:scene,item=0,prev=0,last=0;
        bool linked=false;
        if(!services->read(owner+0x220,&item,8) || !services->read(owner+0x228,&last,8)) return false;
        for(int n=0;item && n<96;n++) {
            uintptr_t links[3];
            if(item>UINTPTR_MAX-0x275 || !services->read(item+0x230,links,24) ||
               links[0]!=owner || links[1]!=prev) return false;
            if(item==(branch?page:panel)) linked=true;
            for(int i=branch?3:0;i<(branch?5:3);i++)
                if(MPWidgetName(item,parts[i].name) &&
                   !MPStoreWidget(&nodes[i],item,parts[i].table,parts[i].type)) return false;
            prev=item; item=links[2];
        }
        if(!linked || item || prev!=last) return false;
    }
    unsigned visible=0;
    for(int i=0;i<5;i++) {
        uint32_t flags=0;
        if(!nodes[i] || !services->read(nodes[i]+0x270,&flags,4)) return false;
        if(flags&1) visible|=1u<<i;
    }
    if(!MPPageRoot(NModes,&check) || page!=check) return false;
    if(enter) {
        for(int i=0;i<5;i++) if(visible&(1u<<i)) {
            *mask|=1u<<i;
            if(!MPShow(nodes[i],false)) return false;
        }
    } else {
        for(int i=4;i>=0;i--) if((*mask&(1u<<i)) && MPShow(nodes[i],true)) *mask&=~(1u<<i);
    }
    return enter || !*mask;
}

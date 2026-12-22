#pragma once
#include "ModAPI.h"
#include "MenuGate.h"

/* MainMenu API 1, Steam macOS 1.6.1 (381A9DB7). Mismo recorrido del panel
 * 88 y SetVisible que FrostMultiplayer/NativeButton.h y NativePages.h.
 * El motor procesa el ratón, el foco y las pulsaciones de los UIButton. */
@protocol MEFrameworkView
- (int)scene;
@end

/* -1 abre el proyecto. 0…5 siguen el orden de STORIES en menu.py. */
typedef bool (*MEOpenMap)(int source);
typedef void (*MEVisibility)(void *,bool,bool,bool);
static const FFModHostV1 *meMenuHost;
static MEOpenMap meOpenMap;
static dispatch_source_t meMenuTimer;

enum { MEEntry, MEInk, MEChoice, MEBlocked, MEStories, MEBackground, MEWatermark, METerms, MEMenuCount };
enum { MENew, MECustom, MEBack, MELight, MELight1, MEHot, MEHot1, MEIdle, MEIdle1, MEPageCount };
enum { MEStoryLeft, MEStoryRight, MEStoryOpen, MEStoryBack, MESlide0, MEStoryCount=6,
       MEStoryWidgets=MESlide0+MEStoryCount };
typedef struct { const char *name; uintptr_t table,type; } MEWidgetSpec;
static const MEWidgetSpec meMenuSpecs[MEMenuCount]={
    {"FFME_LOBBY_BUTTON",0x10190f728,0x10190fb40},
    {"INK_PANEL",0x1019057c0,0x101906018},
    {"FFME_CHOICE",0x1019057c0,0x101906018},
    {"FFME_BLOCKED",0x1019057c0,0x101906018},
    {"FFME_MAPS",0x1019057c0,0x101906018},
    {"BACKGROUND",0x1019057c0,0x101906018},
    {"WATERMARK",0x10190f728,0x10190fb40},
    {"TERMS_CONTAINER",0x1019277e8,0x101927c00}
};
static const MEWidgetSpec meStorySpecs[MEStoryWidgets]={
    {"FF_ACTION_0",0x10190f728,0x10190fb40},
    {"FF_ACTION_1",0x10190f728,0x10190fb40},
    {"FF_ACTION_2",0x10190f728,0x10190fb40},
    {"FF_BACK",0x10190f728,0x10190fb40},
    {"FF_SLIDE_0",0x1019057c0,0x101906018},
    {"FF_SLIDE_1",0x1019057c0,0x101906018},
    {"FF_SLIDE_2",0x1019057c0,0x101906018},
    {"FF_SLIDE_3",0x1019057c0,0x101906018},
    {"FF_SLIDE_4",0x1019057c0,0x101906018},
    {"FF_SLIDE_5",0x1019057c0,0x101906018}
};
static const MEWidgetSpec mePageSpecs[MEPageCount]={
    {"FF_ACTION_0",0x10190f728,0x10190fb40},
    {"FF_ACTION_1",0x10190f728,0x10190fb40},
    {"FF_BACK",0x10190f728,0x10190fb40},
    {"FF_LIGHT_0",0x10191a270,0x10191a688},
    {"FF_LIGHT_1",0x10191a270,0x10191a688},
    {"FF_HOT_0",0x1019057c0,0x101906018},
    {"FF_HOT_1",0x1019057c0,0x101906018},
    {"FF_IDLE_0",0x1019057c0,0x101906018},
    {"FF_IDLE_1",0x1019057c0,0x101906018}
};

typedef struct { uintptr_t item; unsigned flags; } MEWidget;
typedef struct { uintptr_t root; MEWidget parts[MEMenuCount]; } MEMenuSnapshot;
typedef struct {
    uintptr_t identity,entry;   /* Solo para comparar. Releer el árbol en cada muestra. */
    unsigned page,restore,selected,observed,story;
    bool closing;
} MEMenuState;
static MEMenuState meUI;

static bool MEReadMenu(void *ctx,uintptr_t at,void *out,size_t bytes) {
    (void)ctx;
    return meMenuHost->read(at,out,bytes);
}
static bool MECollect(uintptr_t parent,uintptr_t sibling,const MEWidgetSpec *spec,int count,MEWidget *out) {
    uintptr_t item=0,prev=0,end=0;
    bool linked=!sibling;
    if(!parent || parent>UINTPTR_MAX-0x275 || !meMenuHost->read(parent+0x220,&item,8) ||
       !meMenuHost->read(parent+0x228,&end,8)) return false;
    for(int n=0;item && n<96;n++) {
        uintptr_t links[3],text=0;
        char key[32]={0};
        if(item>UINTPTR_MAX-0x275 || !meMenuHost->read(item+0x230,links,24) ||
           links[0]!=parent || links[1]!=prev || !meMenuHost->read(item+0x1d8,&text,8) ||
           (text && (text>UINTPTR_MAX-32 || !meMenuHost->read(text,key,31)))) return false;
        if(item==sibling) linked=true;
        for(int i=0;i<count;i++) if(!strcmp(key,spec[i].name)) {
            if(out[i].item || !FFMenuType(MEReadMenu,NULL,item,meMenuHost->slide,spec[i].table,spec[i].type) ||
               !meMenuHost->read(item+0x270,&out[i].flags,4)) return false;
            out[i].item=item;
        }
        prev=item; item=links[2];
    }
    for(int i=0;i<count;i++) if(!out[i].item) return false;
    return linked && !item && prev==end;
}
static bool MESampleMenu(MEMenuSnapshot *menu,bool full) {
    FFMenuSnapshot top;
    uintptr_t safe=0,root=0,name=0,scene=0,again=0;
    char key[sizeof "EXT_MAIN_MENU_PANEL"];
    unsigned flags=0;
    *menu=(MEMenuSnapshot){0};
    if(!NSThread.isMainThread || FFMenuReadSnapshot(MEReadMenu,NULL,meMenuHost->slide,&top) ||
       top.panel>UINTPTR_MAX-0xb0 || !meMenuHost->read(top.panel+0xa8,&safe,8) ||
       !safe || safe>UINTPTR_MAX-8 || !meMenuHost->read(safe,&root,8) || root>UINTPTR_MAX-0x275 ||
       !FFMenuType(MEReadMenu,NULL,root,meMenuHost->slide,0x1019057c0,0x101906018) ||
       !meMenuHost->read(root+0x1d8,&name,8) || !name || name>UINTPTR_MAX-sizeof key ||
       !meMenuHost->read(name,key,sizeof key) || memcmp(key,"EXT_MAIN_MENU_PANEL",sizeof key) ||
       !meMenuHost->read(root+0x270,&flags,4) || (flags&9)!=9 ||
       !MECollect(root,0,meMenuSpecs,MEBackground,menu->parts) ||
       !(menu->parts[MEEntry].flags&512)) return false;
    if(full && (!meMenuHost->read(root+0x230,&scene,8) ||
       !MECollect(scene,root,meMenuSpecs+MEBackground,MEMenuCount-MEBackground,menu->parts+MEBackground)))
        return false;
    menu->root=root;
    return meMenuHost->read(safe,&again,8) && again==root &&
           meMenuHost->read(top.panel+0xa8,&again,8) && again==safe;
}
static MEVisibility MEVisibleMethod(void) {
    if(!NSThread.isMainThread || meMenuHost->guard(YES) ||
       !meMenuHost->verifyCode(0x100c36530,465,"68a5fce2963848f9c24d905c362aa58797ab50ae353df2d2c1b82629fe7b0c23"))
        return NULL;
    return meMenuHost->resolve("_ZN9UIElement10SetVisibleEbbb",0x100c36530);
}
static bool MEVisible(MEVisibility set,MEWidget node,bool show) {
    unsigned flags=0; uint8_t busy=1;
    if(!set || !meMenuHost->read(node.item+0x270,&flags,4)) return false;
    if(!!(flags&1)==show) return true;
    if(!meMenuHost->read(node.item+0x274,&busy,1) || busy) return false;
    set((void *)node.item,show,false,false);
    return meMenuHost->read(node.item+0x270,&flags,4) && !!(flags&1)==show;
}
static bool MEOwnsMenu(void) { return meUI.page!=MEEntry; }
static void MEPage(unsigned page) {
    meUI.page=page;
    meUI.observed=0;
    if(meMenuTimer) {
        uint64_t interval=(MEOwnsMenu()?33:100)*NSEC_PER_MSEC;
        dispatch_source_set_timer(meMenuTimer,dispatch_time(DISPATCH_TIME_NOW,interval),interval,interval/10);
    }
}
static bool MESameMenu(const MEMenuSnapshot *menu) {
    return menu->root==meUI.identity && menu->parts[MEEntry].item==meUI.entry;
}
static void MEResetMenu(void) {
    meUI=(MEMenuState){0};
    MEPage(MEEntry);
}
/* Si cambia el panel no se aplica al nuevo la máscara de la visita anterior.
 * Si cambia el estado de un control, reintentar el cierre antes de admitir otra acción. */
static bool MEClosePage(void) {
    meUI.observed=0;
    if(!MEOwnsMenu()) return true;
    meUI.closing=true;
    MEMenuSnapshot menu;
    if(!MESampleMenu(&menu,true)) return false;
    if(!MESameMenu(&menu)) { MEResetMenu(); return false; }
    MEVisibility set=MEVisibleMethod();
    if(!MEVisible(set,menu.parts[meUI.page],false)) return false;
    for(int i=MEMenuCount-1;i>=0;i--)
        if((meUI.restore&(1u<<i)) && MEVisible(set,menu.parts[i],true)) meUI.restore&=~(1u<<i);
    if(meUI.restore) return false;
    meUI.closing=false;
    MEPage(MEEntry);
    return true;
}
static void MEDismissMenu(void) { (void)MEClosePage(); }
static bool MEReadChoices(const MEMenuSnapshot *menu,unsigned page,MEWidget nodes[MEStoryWidgets]) {
    bool stories=page==MEStories;
    if(!MECollect(menu->parts[page].item,0,stories?meStorySpecs:mePageSpecs,
                  stories?MEStoryWidgets:MEPageCount,nodes)) return false;
    /* Al abrir, los hijos todavía pueden heredar el estado de la rama oculta.
     * La visibilidad y la habilitación sí se exigen al soltar. */
    for(int i=0;i<=(stories?MEStoryBack:MEBack);i++) if(!(nodes[i].flags&512)) return false;
    return true;
}
static bool MESelectStory(MEWidget *nodes,unsigned index) {
    if(index>=MEStoryCount) return false;
    MEVisibility set=NULL;
    for(unsigned i=0;i<MEStoryCount;i++) {
        MEWidget slide=nodes[MESlide0+i];
        if(!!(slide.flags&1)==(i==index)) continue;
        if(!set) set=MEVisibleMethod();
        if(!MEVisible(set,slide,i==index)) return false;
    }
    meUI.story=index;
    return true;
}
static bool MEEnterPage(unsigned page) {
    MEMenuSnapshot menu;
    MEWidget nodes[MEStoryWidgets]={0};
    if(!MESampleMenu(&menu,true) || !MESameMenu(&menu) ||
       (menu.parts[MEEntry].flags&9)!=9 || !(menu.parts[MEInk].flags&1) ||
       (menu.parts[MEChoice].flags&1) || (menu.parts[MEBlocked].flags&1) || (menu.parts[MEStories].flags&1) ||
       !MEReadChoices(&menu,page,nodes)) return false;
    MEVisibility set=MEVisibleMethod();
    if(!set) return false;
    MEPage(page);
    for(int i=0;i<MEMenuCount;i++) if(menu.parts[i].flags&1) {
        meUI.restore|=1u<<i;
        if(!MEVisible(set,menu.parts[i],false)) { MEDismissMenu(); return false; }
    }
    if(!MEVisible(set,menu.parts[page],true)) { MEDismissMenu(); return false; }
    memset(nodes,0,sizeof nodes);
    if(!MEReadChoices(&menu,page,nodes) || (page==MEStories && !MESelectStory(nodes,0))) {
        MEDismissMenu(); return false;
    }
    meUI.selected=0;
    for(int i=0;i<=(page==MEStories?MEStoryBack:MEBack);i++) {
        if(nodes[i].flags&0x40) meUI.selected|=1u<<i;
        if(!(nodes[i].flags&0x20)) meUI.observed|=1u<<i;
    }
    fprintf(stderr,"[FFME] MENU %s\n",meMenuSpecs[page].name);
    return true;
}
/* Bit 0x40 de selección estable después de soltar. Una reconstrucción, una
 * pulsación arrastrada fuera o varios cambios simultáneos no eligen un mapa. */
static int MEChoiceReleased(MEWidget *buttons,int count) {
    int selected=-1;
    for(int i=0;i<count;i++) {
        unsigned bit=1u<<i,f=buttons[i].flags;
        if(f&0x20) continue;
        bool changed=(meUI.observed&bit) && !!(meUI.selected&bit)!=!!(f&0x40);
        meUI.observed|=bit;
        if(f&0x40) meUI.selected|=bit; else meUI.selected&=~bit;
        if(changed && (f&0x209)==0x209 && (f&0x90)) selected=selected==-1?i:-2;
    }
    return selected;
}
static bool MEHighlight(MEWidget *nodes,int focus) {
    MEVisibility set=NULL;
    for(int i=0;i<2;i++) for(int j=MELight;j<=MEIdle;j+=2) {
        bool show=(i==focus)!=(j==MEIdle);
        if(!!(nodes[j+i].flags&1)==show) continue;
        if(!set) set=MEVisibleMethod();
        if(!MEVisible(set,nodes[j+i],show)) return false;
    }
    return true;
}
static void MEPollMenu(int focus) {
    MEMenuSnapshot menu;
    if(!MESampleMenu(&menu,false)) { meUI.observed=0; return; }
    if(!MESameMenu(&menu)) {
        MEResetMenu();
        meUI.identity=menu.root;
        meUI.entry=menu.parts[MEEntry].item;
    }
    if(meUI.closing) { MEDismissMenu(); return; }
    if(!MEOwnsMenu()) {
        if(MEChoiceReleased(menu.parts,1)==MEEntry && !MEEnterPage(MEChoice))
            fprintf(stderr,"[FFME] MENU_ENTRY_BLOCKED\n");
        return;
    }
    bool stories=meUI.page==MEStories;
    MEWidget nodes[MEStoryWidgets]={0};
    if(!(menu.parts[meUI.page].flags&1) || !MEReadChoices(&menu,meUI.page,nodes) ||
       (!stories && !MEHighlight(nodes,focus))) { MEDismissMenu(); return; }
    /* No abrir si la receta visible ya no coincide con la opción observada. */
    if(stories) for(unsigned i=0;i<MEStoryCount;i++) {
        if(!!(nodes[MESlide0+i].flags&1)!=(i==meUI.story)) { MEDismissMenu(); return; }
    }
    int pick=MEChoiceReleased(nodes,stories?4:3);
    if(pick<0) return;
    if(stories && (pick==MEStoryLeft || pick==MEStoryRight)) {
        unsigned step=pick==MEStoryLeft?MEStoryCount-1:1;
        if(!MESelectStory(nodes,(meUI.story+step)%MEStoryCount)) MEDismissMenu();
        return;
    }
    if(!MEClosePage()) return;
    if(stories && pick==MEStoryBack) { (void)MEEnterPage(MEChoice); return; }
    if(!stories && pick==MEBack) return;
    if(!stories && pick==MENew) {
        if(!MEEnterPage(MEStories)) (void)MEEnterPage(MEBlocked);
        return;
    }
    int source=stories?(int)meUI.story:-1;
    fprintf(stderr,"[FFME] SELECT source=%d\n",source);
    if(!meOpenMap(source) && !MEEnterPage(MEBlocked))
        fprintf(stderr,"[FFME] MENU_NOTICE_BLOCKED\n");
}
static int MEPointer(NSView *view) {
    NSPoint pos=[view convertPoint:view.window.mouseLocationOutsideOfEventStream fromView:nil];
    NSRect b=view.bounds;
    CGFloat scale=MIN(NSWidth(b)/1280.,NSHeight(b)/720.);
    if(scale<=0 || !NSPointInRect(pos,b)) return -1;
    CGFloat x=(pos.x-NSMidX(b))/scale,y=(pos.y-NSMidY(b))/scale*(view.isFlipped?1:-1);
    if(y>=-240 && y<280) {
        if(fabs(x+286)<268) return MENew;
        if(fabs(x-286)<268) return MECustom;
    }
    return -1;
}
static inline void MEStopMenu(void) {
    MEDismissMenu();
    if(meMenuTimer) dispatch_source_cancel(meMenuTimer);
    meMenuTimer=nil;
    meMenuHost=NULL;
    meOpenMap=NULL;
    MEResetMenu();
}
static bool MEStartMenu(NSView *owner,const FFModHostV1 *host,MEOpenMap openMap) {
    if(!owner || !host || host->version!=1 || !host->read || !host->guard || !host->verifyCode ||
       !host->resolve || !openMap || meMenuTimer || !NSThread.isMainThread) return false;
    meMenuTimer=dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER,0,0,dispatch_get_main_queue());
    if(!meMenuTimer) return false;
    meMenuHost=host;
    meOpenMap=openMap;
    __weak NSView *weak=owner;
    dispatch_source_set_event_handler(meMenuTimer, ^{
        @autoreleasepool {
            NSView *view=weak;
            if(!view) { MEStopMenu(); return; }
            NSView *parent=view.superview;
            if(!view.window.isKeyWindow || parent.hidden || ![parent respondsToSelector:@selector(scene)] ||
               [(id<MEFrameworkView>)parent scene]!=1) {
                meUI.observed=0;
                if(MEOwnsMenu()) meUI.closing=true;
                return;
            }
            MEPollMenu(MEOwnsMenu()?MEPointer(view):-1);
        }
    });
    MEResetMenu();
    dispatch_resume(meMenuTimer);
    return true;
}

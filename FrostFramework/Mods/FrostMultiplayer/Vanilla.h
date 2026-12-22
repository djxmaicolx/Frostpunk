#pragma once
/* La selección se mantiene en el panel 91. Los paneles de infinito solo
 * intervienen al preparar la partida, una vez confirmada la sala. */
enum { VOpen=1,VBind,VSelect,VWait,VReady,VExit };
typedef void (*MPRegister)(void *,void *,MPClick,uintptr_t,int,uintptr_t,unsigned);
typedef void (*MPUnregister)(void *,void *,int);
typedef void (*MPClose)(void *,bool);
typedef struct {
    MPRegister add;
    MPUnregister remove;
    MPClose close;
    MPClick start,arrow;
} MPPanelAPI;
static bool MPPanelMethods(MPPanelAPI *api) {
    if(!NSThread.isMainThread || services->guard(YES) ||
       !services->verifyCode(0x100c35fb0,688,"33ce7226d1b73987e62bf2fa1d4d7cb55f5bd0de18040776eafb3752960529aa") ||
       !services->verifyCode(0x100c36260,288,"627143ef8ea3c61c62bf0316800968ac0adc77f8401bcb237930ff682a01a288") ||
       !services->verifyCode(0x100019cac,100,"66efa47fe747d8a9cb32c2c6bed2f289af2df8c4b01eb0fce6cbaf7eee9704e5") ||
       !services->verifyCode(0x10086c3d0,52,"8c854e6ae7340770bbe5a407cfa1c760d9dfc86534d12368add8ace3473454e4")) return false;
    api->add=services->resolve("_ZN9UIElement21RegisterEventReceiverEP11SafePtrRootMS0_FvP21UIAdditionalEventInfoE8eUIEventmj",0x100c35fb0);
    api->remove=services->resolve("_ZN9UIElement23UnregisterEventReceiverEP11SafePtrRoot8eUIEvent",0x100c36260);
    api->close=services->resolve("_ZN30FrostpunkUIPanelControllerBase5CloseEb",0x100019cac);
    api->start=MPStartCallback();
    api->arrow=services->resolve("_ZN33FrostpunkUIMainMenuScenariosPanel23OnScenariosArrowClickedEP21UIAdditionalEventInfo",0x10086c3d0);
    return api->add && api->remove && api->close && api->start && api->arrow;
}
static bool MPPanelWidget(uintptr_t panel,unsigned offset,uintptr_t *out) {
    uintptr_t ref=0;
    return services->read(panel+offset,&ref,8) && ref && services->read(ref,out,8) &&
           *out && *out<=UINTPTR_MAX-0x275;
}
static uintptr_t MPChildNamed(uintptr_t parent,const char *name) {
    uintptr_t child=0;
    if(!parent || parent>UINTPTR_MAX-0x275 || !services->read(parent+0x220,&child,8)) return 0;
    for(int i=0;i<32 && child;i++) {
        uintptr_t links[3];
        if(child>UINTPTR_MAX-0x275 || !services->read(child+0x230,links,24) || links[0]!=parent) return 0;
        if(MPWidgetName(child,name)) return child;
        child=links[2];
    }
    return 0;
}
static int MPQueuedClick,MPListening;
static void __attribute__((aligned(16))) MPChooserClick(void *owner,void *event) {
    uintptr_t panel=0;
    if(!NSThread.isMainThread || !MPListening || !event || MPQueuedClick ||
       !MPPanelOf(MPListening,&panel) || panel!=(uintptr_t)owner) return;
    intptr_t delta;
    memcpy(&delta,(char *)event+0x18,8);
    if(delta>=-1 && delta<=1) MPQueuedClick=delta? (int)delta : 2;
}
/* Comprobar el receptor exacto antes de usar Register/UnregisterEventReceiver.
 * El par función/desplazamiento corresponde al puntero a miembro de esta ABI. */
typedef struct { uintptr_t node; MPClick fn; uintptr_t adjust; uint32_t event,flags; uintptr_t data; } MPHandler;
static bool MPCheckReceiver(uintptr_t button,uintptr_t panel,MPClick fn,uintptr_t data) {
    uintptr_t list=0;
    int count=0,found=0;
    if(!services->read(button+0x258,&list,8) || !list || list>UINTPTR_MAX-16*sizeof(MPHandler) ||
       !services->read(button+0x260,&count,4) || count<1 || count>16) return false;
    for(int i=0;i<count;i++) {
        MPHandler h;
        uintptr_t owner=0;
        if(!services->read(list+i*sizeof h,&h,sizeof h)) return false;
        if(h.event) continue;
        if(!h.node || !services->read(h.node,&owner,8) || owner!=panel ||
           h.fn!=fn || h.adjust || h.flags!=1 || h.data!=data) return false;
        found++;
    }
    return found==1;
}
static bool MPPanelBindings(uintptr_t panel,const MPPanelAPI *api,int *bound,bool install) {
    const unsigned story[]={0x110,0x138,0x140};
    const char *names[]={"START_BUTTON","SCENARIOS_ARROW_LEFT",
                         "SCENARIOS_ARROW_RIGHT"};
    const uintptr_t data[]={0,UINTPTR_MAX,1};
    uintptr_t button[3]={0};
    for(int i=0;i<3;i++) {
        if(!install && !(*bound&(1<<i))) continue;
        if(!MPPanelWidget(panel,story[i],&button[i]) ||
           !FFMenuType(MPRead,NULL,button[i],services->slide,0x10190f728,0x10190fb40) ||
           !MPWidgetName(button[i],names[i]) ||
           !MPCheckReceiver(button[i],panel,install?(i?api->arrow:api->start):MPChooserClick,data[i])) return false;
    }
    for(int n=0;n<3;n++) {
        int i=install?n:2-n;
        if(!button[i]) continue;
        MPClick fn=install?MPChooserClick:(i?api->arrow:api->start);
        api->remove((void *)button[i],(void *)panel,0);
        api->add((void *)button[i],(void *)panel,fn,0,0,data[i],1);
        if(install) *bound|=1<<i;
        if(!MPCheckReceiver(button[i],panel,fn,data[i])) return false;
        if(!install) *bound&=~(1<<i);
    }
    return true;
}
static uintptr_t MPNamedPanelWidget(uintptr_t panel,unsigned offset,const char *name) {
    uintptr_t item=0;
    return MPPanelWidget(panel,offset,&item) && MPWidgetName(item,name)?item:0;
}
static uintptr_t MPNumberedChild(uintptr_t parent,const char *prefix,unsigned index) {
    char name[32];
    snprintf(name,sizeof name,"%s%u",prefix,index);
    return MPChildNamed(parent,name);
}
static bool MPDisplay(uintptr_t parent,const char *name,bool show) {
    uintptr_t child=MPChildNamed(parent,name);
    return child && MPShow(child,show);
}
/* Una pasada por grupo y por cambio de ficha. Solo se conserva el índice
 * lógico, ya que el motor puede recrear o reordenar los hijos. */
static bool MPDisplayOne(uintptr_t parent,const char *prefix,int count,int selected,bool marks) {
    uintptr_t item=0;
    unsigned seen=0;
    if(!parent || !services->read(parent+0x220,&item,8)) return false;
    for(int n=0;item && n<16;n++) {
        char name[32]={0};
        uintptr_t ref=0,links[3];
        if(item>UINTPTR_MAX-0x275 || !services->read(item+0x230,links,24) || links[0]!=parent ||
           !services->read(item+0x1d8,&ref,8) || !ref || ref>UINTPTR_MAX-32 ||
           !services->read(ref,name,31)) return false;
        int i=MPIndex(name,prefix,count);
        if(i<0 || (seen&(1u<<i))) return false;
        seen|=1u<<i;
        if(!(marks?MPDisplay(item,"FF_MARK",i==selected):MPShow(item,i==selected))) return false;
        item=links[2];
    }
    return !item && seen==(1u<<count)-1;
}
static uintptr_t MPOptionsRoot(uintptr_t panel) {
    return MPChildNamed(MPNamedPanelWidget(panel,0xe0,"SCENARIO_CUSTOMISATION"),"FFMP_OPTIONS");
}
/* map=0 devuelve al juego sus elementos originales. Nunca tocar la lista
 * de punteros de escenarios ni sus puntos dinámicos. */
static bool MPDrawMap(uintptr_t panel,unsigned map,unsigned variant,bool locked,int state) {
    bool alternate=map>6 || locked, infinite=map>6, custom=state==2;
    uintptr_t title=MPNamedPanelWidget(panel,0xf0,"SCENARIO_TITLE");
    uintptr_t details=MPNamedPanelWidget(panel,0xe8,"SCENARIO_DETAILS");
    uintptr_t customRoot=MPNamedPanelWidget(panel,0xe0,"SCENARIO_CUSTOMISATION");
    uintptr_t mask=MPChildNamed(MPNamedPanelWidget(panel,0xf8,"PICTURE_PARENT"),"SFX_MASK");
    uintptr_t start=MPNamedPanelWidget(panel,0x110,"START_BUTTON");
    uintptr_t points=MPChildNamed(title,"carousel_points_container");
    uintptr_t dots=MPChildNamed(points,"FFMP_DOTS");
    uintptr_t selector=MPChildNamed(title,"SCENARIO_SELECTOR");
    uintptr_t modes=MPChildNamed(details,"FFMP_MODES");
    uintptr_t toggle=MPNamedPanelWidget(panel,0x158,"IRON_MAN_MODE_BUTTON"),iron=0;
    if(!title || !details || !customRoot || !mask || !start || !dots || !selector || !modes ||
       !toggle || !services->read(toggle+0x230,&iron,8) || !iron || !MPWidgetName(iron,"IRON_MAN_TOGGLE")) return false;
    if(map) {
        if(!MPDisplayOne(dots,"FF_POINT_",14,map-1,true)) return false;
    }
    int count=0;
    if(!services->read(panel+0x1b0,&count,4) || count<0 || count>32 || (map && !count)) return false;
    if(count==1 && (!MPDisplay(selector,"SCENARIOS_ARROW_LEFT",map && !custom) ||
       !MPDisplay(selector,"SCENARIOS_ARROW_RIGHT",map && !custom))) return false;
    if(alternate && (!MPDisplayOne(MPChildNamed(title,"FFMP_NAMES"),"FF_NAME_",14,map-1,false) ||
        !MPDisplayOne(MPChildNamed(details,"FFMP_CARDS"),"FF_CARD_",14,map-1,false) ||
        !MPDisplayOne(MPChildNamed(mask,"FFMP_ART"),"FF_SLIDE_",14,map-1,false))) return false;
    if(infinite) {
        for(unsigned i=0;i<3;i++) {
            uintptr_t label=MPNumberedChild(modes,"FF_VARIANT_",i);
            if(!label || !MPShow(label,variant==i)) return false;
        }
    }
    return MPDisplay(points,"CAROUSEL_DOTS_LAYOUT",!map) && MPShow(dots,map!=0) &&
        MPDisplay(selector,"TITLE_TEXT",!alternate) && MPDisplay(title,"FFMP_NAMES",alternate) &&
        MPDisplay(details,"DESCRIPTION_TEXT",!alternate) && MPDisplay(details,"FFMP_CARDS",alternate) &&
        MPDisplay(mask,"PICTURE_A",!alternate) && MPDisplay(mask,"PICTURE_B",!alternate) &&
        MPDisplay(mask,"FFMP_ART",alternate) && MPShow(modes,infinite && !custom) &&
        MPDisplay(customRoot,"SCENARIO_CUSTOMISATION_LAYOUT",!infinite) &&
        MPDisplay(customRoot,"FFMP_OPTIONS",infinite && custom) && MPShow(iron,!map) &&
        MPDisplay(start,"TEXT",!map) && MPDisplay(start,"FFMP_CREATE",map && !locked) &&
        MPDisplay(start,"FFMP_LOCK",locked);
}
static bool MPButtonState(uintptr_t item,unsigned *flags) {
    return item && FFMenuType(MPRead,NULL,item,services->slide,0x10190f728,0x10190fb40) &&
           services->read(item+0x270,flags,4) && (*flags&512);
}
static bool MPPickerAction(uintptr_t panel,bool custom,int *mask,int *action) {
    uintptr_t root=custom?MPOptionsRoot(panel):MPChildNamed(MPNamedPanelWidget(panel,0xe8,"SCENARIO_DETAILS"),"FFMP_MODES");
    for(int i=custom?2:0;i<(custom?3:2);i++) {
        uintptr_t item=custom?MPChildNamed(root,"FF_RESET"):MPNumberedChild(root,"FF_MODE_",i);
        unsigned flags=0;
        if(!MPButtonState(item,&flags)) return false;
        if(flags&32) continue;
        int bit=1<<i;
        if(action && (flags&9)==9 && !!(flags&64)!=!!(*mask&bit)) *action=custom?2:i?1:-1;
        if(flags&64) *mask|=bit; else *mask&=~bit;
    }
    return true;
}
static bool MPParameters(uintptr_t mode,bool *settlements) {
    uintptr_t defs=0;
    int count=0;
    if(!services->read(mode+0xc0,&defs,8) || !defs || defs>UINTPTR_MAX-0x62 ||
       !services->read(mode+0xc8,&count,4) || count!=2 || !MPDLC(defs+0x21)) return false;
    *settlements=MPDLC(defs+0x31+0x21);
    return true;
}
/* Controles de la plantilla infinita bajo SCENARIO_CUSTOMISATION.
 * Al preparar la sala se vuelven a verificar en el panel 98 con MPDifficulty. */
static bool MPInlineSettings(uintptr_t panel,unsigned map,unsigned *options,bool settlements,bool apply) {
    uintptr_t root=MPOptionsRoot(panel);
    unsigned result=*options&3;
    const unsigned rows[]={1,2,4,5};
    if(!root || !MPOptionsValid(map,*options)) return false;
    for(unsigned i=0;i<4;i++) {
        uintptr_t row=MPNumberedChild(root,"FF_ROW_",i);
        bool show=MPHasRow(map,*options,rows[i]);
        if(!row || (apply && !MPShow(row,show))) return false;
        if(!show) continue;
        uintptr_t slider=MPChildNamed(row,"SLIDER");
        unsigned level=MPLevel(*options,rows[i]);
        if(!slider || (apply?!MPSliderSet(slider,level,true,true):!MPSliderRead(slider,&level))) return false;
        result=MPWithLevel(result,rows[i],level);
    }
    bool values[2]={MPHazardsOn(*options),settlements && !!(*options&MPSettlements)};
    uintptr_t buttons[2];
    unsigned flags[2];
    for(int i=0;i<2;i++) {
        uintptr_t row=MPNumberedChild(root,"FF_TOGGLE_",i);
        buttons[i]=MPChildNamed(row,"PARAMETER_TOGGLE_BUTTON");
        if(!row || !MPButtonState(buttons[i],&flags[i]) || (apply && !MPShow(row,!i || settlements))) return false;
        if(!apply) values[i]=(!i || settlements) && !!(flags[i]&64);
    }
    if(values[1] && !values[0]) {
        if(*options&MPSettlements) values[1]=false;
        else values[0]=true;
    }
    for(int i=0;i<2;i++) {
        if(!!(flags[i]&64)!=values[i] && !MPSetToggle(buttons[i],flags[i],values[i])) return false;
    }
    if(MPHazardsOn(result)!=values[0]) result|=MPHazards;
    if(values[1]) result|=MPSettlements;
    if(!MPOptionsValid(map,result)) return false;
    *options=result;
    return true;
}

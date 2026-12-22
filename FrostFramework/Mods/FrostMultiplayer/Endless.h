#pragma once
/* Resistencia, Constructores y Apacible. IDs 7–14 en la sala, sin asumir la posición en la lista
 * filtrada del panel. Solo se usan instancias creadas por el propio menú. */
static bool MPModeButton(uintptr_t root,uintptr_t mode,unsigned depth,unsigned *budget,uintptr_t *out) {
    uintptr_t child=0;
    if(!root || root>UINTPTR_MAX-0x248 || depth>16 || !services->read(root+0x220,&child,8)) return false;
    while(child) {
        uintptr_t links[3],data=0;
        if(!*budget || child>UINTPTR_MAX-0x248 || !services->read(child+0x230,links,24) || links[0]!=root) return false;
        --*budget;
        if(FFMenuType(MPRead,NULL,child,services->slide,0x10190f728,0x10190fb40) &&
           services->read(child+0x200,&data,8) && data==mode) {
            if(*out) return false;
            *out=child;
        }
        if(!MPModeButton(child,mode,depth+1,budget,out)) return false;
        child=links[2];
    }
    return true;
}
static bool MPEndlessMap(unsigned id,unsigned variant,uintptr_t *mode,uintptr_t *entry) {
    uintptr_t cfg=FFMenuAddress(0x102dbb2c8,services->slide),maps=0;
    int count=0;
    if(!cfg || variant>2 || id<7 || id>14 || !services->read(cfg+0x60,&count,4) || count!=3 ||
       !services->read(cfg+0x58,mode,8) || !*mode || *mode>UINTPTR_MAX-3*0x128) return false;
    *mode+=variant*0x128;
    if(
       !services->read(*mode+0x98,&count,4) || count!=8 ||
       !services->read(*mode+0x90,&maps,8) || !maps || maps>UINTPTR_MAX-8*0x98) return false;
    *entry=maps+(id-7)*0x98;
    unsigned char guid[16],enabled=0;
    return services->read(*entry+0x50,&enabled,1) && enabled==1 &&
           services->read(*entry,guid,16) && !memcmp(guid,MPEndurance[id-7].world,16) &&
           MPDLC(*mode);
}
static bool MPEndlessEntry(unsigned id,unsigned variant,uintptr_t *mode,uintptr_t *entry) {
    return MPEndlessMap(id,variant,mode,entry) && MPDLC(*entry+0x88);
}
static bool MPChooseEndlessMode(uintptr_t panel,uintptr_t mode) {
    MPClick choose=services->resolve(
        "_ZN44FrostpunkUIMainMenuEndlessModeSelectionPanel19OnModeButtonClickedEP21UIAdditionalEventInfo",0x1000c8202);
    uintptr_t safe=0,root=0,button=0,again=0;
    unsigned budget=512;
    if(!choose || !services->verifyCode(0x1000c8202,194,"558d1ad0852e7adb64e78ce17cb3094e13f1f3378e44e6b654f5176da8164c45") ||
       !services->read(panel+0xa8,&safe,8) || !safe || !services->read(safe,&root,8) ||
       !MPModeButton(root,mode,0,&budget,&button) || !button || !MPPanelOf(97,&again) || again!=panel ||
       services->guard(YES)) return false;
    uintptr_t event[4]={0,(uintptr_t)&button,0,0};
    choose((void *)panel,event);
    return true;
}
static bool MPEndlessSelection(uintptr_t panel,uintptr_t mode,uintptr_t entry,bool select) {
    uintptr_t active=0,items=0,item=0;
    int count=0,index=-1,selected=-1,state=-1;
    if(!services->read(panel+0xd0,&state,4) || state ||
       !services->read(panel+0xf0,&active,8) || active!=mode ||
       !services->read(panel+0xf8,&items,8) || !items || items>UINTPTR_MAX-64 ||
       !services->read(panel+0x100,&count,4) || count<1 || count>8 ||
       !services->read(panel+0x110,&selected,4) || selected<0 || selected>=count) return false;
    for(int i=0;i<count;i++) {
        if(!services->read(items+8*i,&item,8)) return false;
        if(item==entry) {
            if(index!=-1) return false;
            index=i;
        }
    }
    if(index<0) return false;
    if(!select || selected==index) return selected==index;
    void (*pick)(void *,int)=services->resolve(
        "_ZN44FrostpunkUIMainMenuEndlessConfigurationPanel9SelectMapEi",0x100242402);
    if(!pick || services->guard(YES) || !services->verifyCode(0x100242402,678,"805447c89ddfee071a9afc5a9c83b1c9d5f26423407c1876f00489545df7ff56")) return false;
    pick((void *)panel,index);
    return true;
}
static MPClick MPEndlessStart(void) {
    if(!services->verifyCode(0x100240ffa,1490,"308d297961a77f4ec44868894d83de5f798574ae41ad6c363203825d8b8a3dd7")) return NULL;
    return services->resolve(
        "_ZN44FrostpunkUIMainMenuEndlessConfigurationPanel20OnStartButtonClickedEP21UIAdditionalEventInfo",0x100240ffa);
}

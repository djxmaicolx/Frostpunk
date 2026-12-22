#pragma once
/* Lectura del anfitrión y aplicación en los mismos controles del juego. */
static bool MPSliderRead(uintptr_t slider,unsigned *value) {
    int limits[3];
    if(!slider || slider>UINTPTR_MAX-0x320 ||
       !FFMenuType(MPRead,NULL,slider,services->slide,0x101791da8,0x1017921c0) ||
       !services->read(slider+0x314,limits,sizeof limits) ||
       limits[1]!=0 || limits[2]!=3 || limits[0]<0 || limits[0]>3) return false;
    *value=limits[0];
    return true;
}
static bool MPSliderSet(uintptr_t slider,unsigned target,bool setup,bool apply) {
    unsigned level=0;
    if(target>3 || !NSThread.isMainThread || services->guard(YES)) return false;
    if(!MPSliderRead(slider,&level)) {
        if(!setup || !FFMenuType(MPRead,NULL,slider,services->slide,0x101791da8,0x1017921c0) ||
           !services->verifyCode(0x1000efe7a,920,"062262d8d3a63611304d9af4cc078d6158d300824c34b42c67054ccf314aa437")) return false;
        void (*range)(void *,int,int)=services->resolve("_ZN17FrostpunkUISlider8SetRangeEii",0x1000efe7a);
        if(!range) return false;
        range((void *)slider,0,3);
        if(!MPSliderRead(slider,&level)) return false;
    }
    if(!setup && level==target) return true;
    if(!apply || !services->verifyCode(0x1000f02c8,552,"8153b51b6109fc4e1dcdbd078cf88be4b578eb028027daffb460fd3ed823c23a")) return false;
    void (*set)(void *,int,bool)=services->resolve("_ZN17FrostpunkUISlider8SetValueEib",0x1000f02c8);
    if(!set) return false;
    set((void *)slider,target,false);
    return MPSliderRead(slider,&level) && level==target;
}
static bool MPSetToggle(uintptr_t button,uint32_t flags,bool on) {
    if(!(flags&8) || services->guard(YES) ||
       !services->verifyCode(0x100c359a0,1008,"c141e85d7708e1433df0a07f6d98b6a41209e0f7f1591bae1b238e450ca186b3")) return false;
    void (*set)(void *,bool,bool,unsigned,unsigned)=services->resolve("_ZN9UIElement9SetSelectEbbjj",0x100c359a0);
    if(!set) return false;
    set((void *)button,on,true,0xffff,0xffff);
    if(!services->read(button+0x270,&flags,4) || !!(flags&64)!=on) return false;
    return true;
}
static bool MPToggles(uintptr_t panel,uintptr_t mode,unsigned options,bool apply,unsigned *capture) {
    int count=0,total=0;
    uintptr_t list=0,definitions=0;
    if(!services->read(panel+0x1d0,&count,4) || count<1 || count>2 ||
       !services->read(panel+0x1c8,&list,8) || !list || list>UINTPTR_MAX-16 ||
       !services->read(mode+0xc0,&definitions,8) || !definitions || definitions>UINTPTR_MAX-0x62 ||
       !services->read(mode+0xc8,&total,4) || total!=2 ||
       (count<2 && (options&MPSettlements))) return false;
    for(int i=0;i<count;i++) {
        uintptr_t button=0,def=0;
        uint32_t flags=0;
        bool on=i?!!(options&MPSettlements):MPHazardsOn(options);
        if(!services->read(list+8*i,&button,8) || button>UINTPTR_MAX-0x274 ||
           !FFMenuType(MPRead,NULL,button,services->slide,0x10190f728,0x10190fb40) ||
           !services->read(button+0x200,&def,8) || def!=definitions+0x31*i ||
           !services->read(button+0x270,&flags,4)) return false;
        if(capture) {
            if(!!(flags&64)!=on) *capture^=i?MPSettlements:MPHazards;
            continue;
        }
        if(!!(flags&64)==on) continue;
        if(!apply || !MPSetToggle(button,flags,on)) return false;
    }
    return true;
}
static bool MPSettings(uintptr_t panel,uintptr_t mode,const MPRoom *r,bool apply,unsigned *capture) {
    bool endless=r->map>6;
    unsigned options=r->options;
    if(endless!=!!mode || !MPOptionsValid(r->map,options) || !NSThread.isMainThread || services->guard(YES)) return false;
    uintptr_t table=0,defs=0,config=mode;
    int count=0,total=0,expected=endless?((options&3)==MPBuilders?4:3):6;
    if(!endless && !services->read(FFMenuAddress(0x10174fc30,services->slide),&config,8)) return false;
    if(!config || config>UINTPTR_MAX-0xe00 ||
       !services->read(config+(endless?0xa8:0xdf0),&defs,8) || !defs || defs>UINTPTR_MAX-6*0xb8 ||
       !services->read(config+(endless?0xb0:0xdf8),&total,4) || total!=expected ||
       !services->read(panel+(endless?0x1b0:0x1d8),&table,8) || !table || table>UINTPTR_MAX-96 ||
       !services->read(panel+(endless?0x1b8:0x1e0),&count,4) || count!=expected) return false;
    /* Hay dos economías en campaña. El último otoño usa la segunda.
     * Resolver la definición, sin depender del orden del mapa de punteros. */
    const unsigned story[]={1,2,2,3,4,5},infinite[]={1,2,4,5};
    unsigned seen=0;
    for(int i=0;i<count;i++) {
        uintptr_t pair[2];
        if(!services->read(table+16*i,pair,sizeof pair) || pair[0]<defs ||
           (pair[0]-defs)%0xb8 || (pair[0]-defs)/0xb8>=(unsigned)count) return false;
        unsigned index=(pair[0]-defs)/0xb8;
        if(seen&(1u<<index)) return false;
        seen|=1u<<index;
        unsigned row=(endless?infinite:story)[index];
        if(capture) {
            if(!MPHasRow(r->map,options,row) ||
               (!endless && row==2 && index!=(r->map==5?2u:1u))) continue;
            unsigned level;
            if(!MPSliderRead(pair[1],&level)) return false;
            *capture=MPWithLevel(*capture,row,level);
            continue;
        }
        if(!MPSliderSet(pair[1],MPLevel(options,row),false,apply)) return false;
    }
    return !endless || MPToggles(panel,mode,options,apply,capture);
}
static bool MPDifficulty(uintptr_t panel,uintptr_t mode,const MPRoom *r,bool apply) {
    return MPSettings(panel,mode,r,apply,NULL);
}

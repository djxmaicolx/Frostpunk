#pragma once
#include "MenuGate.h"

/* FrostUI experimental, perfil Steam macOS 1.6.1.
 * Sondeo de solo lectura al entrar desde el menú principal. Sin retener
 * referencias entre muestras ni asumir que una ranura vacía sea utilizable. */
enum { FFScreenCapacity=100, FFScreenMain=88, FFScreenScenarios=91 };
typedef enum {
    FFScreenUnstable, FFScreenAbsent, FFScreenDetached, FFScreenOwnerObserved
} FFScreenStatus;

static inline bool FFScreenRoot(FFMenuReader read,void *ctx,uintptr_t address,uintptr_t *out) {
    uintptr_t safe=0;
    return read(ctx,address,&safe,8) && safe && safe<=UINTPTR_MAX-8 &&
           read(ctx,safe,out,8) && *out && *out<=UINTPTR_MAX-0x275;
}

/* Solo hermanos de EXT_MAIN_MENU_PANEL y EXT_SCENARIOS_PANEL. La coincidencia
 * del nombre de un descendiente o de otra pantalla no identifica al panel. */
static inline bool FFScreenSibling(FFMenuReader read,void *ctx,intptr_t slide,
                                   uintptr_t parent,uintptr_t main,uintptr_t scenarios,
                                   const char *name,uintptr_t *target) {
    uintptr_t item=0,prev=0,last=0;
    bool sawMain=false,sawScenarios=false;
    *target=0;
    if(!read(ctx,parent+0x220,&item,8) || !read(ctx,parent+0x228,&last,8)) return false;
    for(unsigned i=0;item && i<96;i++) {
        uintptr_t links[3],text=0;
        char key[32]={0};
        if(item>UINTPTR_MAX-0x275 || !read(ctx,item+0x230,links,sizeof links) ||
           links[0]!=parent || links[1]!=prev || !read(ctx,item+0x1d8,&text,8)) return false;
        if(text && (text>UINTPTR_MAX-sizeof key || !read(ctx,text,key,sizeof key-1))) return false;
        bool isMain=!strcmp(key,"EXT_MAIN_MENU_PANEL");
        bool isScenarios=!strcmp(key,"EXT_SCENARIOS_PANEL");
        if(isMain!=(item==main) || isScenarios!=(item==scenarios)) return false;
        if(isMain || isScenarios || !strcmp(key,name)) {
            if(!FFMenuType(read,ctx,item,slide,0x1019057c0,0x101906018)) return false;
            if(isMain) sawMain=true;
            else if(isScenarios) sawScenarios=true;
            else if(*target) return false;
            else *target=item;
        }
        prev=item;
        item=links[2];
    }
    return !item && prev==last && sawMain && sawScenarios;
}

typedef struct {
    uintptr_t controller,scene,main,scenarios,target,panel;
} FFScreenRegistrySnapshot;

static inline bool FFScreenRegistry(FFMenuReader read,void *ctx,intptr_t slide,
                                    uintptr_t controllerAddress,uintptr_t expectedMain,
                                    const char *name,FFScreenRegistrySnapshot *identity,int *owner) {
    uintptr_t panels[FFScreenCapacity],scene=0,main=0,scenarios=0,target=0;
    if(!controllerAddress || controllerAddress>UINTPTR_MAX-0x400 ||
       !read(ctx,controllerAddress+0x70,panels,sizeof panels) ||
       (expectedMain && panels[FFScreenMain]!=expectedMain) ||
       !FFMenuType(read,ctx,panels[FFScreenMain],slide,0x1017f2020,0x1017f21a8) ||
       !FFMenuType(read,ctx,panels[FFScreenScenarios],slide,0x101882490,0x101882618) ||
       !FFScreenRoot(read,ctx,controllerAddress+0x38,&scene) ||
       !FFMenuType(read,ctx,scene,slide,0x1019057c0,0x101906018)) return false;
    *owner=-1;
    uintptr_t roots[FFScreenCapacity]={0};
    for(int id=0;id<FFScreenCapacity;id++) {
        uintptr_t panel=panels[id],controller=0;
        int32_t actual=-1;
        if(!panel) continue;
        if(panel>UINTPTR_MAX-0xcc || !read(ctx,panel+0xc8,&actual,4) || actual!=id ||
           !read(ctx,panel+0x50,&controller,8) || controller!=controllerAddress ||
           !FFScreenRoot(read,ctx,panel+0xa8,&roots[id])) return false;
    }
    main=roots[FFScreenMain]; scenarios=roots[FFScreenScenarios];
    if(!FFScreenSibling(read,ctx,slide,scene,main,scenarios,name,&target)) return false;
    for(int id=0;target && id<FFScreenCapacity;id++) if(roots[id]==target) {
        if(*owner>=0) return false;
        *owner=id;
    }
    FFScreenRegistrySnapshot result={controllerAddress,scene,main,scenarios,target,
                                     *owner>=0?panels[*owner]:0};
    *identity=result;
    return true;
}

static inline bool FFScreenSample(FFMenuReader read,void *ctx,intptr_t slide,
                                  const char *name,uintptr_t *identity,int *owner) {
    FFMenuSnapshot menu;
    FFScreenRegistrySnapshot result;
    if(FFMenuReadSnapshot(read,ctx,slide,&menu) ||
       !FFScreenRegistry(read,ctx,slide,menu.controller,menu.panel,name,&result,owner)) return false;
    identity[0]=result.controller; identity[1]=result.scene; identity[2]=result.main;
    identity[3]=result.scenarios; identity[4]=result.target; identity[5]=result.panel;
    return true;
}

/* Un propietario observado no acredita su ABI ni autoriza su apertura. */
static inline FFScreenStatus FFScreenProbe(FFMenuReader read,void *ctx,intptr_t slide,
                                            const char *name,int *observed) {
    uintptr_t first[6],second[6];
    int a=-1,b=-1;
    *observed=-1;
    if(!name || !*name || strlen(name)>=31 || !strcmp(name,"EXT_MAIN_MENU_PANEL") ||
       !strcmp(name,"EXT_SCENARIOS_PANEL") ||
       !FFScreenSample(read,ctx,slide,name,first,&a) ||
       !FFScreenSample(read,ctx,slide,name,second,&b) || a!=b ||
       memcmp(first,second,sizeof first)) return FFScreenUnstable;
    *observed=a;
    return !first[4]?FFScreenAbsent:a<0?FFScreenDetached:FFScreenOwnerObserved;
}

/* Un perfil se obtiene de una clase acreditada en la imagen concreta.
 * No deducirlo de una coincidencia de nombre ni del primer hueco del registro. */
typedef struct {
    int id;
    uintptr_t vptr,typeinfo;
    const char *element;
} FFScreenProfile;

typedef struct {
    uintptr_t state,controller,stack,depth,panel,root;
} FFScreenTopSnapshot;

static inline bool FFScreenTop(FFMenuReader read,void *ctx,intptr_t slide,
                                  const FFScreenProfile *profile,FFScreenTopSnapshot *identity) {
    if(!profile || profile->id<0 || profile->id>=FFScreenCapacity ||
       !profile->vptr || !profile->typeinfo || !profile->element) return false;
    size_t n=strlen(profile->element)+1;
    if(n<2 || n>32) return false;
    FFScreenTopSnapshot previous={0};
    for(int pass=0;pass<2;pass++) {
        uintptr_t game=FFMenuAddress(0x102dbcc60,slide),slot=FFMenuAddress(0x10174fbc8,slide);
        uintptr_t weak=FFMenuAddress(0x102dbb4a0,slide),state=0,controller=0,check=0;
        uintptr_t stack=0,panel=0,root=0,name=0;
        unsigned char states[44],opened=0;
        int32_t index=-1,count=0,top=-1,id=-1;
        char key[32];
        if(!slot || !weak || !game || game>UINTPTR_MAX-0x43c ||
           !read(ctx,slot,&check,8) || check!=game ||
           !FFMenuType(read,ctx,game,slide,0x101808b28,0x101808ae0) ||
           !read(ctx,game+0x410,states,sizeof states)) return false;
        memcpy(&index,states+40,4);
        if(index<0 || index>=5) return false;
        memcpy(&state,states+8*index,8);
        if(state>UINTPTR_MAX-0x20 || !FFMenuType(read,ctx,state,slide,0x10178bc90,0x10178bd28) ||
           !read(ctx,state+0x18,&controller,8) || controller>UINTPTR_MAX-0x400 ||
           !FFMenuType(read,ctx,controller,slide,0x1017d1308,0x1017d14a8) ||
           !FFScreenRoot(read,ctx,weak,&check) || check!=controller ||
           !read(ctx,controller+0x3c8,&stack,8) || !stack || stack>UINTPTR_MAX-512 ||
           !read(ctx,controller+0x3d0,&count,4) || count<1 || count>128 ||
           !read(ctx,stack+4*(count-1),&top,4) || top!=profile->id ||
           !read(ctx,controller+0x70+8*top,&panel,8) || panel>UINTPTR_MAX-0xcc ||
           !FFMenuType(read,ctx,panel,slide,profile->vptr,profile->typeinfo) ||
           !read(ctx,panel+0x50,&check,8) || check!=controller ||
           !read(ctx,panel+0xc8,&id,4) || id!=top ||
           !read(ctx,panel+0x30,&opened,1) || opened!=1 ||
           !FFScreenRoot(read,ctx,panel+0xa8,&root) ||
           !FFMenuType(read,ctx,root,slide,0x1019057c0,0x101906018) ||
           !read(ctx,root+0x1d8,&name,8) || !name || name>UINTPTR_MAX-n ||
           !read(ctx,name,key,n) || memcmp(key,profile->element,n)) return false;
        FFScreenTopSnapshot current={state,controller,stack,(uintptr_t)count,panel,root};
        if(pass && memcmp(&previous,&current,sizeof current)) return false;
        previous=current;
    }
    if(identity) *identity=previous;
    return true;
}

static inline bool FFScreenActive(FFMenuReader read,void *ctx,intptr_t slide,
                                  const FFScreenProfile *profile) {
    return FFScreenTop(read,ctx,slide,profile,NULL);
}

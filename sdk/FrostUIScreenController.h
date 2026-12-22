#pragma once
#include "FrostUIScreen.h"

/* Verificar el vínculo después de que una fábrica del motor haya registrado
 * al propietario. No reservar índices, escribir en la tabla ni retener objetos.
 * Solo se aceptan los recorridos de navegación ensayados para Multijugador. */
typedef enum {
    FFScreenUnavailable, FFScreenReady, FFScreenForeground, FFScreenUnderScenarios
} FFScreenPhase;

static inline FFScreenPhase FFScreenInspect(FFMenuReader read,void *ctx,intptr_t slide,
                                             const FFScreenProfile *profile,int expectedTop) {
    const FFScreenProfile main={FFScreenMain,0x1017f2020,0x1017f21a8,"EXT_MAIN_MENU_PANEL"};
    const FFScreenProfile scenarios={FFScreenScenarios,0x101882490,0x101882618,"EXT_SCENARIOS_PANEL"};
    if(!read || !profile || profile->id<0 || profile->id>=FFScreenCapacity ||
       profile->id==main.id || profile->id==scenarios.id || !profile->element ||
       !*profile->element || strlen(profile->element)>=31 || !profile->typeinfo || !profile->vptr ||
       profile->vptr==main.vptr || profile->vptr==scenarios.vptr ||
       !strcmp(profile->element,main.element) || !strcmp(profile->element,scenarios.element))
        return FFScreenUnavailable;
    const FFScreenProfile *top=expectedTop==main.id?&main:
        expectedTop==scenarios.id?&scenarios:expectedTop==profile->id?profile:NULL;
    if(!top) return FFScreenUnavailable;
    const int32_t route[]={main.id,profile->id,scenarios.id};
    size_t depth=top==&main?1:top==profile?2:3;
    FFScreenTopSnapshot previous={0};
    FFScreenRegistrySnapshot priorRegistry={0};
    for(int pass=0;pass<2;pass++) {
        FFScreenTopSnapshot sample;
        FFScreenRegistrySnapshot registry;
        int32_t stack[3];
        int owner=-1;
        unsigned char opened=0;
        if(!FFScreenTop(read,ctx,slide,top,&sample) || sample.depth!=depth ||
           !read(ctx,sample.stack,stack,depth*4) || memcmp(stack,route,depth*4) ||
           !FFScreenRegistry(read,ctx,slide,sample.controller,depth==1?sample.panel:0,
                             profile->element,&registry,&owner) ||
           owner!=profile->id || !registry.panel ||
           !FFMenuType(read,ctx,registry.panel,slide,profile->vptr,profile->typeinfo) ||
           !read(ctx,registry.panel+0x30,&opened,1) || opened!=(depth>1) ||
           sample.root!=(depth==1?registry.main:depth==2?registry.target:registry.scenarios) ||
           (depth==2 && sample.panel!=registry.panel) ||
           (pass && (memcmp(&sample,&previous,sizeof sample) ||
                     memcmp(&registry,&priorRegistry,sizeof registry)))) return FFScreenUnavailable;
        previous=sample;
        priorRegistry=registry;
    }
    return depth==1?FFScreenReady:depth==2?FFScreenForeground:FFScreenUnderScenarios;
}

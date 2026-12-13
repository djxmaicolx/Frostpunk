 
#ifndef FF_SCENE_GATE_H
#define FF_SCENE_GATE_H
#include "MenuGate.h"

typedef enum { FFHidden, FFMainMenu, FFPauseMenu, FFCity } FFScene;
enum { FFResources=54, FFConfirmation=81, FFPause=83, FFLastMenu=86 };

static int FFPanelOpen(FFMenuReader read,void *ctx,uintptr_t panel,int32_t expected)
{
    if (!panel) return 0;
    int32_t id=0; uint8_t open=0;
    if (panel>UINTPTR_MAX-0xcc || !read(ctx,panel+0x30,&open,1) || open>1 ||
        (open && (!read(ctx,panel+0xc8,&id,4) || id!=expected))) return -1;
    return open;
}

 


static bool FFCityControl(FFMenuReader read,void *ctx,intptr_t slide,uintptr_t controller)
{
    uintptr_t input=0,cinematics=0;
    int32_t hidden=-1,mode=-1,disabled=-1;
    uint8_t playing=1;
    return read(ctx,controller+0x840,&hidden,4) && hidden==0 &&
        read(ctx,FFMenuAddress(0x102dc9600,slide),&input,8) &&
        FFMenuType(read,ctx,input,slide,0x1018e9448,0x1018e95c8) &&
        read(ctx,input+0xa8,&mode,4) && mode==0 &&
        read(ctx,input+0x6c0,&disabled,4) && disabled==0 &&
        read(ctx,FFMenuAddress(0x102dc8f60,slide),&cinematics,8) &&
        FFMenuType(read,ctx,cinematics,slide,0x1018e0360,0x1018e0480) &&
        read(ctx,cinematics+0x4c,&playing,1) && playing==0;
}

static FFScene FFSceneRead(FFMenuReader read,void *ctx,intptr_t slide,uintptr_t renderer)
{
    uint8_t loading=0;
    if (!renderer || !read(ctx,renderer+0x99d,&loading,1) || loading) return FFHidden;
    FFMenuSnapshot menu;
    if (!FFMenuReadSnapshot(read,ctx,slide,&menu)) return FFMainMenu;

    uintptr_t game=FFMenuAddress(0x102dbcc60,slide), controller=0, state=0, check=0;
    unsigned char states[44],again[44]; int32_t index=-1,phase=-1;
    if (!game || !read(ctx,FFMenuAddress(0x10174fbc8,slide),&check,8) || check!=game ||
        !FFMenuType(read,ctx,game,slide,0x101808b28,0x101808ae0) ||
        !read(ctx,game+0x410,states,sizeof(states))) return FFHidden;
    memcpy(&index,states+40,4);
    if (index<0 || index>=5) return FFHidden;
    memcpy(&state,states+8*index,8);
    if (!FFMenuType(read,ctx,state,slide,0x1017cf188,0x1017cf228) ||
        !read(ctx,state+0x50,&phase,4) || phase!=3 ||
        !read(ctx,state+0x18,&controller,8) ||
        !FFMenuType(read,ctx,controller,slide,0x101815bd0,0x101815d78)) return FFHidden;

    uintptr_t panels[FFLastMenu+1], stack=0; int32_t count=0,top=-1;
    if (!read(ctx,controller+0x70,panels,sizeof(panels)) ||
        !read(ctx,controller+0x3c8,&stack,8) || !read(ctx,controller+0x3d0,&count,4) ||
        count<0 || count>128 || (count && (!stack || stack>UINTPTR_MAX-512 ||
        !read(ctx,stack+4*(count-1),&top,4) || top<0 || top>99))) return FFHidden;
     
    const int32_t blockers[]={3,16,18,20,22,24,29,38,39,40,41,42,43,44,49,60,78,
                              FFConfirmation,82,84,85,86};
    for (unsigned i=0;i<sizeof(blockers)/sizeof(*blockers);++i) {
        int32_t id=blockers[i];
        if (top==id || FFPanelOpen(read,ctx,panels[id],id)!=0) return FFHidden;
    }
    int pause=FFPanelOpen(read,ctx,panels[FFPause],FFPause);
    FFScene result=FFHidden;
    if (pause==1 && top==FFPause) result=FFPauseMenu;
    if (pause==0 && top!=FFPause && FFPanelOpen(read,ctx,panels[FFResources],FFResources)==1 &&
        FFCityControl(read,ctx,slide,controller))
        result=FFCity;
    int32_t current=0;
    if (!read(ctx,game+0x410,again,sizeof(again)) || memcmp(states,again,sizeof(states)) ||
        !read(ctx,state+0x50,&phase,4) || phase!=3 ||
        !read(ctx,state+0x18,&check,8) || check!=controller ||
        !read(ctx,controller+0x3c8,&check,8) || check!=stack ||
        !read(ctx,controller+0x3d0,&current,4) || current!=count ||
        (count && (!read(ctx,stack+4*(count-1),&current,4) || current!=top)) ||
        !read(ctx,renderer+0x99d,&loading,1) || loading) return FFHidden;
    return result;
}
#endif

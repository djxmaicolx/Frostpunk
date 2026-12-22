#pragma once
#include "CityProbe.h"

/* Identidad macOS de tests/profile.py. El lector solo copia valores, sin
 * llamar al motor ni retener objetos del juego de un fotograma al siguiente. */
static bool MPProbeProfile(void) {
    return services->verifyCode(0x100633c48,52,"9a5068af0c7e520111e0c87f84f6223183f46d91d6e2309083917b5ea284ea98") &&
           services->verifyCode(0x1004c79ec,583,"961c4f5167c8127d0d222956be65b0839e77170f7c879082b03938c2126c6741") &&
           services->verifyCode(0x100631750,70,"11768c2dd3758924a7ae5a1ed5693259c3eb7e6a0809bd497b6ba21a7642487c") &&
           services->verifyCode(0x100633158,48,"9345c0a472e0736e353b6982ed10a69cfec417a4386f8826e067beeb1662de6f") &&
           services->verifyCode(0x1005ec950,13,"0536cadccbe9da475e1a3b88851fe14210f8442722bfbfc2980cdc542be0d962");
}
static bool MPProbeSystem(uintptr_t slot,uintptr_t vptr,uintptr_t type,uintptr_t *out) {
    uintptr_t address=FFMenuAddress(slot,services->slide);
    return address && services->read(address,out,8) && *out<=UINTPTR_MAX-0x2300 &&
        FFMenuType(MPRead,NULL,*out,services->slide,vptr,type);
}
static bool MPReadPlane(MPCamera *plane) {
    uintptr_t system=0,camera=0,again=0;
    float view[16],projection[16];
    return MPProbeSystem(0x102dbbac8,0x1017d8308,0x1017d8428,&system) &&
        services->read(system+0xa8,&camera,8) && camera && !(camera&15) && camera<=UINTPTR_MAX-0x150 &&
        services->read(camera+0x50,view,sizeof view) &&
        services->read(camera+0x110,projection,sizeof projection) &&
        services->read(system+0xa8,&again,8) && again==camera &&
        MPPlane(plane,view,projection);
}
static bool MPTemplateID(uintptr_t tpl,uint8_t guid[16]) {
    return tpl && tpl<=UINTPTR_MAX-0x55 &&
        FFMenuType(MPRead,NULL,tpl,services->slide,0x10187cfb8,0x10187d1b8) &&
        services->read(tpl+0x45,guid,16);
}
/* Una clase desconocida no borra el resto del plano. Para replicar se
 * exige además plantilla, posición y orientación válidas. */
static int MPReadBuildings(MPPoint *out,MPBlueprint *items,unsigned *used,unsigned *completed) {
    uintptr_t system=0,array=0,again=0,entities[MPMapLimit];
    int count=0,check=0;
    if(!MPProbeSystem(0x102dbfd28,0x101835070,0x1018351c8,&system) ||
       !services->read(system+0x22d8,&array,8) || !services->read(system+0x22e0,&count,4) ||
       count<0 || count>MPMapLimit || (count && (!array || array>UINTPTR_MAX-sizeof entities ||
       !services->read(array,entities,8*count)))) return -1;
    // GetConstructedBuildings y GetNotConstructedBuildings dividen el
    // mismo vector. Contar solo entradas identificadas antes del corte.
    int first=-1,last=-1;
    if(!services->read(system+0x22f4,&first,4) || first< -1 || first>count) return -1;
    int points=0;
    *completed=0;
    *used=0;
    for(int i=0;i<count;i++) {
        float pos[3],dir[3];
        uintptr_t ent=entities[i],tpl=0;
        if(!ent || ent>UINTPTR_MAX-0x150 ||
           !(FFMenuType(MPRead,NULL,ent,services->slide,0x10182cf38,0x10182d178) ||
             FFMenuType(MPRead,NULL,ent,services->slide,0x101915bc8,0x101915e08)) ||
           !services->read(ent+0x140,pos,sizeof pos) || !MPValidPoint(pos[0],pos[2])) continue;
        out[points++]=(MPPoint){pos[0],pos[2]};
        MPBlueprint b={.x=pos[0],.y=pos[1],.z=pos[2]};
        if(!services->read(ent+0x28,&tpl,8) || !MPTemplateID(tpl,b.guid) ||
           !services->read(ent+0x130,dir,sizeof dir) || fabsf(hypotf(dir[0],dir[2])-1)>.05f) continue;
        b.yaw=atan2f(dir[0],dir[2])*(180.f/M_PI);
        if(MPValidItem(b)) {
            items[(*used)++]=b;
            if(first<0 || i<first) ++*completed;
        }
    }
    if(!services->read(system+0x22f4,&last,4) || first!=last ||
       !services->read(system+0x22d8,&again,8) || array!=again ||
       !services->read(system+0x22e0,&check,4) || count!=check) return -1;
    return points;
}
static bool MPSendBuildings(MPNode *node,const MPPoint *points,unsigned count) {
    MPMapPacket packet={.source=node->room.token,.destination=node->room.peerToken,.total=count};
    do {
        unsigned n=packet.total-packet.first;
        if(n>MPChunk) n=MPChunk;
        memset(packet.points,0,sizeof packet.points);
        memcpy(packet.points,points+packet.first,n*sizeof(MPPoint));
        if(!MPSend(&node->link,&node->session,MPMapChunk,&packet,sizeof packet)) return false;
        packet.first+=n;
    } while(packet.first<packet.total);
    return true;
}

#pragma once
#include "CityProbe.h"

/* Identidad de la plantilla y transformación de mundo. Nunca punteros,
 * precios, banderas de creación ni instrucciones genéricas del motor. */
typedef struct { uint8_t guid[16]; float x,y,z,yaw; } MPBlueprint;
typedef struct {
    uint64_t source,destination,permit;
    uint32_t serial,result;
    MPBlueprint item;
} MPBuild;
_Static_assert(sizeof(MPBuild)==64,"construction v1");
enum { MPOrder, MPPlaced, MPDenied, MPLimit=16, MPWorkWindow=120 };
typedef struct {
    MPBlueprint known[MPMapLimit];
    // Un recibo de colocación y un final de obra son hechos distintos.
    struct MPWatch {
        MPBuild order;
        bool localDone,remoteDone;
    } sentSites[MPLimit],receivedSites[MPLimit];
    uint64_t reportsFrom;
    unsigned building,awaitingPeer;
    double completedUntil;
    // Solo altas locales nunca enviadas. Se vuelven a validar al recuperar el HUD remoto.
    struct MPDeferred { MPBlueprint item; double since; } deferred[MPLimit];
    unsigned pending;
    MPBuild queue[MPLimit],sent[MPLimit];
    double expires[MPLimit],deadline[MPLimit];
    unsigned count,waiting,points;
    uint32_t incoming,outgoing,confirmed;
    // Estado de presentación local. No forma parte de MPBuild ni del protocolo.
    uint32_t unverifiedSent,unverifiedReceived;
    double nextStockCheck;

    uint64_t permit,previous;
    double rotate;
    bool initialized,readable,diverged,ended;
} MPWorks;
static inline bool MPValidItem(MPBlueprint b) {
    return memcmp(b.guid,(uint8_t[16]){0},16) && MPValidPoint(b.x,b.z) &&
        fabsf(b.x)<=1000 && fabsf(b.z)<=1000 && fabsf(b.y)<=100 && fabsf(b.yaw)<=180.01f;
}
static inline bool MPContains(const MPBlueprint *list,unsigned count,MPBlueprint b) {
    for(unsigned i=0;i<count;i++)
        if(fabsf(list[i].x-b.x)<.1f && fabsf(list[i].z-b.z)<.1f &&
           fabsf(list[i].y-b.y)<.2f && !memcmp(list[i].guid,b.guid,16)) return true;
    return false;
}
static inline bool MPFinishReport(MPWorks *w,const MPRoom *r,MPBuild b) {
    if(!MPProbeReady(r,b.source,b.destination) || !b.serial || b.serial>w->confirmed ||
       b.result!=MPPlaced || !b.permit || !MPValidItem(b.item)) return false;
    struct MPWatch *site=&w->sentSites[b.serial%MPLimit];
    if(site->order.serial!=b.serial) return true; // Ya salió de la ventana.
    if(site->order.permit!=b.permit || memcmp(&site->order.item,&b.item,sizeof b.item)) return false;
    if(!site->remoteDone) fprintf(stderr,"[FFMP] BUILD_PEER_FINISHED id=%u\n",b.serial);
    site->remoteDone=true;
    return true;
}
static inline bool MPReceiveBuild(MPWorks *w,const MPRoom *r,MPBuild b,double now) {
    if(!MPProbeReady(r,b.source,b.destination) || !b.serial || !b.permit ||
       b.result>MPDenied || !MPValidItem(b.item)) return false;
    if(b.result) {
        unsigned i=b.serial%MPLimit;
        MPBuild *pending=&w->sent[i];
        if(b.serial!=w->confirmed+1 || b.serial!=pending->serial || pending->permit!=b.permit ||
           memcmp(&pending->item,&b.item,sizeof b.item)) return false;
        w->confirmed=b.serial;
        fprintf(stderr,"[FrostMultiplayer] BUILD_ACK id=%u result=%u elapsed_ms=%.0f\n",
                b.serial,b.result,(now+6-w->deadline[i])*1000);
        if(b.result!=MPPlaced) {
            w->diverged=true;
            w->unverifiedSent++;
        }
        else if(now>w->deadline[i]) fprintf(stderr,"[FFMP] BUILD_ACK_RECOVERED id=%u\n",b.serial);
        if(b.result==MPPlaced) w->sentSites[i]=(struct MPWatch){.order=*pending};
        return true;
    }
    if(b.serial!=w->incoming+1 || w->waiting>=MPLimit) return false;
    w->incoming=b.serial;
    // Reservar el permiso al recibir la orden, nunca al descongelar una cola antigua.
    bool authorized=(b.permit==w->permit && now<=w->rotate+2) ||
                    (b.permit==w->previous && now<=w->rotate);
    w->expires[w->waiting]=authorized?now+MPWorkWindow:0;
    w->queue[w->waiting++]=b;
    return true;
}
static inline void MPRevoke(MPWorks *w) {
    w->permit=w->previous=0; w->rotate=0;
}
static inline void MPRenew(MPWorks *w,double now) {
    if(now<w->rotate) return;
    w->previous=now<w->rotate+2?w->permit:0;
    w->permit=MPNonce(); w->rotate=now+2;
}

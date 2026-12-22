#pragma once
#include <math.h>
#include "Room.h"

/* Prototipo de observación. Nunca representa una orden de juego. */
typedef struct { float x,z; } MPPoint;
typedef struct {
    uint64_t source, destination;
    MPPoint point;
    uint32_t visible, signal;
    int32_t amounts[6];
    uint64_t permit;
    uint32_t paused, speed;
    uint64_t buildPermit;
} MPProbe;
enum { MPMapLimit=512, MPChunk=24 };
typedef struct {
    uint64_t source, destination;
    uint32_t total, first;
    MPPoint points[MPChunk];
} MPMapPacket;
_Static_assert(sizeof(MPProbe)==80 && sizeof(MPMapPacket)==216,"city probe v1");

typedef struct {
    MPProbe remote;
    uint64_t pauseRequest;
    double received, signaled, mapped;
    MPPoint pin;
    MPPoint buildings[MPMapLimit], pending[MPMapLimit];
    uint32_t count, used, expected;
    bool available,held;
} MPObservation;

static inline bool MPValidPoint(float x,float z) {
    return isfinite(x) && isfinite(z) && fabsf(x)<=10000 && fabsf(z)<=10000;
}
static inline bool MPProbeReady(const MPRoom *r,uint64_t src,uint64_t dst) {
    return r->probe && r->phase==Arrived && r->peerPhase==Arrived &&
           r->peerToken && src==r->peerToken && dst==r->token;
}
static inline bool MPObserve(MPObservation *o,const MPRoom *r,MPProbe p,double now) {
    if(!MPProbeReady(r,p.source,p.destination) || p.visible>1 || p.signal>p.visible ||
       p.speed>3 || p.paused>1 || (r->host && (p.paused || p.speed)) || (p.paused && p.permit) ||
       !MPValidPoint(p.point.x,p.point.z)) return false;
    for(int i=0;i<6;i++) if(p.amounts[i]<-1 || (r->host && p.amounts[i])) return false;
    if(r->host && p.permit) o->pauseRequest=p.permit;
    if(o->held) fprintf(stderr,"[FFMP] PEER_CITY_RESUMED\n");
    o->held=false;
    o->remote=p;
    o->received=now;
    if(p.signal) { o->signaled=now; o->pin=p.point; }
    return true;
}
static inline bool MPMapReceive(MPObservation *o,const MPRoom *r,MPMapPacket p,double now) {
    if(r->host || !MPProbeReady(r,p.source,p.destination) || p.total>MPMapLimit ||
       (p.first && (p.first>=p.total || p.first!=o->used || p.total!=o->expected))) return false;
    if(!p.first) { o->used=0; o->expected=p.total; }
    unsigned n=p.total-p.first;
    if(n>MPChunk) n=MPChunk;
    for(unsigned i=0;i<n;i++) if(!MPValidPoint(p.points[i].x,p.points[i].z)) return false;
    memcpy(o->pending+p.first,p.points,n*sizeof(MPPoint));
    o->used+=n;
    if(o->used==p.total) {
        memcpy(o->buildings,o->pending,p.total*sizeof(MPPoint));
        o->count=p.total; o->mapped=now; o->available=true; o->used=0;
    }
    return true;
}

/* Proyección sobre el plano de la ciudad y=0. Matrices por filas,
 * vector a la izquierda. AppKit usa aquí una vista con origen arriba. */
typedef struct { double xx,xz,xc,yx,yz,yc,wx,wz,wc; } MPCamera;
static inline bool MPPlane(MPCamera *c,const float view[16],const float projection[16]) {
    double h[9];
    const int axis[]={0,1,3},basis[]={0,2,3};
    for(int i=0;i<3;i++) for(int j=0;j<3;j++) {
        double v=0;
        for(int k=0;k<4;k++) v+=(double)view[4*basis[j]+k]*projection[4*k+axis[i]];
        if(!isfinite(v)) return false;
        h[3*i+j]=v;
    }
    *c=(MPCamera){h[0],h[1],h[2],h[3],h[4],h[5],h[6],h[7],h[8]};
    return true;
}
static inline bool MPToScreen(MPCamera c,float x,float z,double *u,double *v) {
    double w=c.wx*x+c.wz*z+c.wc;
    if(!MPValidPoint(x,z) || !isfinite(w) || w<=1e-6) return false;
    *u=(1+(c.xx*x+c.xz*z+c.xc)/w)*.5;
    *v=(1-(c.yx*x+c.yz*z+c.yc)/w)*.5;
    return *u>=0 && *u<=1 && *v>=0 && *v<=1;
}
/* Cuando el compañero apunta fuera de nuestra vista, mostrar su dirección
 * en el borde. Nunca alterar las coordenadas enviadas ni mover la cámara. */
static inline bool MPProjectPointer(MPCamera c,MPPoint p,double *u,double *v,bool *edge) {
    *edge=false;
    if(MPToScreen(c,p.x,p.z,u,v)) return true;
    if(!MPValidPoint(p.x,p.z) || c.wx*p.x+c.wz*p.z+c.wc<=1e-6 ||
       !isfinite(*u) || !isfinite(*v)) return false;
    double x=*u-.5,y=*v-.5,d=fmax(fabs(x),fabs(y));
    if(!isfinite(d) || d<=.5) return false;
    *u=.5+.46*x/d; *v=.5+.46*y/d;
    *edge=true; return true;
}
static inline bool MPToGround(MPCamera c,double u,double v,float *x,float *z) {
    if(!(u>=0 && u<=1 && v>=0 && v<=1)) return false;
    double a=2*u-1,b=1-2*v;
    double m=c.xx-a*c.wx,n=c.xz-a*c.wz,p=a*c.wc-c.xc;
    double s=c.yx-b*c.wx,t=c.yz-b*c.wz,q=b*c.wc-c.yc;
    double det=m*t-n*s;
    if(!isfinite(det) || fabs(det)<1e-10) return false;
    float gx=(p*t-n*q)/det,gz=(m*q-p*s)/det;
    if(!MPValidPoint(gx,gz) || c.wx*gx+c.wz*gz+c.wc<=1e-6) return false;
    *x=gx; *z=gz;
    return true;
}

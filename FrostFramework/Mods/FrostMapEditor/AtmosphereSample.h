#pragma once
#include "Liquid.h"
#include <stdio.h>
#include <math.h>

/* Comparar las plantillas y los factores que realmente quedan activos una vez
 * terminada la transición. La única entrada en ciudad se limita a la lectura
 * de dos muestras tras usar el editor, sin invocar funciones de simulación. */
typedef struct {
    unsigned count,weights;
    uint8_t ids[8][16];
    float factors[7];
} MEAtmosphereSample;

static inline bool MEAtmosphereRead(const FFModHostV1 *h,MEAtmosphereSample *snapshot) {
    if(!h || !h->read || !h->guard || !h->resolve || !snapshot || h->guard(NO)) return false;
    uintptr_t m=(uintptr_t)h->resolve("gSceneParametersManager",0x102dcabd0);
    uint8_t initialized=0;
    uintptr_t ids=0,factors=0,after=0;
    unsigned count=0,n=0;
    MEAtmosphereSample out={0};
    if(!m || m>UINTPTR_MAX-0x119 || !h->read(m+0x118,&initialized,1) || initialized!=1 ||
       !h->read(m+0x40,&count,4) || count==0 || count>8 || !h->read(m+0x38,&ids,8) ||
       !ids || ids>UINTPTR_MAX-count*16 || !h->read(ids,out.ids,count*16) ||
       !h->read(m+0xe8,&n,4) || n>7) return false;
    if(n && (!h->read(m+0xe0,&factors,8) || !factors || factors>UINTPTR_MAX-n*4 ||
             !h->read(factors,out.factors,n*4) || !h->read(m+0xe0,&after,8) || after!=factors)) return false;
    for(unsigned i=0;i<n;++i)
        if(!isfinite(out.factors[i]) || out.factors[i]<0 || out.factors[i]>1) return false;
    unsigned check;
    if(!h->read(m+0x40,&check,4) || check!=count || !h->read(m+0xe8,&check,4) || check!=n ||
       !h->read(m+0x38,&after,8) || after!=ids || h->guard(NO)) return false;
    out.count=count;
    out.weights=n;
    *snapshot=out;
    return true;
}

static inline void MEAtmosphereReport(const FFModHostV1 *h,bool city) {
    MEAtmosphereSample sample;
    if(!MEAtmosphereRead(h,&sample)) return;
    char ids[8*9+1]={0},factors[7*9+1]={0};
    for(unsigned i=0;i<sample.count;i++) {
        const uint8_t *p=sample.ids[i];
        snprintf(ids+9*i,10,"%02x%02x%02x%02x%s",p[0],p[1],p[2],p[3],i+1==sample.count?"":",");
    }
    for(unsigned i=0;i<sample.weights;i++)
        snprintf(factors+9*i,10,"%.6f%s",fabsf(sample.factors[i]),i+1==sample.weights?"":",");
    fprintf(stderr,"[FFME] FSE_SAMPLE mode=%s templates=%s factors=%s\n",city?"city":"editor",ids,factors);
}

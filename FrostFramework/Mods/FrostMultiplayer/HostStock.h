#pragma once
#include "Construction.h"

// Una ciudad v6. Una respuesta solo tiene valor para una consulta local viva.
// Ni el cursor ni los paquetes de comercio autorizan cambios en el inventario.
typedef struct { uint64_t source,destination,nonce; } MPStockQuery;
typedef struct { MPStockQuery key; int32_t amount[6]; } MPStockAnswer;
typedef struct { MPStockQuery key; uint32_t status,remaining; } MPStockReceipt;
_Static_assert(sizeof(MPStockQuery)==24 && sizeof(MPStockAnswer)==48 &&
               sizeof(MPStockReceipt)==32,"host stock v1");
enum { StockEqual=1,StockProgress,StockBlocked,StockUncertain };
typedef struct {
    uint64_t nonce, awaitingReceipt;
    double since,next,lastReceipt;
    int32_t target[6];
    unsigned cursor,status;
    bool ready,uncertain;
} MPHostStock;

static inline void MPStockSuspend(MPHostStock *p) {
    p->nonce=p->awaitingReceipt=0;
    p->ready=false;
    // La interfaz conserva brevemente el último recibo al abrir MP. No reutilizar su saldo.
}
static inline bool MPStockFresh(const MPHostStock *p,double now) {
    return p->nonce && now>=p->since && now-p->since<2;
}
static inline bool MPStockReceive(MPHostStock *p,const MPRoom *r,const MPMessage *m,double now,bool holding) {
    MPStockQuery k;
    memcpy(&k,m->data,sizeof k);
    if(!k.nonce || !r->token || !MPProbeReady(r,k.source,k.destination)) return false;
    switch(m->header.type) {
        case MPStockAsk:
            if(!r->host) return false;
            if(!holding && now>=p->next) {
                p->nonce=k.nonce; p->since=now; p->next=now+.2; p->ready=false;
            }
            return true;
        case MPStockState: {
            if(r->host) return false;
            if(holding || !MPStockFresh(p,now) || p->nonce!=k.nonce || p->ready) return true;
            MPStockAnswer a;
            memcpy(&a,m->data,sizeof a);
            for(unsigned i=0;i<6;i++) if(a.amount[i]<-1 || a.amount[i]>1000000) return false;
            memcpy(p->target,a.amount,sizeof p->target);
            p->ready=true;
            return true;
        }
        case MPStockAck: {
            if(!r->host) return false;
            MPStockReceipt a;
            memcpy(&a,m->data,sizeof a);
            if(a.status<StockEqual || a.status>StockUncertain || a.remaining>6 ||
               (a.status==StockEqual && a.remaining)) return false;
            if(!holding && p->awaitingReceipt==k.nonce) {
                p->lastReceipt=now; p->awaitingReceipt=0;
                if(p->status!=a.status || a.status==StockProgress)
                    fprintf(stderr,"[FFMP] HOST_STOCK_ACK id=%llu status=%u remaining=%u\n",
                        (unsigned long long)k.nonce,a.status,a.remaining);
                p->status=a.status;
            }
            return true;
        }
        default: return false;
    }
}

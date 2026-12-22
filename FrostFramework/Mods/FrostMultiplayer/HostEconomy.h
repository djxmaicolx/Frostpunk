#pragma once
#include "Economy.h"
#include "Session.h"

// El saldo del host sustituye al objetivo anterior. Nunca acumular diferencias.
// Cada respuesta admite como máximo una llamada, siempre desde la vista de ciudad.
static unsigned MPStockDifferences(const int32_t *target,const MPStock *stock) {
    unsigned n=0;
    for(int i=0;i<6;i++) if(target[i]!=stock->stock[i]) n++;
    return n;
}
static unsigned MPReconcileStock(MPNode *node,const FFTrainerSnapshot *anchor,MPStock *stock,uint64_t id) {
    MPHostStock *p=&node->mirror;
    if(node->room.host || !node->room.probe || node->readOnly || node->holding ||
       node->works.ended || !node->session.connected || !services->inCity()) return StockBlocked;
    if(p->uncertain) return StockUncertain;
    FFTrainerSnapshot before;
    if(MPSnapshot(&before,YES) || !MPSameCity(anchor,&before)) return StockBlocked;
    *stock=MPExport(&before);
    if(!MPStockDifferences(p->target,stock)) return StockEqual;
    for(unsigned offset=0;offset<6;offset++) {
        unsigned i=(p->cursor+offset)%6;
        int target=p->target[i], current=stock->stock[i];
        if(current<0 || current>FFMaximumAmount || target<0 || target>FFMaximumAmount ||
           current==target || (target>current && before.capacity[i]>0 && target>before.capacity[i])) continue;
        int delta=target-current;
        delta=delta>FFStep?FFStep:delta< -FFStep?-FFStep:delta;
        p->cursor=(i+1)%6;
        int result=MPApplyVerified(before,i,delta,true,stock);
        // Una llamada con efecto desconocido nunca se compensa ni se repite a ciegas.
        if(result==MPUnknown) p->uncertain=true;
        fprintf(stderr,"[FFMP] HOST_STOCK_APPLY id=%llu resource=%u before=%d target=%d delta=%d verified=%d after=%d\n",
            (unsigned long long)id,i,current,target,delta,result==delta,p->uncertain?-1:stock->stock[i]);
        if(p->uncertain) return StockUncertain;
        if(!result) return StockBlocked;
        return MPStockDifferences(p->target,stock)?StockProgress:StockEqual;
    }
    return StockBlocked;
}
static bool MPHostEconomyTick(MPNode *node,const FFTrainerSnapshot *anchor,MPStock *stock,
                              double now,bool scanned,bool active) {
    MPRoom *r=&node->room;
    MPHostStock *p=&node->mirror;
    MPWorks *w=&node->works;
    MPSession *s=&node->session;
    MPLink *link=&node->link;
    MPObservation *o=&node->observation;
    if(!s->connected || !r->token || !MPProbeReady(r,r->peerToken,r->token) ||
       !active || node->holding || o->held || !o->received || now<o->received || now-o->received>=1 ||
       link->stalled || w->ended || !w->initialized || !w->readable ||
       w->pending || w->waiting || w->outgoing!=w->confirmed) {
        MPStockSuspend(p);
        return true;
    }
    if(!MPStockFresh(p,now)) { p->nonce=0; p->ready=false; }
    if(r->host) {
        if(!p->ready) return true;
        MPStockAnswer a={.key={r->token,r->peerToken,p->nonce}};
        for(unsigned i=0;i<6;i++) {
            int value=stock->stock[i];
            a.amount[i]=value>=0 && value<=FFMaximumAmount?value:-1;
        }
        p->awaitingReceipt=p->nonce;
        p->nonce=0; p->ready=false;
        return MPSend(link,s,MPStockState,&a,sizeof a);
    }
    if(p->ready && scanned) {
        // Consumir antes de entrar al motor, incluso si cambia la escena o falla el recibo.
        uint64_t id=p->nonce;
        p->nonce=0; p->ready=false;
        p->status=MPReconcileStock(node,anchor,stock,id);
        p->lastReceipt=now;
        MPStockReceipt a={{r->token,r->peerToken,id},p->status,MPStockDifferences(p->target,stock)};
        if(!MPSend(link,s,MPStockAck,&a,sizeof a)) return false;
    }
    if(!p->nonce && now>=p->next) {
        p->nonce=MPNonce(); p->since=now; p->next=now+.5;
        MPStockQuery q={r->token,r->peerToken,p->nonce};
        return MPSend(link,s,MPStockAsk,&q,sizeof q);
    }
    return true;
}

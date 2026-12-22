#pragma once
#include "Transport.h"
#include "HostStock.h"

/* Sin acceso al juego desde el transporte. Solo el adaptador de la ciudad puede
 * resolver cambios de inventario y confirmar el resultado mediante relectura. */
enum { MPUnknown=INT32_MIN };
typedef int32_t (*MPApply)(void *,int,int);
typedef struct {
    MPSession session;
    MPLink link;
    MPRoom room;
    MPObservation observation;
    MPWorks works;
    MPHostStock mirror;
    bool readOnly,holding;
    MPApply apply;
    void *context;
    char player[64];
    /* Se conservan todos los mensajes del lote de un tick, incluso si llegan juntos. */
    char inbox[16][MPTextLimit+1];
    unsigned count;
    const char *event;
} MPNode;

static bool MPGreet(MPNode *node,bool ack,const MPGreeting *hello) {
    MPSession *s=&node->session;
    MPGreeting g={.started=s->started};
    snprintf(g.name,sizeof g.name,"%s",node->player[0]?node->player:"Mac");
    if(node->link.mode==MPP2P) {
        if(ack) memcpy(g.city,hello->city,sizeof g.city);
        else snprintf(g.city,sizeof g.city,"Mac-%016llx",(unsigned long long)s->challenge);
    } else snprintf(g.city,sizeof g.city,"%s","Frostpunk");
    // Extensión optativa de Hello. El ACK de Steam sigue devolviendo
    // los 64 bytes exactos del reto, incluso con un cliente anterior.
    if(!ack && node->room.probe) memcpy(g.city+56,"FFWORK1",8);
    return MPSend(&node->link,s,ack?MPAck:MPHello,&g,sizeof g);
}
static bool MPSendResult(MPNode *node,MPTrade result) {
    return MPSend(&node->link,&node->session,MPResult,&result,sizeof result);
}
static bool MPDecide(MPNode *node,bool accept,double now) {
    MPSession *s=&node->session;
    MPTrade t=s->offer;
    if(!t.id) return false;
    s->offer=(MPTrade){0};
    int a=0;
    if(accept && !node->room.probe && !node->readOnly && node->apply && now<s->offerUntil && now<s->deadline)
        a=node->apply(node->context,t.kind,t.amount);
    if(a<0 || a>t.amount) { node->event="UNKNOWN"; return false; }
    s->cached=(MPTrade){t.id,a==t.amount?1:-1,a};
    node->event=!a?"REJECTED":a==t.amount?"RECEIVED":"PARTIAL";
    return MPSendResult(node,s->cached);
}
static bool MPPay(MPNode *node,int kind,int amount,double now) {
    MPSession *s=&node->session;
    MPTrade t={s->nextID+1,kind,amount};
    if(node->room.probe || !s->connected || !MPTradeValid(t) || s->offer.id || s->outgoing.id ||
       node->readOnly || !node->apply || now>=s->deadline || !s->hasStock || now-s->lastCity>5 ||
       s->stock.stock[kind]<0) { node->event="UNAVAILABLE"; return true; }
    int a=node->apply(node->context,kind,-amount);
    if(a!= -amount) {
        if(a>0 || a< -amount || (a<0 && node->apply(node->context,kind,-a)!=-a)) {
            node->event="UNKNOWN"; return false;
        }
        node->event="NO_DEBIT"; return true;
    }
    s->outgoing=t; s->nextID=t.id; s->replyUntil=now+10;
    node->event="SENDING";
    /* Fallo local antes de encolar cualquier byte, sin entrega posible. */
    if(!MPSend(&node->link,s,MPRequest,&t,sizeof t)) {
        s->outgoing=(MPTrade){0};
        node->event=node->apply(node->context,kind,amount)==amount?"REFUNDED":"UNKNOWN";
        return false;
    }
    return true;
}
static bool MPReceive(MPNode *node,const MPMessage *m,double now) {
    MPSession *s=&node->session;
    MPHeader h=m->header;
    if(h.type==MPHello || h.type==MPAck) {
        MPGreeting g;
        memcpy(&g,m->data,sizeof g);
        if(h.type==MPHello && node->room.probe && !memcmp(g.city+56,"FFWORK1",8))
            node->works.reportsFrom=g.started;
        /* Steam conserva colas entre conexiones. Exigir un eco fresco. */
        if(node->link.mode==MPP2P) {
            if(h.type==MPHello) return MPGreet(node,true,&g);
            char expected[64]={0};
            snprintf(expected,sizeof expected,"Mac-%016llx",(unsigned long long)s->challenge);
            if(node->room.probe) memcpy(expected+56,"FFWORK1",8);
            if(memcmp(expected,g.city,sizeof expected)) return true;
        }
        s->peer=h.sender; s->remoteStart=g.started;
        memcpy(s->name,g.name,sizeof g.name);
        if(h.type==MPHello && !MPGreet(node,true,&g)) return false;
        if(!s->connected) node->event="CONNECTED";
        s->connected=true;
    }
    s->deadline=now+(node->room.phase>=Countdown && (node->room.phase<Arrived || node->room.peerPhase<Arrived)?300:node->room.probe && node->room.phase==Arrived?45:15);
    s->last=h.sequence;
    if(node->room.probe && (h.type==MPRequest || h.type==MPResult || h.type==MPCity)) return false;
    switch(h.type) {
        case MPPulse: {
            uint64_t stamp;
            memcpy(&stamp,m->data,sizeof stamp);
            // Los clientes anteriores ignoran el contenido del latido.
            if((stamp>>63) && node->room.probe && node->room.phase==Arrived) {
                MPObservation *o=&node->observation;
                if(!o->held) fprintf(stderr,"[FFMP] PEER_CITY_HIDDEN\n");
                o->held=true; o->received=0; o->remote=(MPProbe){0};
                o->pauseRequest=0; o->signaled=0;
                MPStockSuspend(&node->mirror);
            }
            break;
        }
        case MPStockAsk: case MPStockState: case MPStockAck:
            return MPStockReceive(&node->mirror,&node->room,m,now,node->holding || node->observation.held);
        case MPWorkFinished: {
            MPBuild p;
            memcpy(&p,m->data,sizeof p);
            return MPFinishReport(&node->works,&node->room,p);
        }
        case MPConstruction: {
            MPBuild p;
            memcpy(&p,m->data,sizeof p);
            return MPReceiveBuild(&node->works,&node->room,p,now);
        }
        case MPEnd: {
            uint64_t tokens[2];
            memcpy(tokens,m->data,sizeof tokens);
            if(node->room.host || !MPProbeReady(&node->room,tokens[0],tokens[1])) return false;
            node->works.ended=true;
            return true;
        }
        case MPMapChunk: {
            MPMapPacket p;
            memcpy(&p,m->data,sizeof p);
            return MPMapReceive(&node->observation,&node->room,p,now);
        }
        case MPObservationPacket: {
            MPProbe p;
            memcpy(&p,m->data,sizeof p);
            return MPObserve(&node->observation,&node->room,p,now);
        }
        case MPLobby: {
            RoomPacket packet;
            memcpy(&packet,m->data,sizeof packet);
            if(!roomReceive(&node->room,packet,now)) return false;
            break;
        }
        case MPCity: {
            MPStock stock;
            memcpy(&stock,m->data,sizeof stock);
            for(unsigned i=0;i<6;i++) if(stock.stock[i]<-1) return false;
            s->stock=stock; s->hasStock=true; s->lastCity=now;
            break;
        }
        case MPChat:
            for(unsigned i=0;i<h.length;i++) if(m->data[i]<32 || m->data[i]==127) return false;
            if(node->count>=16) return false;
            memcpy(node->inbox[node->count],m->data,h.length);
            node->inbox[node->count++][h.length]=0;
            break;
        case MPRequest: {
            MPTrade t;
            memcpy(&t,m->data,sizeof t);
            if(!t.id) return false;
            if(t.id==s->cached.id) return MPSendResult(node,s->cached);
            if(t.id<s->cached.id) return true;
            if(s->offer.id) {
                if(t.id==s->offer.id) return t.kind==s->offer.kind && t.amount==s->offer.amount;
                return false;
            }
            s->offer=t; s->offerUntil=now+6;
            if(!MPTradeValid(t) || s->outgoing.id || node->readOnly || !node->apply)
                return MPDecide(node,false,now);
            node->event="OFFER";
            break;
        }
        case MPResult: {
            MPTrade t=s->outgoing,r;
            memcpy(&r,m->data,sizeof r);
            if(!t.id || r.id!=t.id) break;
            if(!MPResultValid(t,r)) return false;
            s->outgoing=(MPTrade){0};
            int refund=t.amount-r.amount;
            if(refund && node->apply(node->context,t.kind,refund)!=refund) {
                node->event="UNKNOWN"; return false;
            }
            node->event=!refund?"SENT":r.amount?"PARTIAL":"REFUNDED";
            break;
        }
    }
    return true;
}
static bool MPTick(MPNode *node,double now,const MPStock *stock) {
    MPSession *s=&node->session;
    MPLink *l=&node->link;
    node->count=0;
    bool sharing=node->room.probe && node->room.phase==Arrived && node->room.peerPhase==Arrived && s->connected;
    if((!sharing && now>=s->deadline) || (s->outgoing.id && now>=s->replyUntil)) {
        node->event="TIMEOUT"; return false;
    }
    l->sharedCity=sharing;
    if(!MPPump(l)) return false;
    if(sharing && l->queued) {
        if(!l->stalled) { l->stalled=now; fprintf(stderr,"[FFMP] LINK_BUFFERED\n"); }
        if(now-l->stalled>45) { node->event="TIMEOUT"; return false; }
    } else if(l->stalled) {
        fprintf(stderr,"[FFMP] LINK_DRAINED\n"); l->stalled=0;
    }
    if(l->mode==MPListen || l->mode==MPConnecting) return true;
    if(!s->connected && now>=s->nextHello) {
        if(l->mode==MPP2P) l->steam.accept(l->steam.net,l->steam.peer);
        if(!MPGreet(node,false,NULL)) return false;
        s->nextHello=now+2;
    }
    for(int i=0;i<16;i++) {
        MPMessage m;
        int n=MPNext(l,s,&m);
        if(!n) break;
        if(n<0 || !MPReceive(node,&m,now)) return false;
    }
    // Tras una pausa del hilo principal, primero consumir los mensajes ya entregados.
    if(sharing && now>=s->deadline) { node->event="TIMEOUT"; return false; }
    if(!s->connected) return true;
    MPRoom *r=&node->room;
    if(r->phase && now>=r->announce) {
        RoomPacket state=roomState(r);
        if(!MPSend(l,s,MPLobby,&state,sizeof state)) return false;
        if(r->host && r->phase==Countdown && !r->sentAt) r->sentAt=now;
        r->announce=now+(r->phase==Arrived && r->peerPhase==Arrived?5:.5);
    }
    if(s->offer.id && now>=s->offerUntil && !MPDecide(node,false,now)) return false;
    if(now>=s->nextPulse) {
        uint64_t uptime=(uint64_t)(now*1000);
        if(sharing && node->holding) uptime|=UINT64_C(1)<<63;
        if(!MPSend(l,s,MPPulse,&uptime,8)) return false;
        s->nextPulse=now+(sharing?1:3);
    }
    if(stock && !r->probe && now>=s->nextCity) {
        if(!MPSend(l,s,MPCity,stock,sizeof *stock)) return false;
        s->nextCity=now+1;
    }
    return true;
}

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
#include "Trade.h"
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
    s->deadline=now+(node->room.phase>=Countdown && (node->room.phase<Arrived || node->room.peerPhase<Arrived)?300:node->room.probe?(node->room.phase==Arrived?45:15):60);
    s->last=h.sequence;
    if(node->room.probe && h.type==MPCity) return false;
    switch(h.type) {
        case MPPulse: {
            uint64_t stamp;
            memcpy(&stamp,m->data,sizeof stamp);
            if(!node->room.probe) {
                s->peerHidden=(stamp>>63)!=0;
                if(s->peerHidden) s->hasStock=false;
            }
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
            s->stock=stock; s->hasStock=true; s->peerHidden=false; s->lastCity=now;
            break;
        }
        case MPChat:
            for(unsigned i=0;i<h.length;i++) if(m->data[i]<32 || m->data[i]==127) return false;
            if(node->count>=16) return false;
            memcpy(node->inbox[node->count],m->data,h.length);
            node->inbox[node->count++][h.length]=0;
            break;
        case MPRequest: case MPApprove: case MPCommitTrade: case MPAbortTrade: case MPResult: {
            MPTrade t;
            memcpy(&t,m->data,sizeof t);
            return MPTradeReceive(node,h.type,t);
        }
        case MPAid: {
            MPTrade t;
            memcpy(&t,m->data,sizeof t);
            if(!MPReadyPair(node) || !MPTradeValid(t)) return false;
            if(t.id>s->aid.id) { s->aid=t; s->aidUntil=now+120; }
            break;
        }
        case MPGoodbye: {
            uint64_t destination;
            memcpy(&destination,m->data,sizeof destination);
            if(destination==s->started && !node->room.probe) {
                node->event="LEFT"; return false;
            }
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
    bool pair=MPReadyPair(node);
    if(!sharing && !pair && now>=s->deadline) {
        node->event="TIMEOUT"; return false;
    }
    l->sharedCity=sharing; l->twoCities=pair;
    if(!MPPump(l)) return false;
    if((sharing || pair) && l->queued) {
        if(!l->stalled) { l->stalled=now; fprintf(stderr,"[FFMP] LINK_BUFFERED\n"); }
        if(now-l->stalled>(sharing?45:60)) { node->event="TIMEOUT"; return false; }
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
    if((sharing || pair) && now>=s->deadline) { node->event="TIMEOUT"; return false; }
    if(!s->connected) return true;
    MPRoom *r=&node->room;
    if(r->phase && now>=r->announce) {
        RoomPacket state=roomState(r);
        if(!MPSend(l,s,MPLobby,&state,sizeof state)) return false;
        if(r->host && r->phase==Countdown && !r->sentAt) r->sentAt=now;
        r->announce=now+(r->phase==Arrived && r->peerPhase==Arrived?5:.5);
    }
    if(MPReadyPair(node)) {
        if(stock && !MPSettle(node,now)) return false;
        if(s->outgoing.id && now>=s->retryAt && !l->queued && !MPRetryTrade(node,now)) return false;
    }
    if(now>=s->nextPulse) {
        uint64_t uptime=(uint64_t)(now*1000);
        if((sharing || pair) && node->holding) uptime|=UINT64_C(1)<<63;
        if(!MPSend(l,s,MPPulse,&uptime,8)) return false;
        s->nextPulse=now+(sharing || pair?1:3);
    }
    if(stock && !node->holding && !r->probe && now>=s->nextCity) {
        if(!MPSend(l,s,MPCity,stock,sizeof *stock)) return false;
        s->nextCity=now+1;
    }
    return true;
}

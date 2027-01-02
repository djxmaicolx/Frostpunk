#pragma once
#include "Wire.h"

/* Bits 0-1: variante. Cinco niveles de dos bits (normal se representa
 * por cero) y dos interruptores relativos a los valores del juego. */
enum { MPBuilders=1, MPSerenity=2, MPHazards=1<<12, MPSettlements=1<<13 };
static inline unsigned MPLevel(unsigned options,unsigned n) {
    return ((options>>(2*n))&3)^1;
}
static inline unsigned MPWithLevel(unsigned options,unsigned n,unsigned value) {
    return (options&~(3u<<(2*n)))|((value^1u)<<(2*n));
}
static inline bool MPHasRow(unsigned map,unsigned options,unsigned n) {
    if(n==3) return map<=6;
    if(n==5) return map==5 || (map>6 && (options&3)==MPBuilders);
    return n<=4;
}
static inline bool MPHazardsOn(unsigned options) {
    return ((options&3)==0) != !!(options&MPHazards);
}
static inline bool MPOptionsValid(unsigned map,unsigned options) {
    if(!map) return !options;
    if(map>14 || options>=16384 || (options&3)==3 ||
       (map<=6 && (options&(3|MPHazards|MPSettlements))) ||
       ((options&MPSettlements) && !MPHazardsOn(options))) return false;
    for(unsigned n=1;n<=5;n++)
        if(!MPHasRow(map,options,n) && MPLevel(options,n)!=1) return false;
    return true;
}

/* Estado anunciado periódicamente por ambos jugadores. Los desafíos pertenecen
 * a esta conexión. Solo una acción local puede autorizar una partida nueva. */
enum { Waiting=1, Accepted, Preparing, Prepared, Commit, Countdown, Loading, Arrived };
enum { MPTwoCitiesRoom=7, MPOneCityRoom=6 };
typedef struct {
    uint64_t source, destination;
    uint32_t version, host, map, phase;
} RoomPacket;
_Static_assert(sizeof(RoomPacket)==32,"lobby v1");
typedef struct {
    bool host, probe, contentChecked;
    uint32_t map, options, phase, peerPhase;
    uint64_t token, peerToken;
    double expires, announce, startAt, sentAt, barDeadline;
} MPRoom;
static inline void roomInit(MPRoom *r,bool host,unsigned map,double now) {
    *r=(MPRoom){.host=host,.map=host?map:0,.phase=Waiting,.token=MPNonce(),.expires=now+60};
}
static inline void roomMove(MPRoom *r,unsigned phase,double now) {
    r->phase=phase; r->announce=0;
    r->expires=now+(phase>=Loading?300:phase<=Accepted?180:phase==Countdown?5:25);
}
static inline bool roomAction(MPRoom *r,double now) {
    if(r->phase!=Waiting || !r->map || !r->peerToken ||
       r->peerPhase!=(r->host?Accepted:Waiting) || now>=r->expires) return false;
    roomMove(r,r->host?Preparing:Accepted,now);
    return true;
}
static inline RoomPacket roomState(const MPRoom *r) {
    return (RoomPacket){r->token,r->peerToken,r->probe?MPOneCityRoom:MPTwoCitiesRoom,r->host,
                        r->map|(r->options<<8),r->phase};
}
static inline bool roomReceive(MPRoom *r,RoomPacket p,double now) {
    unsigned options=p.map>>8;
    p.map&=255;
    if(!MPOptionsValid(p.map,options) || !r->phase || p.version!=(r->probe?MPOneCityRoom:MPTwoCitiesRoom) ||
       !p.source || p.source==r->token || p.host!=!r->host || (p.host && p.phase==Accepted) ||
       p.phase<Waiting || p.phase>Arrived || p.map>14 ||
       (r->peerToken && p.source!=r->peerToken) ||
       (p.destination && p.destination!=r->token) ||
       (!p.destination && (p.phase!=Waiting || r->peerPhase)) || ((p.host || p.destination) && !p.map)) return false;
    if(p.phase<r->peerPhase || p.phase>r->phase+1) return false;
    if(r->map && p.map && (r->map!=p.map || r->options!=options)) return false;
    if(!r->host && !r->map) {
        if(p.phase!=Waiting) return false;
        r->map=p.map; r->options=options;
    }
    if(!r->peerToken) { r->peerToken=p.source; r->announce=0; r->expires=now+180; }
    if(!p.destination) return true;
    if(p.map!=r->map) return false;
    if(p.phase==Preparing && !r->host && r->phase==Accepted) roomMove(r,Preparing,now);
    if(p.phase==Commit && !r->host && r->phase==Prepared) roomMove(r,Commit,now);
    if(p.phase==Countdown && !r->host && r->phase==Commit) {
        roomMove(r,Countdown,now); r->startAt=now+2;
    }
    if(p.phase==Countdown && r->host && r->phase==Countdown && !r->startAt) {
        double elapsed=now-r->sentAt;
        if(!r->sentAt || elapsed<0 || elapsed>1.5) return false;
        r->startAt=now+2-elapsed*.5;
    }
    r->peerPhase=p.phase;
    if(r->phase==Prepared && r->host && p.phase==Prepared) roomMove(r,Commit,now);
    if(r->phase==Commit && r->host && p.phase==Commit) roomMove(r,Countdown,now);
    return true;
}

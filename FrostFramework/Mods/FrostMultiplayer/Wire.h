#pragma once
#include <stddef.h>
/* Implementación independiente del formato FBP1 de Fitchers, revisión 9a059a4.
 * El interior es little endian. Solo la longitud TCP va en orden de red. */
#include <stdint.h>
#include <stdbool.h>
#include <string.h>
#include <stdlib.h>
#include <sys/time.h>
#include <stdio.h>
#if __BYTE_ORDER__ != __ORDER_LITTLE_ENDIAN__
#error FBP1 requires a little-endian target
#endif

enum { MPHello=1, MPAck=2, MPPulse=3, MPCity=4, MPChat=5, MPRequest=10, MPResult=11, MPLobby=0x300, MPObservationPacket=0x301, MPMapChunk=0x302, MPConstruction=0x303, MPEnd=0x304, MPWorkFinished=0x305,
       MPStockAsk=0x306, MPStockState=0x307, MPStockAck=0x308,
       MPApprove=17, MPCommitTrade=18, MPAbortTrade=19, MPAid=20, MPGoodbye=21 };
enum { MPVersion=17, MPMagic=0x31504246, MPPort=27020, MPChannel=17, MPTextLimit=240 };
typedef struct {
    uint32_t magic;
    uint16_t version, type;
    uint32_t sequence, length;
    uint64_t sender, session;
} MPHeader;
typedef struct { char name[64], city[64]; uint64_t started; } MPGreeting;
typedef struct { int32_t stock[6], population, temperature, hope, discontent; } MPStock;
typedef struct { uint32_t id; int32_t kind, amount; } MPTrade;
typedef struct { MPHeader header; unsigned char data[MPTextLimit]; } MPMessage;
_Static_assert(sizeof(MPHeader)==32 && sizeof(MPGreeting)==136 && sizeof(MPStock)==40 &&
               sizeof(MPTrade)==12 && offsetof(MPMessage,data)==32,"FBP1 layout");

static uint64_t MPWall(void) {
    struct timeval t;
    gettimeofday(&t,NULL);
    return (uint64_t)t.tv_sec*1000+t.tv_usec/1000;
}
static uint64_t MPNonce(void) {
    uint64_t value;
    arc4random_buf(&value,sizeof value);
    return value ?: 1;
}
static bool MPSize(uint16_t type,size_t n) {
    switch (type) {
        case MPHello: case MPAck: return n==136;
        case MPPulse: case MPGoodbye: return n==8;
        case MPLobby: return n==32;
        case MPObservationPacket: return n==80;
        case MPStockAsk: return n==24;
        case MPStockState: return n==48;
        case MPStockAck: return n==32;
        case MPConstruction: case MPWorkFinished: return n==64;
        case MPEnd: return n==16;
        case MPMapChunk: return n==216;
        case MPCity: return n==40;
        case MPChat: return n && n<=MPTextLimit;
        case MPRequest: case MPResult: case MPApprove: case MPCommitTrade:
        case MPAbortTrade: case MPAid: return n==12;
        default: return false;
    }
}
static bool MPTradeValid(MPTrade t) {
    return t.id && t.kind>=0 && t.kind<6 && t.amount>0 && t.amount<=50;
}
/* Allow one stock operation at a time. Never reuse the same combination
 * of source session, destination and ID. Keep the final result until
 * the sender makes a new offer. */
enum { MPIdleTrade, MPProposed, MPAuthorized, MPDebited, MPCancelling, MPReturning };
typedef struct {
    uint64_t local, peer, started, remoteStart, challenge;
    uint32_t seq, last, nextID;
    double deadline, nextHello, nextCity, lastCity, nextPulse;
    bool connected, hasStock, peerHidden;
    MPStock stock;
    MPTrade outgoing, offer, accepted, cached, completed, aid;
    uint32_t aidID;
    int stage, pendingCredit, refund;
    double retryAt, drainAt, nextAid, aidUntil;
    char name[64];
} MPSession;

static void MPBegin(MPSession *s,uint64_t local,uint64_t peer,double now) {
    *s=(MPSession){.local=local,.peer=peer,.started=MPNonce(),.challenge=MPNonce(),
                   .deadline=now+45,.nextID=arc4random_uniform(0x7fffffff)};
}
static bool MPParse(MPSession *s,const void *bytes,size_t n,MPMessage *m) {
    if(n<32 || n>sizeof *m) return false;
    memcpy(m,bytes,n);
    MPHeader h=m->header;
    if(h.magic!=MPMagic || h.version!=MPVersion || h.length!=n-32 || !MPSize(h.type,h.length) ||
       !h.sender || h.sender==s->local || (s->peer && h.sender!=s->peer) ||
       h.sequence<=s->last || (!s->connected && h.type!=MPHello && h.type!=MPAck)) return false;
    if(h.type==MPHello || h.type==MPAck) {
        MPGreeting g;
        memcpy(&g,m->data,sizeof g);
        if(h.session!=g.started || !g.name[0] || !memchr(g.name,0,sizeof g.name) || !g.started ||
           (s->remoteStart && s->remoteStart!=g.started)) return false;
    } else if(!s->remoteStart || h.session!=s->remoteStart) return false;
    return true;
}

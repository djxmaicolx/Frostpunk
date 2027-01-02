#include "../Session.h"
#include <assert.h>

static bool MPPair(MPLink *a,MPLink *b) {
    int fd[2];
    if(socketpair(AF_UNIX,SOCK_STREAM,0,fd)) return false;
    if(!MPSocket(fd[0]) || !MPSocket(fd[1])) { close(fd[0]); close(fd[1]); return false; }
    a->mode=b->mode=MPStream;
    a->fd=fd[0]; b->fd=fd[1];
    return true;
}
static MPNode a,b;
static int coins[2]={100,20};
static int apply(void *p,int i,int d) {
    assert(i==0 && d<=50 && d>=-50);
    int *v=p;
    if(*v+d<0) return 0;
    if(*v+d>120) d=120-*v;
    *v+=d;
    return d;
}
static MPStock stock={{100,75,60,2,88,36},-1,-1,-1,-1};
static void step(double now) {
    for(int i=0;i<12;i++) {
        assert(MPTick(&a,now,&stock)); assert(MPTick(&b,now,&stock));
        usleep(1000);
    }
}
static void setup(bool tcp) {
    a=(MPNode){.apply=apply,.context=coins};
    b=(MPNode){.apply=apply,.context=coins+1};
    strcpy(a.player,"Capitán"); strcpy(b.player,"北");
    MPBegin(&a.session,11,0,1); MPBegin(&b.session,22,0,1);
    if(tcp) {
        assert(MPLan(&a.link,"127.0.0.1",true,0));
        struct sockaddr_in addr;
        socklen_t len=sizeof addr;
        assert(!getsockname(a.link.fd,(struct sockaddr *)&addr,&len));
        assert(MPLan(&b.link,"127.0.0.1",false,ntohs(addr.sin_port)));
    } else assert(MPPair(&a.link,&b.link));
    step(1);
    assert(a.session.connected && b.session.connected && a.session.peer==22 && b.session.peer==11);
    assert(a.session.remoteStart==b.session.started && b.session.remoteStart==a.session.started);
    assert(!strcmp(a.session.name,b.player) && !strcmp(b.session.name,a.player));
    assert(a.session.hasStock && b.session.hasStock && !memcmp(&stock,&a.session.stock,sizeof stock));
}
static void done(void) { MPStop(&a.link); MPStop(&b.link); }
static void optionsTest(void) {
    for(unsigned map=1;map<=14;map++) for(unsigned variant=0;variant<3;variant++) {
        unsigned options=variant;
        if(map<=6 && variant) { assert(!MPOptionsValid(map,variant)); continue; }
        for(unsigned n=1;n<=5;n++) if(MPHasRow(map,options,n)) options=MPWithLevel(options,n,n%4);
        if(map>6) {
            options|=MPSettlements;
            if(variant) options|=MPHazards;
            assert(!MPOptionsValid(map,options^MPHazards));
        }
        MPRoom a,b;
        roomInit(&a,true,map,1); roomInit(&b,false,0,1); a.options=options;
        assert(roomReceive(&b,roomState(&a),2) && b.options==options && b.map==map);
        assert(roomReceive(&a,roomState(&b),2));
        b.options^=4;
        assert(!roomReceive(&a,roomState(&b),2));
    }
    assert(!MPOptionsValid(7,3) && !MPOptionsValid(6,MPSettlements) && !MPOptionsValid(2,1<<14));
    puts("PASS 30 compatible scenarios and modes, shared levels, dependencies, mismatched and malformed options");
}
static void lobby(void) {
    optionsTest();
    setup(true);
    a.readOnly=b.readOnly=true;
    roomInit(&a.room,true,2,1); roomInit(&b.room,false,0,1);
    assert(!roomAction(&b.room,1.1));
    step(1.2); step(2);
    assert(a.room.peerPhase==Waiting && b.room.map==2 && b.room.peerPhase==Waiting);
    assert(!roomAction(&a.room,2));
    RoomPacket p=roomState(&a.room);
    p.phase=Preparing;
    assert(!roomReceive(&b.room,p,2));
    p.phase=Waiting; p.map=5; assert(!roomReceive(&b.room,p,2));
    p.map=2; p.host=0; assert(!roomReceive(&b.room,p,2));
    p.host=1; p.source++; assert(!roomReceive(&b.room,p,2));
    p=roomState(&a.room); p.destination++; assert(!roomReceive(&b.room,p,2));
    assert(!roomAction(&b.room,200));
    assert(roomAction(&b.room,2.1)); step(2.2);
    assert(roomAction(&a.room,2.3)); step(2.4);
    assert(a.room.phase==Preparing && b.room.phase==Preparing);
    roomMove(&a.room,Prepared,3); step(3.1);
    assert(a.room.phase==Prepared && b.room.phase==Preparing);
    roomMove(&b.room,Prepared,3.2); step(3.3);
    assert(a.room.phase==Countdown && b.room.phase==Countdown);
    assert(a.room.startAt==5.3 && b.room.startAt==5.3);
    roomMove(&a.room,Loading,5.3); roomMove(&b.room,Loading,5.3); step(5.4);
    roomMove(&b.room,Arrived,20); step(20);
    assert(b.room.peerPhase==Loading && a.room.peerPhase==Arrived);
    roomMove(&a.room,Arrived,45); step(45);
    assert(a.room.peerPhase==Arrived && b.room.peerPhase==Arrived);
    done();
    puts("PASS TCP lobby, consent, map, token, role, timeout, countdown, delayed city");
}
#include "probe.inc"
static bool rejectSend;
static unsigned sends;
static bool mockSend(void *context,uint64_t peer,const void *bytes,uint32_t n,int mode,int channel) {
    (void)context; (void)peer;
    assert(mode==2 && channel==MPChannel && n>=32);
    if(rejectSend) return false;
    MPHeader header;
    memcpy(&header,bytes,32);
    assert(header.type==(sends?MPWorkFinished:MPConstruction));
    sends++;
    return true;
}
static void continuity(void) {
    MPNode x={0};
    x.link.mode=MPP2P; x.link.steam.send=mockSend; x.link.sharedCity=true;
    rejectSend=true;
    MPProbe sample={0};
    MPBuild work={0};
    assert(MPSend(&x.link,&x.session,MPObservationPacket,&sample,sizeof sample) && !x.link.queued);
    assert(MPSend(&x.link,&x.session,MPConstruction,&work,sizeof work));
    assert(MPSend(&x.link,&x.session,MPWorkFinished,&work,sizeof work));
    assert(MPFlush(&x.link) && x.link.queued==200 && !sends);
    rejectSend=false;
    assert(MPFlush(&x.link) && MPFlush(&x.link) && !x.link.queued && sends==2);
    puts("PASS Steam simulated backpressure, obsolete position discarded and ordered work flushed once");
    setup(false);
    roomInit(&a.room,true,2,1); roomInit(&b.room,false,0,1);
    a.room.probe=b.room.probe=true;
    a.room.peerToken=b.room.token; b.room.peerToken=a.room.token;
    a.room.phase=b.room.phase=a.room.peerPhase=b.room.peerPhase=Arrived;
    a.room.announce=b.room.announce=1000;
    b.holding=true; b.session.nextPulse=0;
    for(int t=2;t<=88;t++) {
        assert(MPTick(&b,t,NULL) && MPFlush(&b.link));
        assert(MPTick(&a,t,NULL) && MPFlush(&a.link));
        assert(a.observation.held && !a.observation.received);
    }
    b.holding=false;
    sample=(MPProbe){.source=b.room.token,.destination=a.room.token,.visible=1,.buildPermit=89};
    assert(MPSend(&b.link,&b.session,MPObservationPacket,&sample,sizeof sample) && MPFlush(&b.link));
    assert(MPTick(&a,108,NULL) && a.observation.received==108 && !a.observation.held);
    assert(MPTick(&a,150,NULL) && !MPTick(&a,154,NULL));
    done();
    puts("PASS 86 s hidden, 20 s delay, cursor resumed, 45 s complete silence times out");
}
int main(int argc,char **argv) {
    probeTests(); continuity(); a=(MPNode){0}; b=(MPNode){0};
    assert(argc==2);
    void *lib=dlopen(argv[1],RTLD_LOCAL|RTLD_NOW);
    MPSteam steam={0};
    assert(MPSteamLoad(&steam,lib,false));
    assert(dlsym(lib,"SteamAPI_RegisterCallback") && dlsym(lib,"SteamAPI_UnregisterCallback"));
    assert(dlsym(lib,"SteamAPI_SteamFriends_v017") && dlsym(lib,"SteamAPI_ISteamFriends_GetFriendRelationship"));
    assert(dlsym(lib,"SteamAPI_ISteamFriends_GetFriendPersonaName"));
    dlclose(lib);
    puts("PASS Steam x86_64 exports (no login or activation)");
    assert(!MPLan(&a.link,"1.2.3.4",true,0));
    assert(!MPLan(&a.link,"172.32.0.5",false,0));
    assert(!MPLan(&a.link,"::1",false,0));
    assert(!MPLan(&a.link,"0.0.0.0",true,0));
    assert(!MPTradeValid((MPTrade){1,-1,50}) && !MPTradeValid((MPTrade){2,6,1}));
    assert(!MPTradeValid((MPTrade){1,2,-1}) && !MPTradeValid((MPTrade){1,2,51}));
    MPMessage m={0};
    MPBegin(&a.session,11,22,1);
    MPMessage bad={{MPMagic,MPVersion,MPHello,1,136,22,1234},{0}};
    MPGreeting g={"Test","City",1234};
    memcpy(bad.data,&g,sizeof g);
    assert(MPVersion==17 && MPParse(&a.session,&bad,168,&m));
    assert(!MPParse(&a.session,&bad,167,&m));
    bad.header.version=16; assert(!MPParse(&a.session,&bad,168,&m));
    bad.header.version=MPVersion; bad.header.session=2000;
    assert(!MPParse(&a.session,&bad,168,&m));
    bad.header.session=g.started; bad.header.sender=23; assert(!MPParse(&a.session,&bad,168,&m));
    bad.header.sender=22; a.session.last=1; assert(!MPParse(&a.session,&bad,168,&m));
    a.session.last=0; a.session.remoteStart=5678; assert(!MPParse(&a.session,&bad,168,&m));
    a.session.remoteStart=0; a.link.mode=MPP2P; bad.header.type=MPAck;
    assert(MPParse(&a.session,&bad,168,&m));
    assert(MPReceive(&a,&m,1) && !a.session.connected);
    snprintf(g.city,64,"Mac-%016llx",(unsigned long long)a.session.challenge);
    memcpy(m.data,&g,sizeof g);
    assert(MPReceive(&a,&m,1) && a.session.connected);
    MPMessage pulse={{MPMagic,MPVersion,MPPulse,2,8,22,g.started},{0}};
    assert(MPParse(&a.session,&pulse,40,&m));
    pulse.header.session++;
    assert(!MPParse(&a.session,&pulse,40,&m));
    a.link=(MPLink){0};
    puts("PASS private IP, trade bounds, malformed, v16 rejected, sender, replay, session, stale Steam ACK");
    lobby();
    setup(false); a.readOnly=b.readOnly=true;
    const char text[]="¡Frío en el sur!";
    assert(MPSend(&a.link,&a.session,MPChat,text,sizeof text-1));
    assert(MPSend(&a.link,&a.session,MPChat,"Dos",3));
    assert(MPTick(&a,2,&stock) && MPTick(&b,2,&stock));
    assert(b.count==2 && !strcmp(b.inbox[0],text) && !strcmp(b.inbox[1],"Dos"));
    assert(MPTick(&b,2,&stock) && b.count==0);
    assert(MPPay(&a,0,1,2) && !a.session.outgoing.id && coins[0]==100);
    done();
    puts("PASS UTF-8 player names and burst chat, six stocks and read-only simulation");
    setup(true);
    assert(MPPay(&a,0,10,2) && a.session.stage==MPProposed && coins[0]==100);
    MPTrade transfer=a.session.outgoing;
    step(2); step(22);
    assert(transfer.id && MPSameTrade(b.session.offer,transfer) && coins[0]==100 && coins[1]==20);
    assert(MPDecide(&b,true,22) && b.session.accepted.id==transfer.id && coins[1]==20);
    step(22.2);
    assert(!a.session.outgoing.id && coins[1]==30 && coins[0]==90);
    assert(MPSend(&a.link,&a.session,MPRequest,&transfer,sizeof transfer));
    step(22.5);
    assert(!b.session.offer.id && coins[1]==30 && coins[0]==90);
    assert(MPPay(&b,0,10,23)); step(23);
    assert(a.session.offer.id && MPDecide(&a,false,23)); step(23.2);
    assert(!b.session.outgoing.id && coins[1]==30 && coins[0]==90);
    assert(MPPay(&a,0,10,24)); step(24); step(31);
    assert(b.session.offer.id && MPCancelTrade(&a,31) && a.session.stage==MPCancelling);
    step(31.2);
    assert(!b.session.offer.id && !a.session.outgoing.id && coins[0]==90 && coins[1]==30);
    // The recipient retains five pending units until explicitly returning them.
    coins[1]=115;
    assert(MPPay(&a,0,10,32)); step(32);
    assert(MPDecide(&b,true,32)); step(32.1); step(36);
    assert(coins[1]==120 && coins[0]==80 && b.session.pendingCredit==5 && a.session.stage==MPDebited);
    assert(MPReturnRemainder(&b)); step(36.2);
    assert(!MPTradeBusy(&a.session) && !MPTradeBusy(&b.session) && coins[1]==120 && coins[0]==85);
    // A disconnect after a debit neither confirms delivery nor authorizes a refund.
    assert(MPPay(&a,0,1,37)); step(37);
    assert(MPDecide(&b,true,37)); step(37.1);
    assert(a.session.stage==MPDebited && b.session.pendingCredit==1 && coins[0]==84);
    assert(MPTick(&a,96,&stock) && !MPTick(&a,98,&stock));
    assert(!strcmp(a.event,"TIMEOUT") && coins[0]==84 && a.session.outgoing.id);
    done();
    puts("PASS loopback TCP, deferred debit, 20 s wait, replay, reject, cancel, partial return, 60 s timeout");
    setup(false);
    assert(MPSend(&a.link,&a.session,MPChat,"abc",3));
    assert(write(a.link.fd,a.link.output,5)==5);
    assert(MPPump(&b.link) && MPNext(&b.link,&b.session,&m)==0);
    assert(write(a.link.fd,a.link.output+5,a.link.queued-5)==(ssize_t)a.link.queued-5);
    assert(MPPump(&b.link) && MPNext(&b.link,&b.session,&m)==1);
    assert(m.header.type==MPChat && !memcmp(m.data,"abc",3));
    uint32_t size=htonl(65537);
    assert(write(a.link.fd,&size,4)==4 && MPPump(&b.link));
    assert(MPNext(&b.link,&b.session,&m)<0);
    MPStop(&a.link); assert(!MPPump(&b.link)); done();
    puts("PASS fragmented frames, oversize, EOF and cleanup");
}

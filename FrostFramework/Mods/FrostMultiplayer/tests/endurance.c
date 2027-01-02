/* Two nodes run the actual protocol with simulated Steam, clock and inventories.
 * The test does not connect to Steam or launch the game. */
#include "../Session.h"
#include <assert.h>

#ifdef NDEBUG
#error Este banco requiere las comprobaciones de assert.
#endif

enum { QueueSize=128, StepsPerSecond=8, Transfers=20000 };
typedef struct {
    MPNode node;
    MPStock stock;
    int capacity[6];
    bool partial;
    unsigned writes,messages,first,queued;
    MPMessage queue[QueueSize];
} City;
static City cities[2];
static double now=1;
static unsigned drops,copies;
static uint16_t loseOnce;
static bool blackout,duplicate,busy;
static MPMessage lastCommit;
static const char chat[]="Necesito carbón para el generador.";

static City *other(City *c) { return c==cities?cities+1:cities; }
static bool acceptPeer(void *context,uint64_t peer) {
    return peer==other(context)->node.session.local;
}
static bool closePeer(void *context,uint64_t peer,int channel) {
    assert(channel==MPChannel && acceptPeer(context,peer));
    return true;
}
static bool put(void *context,uint64_t peer,const void *bytes,uint32_t n,int mode,int channel) {
    City *dest=other(context);
    assert(mode==2 && channel==MPChannel && acceptPeer(context,peer));
    assert(n>=sizeof(MPHeader) && n<=sizeof(MPMessage));
    MPHeader header;
    memcpy(&header,bytes,sizeof header);
    assert(header.length+sizeof header==n && header.sender==((City *)context)->node.session.local);
    if(header.type==MPCommitTrade) memcpy(&lastCommit,bytes,n);
    if(busy) return false; // Steam refused the send. Keep the packet queued.
    if(blackout || header.type==loseOnce) {
        if(header.type==loseOnce) loseOnce=0;
        drops++;
        return true; // Simulate accepted packets that never arrive.
    }
    bool twice=duplicate && (header.type==MPRequest || header.type==MPResult ||
        header.type==MPCommitTrade || header.type==MPApprove || header.type==MPAbortTrade);
    for(int i=0;i<1+twice;i++) {
        assert(dest->queued<QueueSize);
        memcpy(&dest->queue[(dest->first+dest->queued++)%QueueSize],bytes,n);
    }
    copies+=twice;
    return true;
}
static bool available(void *context,uint32_t *n,int channel) {
    City *c=context;
    assert(channel==MPChannel);
    if(!c->queued) return false;
    *n=sizeof(MPHeader)+c->queue[c->first].header.length;
    return true;
}
static bool take(void *context,void *bytes,uint32_t limit,uint32_t *n,uint64_t *from,int channel) {
    City *c=context;
    assert(available(context,n,channel) && *n<=limit);
    *from=other(c)->node.session.local;
    memcpy(bytes,&c->queue[c->first],*n);
    c->first=(c->first+1)%QueueSize;
    c->queued--;
    return true;
}
static int32_t apply(void *context,int kind,int amount) {
    City *c=context;
    assert(!c->node.holding && !c->node.readOnly);
    assert(kind>=0 && kind<6 && amount && abs(amount)<=50);
    int32_t *v=&c->stock.stock[kind];
    if(c->partial && amount>0 && *v+amount>c->capacity[kind]) amount=c->capacity[kind]-*v;
    if(!amount) return 0;
    if(*v+amount<0 || *v+amount>c->capacity[kind]) return 0;
    *v+=amount;
    c->writes++;
    return amount;
}
static void advance(int steps) {
    for(int i=0;i<steps;i++) {
        now+=1./StepsPerSecond;
        for(City *c=cities;c<cities+2;c++) {
            MPNode *p=&c->node;
            if(!MPTick(p,now,p->holding?NULL:&c->stock)) {
                fprintf(stderr,"Fallo en t=%.3f, nodo %td, estado %s\n",now,c-cities,p->event?:"?");
                abort();
            }
            for(unsigned j=0;j<p->count;j++) {
                assert(!strcmp(p->inbox[j],chat));
                c->messages++;
            }
        }
    }
}
static void setup(void) {
    memset(cities,0,sizeof cities);
    for(int i=0;i<2;i++) {
        City *c=cities+i;
        MPNode *p=&c->node;
        MPBegin(&p->session,11+i,12-i,now);
        p->apply=apply; p->context=c;
        p->link.mode=MPP2P;
        p->link.steam=(MPSteam){.net=c,.user=11+i,.peer=12-i,.send=put,.available=available,
            .read=take,.accept=acceptPeer,.closeChannel=closePeer};
        for(int k=0;k<6;k++) {
            c->stock.stock[k]=150;
            c->capacity[k]=300;
        }
        roomInit(&p->room,i==0,1,now);
        p->room.map=1;
        p->room.phase=p->room.peerPhase=Arrived;
    }
    for(int i=0;i<2;i++) cities[i].node.room.peerToken=cities[1-i].node.room.token;
    advance(4*StepsPerSecond);
    for(int i=0;i<2;i++) assert(cities[i].node.session.connected && cities[i].node.session.hasStock);
}
static void finish(void) {
    for(int i=0;i<2;i++) MPStop(&cities[i].node.link);
}
static void offer(City *from,int kind,int amount) {
    unsigned writes=from->writes;
    assert(MPPay(&from->node,kind,amount,now));
    assert(from->node.session.outgoing.id && from->writes==writes);
}
static void receiveOffer(City *from) {
    MPTrade t=from->node.session.outgoing;
    MPTrade *pending=&other(from)->node.session.offer;
    for(int n=0;n<12*StepsPerSecond && !pending->id;n++) advance(1);
    assert(t.id && pending->id==t.id && pending->kind==t.kind && pending->amount==t.amount);
}
static void settle(void) {
    for(int n=0;n<20*StepsPerSecond;n++) {
        advance(1);
        if(!cities[0].node.session.outgoing.id && !cities[1].node.session.outgoing.id &&
           !cities[0].queued && !cities[1].queued &&
           !cities[0].node.link.queued && !cities[1].node.link.queued) {
            for(int i=0;i<2;i++) {
                MPSession *s=&cities[i].node.session;
                assert(!s->offer.id && !s->accepted.id && !s->pendingCredit && !s->refund);
            }
            assert(!loseOnce);
            return;
        }
    }
    assert(false && "No se resolvió el intercambio");
}

static void hidden(void) {
    setup();
    City *a=cities,*b=cities+1;
    // Both peers keep receiving messages while switching views.
    for(int i=0;i<60;i++) {
        City *visible=cities+(i%2);
        visible->node.holding=false;
        other(visible)->node.holding=true;
        assert(MPSend(&visible->node.link,&visible->node.session,MPChat,chat,sizeof chat-1));
        advance(30*StepsPerSecond);
        assert(visible->node.session.peerHidden && !visible->node.session.hasStock);
        assert(MPPay(&visible->node,1,1,now) && !visible->node.session.outgoing.id);
    }
    assert(a->messages==30 && b->messages==30);
    a->node.holding=b->node.holding=false;
    advance(3*StepsPerSecond);
    offer(a,1,10);
    receiveOffer(a);
    b->node.holding=true;
    advance(30*StepsPerSecond);
    assert(b->node.session.offer.id && !a->writes && !b->writes);
    b->node.holding=false;
    advance(2*StepsPerSecond);
    assert(MPDecide(&b->node,true,now));
    a->node.holding=true;
    advance(12*StepsPerSecond);
    assert(!a->writes && !b->writes);
    b->node.holding=true;
    advance(2*StepsPerSecond);
    a->node.holding=false;
    advance(4*StepsPerSecond);
    assert(!a->writes && !b->writes && a->node.session.peerHidden);
    b->node.holding=false;
    settle();
    assert(a->writes==1 && b->writes==1 && a->stock.stock[1]==140 && b->stock.stock[1]==160);
    finish();
    puts("PASS 30 min virtuales, 60 chats entre vistas y aceptación diferida sin escrituras en oculto");
}

static void interruptions(void) {
    setup();
    City *a=cities,*b=cities+1;
    offer(a,2,10); offer(b,2,1);
    settle();
    assert(!a->writes && !b->writes);
    // An SOS is a notification. A repeated ID must not extend its lifetime.
    MPTrade request={1,0,50};
    assert(MPTradeSend(&a->node,MPAid,request));
    advance(StepsPerSecond);
    double until=b->node.session.aidUntil;
    assert(until>now && MPSameTrade(request,b->node.session.aid));
    assert(MPTradeSend(&a->node,MPAid,request));
    advance(StepsPerSecond);
    assert(b->node.session.aidUntil==until && !MPTradeBusy(&b->node.session));
    // Offer and cancel while the transport temporarily refuses to send.
    busy=true;
    offer(a,1,1);
    advance(3*StepsPerSecond);
    assert(a->node.link.queued && !b->node.session.offer.id);
    assert(MPCancelTrade(&a->node,now));
    busy=false;
    settle();
    assert(!a->writes && !b->writes);
    // A late acceptance cannot charge a cancelled transfer.
    offer(a,1,10);
    receiveOffer(a);
    assert(MPDecide(&b->node,true,now));
    loseOnce=MPAbortTrade;
    assert(MPCancelTrade(&a->node,now));
    settle();
    assert(!a->writes && !b->writes);
    // Block delivery for 20 seconds from the first offer.
    blackout=true;
    offer(a,1,50);
    advance(20*StepsPerSecond);
    assert(!a->writes && !b->writes && !b->node.session.offer.id);
    blackout=false;
    receiveOffer(a);
    assert(MPDecide(&b->node,true,now));
    settle();
    assert(a->writes==1 && b->writes==1 && a->stock.stock[1]==100 && b->stock.stock[1]==200);
    finish();
    puts("PASS ofertas cruzadas, SOS, cola de salida, aceptación tardía y 20 s de silencio con entrega única");
}

static void fullStore(void) {
    setup();
    for(int i=0;i<20;i++) {
        City *a=cities+(i/2)%2,*b=other(a);
        int k=1;
        int sent=a->stock.stock[k],received=b->stock.stock[k];
        b->capacity[k]=received;
        a->capacity[k]=sent;
        offer(a,k,10);
        receiveOffer(a);
        bool accept=i%2==0;
        assert(MPDecide(&b->node,accept,now));
        advance(8*StepsPerSecond);
        assert(b->stock.stock[k]==received);
        assert(b->node.session.pendingCredit==(accept?10:0));
        assert(a->stock.stock[k]+b->stock.stock[k]+b->node.session.pendingCredit==sent+received);
        b->capacity[k]=300;
        settle();
        int units=accept?10:0;
        assert(a->stock.stock[k]==sent-units && b->stock.stock[k]==received+units);
    }
    assert(cities[0].writes==10 && cities[1].writes==10);
    finish();
    puts("PASS almacenes llenos en ambos extremos, 10 aceptaciones con espacio posterior y 10 rechazos");
}

static void replay(void) {
    setup();
    City *a=cities,*b=cities+1;
    offer(a,3,10);
    receiveOffer(a);
    assert(MPDecide(&b->node,true,now));
    loseOnce=MPResult;
    advance(StepsPerSecond);
    assert(a->writes==1 && b->writes==1 && a->node.session.outgoing.id);
    // Lose the receipt after applying the transfer. Retries during the outage
    // must neither refund the debit nor duplicate the credit.
    blackout=true;
    advance(20*StepsPerSecond);
    blackout=false;
    settle();
    assert(a->writes==1 && b->writes==1 && a->stock.stock[3]==140 && b->stock.stock[3]==160);
    MPMessage old=lastCommit;
    assert(old.header.session==a->node.session.started);
    assert(MPSend(&a->node.link,&a->node.session,MPCommitTrade,old.data,old.header.length));
    settle();
    assert(a->writes==1 && b->writes==1);
    finish();
    setup();
    // A high sequence number from the previous session must not
    // invalidate the current peer sequence.
    old.header.sequence=UINT32_MAX-1;
    assert(put(a,b->node.session.local,&old,sizeof(MPHeader)+old.header.length,2,MPChannel));
    offer(a,3,1);
    receiveOffer(a);
    assert(MPDecide(&b->node,false,now));
    settle();
    assert(!a->writes && !b->writes);
    finish();
    puts("PASS 20 s sin acuse tras el abono, reenvío lógico y trama de otra sesión");
}

static void returnRemainder(void) {
    setup();
    City *a=cities,*b=cities+1;
    offer(a,1,10);
    receiveOffer(a);
    b->capacity[1]=154; b->partial=true;
    assert(MPDecide(&b->node,true,now));
    advance(3*StepsPerSecond);
    assert(a->stock.stock[1]==140 && b->stock.stock[1]==154 && b->node.session.pendingCredit==6);
    // Storage may fill up while the resources travel back.
    a->capacity[1]=140;
    loseOnce=MPResult;
    assert(MPReturnRemainder(&b->node));
    advance(5*StepsPerSecond);
    assert(a->node.session.refund==6 && a->writes==1 && b->writes==1);
    a->capacity[1]=300;
    settle();
    assert(a->writes==2 && b->writes==1 && a->stock.stock[1]==146 && b->stock.stock[1]==154);
    finish();
    puts("PASS abono parcial, devolución del resto, acuse perdido y reembolso tras liberar espacio");
}

static void permanentLoss(void) {
    setup();
    City *a=cities,*b=cities+1;
    offer(a,1,10);
    receiveOffer(a);
    assert(MPDecide(&b->node,true,now));
    // Authorization is already queued on the sender. A disconnect prevents
    // delivery of the debit and the sender cannot assume a refund is due.
    blackout=true;
    advance(55*StepsPerSecond);
    now+=10;
    assert(!MPTick(&a->node,now,&a->stock) && !strcmp(a->node.event,"TIMEOUT"));
    assert(a->node.session.stage==MPDebited && a->node.session.outgoing.id);
    assert(a->stock.stock[1]==140 && b->stock.stock[1]==150 && a->writes==1 && !b->writes);
    blackout=false;
    finish();
    puts("PASS límite de 60 s de silencio, saldo sin confirmar y sin reembolso unilateral");
}

static void load(void) {
    setup();
    drops=copies=0;
    unsigned accepted=0;
    for(int i=0;i<Transfers;i++) {
        int k=i%6,amount=(int[]){1,10,50}[(i/6)%3];
        City *a=cities+(cities[0].stock.stock[k]<cities[1].stock.stock[k]),*b=other(a);
        MPStock expectedA=a->stock,expectedB=b->stock;
        bool accept=i%5!=0;
        loseOnce=accept?(uint16_t[]){MPRequest,MPApprove,MPCommitTrade,MPResult}[i%4]:MPResult;
        duplicate=(i/4)%2==0;
        offer(a,k,amount);
        receiveOffer(a);
        assert(MPDecide(&b->node,accept,now));
        settle();
        if(accept) {
            accepted++;
            expectedA.stock[k]-=amount;
            expectedB.stock[k]+=amount;
        }
        assert(a->writes==accepted && b->writes==accepted);
        assert(!memcmp(&expectedA,&a->stock,sizeof expectedA) && !memcmp(&expectedB,&b->stock,sizeof expectedB));
    }
    assert(drops==Transfers && copies>0);
    finish();
    printf("PASS %u aceptadas, %u rechazadas, %u tramas perdidas y %u duplicadas, seis saldos exactos\n",
           accepted,Transfers-accepted,drops,copies);
}
int main(void) {
    hidden();
    interruptions();
    fullStore();
    replay();
    returnRemainder();
    permanentLoss();
    load();
}

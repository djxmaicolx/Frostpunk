#pragma once
/* Los avisos del otro Mac nunca ejecutan acciones en el motor. Cada ciudad
 * construye con sus propios trabajadores y recursos. No duplicar el coste. */
// Identidad de plantilla en bytes del motor. El ID solo es único por sentido y sala.
static void MPTraceSite(const MPRoom *r,MPBuild b,const char *direction,const char *stage) {
    static const char digits[]="0123456789abcdef";
    char guid[33]={0};
    for(unsigned i=0;i<16;i++) {
        guid[2*i]=digits[b.item.guid[i]>>4]; guid[2*i+1]=digits[b.item.guid[i]&15];
    }
    fprintf(stderr,"[FFMP] SITE host=%d dir=%s id=%u stage=%s template=%s xyz=%.5f,%.5f,%.5f yaw=%.4f\n",
            r->host,direction,b.serial,stage,guid,b.item.x,b.item.y,b.item.z,b.item.yaw);
}
static bool MPCheckSites(MPNode *node,const MPBlueprint *items,unsigned count,unsigned completed,double now) {
    MPWorks *w=&node->works;
    bool reports=w->reportsFrom && node->session.remoteStart==w->reportsFrom;
    w->building=w->awaitingPeer=0;
    for(int direction=0;direction<2;direction++) for(int i=0;i<MPLimit;i++) {
        struct MPWatch *site=direction?&w->receivedSites[i]:&w->sentSites[i];
        MPBuild b=site->order;
        if(!b.serial) continue;
        if(!site->localDone) {
            if(!MPContains(items,count,b.item)) {
                fprintf(stderr,"[FFMP] BUILD_SITE_LOST id=%u incoming=%d\n",b.serial,direction);
                site->order.serial=0; w->diverged=true;
                continue;
            }
            if(!MPContains(items,completed,b.item)) { w->building++; continue; }
            site->localDone=true;
            fprintf(stderr,"[FFMP] BUILD_LOCAL_FINISHED id=%u incoming=%d\n",b.serial,direction);
            if(direction && reports &&
               !MPSend(&node->link,&node->session,MPWorkFinished,&b,sizeof b)) return false;
        }
        if(!direction && reports && !site->remoteDone) { w->awaitingPeer++; continue; }
        if(!direction && site->remoteDone) {
            fprintf(stderr,"[FFMP] BUILD_BOTH_FINISHED id=%u\n",b.serial);
            w->completedUntil=now+4;
        }
        site->order.serial=0;
    }
    return true;
}
/* Mantener el orden local. Una orden ya enviada nunca vuelve a esta lista.
 * Conservar solo mientras siga en el mismo mundo y continúe en el inventario. */
static bool MPDrainWorks(MPNode *node,const MPBlueprint *items,unsigned n,double now) {
    MPWorks *w=&node->works;
    MPRoom *r=&node->room;
    MPObservation *obs=&node->observation;
    while(w->pending) {
        struct MPDeferred job=w->deferred[0];
        if(!MPContains(items,n,job.item)) {
            fprintf(stderr,"[FFMP] BUILD_CANCELLED before_send=1\n");
        } else if(now-job.since>=MPWorkWindow || w->outgoing==UINT32_MAX) {
            fprintf(stderr,"[FFMP] BUILD_EXPIRED before_send=1\n");
            w->diverged=true;
        } else {
            if(obs->held || !obs->received || now-obs->received>=1 || !obs->remote.buildPermit ||
               w->outgoing-w->confirmed>=MPLimit || node->link.stalled || !MPEntry(job.item.guid)) break;
            MPBuild order={r->token,r->peerToken,obs->remote.buildPermit,w->outgoing+1,MPOrder,job.item};
            if(!MPSend(&node->link,&node->session,MPConstruction,&order,sizeof order)) return false;
            MPTraceSite(r,order,"send","OBSERVED");
            w->outgoing=order.serial;
            unsigned slot=order.serial%MPLimit;
            w->sent[slot]=order; w->deadline[slot]=now+6;
            fprintf(stderr,"[FrostMultiplayer] BUILD_SENT id=%u queued_ms=%.0f\n",order.serial,1000*(now-job.since));
        }
        --w->pending;
        memmove(w->deferred,w->deferred+1,sizeof job*w->pending);
    }
    return true;
}
/* Tomar la colección inicial como referencia, sin copiar las estructuras
 * del escenario. Solo se envían altas con entrada de construcción local. */
static bool MPScanWorks(MPNode *node,double now,bool map) {
    MPWorks *w=&node->works;
    MPRoom *r=&node->room;
    MPPoint points[MPMapLimit];
    MPBlueprint items[MPMapLimit];
    unsigned n=0,completed=0;
    int count=MPReadBuildings(points,items,&n,&completed);
    w->readable=count>=0;
    if(count<0) { MPRevoke(w); return true; }
    if(!MPCheckSites(node,items,n,completed,now)) return false;
    if(map && r->host && !node->link.queued && !MPSendBuildings(node,points,count)) return false;
    if(!w->initialized)
        fprintf(stderr,"[FrostMultiplayer] CITY_BASELINE points=%d templates=%u\n",count,n);
    if(w->initialized && (unsigned)count>w->points && n<=w->count) {
        fprintf(stderr,"[FrostMultiplayer] BUILD_UNIDENTIFIED points=%d templates=%u\n",count,n);
        w->diverged=true;
    }
    w->points=(unsigned)count;
    for(unsigned i=0;w->initialized && i<n;i++) {
        MPBlueprint b=items[i];
        if(MPContains(w->known,w->count,b)) continue;
        if(!MPEntry(b.guid)) {
            fprintf(stderr,"[FrostMultiplayer] BUILD_UNSUPPORTED\n");
            w->diverged=true; continue;
        }
        if(MPContains(items,i,b)) continue;
        // No reflejar una orden remota que ya espera la validación del motor.
        bool incoming=false;
        for(unsigned j=0;j<w->waiting;j++)
            if(w->expires[j]>now && MPContains(&w->queue[j].item,1,b)) incoming=true;
        if(incoming) continue;
        if(w->pending>=MPLimit) {
            fprintf(stderr,"[FFMP] BUILD_QUEUE_FULL\n");
            w->diverged=true; continue;
        }
        w->deferred[w->pending++]=(struct MPDeferred){b,now};
        fprintf(stderr,"[FFMP] BUILD_QUEUED pending=%u\n",w->pending);
    }
    memcpy(w->known,items,n*sizeof *items); w->count=n; w->initialized=true;
    return MPDrainWorks(node,items,n,now);
}
static bool MPProcessWork(MPNode *node,const FFTrainerSnapshot *city,double now) {
    MPWorks *w=&node->works;
    if(!w->waiting) return true;
    MPBuild b=w->queue[0];
    bool ok=false,busy=false;
    if(now<w->expires[0] && (!w->initialized || !w->readable)) return true;
    const char *stage=w->expires[0]?"EXPIRED":"PERMIT";
    MPStock before={.stock={-1,-1,-1,-1,-1,-1}},after=before;
    if(now>=w->expires[0]) fprintf(stderr,"[FFMP] BUILD_BLOCKED id=%u reason=%s\n",
        b.serial,w->expires[0]?"expired":"permit");
    if(now<w->expires[0] && w->initialized && w->readable) {
        ok=MPContains(w->known,w->count,b.item);
        stage=ok?"MATCH_EXISTING":"SITE_LIMIT";
        if(!ok && w->count<MPMapLimit) {
            char label[32]={0};
            bool placed=MPTryPlacement(city,b.item,&busy,label,&stage,&before);
            if(busy) return true;
            if(label[0]) {
                MPPoint points[MPMapLimit];
                MPBlueprint items[MPMapLimit];
                unsigned n=0,completed=0;
                FFTrainerSnapshot current;
                if(placed) {
                    /* Suprimir el eco incluso si el alta llega un fotograma después. */
                    w->known[w->count++]=b.item;
                    stage="PLACED_CONTEXT_UNKNOWN";
                    if(!MPSnapshot(&current,NO) && MPSameCity(city,&current)) {
                        after=MPExport(&current);
                        int count=MPReadBuildings(points,items,&n,&completed);
                        ok=count>=0 && MPContains(items,n,b.item);
                        stage=ok?"PLACED_VERIFIED":count<0?"PLACED_UNREADABLE":"PLACED_NOT_FOUND";
                        if(ok) w->points=(unsigned)count;
                    }
                }
                const char *detail=NULL;
                services->publish(@{@"run":@(services->run),@"kind":@"MPBuild",@"verified":@(ok),
                    @"serial":@(b.serial),@"placed":@(placed),@"busy":@(busy)},label,&detail);
            }
        }
    }
    fprintf(stderr,"[FrostMultiplayer] BUILD_REPLY id=%u verified=%d\n",b.serial,ok);
    MPTraceSite(&node->room,b,"receive",stage);
    fprintf(stderr,"[FFMP] SITE_STOCK id=%u before=%d,%d,%d,%d,%d,%d after=%d,%d,%d,%d,%d,%d\n",
        b.serial,before.stock[0],before.stock[1],before.stock[2],before.stock[3],before.stock[4],before.stock[5],
        after.stock[0],after.stock[1],after.stock[2],after.stock[3],after.stock[4],after.stock[5]);
    if(!ok) { w->diverged=true; w->unverifiedReceived++; }
    b.result=ok?MPPlaced:MPDenied;
    b.source=node->room.token; b.destination=node->room.peerToken;
    if(ok) w->receivedSites[b.serial%MPLimit]=(struct MPWatch){.order=b};
    w->waiting--;
    memmove(w->queue,w->queue+1,w->waiting*sizeof b);
    memmove(w->expires,w->expires+1,w->waiting*sizeof(double));
    return MPSend(&node->link,&node->session,MPConstruction,&b,sizeof b);
}

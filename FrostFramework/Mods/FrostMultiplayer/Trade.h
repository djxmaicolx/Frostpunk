#pragma once
/* Packets only update the state machine. Only MPSettle can apply economic
 * changes in Two Cities, during a verified tick with the city visible. */
static bool MPReadyPair(const MPNode *n) {
    return n->session.connected && !n->room.probe && (!n->room.phase ||
        (n->room.phase==Arrived && n->room.peerPhase==Arrived));
}
static bool MPSameTrade(MPTrade a,MPTrade b) {
    return a.id==b.id && a.kind==b.kind && a.amount==b.amount;
}
static bool MPTradeBusy(const MPSession *s) {
    return s->outgoing.id || s->accepted.id || s->offer.id;
}
static bool MPTradeSend(MPNode *node,int type,MPTrade t) {
    return MPSend(&node->link,&node->session,type,&t,sizeof t);
}
static bool MPRetryTrade(MPNode *node,double now) {
    MPSession *s=&node->session;
    s->retryAt=now+2;
    if(s->stage==MPReturning) return true;
    return MPTradeSend(node,s->stage==MPDebited?MPCommitTrade:
        s->stage==MPCancelling?MPAbortTrade:MPRequest,s->outgoing);
}
static inline bool MPPay(MPNode *node,int kind,int amount,double now) {
    MPSession *s=&node->session;
    MPTrade t={s->nextID+1,kind,amount};
    if(!MPReadyPair(node) || !MPTradeValid(t) || MPTradeBusy(s) || node->holding ||
       node->readOnly || !node->apply || now>=s->deadline || !s->hasStock ||
       now-s->lastCity>5 || s->stock.stock[kind]<0) {
        node->event="UNAVAILABLE"; return true;
    }
    s->outgoing=t; s->nextID=t.id; s->stage=MPProposed;
    node->event="SENDING";
    return MPRetryTrade(node,now);
}
static bool MPCancelTrade(MPNode *node,double now) {
    MPSession *s=&node->session;
    if(s->stage!=MPProposed && s->stage!=MPAuthorized) return true;
    s->stage=MPCancelling;
    node->event="CANCELLING";
    return MPRetryTrade(node,now);
}
/* A retry after a lost receipt must return the same decision.
 * A timeout cannot tell us whether the transfer went through. */
static bool MPFinishTrade(MPNode *node,MPTrade t,int received) {
    MPSession *s=&node->session;
    s->completed=t;
    s->cached=(MPTrade){t.id,received==t.amount?1:-1,received};
    s->offer=s->accepted=(MPTrade){0}; s->pendingCredit=0;
    node->event=received==t.amount?"RECEIVED":received?"PARTIAL":"REJECTED";
    return MPTradeSend(node,MPResult,s->cached);
}
static inline bool MPDecide(MPNode *node,bool accept,double now) {
    MPSession *s=&node->session;
    MPTrade t=s->offer;
    if(!t.id || !MPReadyPair(node)) return true;
    if(!accept) return MPFinishTrade(node,t,0);
    if(node->holding || node->readOnly || !node->apply || now>=s->deadline) {
        node->event="UNAVAILABLE"; return true;
    }
    s->accepted=t; s->offer=(MPTrade){0};
    node->event="APPROVED";
    return MPTradeSend(node,MPApprove,t);
}
static inline bool MPReturnRemainder(MPNode *node) {
    MPSession *s=&node->session;
    if(!s->accepted.id || !s->pendingCredit) return true;
    return MPFinishTrade(node,s->accepted,s->accepted.amount-s->pendingCredit);
}
static bool MPTradeReceive(MPNode *node,int type,MPTrade t) {
    MPSession *s=&node->session;
    if(!MPReadyPair(node) || !t.id) return false;
    if(type==MPResult) {
        if(t.id!=s->outgoing.id || s->stage==MPReturning) return true;
        if(!((t.kind==1 && t.amount==s->outgoing.amount) ||
           (t.kind==-1 && t.amount>=0 && t.amount<s->outgoing.amount))) return false;
        if(s->stage!=MPDebited && t.amount) return false;
        if(s->stage==MPDebited && t.amount<s->outgoing.amount) {
            s->refund=s->outgoing.amount-t.amount;
            s->stage=MPReturning; s->drainAt=0;
            node->event="RETURNING";
        } else {
            node->event=t.amount?"SENT":s->stage==MPCancelling?"CANCELLED":"REJECTED";
            s->outgoing=(MPTrade){0}; s->stage=MPIdleTrade;
        }
        return true;
    }
    if(!MPTradeValid(t)) return false;
    if(type==MPApprove) {
        if(t.id!=s->outgoing.id) return true;
        if(!MPSameTrade(t,s->outgoing)) return false;
        if(s->stage==MPProposed) s->stage=MPAuthorized;
        return true;
    }
    if(t.id<s->completed.id) return true;
    if(t.id==s->completed.id)
        return MPSameTrade(t,s->completed) && MPTradeSend(node,MPResult,s->cached);
    if((s->offer.id && !MPSameTrade(t,s->offer)) ||
       (s->accepted.id && !MPSameTrade(t,s->accepted))) return false;
    if(type==MPAbortTrade) {
        if(s->pendingCredit) return false;
        return MPFinishTrade(node,t,0);
    }
    if(type==MPCommitTrade) {
        if(!s->accepted.id) return false;
        if(!s->pendingCredit) { s->pendingCredit=t.amount; s->drainAt=0; }
        return true;
    }
    if(type!=MPRequest) return false;
    if(s->accepted.id) return MPTradeSend(node,MPApprove,t);
    if(s->offer.id) return true;
    if(s->outgoing.id || node->readOnly || !node->apply) return MPFinishTrade(node,t,0);
    s->offer=t; node->event="OFFER";
    return true;
}
static bool MPSettle(MPNode *node,double now) {
    MPSession *s=&node->session;
    if(node->holding || node->readOnly || !node->apply || !MPReadyPair(node)) return true;
    if(s->stage==MPAuthorized) {
        /* Do not debit stock while the peer is unavailable. */
        if(s->peerHidden || !s->hasStock || now-s->lastCity>5 || node->link.queued) return true;
        MPTrade t=s->outgoing;
        int a=node->apply(node->context,t.kind,-t.amount);
        if(!a) {
            if(!MPCancelTrade(node,now)) return false;
            node->event="NO_DEBIT";
            return true;
        }
        if(a!=-t.amount) {
            if(a>0 || a< -t.amount || node->apply(node->context,t.kind,-a)!=-a) {
                node->event="UNKNOWN"; return false;
            }
            if(!MPCancelTrade(node,now)) return false;
            node->event="NO_DEBIT";
            return true;
        }
        s->stage=MPDebited; node->event="IN_TRANSIT";
        return MPRetryTrade(node,now);
    }
    if(now<s->drainAt || (!s->pendingCredit && !s->refund)) return true;
    bool refund=s->refund>0;
    int *left=refund?&s->refund:&s->pendingCredit;
    MPTrade t=refund?s->outgoing:s->accepted;
    int a=node->apply(node->context,t.kind,*left);
    if(a<0 || a>*left) { node->event="UNKNOWN"; return false; }
    *left-=a;
    if(*left) {
        if(!s->drainAt || a) node->event=refund?"REFUND_WAIT":"DOCK";
        s->drainAt=now+1;
        return true;
    }
    if(!refund) return MPFinishTrade(node,t,t.amount);
    s->outgoing=(MPTrade){0}; s->stage=MPIdleTrade;
    node->event="REFUNDED";
    return true;
}

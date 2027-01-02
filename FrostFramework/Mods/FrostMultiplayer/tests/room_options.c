/* Check all 14 maps and 14 option bits without a network or game engine.
 * Keep assertions enabled. */
#include "../Room.h"
#ifdef NDEBUG
#error Se necesitan comprobaciones de assert.
#endif
#include <assert.h>

/* Independent check of the room decoder. Zero represents Medium
 * for any hidden rows. */
static bool allowed(unsigned map,unsigned bits) {
    unsigned variant=bits&3;
    bool generator=(bits&(3u<<10))!=0;
    bool weatherSwitch=(bits&(1u<<12))!=0;
    bool settlements=(bits&(1u<<13))!=0;
    if(map<=6) return !variant && !weatherSwitch && !settlements && (map==5 || !generator);
    if(variant>2 || (bits&(3u<<6)) || (variant!=1 && generator)) return false;
    bool hazards=variant?weatherSwitch:!weatherSwitch;
    return !settlements || hazards;
}

int main(void) {
    unsigned pass=0,reject=0;
    for(unsigned map=1;map<=14;map++) for(unsigned options=0; options<16384; options++) {
        MPRoom a={.host=true,.token=111,.map=map,.options=options,.phase=Waiting,.expires=60};
        MPRoom b={.token=222,.phase=Waiting,.expires=60};
        RoomPacket state=roomState(&a),wrong=state;
        assert(state.version==7);
        wrong.version=4; assert(!roomReceive(&b,wrong,1));
        wrong.version=6; assert(!roomReceive(&b,wrong,1));
        wrong=state; wrong.source=222; assert(!roomReceive(&b,wrong,1));
        wrong=state; wrong.phase=Accepted; wrong.destination=222; assert(!roomReceive(&b,wrong,1));
        assert(!b.peerToken && !b.map && !b.peerPhase && b.phase==Waiting);
        assert(MPOptionsValid(map,options)==allowed(map,options));
        if(!allowed(map,options)) {
            assert(!roomReceive(&b,state,1));
            reject++; continue;
        }
        assert(roomReceive(&b,state,2));
        assert(roomReceive(&a,roomState(&b),3));
        assert(roomReceive(&b,roomState(&a),4));
        assert(!roomReceive(&b,state,5));
        assert(!roomAction(&a,5));
        assert(roomAction(&b,6));
        assert(roomReceive(&a,roomState(&b),7));
        assert(roomAction(&a,8));
        assert(roomReceive(&b,roomState(&a),9));
        roomMove(&a,Prepared,10); roomMove(&b,Prepared,10);
        assert(roomReceive(&a,roomState(&b),11));
        assert(roomReceive(&b,roomState(&a),12));
        assert(roomReceive(&a,roomState(&b),13));
        a.sentAt=13;
        assert(roomReceive(&b,roomState(&a),13.1));
        assert(roomReceive(&a,roomState(&b),13.2));
        assert(a.startAt>15.09 && a.startAt<15.11 && b.startAt>15.09 && b.startAt<15.11);
        roomMove(&a,Loading,15.2); roomMove(&b,Loading,15.2);
        assert(roomReceive(&b,roomState(&a),15.3));
        assert(roomReceive(&a,roomState(&b),15.4));
        roomMove(&a,Arrived,16);
        assert(roomReceive(&b,roomState(&a),16.1));
        roomMove(&b,Arrived,35);
        assert(roomReceive(&a,roomState(&b),35.1));
        assert(a.peerPhase==Arrived && b.peerPhase==Arrived);
        assert(a.map==b.map && a.options==b.options);
        pass++;
    }
    // Five stories have four rows, one has five. Each endless map has
    // two three-row variants and one four-row variant, with three
    // allowed combinations of switches.
    assert(pass==5*256+1024+8*(64+256+64)*3 && pass+reject==14*16384);
    printf("PASS %u valid, %u rejected, %u total\n",pass,reject,pass+reject);
}

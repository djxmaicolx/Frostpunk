/* Valores sintéticos para probar el nombre con la biblioteca de prueba en un
 * directorio temporal. La prueba nunca inicia Steam ni Frostpunk. */
#include <stdint.h>
#include "../Room.h"
#include <stdbool.h>
#include <assert.h>
#include <string.h>
static int token;
static uint64_t me=76561198000000000ULL;
static uint64_t sender,accepted,recipient;
static unsigned char packet[40],sent[40];
static bool pending;
static MPMessage replies[2];
static unsigned replyIndex=2;
static uint64_t roomToken,roomHost;
void FakeRoom(uint64_t value) { roomToken=value; }
typedef struct {void (**methods)(void); unsigned char flags; int number;} Callback;
static Callback *listener;
void SteamAPI_RegisterCallback(Callback *cb,int number) {
    assert(!listener && number==1202 && cb->number==1202);
    assert(((int(*)(Callback *))cb->methods[2])(cb)==8);
    listener=cb; cb->flags=1;
}
void SteamAPI_UnregisterCallback(Callback *cb) {
    assert(listener==cb); listener=NULL; cb->flags=0;
}
int SteamAPI_ISteamFriends_GetFriendRelationship(void *p,uint64_t who) {
    return who==76561198000000002ULL?3:0;
}
const char *SteamAPI_ISteamFriends_GetFriendPersonaName(void *p,uint64_t who) { return "Valle Azul"; }
void FakeAccount(uint64_t owner) { me=owner; }
void FakeOffer(uint64_t from,const void *data) {
    sender=from; memcpy(packet,data,40); pending=true; accepted=0;
    if(listener) ((void(*)(Callback *,void *))listener->methods[0])(listener,&from);
}
uint64_t FakeAccepted(void) { return accepted; }
uint64_t FakeSent(void *data) { memcpy(data,sent,40); return recipient; }
bool SteamAPI_ISteamNetworking_AcceptP2PSessionWithUser(void *p,uint64_t who) {
    accepted=who; return true;
}
bool SteamAPI_ISteamNetworking_CloseP2PChannelWithUser(void *p,uint64_t who,int channel) { return true; }
bool SteamAPI_ISteamNetworking_SendP2PPacket(void *p,uint64_t to,const void *data,uint32_t n,int kind,int channel) {
    if(channel==0x464d) {
        assert(n==40 && kind==2); recipient=to; memcpy(sent,data,40);
    } else {
        assert(channel==17);
        const MPMessage *m=data;
        if(roomToken && m->header.type==MPHello) {
            roomHost=to;
            replies[0].header=(MPHeader){MPMagic,MPVersion,MPAck,1,sizeof(MPGreeting),to,m->header.session};
            memcpy(replies[0].data,m->data,sizeof(MPGreeting));
            strcpy((char *)replies[0].data,"Ciudad del Norte");
            replies[1].header=(MPHeader){MPMagic,MPVersion,MPLobby,2,sizeof(RoomPacket),to,m->header.session};
            uint32_t fields[4];
            memcpy(fields,packet,sizeof fields);
            RoomPacket r={roomToken,0,fields[1]==1?MPOneCityRoom:MPTwoCitiesRoom,1,
                          fields[2]|((fields[3]>>1)<<8),Waiting};
            memcpy(replies[1].data,&r,sizeof r);
            roomToken=0; replyIndex=0;
        } else if(m->header.type==MPLobby && replyIndex==2 && replies[1].header.sequence==2) {
            RoomPacket r,peer;
            memcpy(&r,replies[1].data,sizeof r); memcpy(&peer,m->data,sizeof peer);
            if(peer.destination==r.source) {
                r.destination=peer.source;
                memcpy(replies[1].data,&r,sizeof r);
                replies[1].header.sequence=3; replyIndex=1;
            }
        }
    }
    return true;
}
bool SteamAPI_ISteamNetworking_IsP2PPacketAvailable(void *p,uint32_t *n,int channel) {
    if(channel==17 && replyIndex<2) { *n=32+replies[replyIndex].header.length; return true; }
    if(channel!=0x464d || !pending) return false;
    *n=40; return true;
}
bool SteamAPI_ISteamNetworking_ReadP2PPacket(void *p,void *data,uint32_t cap,uint32_t *n,uint64_t *from,int channel) {
    if(channel==17 && replyIndex<2) {
        *n=32+replies[replyIndex].header.length;
        assert(cap>=*n);
        memcpy(data,&replies[replyIndex++],*n); *from=roomHost; return true;
    }
    assert(channel==0x464d && pending && cap>=40);
    *n=40; *from=sender; memcpy(data,packet,40); pending=false; return true;
}
void *SteamAPI_SteamUser_v021(void) { return &token; }
void *SteamAPI_SteamNetworking_v006(void) { return &token; }
void *SteamAPI_SteamFriends_v017(void) { return &token; }
const char *SteamAPI_ISteamFriends_GetPersonaName(void *p) { return p==&token?"Capitán Norte":0; }
bool SteamAPI_ISteamUser_BLoggedOn(void *p) { return p==&token; }
uint64_t SteamAPI_ISteamUser_GetSteamID(void *p) { return p==&token?me:0; }
static uint32_t missingDLC;
void FakeMissingDLC(uint32_t value) { missingDLC=value; }
void *SteamAPI_SteamApps_v008(void) { return &token; }
bool SteamAPI_ISteamApps_BIsDlcInstalled(void *p,uint32_t id) {
    assert(p==&token && (id==1125020 || id==1146960 || id==1147010));
    return id!=missingDLC;
}

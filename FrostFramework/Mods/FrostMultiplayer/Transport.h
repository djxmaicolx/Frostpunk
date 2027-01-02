#pragma once
#include "Wire.h"
#include <arpa/inet.h>
#include <sys/socket.h>
#include <netinet/tcp.h>
#include <fcntl.h>
#include <poll.h>
#include <unistd.h>
#include <errno.h>
#include <dlfcn.h>

/* El juego es el propietario de Steam y de su bucle de callbacks. */
typedef struct {
    void *net;
    uint64_t user, peer;
    bool (*send)(void *,uint64_t,const void *,uint32_t,int,int);
    bool (*available)(void *,uint32_t *,int);
    bool (*read)(void *,void *,uint32_t,uint32_t *,uint64_t *,int);
    bool (*accept)(void *,uint64_t);
    bool (*closeChannel)(void *,uint64_t,int);
} MPSteam;

static bool MPSteamLoad(MPSteam *steam,void *handle,bool activate) {
    if(!handle) return false;
    void *(*user)(void)=dlsym(handle,"SteamAPI_SteamUser_v021");
    void *(*net)(void)=dlsym(handle,"SteamAPI_SteamNetworking_v006");
    bool (*online)(void *)=dlsym(handle,"SteamAPI_ISteamUser_BLoggedOn");
    uint64_t (*identity)(void *)=dlsym(handle,"SteamAPI_ISteamUser_GetSteamID");
    steam->send=dlsym(handle,"SteamAPI_ISteamNetworking_SendP2PPacket");
    steam->available=dlsym(handle,"SteamAPI_ISteamNetworking_IsP2PPacketAvailable");
    steam->read=dlsym(handle,"SteamAPI_ISteamNetworking_ReadP2PPacket");
    steam->accept=dlsym(handle,"SteamAPI_ISteamNetworking_AcceptP2PSessionWithUser");
    steam->closeChannel=dlsym(handle,"SteamAPI_ISteamNetworking_CloseP2PChannelWithUser");
    if(!user || !net || !online || !identity || !steam->send || !steam->available ||
       !steam->read || !steam->accept || !steam->closeChannel) return false;
    if(!activate) return true;
    void *u=user();
    if(!u || !online(u)) return false;
    steam->user=identity(u);
    steam->net=net();
    return steam->user && steam->net;
}

enum { MPIdle, MPListen, MPConnecting, MPStream, MPP2P };
typedef struct {
    int mode, fd;
    struct in_addr expected;
    MPSteam steam;
    uint8_t input[65540],output[8192];
    size_t used,queued;
    bool sharedCity, twoCities;
    double stalled;
} MPLink;

static void MPStop(MPLink *l) {
    if(l->mode==MPP2P) l->steam.closeChannel(l->steam.net,l->steam.peer,MPChannel);
    else if(l->mode!=MPIdle) close(l->fd);
    *l=(MPLink){0};
}
static bool MPSocket(int fd) {
    int yes=1;
    struct sockaddr_storage address;
    socklen_t length=sizeof address;
    if(!getsockname(fd,(struct sockaddr *)&address,&length) && address.ss_family==AF_INET)
        (void)setsockopt(fd,IPPROTO_TCP,TCP_NODELAY,&yes,sizeof yes);
    return fcntl(fd,F_SETFL,O_NONBLOCK)==0 && fcntl(fd,F_SETFD,FD_CLOEXEC)==0 &&
           setsockopt(fd,SOL_SOCKET,SO_NOSIGPIPE,&yes,sizeof yes)==0;
}
static bool MPPrivate(struct in_addr ip) {
    uint32_t x=ntohl(ip.s_addr);
    return (x>>24)==10 || (x>>20)==0xac1 || (x>>16)==0xc0a8 || x==0x7f000001;
}
static bool MPLan(MPLink *l,const char *address,bool host,uint16_t port) {
    struct sockaddr_in a={.sin_len=sizeof a,.sin_family=AF_INET,.sin_port=htons(port)};
    if(inet_pton(AF_INET,address,&a.sin_addr)!=1 || !MPPrivate(a.sin_addr)) return false;
    l->expected=a.sin_addr;
    int fd=socket(AF_INET,SOCK_STREAM,0);
    if(fd<0) return false;
    bool ok=MPSocket(fd);
    if(host) {
        int yes=1;
        if(ntohl(a.sin_addr.s_addr)!=INADDR_LOOPBACK) a.sin_addr.s_addr=htonl(INADDR_ANY);
        ok=ok && !setsockopt(fd,SOL_SOCKET,SO_REUSEADDR,&yes,sizeof yes) &&
            !bind(fd,(struct sockaddr *)&a,sizeof a) && !listen(fd,2);
    } else ok=ok && (!connect(fd,(struct sockaddr *)&a,sizeof a) || errno==EINPROGRESS);
    if(!ok) { close(fd); return false; }
    l->mode=host?MPListen:MPConnecting;
    l->fd=fd;
    return true;
}
static bool MPBlocked(void) { return errno==EAGAIN || errno==EWOULDBLOCK || errno==EINTR; }
static bool MPFlush(MPLink *l) {
    if(l->mode==MPP2P) {
        // Steam solo permite repetir los envíos que no aceptó. Mantener el orden.
        while(l->queued) {
            uint32_t n=0;
            memcpy(&n,l->output,4); n=ntohl(n);
            if(n<32 || n>sizeof(MPMessage) || n+4>l->queued) return false;
            if(!l->steam.send(l->steam.net,l->steam.peer,l->output+4,n,2,MPChannel)) return true;
            l->queued-=n+4; memmove(l->output,l->output+n+4,l->queued);
        }
        return true;
    }
    if(l->mode!=MPStream) return false;
    if(l->queued) {
        ssize_t n=send(l->fd,l->output,l->queued,0);
        if(n<0 && !MPBlocked()) return false;
        if(n>0) { l->queued-=n; memmove(l->output,l->output+n,l->queued); }
    }
    return true;
}
static bool MPPump(MPLink *l) {
    if(l->mode==MPP2P) return MPFlush(l);
    if(l->mode==MPListen) {
        struct sockaddr_in peer;
        socklen_t len=sizeof peer;
        int fd=accept(l->fd,(struct sockaddr *)&peer,&len);
        if(fd<0) return MPBlocked();
        if(peer.sin_addr.s_addr!=l->expected.s_addr || !MPSocket(fd)) { close(fd); return true; }
        close(l->fd); l->fd=fd; l->mode=MPStream;
    }
    if(l->mode==MPConnecting) {
        struct pollfd p={.fd=l->fd,.events=POLLOUT};
        int ready=poll(&p,1,0);
        if(!ready) return true;
        int error=0;
        socklen_t size=sizeof error;
        if(ready<0 || getsockopt(l->fd,SOL_SOCKET,SO_ERROR,&error,&size) || error) return false;
        l->mode=MPStream;
    }
    if(l->mode!=MPStream) return false;
    if(!MPFlush(l)) return false;
    if(l->used<sizeof l->input) {
        ssize_t n=recv(l->fd,l->input+l->used,sizeof l->input-l->used,0);
        if(!n || (n<0 && !MPBlocked())) return false;
        if(n>0) l->used+=n;
    }
    return true;
}
static bool MPSend(MPLink *l,MPSession *s,uint16_t type,const void *data,uint32_t size) {
    if(!MPSize(type,size) || size>MPTextLimit || s->seq==UINT32_MAX) return false;
    MPMessage m={{MPMagic,MPVersion,type,++s->seq,size,s->local,s->started},{0}};
    memcpy(m.data,data,size);
    bool transient=(l->sharedCity && type==MPObservationPacket) || (l->twoCities && type==MPCity) ||
        ((l->sharedCity || l->twoCities) && (type==MPPulse || type==MPLobby));
    if(l->mode==MPP2P) {
        if(!l->queued && l->steam.send(l->steam.net,l->steam.peer,&m,32+size,2,MPChannel)) return true;
        if(!l->sharedCity && !l->twoCities) return false;
        // Las muestras de posición y latido se renuevan en el siguiente ciclo.
        if(transient) return true;
    } else if(l->mode!=MPStream) return false;
    else if(transient && l->queued>6144) return true;
    uint32_t prefix=htonl(32+size);
    if(l->queued+36+size>sizeof l->output) return false;
    memcpy(l->output+l->queued,&prefix,4);
    memcpy(l->output+l->queued+4,&m,32+size);
    l->queued+=36+size;
    return true;
}
/* 1 = paquete completo, 0 = esperar, -1 = error. */
static int MPNext(MPLink *l,MPSession *s,MPMessage *m) {
    uint32_t n=0;
    if(l->mode==MPP2P) {
        MPSteam *p=&l->steam;
        if(!p->available(p->net,&n,MPChannel)) return 0;
        uint64_t from=0;
        if(n>sizeof l->input || !p->read(p->net,l->input,sizeof l->input,&n,&from,MPChannel)) return -1;
        if(from!=p->peer) return 0;
        return MPParse(s,l->input,n,m)?1:0;
    }
    if(l->used<4) return 0;
    memcpy(&n,l->input,4); n=ntohl(n);
    if(n<32 || n>sizeof *m) return -1;
    if(l->used<n+4) return 0;
    bool ok=MPParse(s,l->input+4,n,m);
    l->used-=n+4;
    memmove(l->input,l->input+n+4,l->used);
    return ok?1:-1;
}

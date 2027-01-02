/* Contraparte TCP para el banco. Codificación explícita e independiente de Wire.h. */
#include <arpa/inet.h>
#include <netinet/tcp.h>
#include <sys/socket.h>
#include <unistd.h>

static int peerSocket;
static uint32_t peerSequence;
static bool peerAck,peerStock;
static uint8_t peerPrevious[3][12];
static unsigned peerRetries;
static void peerPut(uint8_t *p, uint32_t v) {
    for (unsigned i=0;i<4;i++) p[i]=(uint8_t)(v>>(8*i));
}
static uint32_t peerRead(const uint8_t *p) {
    return p[0] | ((uint32_t)p[1]<<8) | ((uint32_t)p[2]<<16) | ((uint32_t)p[3]<<24);
}
static void peerSend(uint8_t type,const void *payload,size_t count) {
    assert(count<=240);
    uint8_t frame[36+240]={0};
    uint32_t length=htonl(32+count);
    memcpy(frame,&length,4);
    memcpy(frame+4,"FBP1",4);
    frame[8]=17;
    frame[10]=type;
    peerPut(frame+12,++peerSequence);
    peerPut(frame+16,(uint32_t)count);
    peerPut(frame+20,77);
    peerPut(frame+28,10000);
    memcpy(frame+36,payload,count);
    for (size_t off=0;off<36+count;) {
        ssize_t sent=send(peerSocket,frame+off,36+count-off,0);
        assert(sent>0);
        off+=(size_t)sent;
    }
}
static void peerTrade(uint8_t type,uint32_t ident,int kind,int amount) {
    uint8_t payload[12];
    peerPut(payload,ident);
    peerPut(payload+4,(uint32_t)kind);
    peerPut(payload+8,(uint32_t)amount);
    peerSend(type,payload,sizeof payload);
}
static void peerRefresh(void) {
    uint8_t city[40]={[0]=52,[4]=31,[8]=16,[12]=2,[16]=4,[20]=8};
    memset(city+32,0xff,8);
    peerSend(4,city,sizeof city);
}
static void peerConnect(void) {
    peerSequence=peerRetries=0;
    memset(peerPrevious,0,sizeof peerPrevious);
    peerAck=peerStock=false;
    peerSocket=socket(AF_INET,SOCK_STREAM,0);
    assert(peerSocket>=0);
    struct sockaddr_in local={.sin_family=AF_INET,.sin_port=htons(27020),
                              .sin_addr.s_addr=htonl(INADDR_LOOPBACK)};
    int one=1;
    struct timeval timeout={1,0};
    assert(!connect(peerSocket,(struct sockaddr *)&local,sizeof local));
    assert(!setsockopt(peerSocket,IPPROTO_TCP,TCP_NODELAY,&one,sizeof one));
    assert(!setsockopt(peerSocket,SOL_SOCKET,SO_RCVTIMEO,&timeout,sizeof timeout));
    uint8_t hello[136]="Valle Azul";
    memcpy(hello+64,"Test",4);
    peerPut(hello+128,10000);
    peerSend(1,hello,sizeof hello);
    peerRefresh();
    const char chat[]="¿Te hace falta madera?";
    peerSend(5,chat,sizeof chat-1);
    peerTrade(10,1,1,10);
}
static uint32_t peerExpect(unsigned type,uint32_t ident,int kind,int amount) {
    for (int i=0;i<32;i++) {
        uint32_t length;
        assert(recv(peerSocket,&length,4,MSG_WAITALL)==4);
        length=ntohl(length);
        uint8_t frame[272];
        assert(length>=32 && length<=sizeof frame);
        assert(recv(peerSocket,frame,length,MSG_WAITALL)==length);
        assert(!memcmp(frame,"FBP1\x11\x00",6) && peerRead(frame+12)==length-32);
        const uint8_t *data=frame+32;
        unsigned actual=frame[6] | frame[7]<<8;
        switch(actual) {
            case 1: case 3: break; // Handshake and heartbeats.
            case 2:
                assert(length==168 && !memcmp(data,"Capitán Norte",sizeof "Capitán Norte"));
                peerAck=true;
                break;
            case 4:
                assert(length==72 && (peerStock || (peerRead(data)==100 && peerRead(data+20)==105)));
                peerStock=true;
                break;
            default:
                assert(peerAck && peerStock && length==44 && peerRead(data));
                // When a check takes over two seconds, the mod may resend the
                // offer, commit or cancellation before receiving a receipt.
                if(actual==10 || actual==18 || actual==19) {
                    uint8_t *previous=peerPrevious[actual==10?0:actual==18?1:2];
                    if(peerRead(previous)==peerRead(data)) {
                        assert(!memcmp(previous,data,12));
                        peerRetries++;
                        continue;
                    }
                    memcpy(previous,data,12);
                }
                assert(actual==type);
                assert(peerRead(data) && (!ident || peerRead(data)==ident));
                assert(peerRead(data+4)==(uint32_t)kind && peerRead(data+8)==(uint32_t)amount);
                return peerRead(data);
        }
    }
    assert(false);
    return 0;
}
static void peerClose(void) { close(peerSocket); }

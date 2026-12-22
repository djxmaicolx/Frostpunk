/* Contraparte TCP para el banco. Codificación explícita e independiente de Wire.h. */
#include <arpa/inet.h>
#include <netinet/tcp.h>
#include <sys/socket.h>
#include <unistd.h>

static int peerSocket;
static void peerPut(uint8_t *p, uint32_t v) {
    for (unsigned i=0;i<4;i++) p[i]=(uint8_t)(v>>(8*i));
}
static uint32_t peerRead(const uint8_t *p) {
    return p[0] | ((uint32_t)p[1]<<8) | ((uint32_t)p[2]<<16) | ((uint32_t)p[3]<<24);
}
static void peerSend(uint8_t type, uint32_t seq, const void *payload, size_t count) {
    assert(count<=240);
    uint8_t frame[36+240]={0};
    uint32_t length=htonl(32+count);
    memcpy(frame,&length,4);
    memcpy(frame+4,"FBP1",4);
    frame[8]=16;
    frame[10]=type;
    peerPut(frame+12,seq);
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
static void peerConnect(void) {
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
    peerSend(1,1,hello,sizeof hello);
    peerSend(12,2,(uint8_t[12]){[4]=1},12);
    peerSend(13,3,(uint8_t[20]){[8]=1},20);
    uint8_t city[40]={[0]=52,[4]=31,[8]=16,[12]=2,[16]=4,[20]=8};
    memset(city+32,0xff,8);
    peerSend(4,4,city,sizeof city);
    const char chat[]="¿Te hace falta madera?";
    peerSend(5,5,chat,sizeof chat-1);
    peerSend(10,6,(uint8_t[12]){1,[4]=1,[8]=10},12);
}
static void peerCheck(void) {
    bool ack=false,city=false,trade=false;
    for (int i=0;i<10;i++) {
        uint32_t length;
        assert(recv(peerSocket,&length,4,MSG_WAITALL)==4);
        length=ntohl(length);
        uint8_t frame[272];
        assert(length>=32 && length<=sizeof frame);
        assert(recv(peerSocket,frame,length,MSG_WAITALL)==length);
        assert(!memcmp(frame,"FBP1\x10\x00",6) && peerRead(frame+12)==length-32);
        const uint8_t *data=frame+32;
        switch (frame[6] | frame[7]<<8) {
            case 2:
                assert(length==168 && !memcmp(data,"Capitán Norte",sizeof "Capitán Norte"));
                ack=true;
                break;
            case 4:
                assert(length==72 && peerRead(data)==100 && peerRead(data+20)==105);
                city=true;
                break;
            case 11:
                assert(length==44 && peerRead(data)==1 && peerRead(data+4)==1 && peerRead(data+8)==10);
                trade=true;
                break;
            case 10: {
                assert(ack && city && trade && length==44);
                assert(peerRead(data) && !peerRead(data+4) && peerRead(data+8)==1);
                uint8_t reject[12]={0};
                memcpy(reject,data,4);
                peerPut(reject+4,UINT32_MAX);
                peerSend(11,7,reject,sizeof reject);
                return;
            }
        }
    }
    assert(false);
}
static void peerClose(void) { close(peerSocket); }

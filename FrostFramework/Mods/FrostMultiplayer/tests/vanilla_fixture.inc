typedef void (*TestClick)(void *,void *);
typedef struct { uintptr_t ref; TestClick fn; uintptr_t delta; unsigned type,flags; uintptr_t data; } TestHandler;
static void removeTest(void *button,void *owner,int event) {
    assert(!event && button && owner);
    storeInt((uintptr_t)button+0x260,0);
}
static void addTest(void *button,void *owner,TestClick fn,uintptr_t delta,int event,uintptr_t data,unsigned flags) {
    uintptr_t obj=(uintptr_t)button;
    int count=1;
    assert(!delta && !event && flags==1 && fastRead(obj+0x260,&count,4) && !count);
    TestHandler handler={obj+0x410,fn,delta,event,flags,data};
    storePointer(obj+0x410,(uintptr_t)owner);
    storePointer(obj+0x258,obj+0x440);
    memory[@(obj+0x440).stringValue]=[NSData dataWithBytes:&handler length:sizeof handler];
    storeInt(obj+0x260,1);
}
static void closeTest(void *ptr,bool instant) {
    assert(!instant && browsing);
    assert((uintptr_t)ptr==0x960000); browseCloses++; storeInt(0x940000,88);
}
static void arrowTest(void *ptr,void *info) {
    uintptr_t field=(uintptr_t)ptr+((uintptr_t)ptr==0x9a0000?0x110:0x1c0);
    int index=0;
    assert(browsing && fastRead(field,&index,4));
    storeInt(field,index+(int)((intptr_t *)info)[3]);
}
static uintptr_t testButton(int which) {
    uintptr_t safe=0,obj=0;
    int offsets[]={0x110,0x138,0x140};
    assert(fastRead(0x960000+offsets[which],&safe,8) && fastRead(safe,&obj,8));
    return obj;
}
static void panelTest(void) {
    for(int i=0;i<3;i++) {
        uintptr_t obj=testButton(i);
        storeInt(obj+0x260,0);
        addTest((void *)obj,(void *)0x960000,i?arrowTest:startMap,0,0,i==1?UINTPTR_MAX:i?1:0,1);
    }
}
static void fireTest(int which) {
    TestHandler handler;
    assert(fastRead(testButton(which)+0x440,&handler,sizeof handler));
    uintptr_t event[]={0,0,0,handler.data};
    handler.fn((void *)0x960000,event);
}

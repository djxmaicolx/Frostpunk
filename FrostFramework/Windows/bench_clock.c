// Banco PE con objetos sintéticos propios. No abre Frostpunk ni ningún otro proceso.
#define WIN32_LEAN_AND_MEAN
#include "behavior_clock.h"
#undef NDEBUG
#include <assert.h>

static void store(void *p,uintptr_t n) { memcpy(p,&n,8); }
static unsigned char state[0x58],timer[0xf0],scenario[0x120],buildings[0x2300];
static unsigned char entities[2][0x30],models[2][0x58];
static unsigned char economy[0x2250],table[6][0x70],entries[6][24];
static char json[131072];

int main(void) {
    assert(!FFWorldFrame(json,sizeof json) && !json[0]);
    unsigned char *b=VirtualAlloc(NULL,0x4508000,MEM_RESERVE|MEM_COMMIT,PAGE_READWRITE);
    assert(b);
    uintptr_t base=(uintptr_t)b;
    IMAGE_DOS_HEADER *d=(void *)b;
    d->e_magic=IMAGE_DOS_SIGNATURE;d->e_lfanew=128;
    IMAGE_NT_HEADERS64 *nt=(void *)(b+128);
    nt->Signature=IMAGE_NT_SIGNATURE;
    nt->FileHeader.Machine=IMAGE_FILE_MACHINE_AMD64;
    nt->FileHeader.TimeDateStamp=0x68e665d9;
    nt->OptionalHeader.Magic=IMAGE_NT_OPTIONAL_HDR64_MAGIC;
    nt->OptionalHeader.SizeOfImage=0x4508000;
    store(b+FFWinGame,base+0x1e02e28);
    store(b+FFWinGame+0x410+16,(uintptr_t)state);
    store(b+FFWinGame+0x438,2);
    store(state,base+0x1e2fad8);state[0x50]=3;
    store(b+FFWinTime,(uintptr_t)timer);store(timer,base+0x1e05f60);
    timer[0xa0]=1;timer[0xe0]=1;store(timer+0xb0,24481530442771LL);
    store(b+FFWinHour,25);
    store(b+FFWinScenario,(uintptr_t)scenario);store(scenario,base+0x1e39998);
    memset(scenario+0x110,0xac,16);
    store(b+FFWinBuildings,(uintptr_t)buildings);store(buildings,base+0x1e293d8);
    uintptr_t slots[2]={(uintptr_t)entities[0],(uintptr_t)entities[1]};
    store(buildings+0x22d8,(uintptr_t)slots);store(buildings+0x22e0,2);
    memset(buildings+0x22f4,255,4);
    for(int i=0;i<2;++i){
        store(entities[i],base+0x20ab628);
        store(entities[i]+0x28,(uintptr_t)models[i]);
        memset(entities[i]+0x18,0x11+i,16);
        store(models[i],base+0x1ecc088);
        memset(models[i]+0x48,0xde,16);
    }
    assert(ffWinSample(base,json,sizeof json));puts(json);
    assert(strstr(json,"\"minutes\":27360,") && strstr(json,"\"paused\":true"));
    assert(strstr(json,"12121212121212121212121212121212"));
    assert(strstr(json,"\"clock\":24481530442771,") && !strstr(json,"\"coal\""));
    store(b+FFWinEconomy,(uintptr_t)economy);store(economy,base+0x1fb3d68);
    store(economy+0x2240,(uintptr_t)table);store(economy+0x2248,6);
    for(unsigned j=0;j<6;++j){
        store(entries[j],(uintptr_t)ffWinResources[j][1]);
        for(unsigned k=0;k<16;++k){
            unsigned x;
            assert(sscanf(ffWinResources[j][2]+k*2,"%02x",&x)==1);
            entries[j][8+k]=(unsigned char)x;
        }
        store(table[j],(uintptr_t)entries[j]);store(table[j]+8,j+100);
        table[j][16]=1;
    }
    assert(ffWinSample(base,json,sizeof json));puts(json);
    assert(strstr(json,"\"coal\":100,\"wood\":101,\"steel\":102,\"steamCores\":103,\"rawFood\":104,\"foodRations\":105}"));
    table[1][16]=0;
    assert(ffWinSample(base,json,sizeof json) && !strstr(json,"\"wood\"") && strstr(json,"\"coal\""));
    table[1][16]=1;
    store(entries[1],(uintptr_t)"WoodX");
    assert(ffWinSample(base,json,sizeof json) && !strstr(json,"\"coal\""));
    store(entries[1],(uintptr_t)"Wood");
    assert(ffWinSample(base,json,sizeof json));
    size_t len=strlen(json);
    assert(!ffWinSample(base,json,len));assert(ffWinSample(base,json,len+1));
    memset(buildings+0x22f4,0,4); buildings[0x22f4]=1;
    timer[0xe0]=0;
    assert(ffWinSample(base,json,sizeof json) && strstr(json,"\"paused\":false") && !strstr(json,"1212121212"));
    buildings[0x22f4]=3;
    assert(!ffWinSample(base,json,sizeof json));
    buildings[0x22f4]=2; slots[1]=slots[0];assert(!ffWinSample(base,json,sizeof json));
    slots[1]=65536;assert(!ffWinSample(base,json,sizeof json));
    slots[1]=(uintptr_t)entities[1];
    unsigned char *bad[]={timer+0xa0,state+0x50,models[1],b+FFWinHour,entities[0],scenario,timer,buildings,b+FFWinGame};
    for(size_t i=0;i<sizeof bad/sizeof *bad;++i){
        *bad[i]^=1; if(i==3)*bad[i]=0;
        assert(!ffWinSample(base,json,sizeof json));
        *bad[i]^=1; if(i==3)*bad[i]=25;
    }
    assert(ffWinSample(base,json,sizeof json));
    nt->FileHeader.TimeDateStamp++;
    assert(!ffWinSample(base,json,sizeof json));
    assert(VirtualFree(b,0,MEM_RELEASE));
    puts("CLOCK OK");return 0;
}

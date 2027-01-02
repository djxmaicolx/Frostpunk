#pragma once
/* Steam 20303936. El host valida el ejecutable completo antes de cargar la DLL.
   Todas las lecturas e invocaciones se hacen en el hilo de la ventana del juego. */
#include "../../Windows/behavior_clock.h"
#include "TrainerRules.h"
#include <math.h>

typedef struct { uintptr_t data; int32_t count,capacity; } Array;
typedef struct { uintptr_t system; float average; bool motivation; } Morale;
typedef struct { uintptr_t system,values[1024]; int count,boosted; } Rates;
typedef struct {
    void (*resource)(void *,const void *,int,int);
    void (*hope)(void *,uint64_t,const void *);
    void (*settle)(void *,int64_t,uint64_t);
    void (*add)(void *,float);
    void (*remove)(void *,float);
} Engine;
static Engine engine;
static uintptr_t base;

static bool bindEngine(void) {
    static const struct { unsigned rva; unsigned char bytes[16]; } methods[]={
        {0x15db180,{0x48,0x83,0xec,0x38,0xc6,0x44,0x24,0x28,0,0x44,0x89,0x4c,0x24,0x20,0x45,0x33}},
        {0x1773310,{0x48,0x89,0x54,0x24,0x10,0x55,0x56,0x57,0x41,0x54,0x41,0x55,0x41,0x56,0x41,0x57}},
        {0x17f2a40,{0x48,0x89,0x5c,0x24,0x10,0x48,0x89,0x74,0x24,0x18,0x57,0x48,0x83,0xec,0x40,0x48}},
        {0x11d3480,{0xf3,0x0f,0x11,0x4c,0x24,0x10,0x53,0x48,0x83,0xec,0x20,0x0f,0x2e,0x0d,0x7e,0x43}},
        {0x11ddc30,{0x40,0x53,0x48,0x83,0xec,0x30,0x0f,0x29,0x74,0x24,0x20,0x48,0x8b,0xd9,0xf3,0x0f}}
    };
    if (!ffWinProfile(base)) return false;
    for (unsigned i=0;i<5;i++) {
        unsigned char buf[16];
        if (!ffWinRead(base+methods[i].rva,buf,16) || memcmp(buf,methods[i].bytes,16)) return false;
    }
    engine=(Engine){(void *)(base+methods[0].rva),(void *)(base+methods[1].rva),
        (void *)(base+methods[2].rva),(void *)(base+methods[3].rva),(void *)(base+methods[4].rva)};
    return true;
}
static bool writable(uintptr_t p,size_t n) {
    MEMORY_BASIC_INFORMATION m;
    return ffWinAddress(p) && VirtualQuery((void *)p,&m,sizeof m)==sizeof m &&
        m.State==MEM_COMMIT && m.Protect==PAGE_READWRITE &&
        p+n<=(uintptr_t)m.BaseAddress+m.RegionSize;
}
static bool systemAt(unsigned slot,unsigned table,uintptr_t *p) {
    return ffWinRead(base+slot,p,8) && ffWinType(*p,base+table);
}
static bool arrayAt(uintptr_t p,int max,Array *v) {
    return ffWinRead(p,v,sizeof *v) && v->count>=0 && v->count<=v->capacity &&
        v->capacity<=max && (!v->capacity || ffWinAddress(v->data));
}
// La tabla de economía identifica las existencias visibles aunque el HUD
// aún no haya publicado su distribución. No conservar filas entre acciones.
static const char *stockIssue;
static bool stockError(const char *issue) { stockIssue=issue; return false; }
static bool stock(const FFWinScene *s,FFTrainerSnapshot *city) {
    static const char *extra[]={"07b72ff55ba802847c440625a83313b9","70d293b013abfa917740e9288fac3f55",
        "8a6c636316bf2186d44671d9f1ae484c","358ba1c033f8fa912e4d27e0ef42d1d3","8d2c2a33f6bf1d8b304fb0974715f7df"};
    memset(city,0,sizeof *city);
    city->state=s->state;
    stockIssue=NULL;
    if (!systemAt(FFWinEconomy,0x1fb3d68,&city->economy))
        return stockError("FrostTrainer WAIT ECONOMY");
    if (!ffWinRead(city->economy+0x2240,&city->entries,8) || !ffWinAddress(city->entries) ||
        !ffWinRead(city->economy+0x2248,&city->count,4) || city->count<1 || city->count>128)
        return stockError("FrostTrainer WAIT RESOURCE LIST");
    int visible=0;
    uintptr_t prev=0;
    for (int i=0;i<city->count;i++) {
        struct { uintptr_t entry; int amount,capacity; unsigned char visible; } row;
        if (!ffWinRead(city->entries+i*0x70,&row,17) || !ffWinAddress(row.entry))
            return stockError("FrostTrainer WAIT RESOURCE ENTRY");
        if (row.entry<=prev) return stockError("FrostTrainer WAIT RESOURCE ORDER");
        if (row.visible>1) return stockError("FrostTrainer WAIT RESOURCE VISIBILITY");
        prev=row.entry;
        if (!row.visible) continue;
        unsigned char guid[16]; char hex[33],name[40]; uintptr_t text;
        if (!ffWinRead(prev+8,guid,16)) return stockError("FrostTrainer WAIT RESOURCE ID");
        ffWinHex(hex,guid);
        for (int j=0;j<FFResourceCount;j++) {
            if (strcmp(hex,j<6?ffWinResources[j][2]:extra[j-6])) continue;
            size_t n=strlen(FFResourceNames[j])+1;
            if (city->resource[j]) return stockError("FrostTrainer WAIT RESOURCE DUPLICATE");
            if (row.amount<0 || row.capacity<0) return stockError("FrostTrainer WAIT RESOURCE VALUE");
            if (!ffWinRead(prev,&text,8) || !ffWinRead(text,name,n) || memcmp(name,FFResourceNames[j],n))
                return stockError("FrostTrainer WAIT RESOURCE NAME");
            city->resource[j]=prev; city->amount[j]=row.amount; city->capacity[j]=row.capacity;
            visible++;
        }
    }
    uintptr_t check;
    int count;
    if (!systemAt(FFWinEconomy,0x1fb3d68,&check) || check!=city->economy ||
        !ffWinRead(city->economy+0x2240,&check,8) || check!=city->entries ||
        !ffWinRead(city->economy+0x2248,&count,4) || count!=city->count)
        return stockError("FrostTrainer WAIT RESOURCE CHANGE");
    return visible>0 || stockError("FrostTrainer WAIT VISIBLE RESOURCES");
}
static bool morale(const FFWinScene *s,Morale *m) {
    uintptr_t scenario,agents,cheats,system,last;
    unsigned char motivation=0,flags[2];
    int mask;
    struct { float sum; int count; } population;
    Array people;
    if (!ffWinRead(s->scenario+0x68,&scenario,8) ||
        (scenario && (!ffWinAddress(scenario) || !ffWinRead(scenario+0x260,&motivation,1) || motivation>1)) ||
        !systemAt(0x3ff8fe0,0x2022030,&system) || !systemAt(0x3fee700,0x1fb5828,&agents) ||
        !systemAt(0x3fbf7a8,0x1e3b0b0,&cheats) || !ffWinRead(cheats+0x68,&mask,4) || (mask&16) ||
        !ffWinRead(system+0x2160,flags,2) || flags[0]!=1 || flags[1]!=1 ||
        !arrayAt(system+0x2060,65536,&people) || !people.count ||
        !ffWinRead(people.data+8*(people.count-1),&last,8) || !ffWinAddress(last) ||
        !ffWinRead(system+0x2164,&population,8) || population.count<1 || population.count>people.count) return false;
    float avg=population.sum/population.count;
    if (!isfinite(avg) || avg<-.0001f || avg>1.0001f) return false;
    *m=(Morale){system,fminf(1,fmaxf(0,avg)),motivation!=0};
    return true;
}
static int rateState(uintptr_t p,int64_t now) {
    float factor,mods[2]; Array a; int64_t last;
    if (!writable(p,0x68) || !ffWinRead(p+0x40,&factor,4) || !arrayAt(p+0x48,64,&a) ||
        !ffWinRead(p+0x60,&last,8) || last>now ||
        (a.capacity && !writable(a.data,a.capacity*4))) return -1;
    if (!a.count && factor==1) return 0;
    return a.count==2 && factor==2 && ffWinRead(a.data,mods,8) && !memcmp(mods,FFBonus,8)?1:-1;
}
static bool rates(bool gather,int64_t now,Rates *r) {
    r->count=r->boosted=0;
    if (!gather) {
        if (!systemAt(0x3fbfa58,0x1e3d9b0,&r->system)) return false;
        r->values[r->count++]=r->system+0x2268;
    } else {
        Array places;
        if (!systemAt(0x3ff4f30,0x1ff5468,&r->system) ||
            !arrayAt(r->system+0x2078,4096,&places) || places.count>1024) return false;
        for (int i=0;i<places.count;i++) {
            uintptr_t pair[2]; Array active;
            if (!ffWinRead(places.data+i*16,pair,16) || !pair[0] || !ffWinType(pair[1],base+0x2051f00) ||
                !arrayAt(pair[1]+0xe8,4096,&active) || active.count>1024-r->count) return false;
            /* Steam build 20303936 keeps the accumulator at row + 8.
               The hourly calculation reads its factor at row + 0x48. */
            for (int j=0;j<active.count;j++) r->values[r->count++]=active.data+j*0x90+0x08;
        }
    }
    for (int i=0;i<r->count;i++) {
        int state=rateState(r->values[i],now);
        if (state<0) return false;
        r->boosted+=state;
    }
    return true;
}
/* Liquid liquida primero el intervalo transcurrido al ritmo anterior.
   El segundo entero de la velocidad indica la unidad del reloj. */
static bool changeRate(uintptr_t p,int64_t now,bool enable) {
    int state=rateState(p,now);
    if (state<0) return false;
    if (state==enable) return true;
    float v[5];
    if (!ffWinRead(p+0x10,v,sizeof v) || !(v[1]<=v[2])) return false;
    float speed=(v[0]+v[4])*(state?2:1);
    if (!isfinite(speed)) return false;
    speed=fminf(v[2],fmaxf(v[1],speed));
    uint64_t packed=UINT64_C(2)<<32;
    memcpy(&packed,&speed,4);
    engine.settle((void *)p,now,packed);
    void (*change)(void *,float)=enable?engine.add:engine.remove;
    change((void *)(p+0x40),FFBonus[enable?0:1]);
    change((void *)(p+0x40),FFBonus[enable?1:0]);
    return rateState(p,now)==enable;
}
static bool setRates(bool gather,int64_t now,bool enable) {
    Rates r,after;
    if (!rates(gather,now,&r)) return false;
    for (int i=0;i<r.count;i++) if (!changeRate(r.values[i],now,enable)) return false;
    return rates(gather,now,&after) && r.system==after.system && r.count==after.count &&
        after.boosted==(enable?after.count:0);
}

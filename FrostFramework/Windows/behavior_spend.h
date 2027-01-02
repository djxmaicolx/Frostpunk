#ifndef FF_BEHAVIOR_SPEND_H
#define FF_BEHAVIOR_SPEND_H
#include "behavior_clock.h"

/* Steam 20303936. El lector ya verificó el SHA-256 completo del PE. Usar en
   el hilo de la ventana comprobado por el host, durante un solo paso de VM.
   TrainerWindows.h y NativeAnalysis#trainer-win-20303936 documentan la fila
   y la llamada de delta. La función de Windows no da acuse de saldo. */
enum { FFWinCoalDelta = 0x15db180 };
static const unsigned char ffWinCoalCode[16]={
    0x48,0x83,0xec,0x38,0xc6,0x44,0x24,0x28,0,0x44,0x89,0x4c,0x24,0x20,0x45,0x33
};
typedef void (*FFWinCoalMethod)(void *,const void *,int,int);
typedef struct {
    FFWinScene scene;
    uintptr_t economy,list,entry;
    int32_t count,index,amount,capacity;
} FFWinCoalSnapshot;
typedef struct {
    FFWinCoalSnapshot snapshot;
    uintptr_t base;
    DWORD pid,thread;
    int32_t before,after;
    BOOL ready,attempted;
} FFWinSpend;

#if defined(FF_TEST_SPEND)
#if defined(FF_WINDOWS_UI)
#error No se permite el banco de gasto en la DLL de producto.
#endif
static uintptr_t ffWinSpendTestBase;
static void ffWinSpendTestCall(void *,const void *,int,int);
#endif

static uintptr_t ffWinSpendModule(void) {
#ifdef FF_TEST_SPEND
    return ffWinSpendTestBase;
#else
    return (uintptr_t)GetModuleHandleW(NULL);
#endif
}

static BOOL ffWinSpendWritable(uintptr_t address,size_t n) {
    MEMORY_BASIC_INFORMATION region;
    return ffWinAddress(address) && VirtualQuery((LPCVOID)address,&region,sizeof region)==sizeof region &&
        region.State==MEM_COMMIT && region.Protect==PAGE_READWRITE &&
        address+n<=(uintptr_t)region.BaseAddress+region.RegionSize;
}

static BOOL ffWinCoalRead(uintptr_t base,FFWinCoalSnapshot *v) {
    unsigned char code[sizeof ffWinCoalCode];
    memset(v,0,sizeof *v);
    if (!ffWinProfile(base) || !ffWinRead(base+FFWinCoalDelta,code,sizeof code) ||
        memcmp(code,ffWinCoalCode,sizeof code) || !ffWinScene(base,&v->scene) ||
        !ffWinRead(base+FFWinEconomy,&v->economy,8) || !ffWinType(v->economy,base+0x1fb3d68) ||
        !ffWinSpendWritable(v->economy,0x2250) ||
        !ffWinRead(v->economy+0x2240,&v->list,8) ||
        !ffWinRead(v->economy+0x2248,&v->count,4) || v->count<1 || v->count>128 ||
        !ffWinSpendWritable(v->list,(size_t)v->count*0x70)) return FALSE;
    uintptr_t previous=0;
    for (int i=0;i<v->count;i++) {
        unsigned char row[17],guid[16];
        uintptr_t entry,text;
        if (!ffWinRead(v->list+i*0x70,row,sizeof row)) return FALSE;
        memcpy(&entry,row,8);
        if (!ffWinAddress(entry) || entry<=previous || row[16]>1 ||
            !ffWinRead(entry+8,guid,sizeof guid)) return FALSE;
        previous=entry;
        char hex[33],name[5];
        ffWinHex(hex,guid);
        if (strcmp(hex,ffWinResources[0][2])) continue;
        if (v->entry || !row[16] || !ffWinRead(entry,&text,8) ||
            !ffWinRead(text,name,sizeof name) || memcmp(name,"Coal",sizeof name)) return FALSE;
        v->entry=entry;
        v->index=i;
        memcpy(&v->amount,row+8,4);
        memcpy(&v->capacity,row+12,4);
        if (v->amount<0 || v->amount>1000000 || v->capacity<0) return FALSE;
    }
    return v->entry!=0;
}

static BOOL ffWinCoalStable(const FFWinSpend *ticket,FFWinCoalSnapshot *v) {
    FFWinCoalSnapshot again;
    return ticket->pid==GetCurrentProcessId() && ticket->thread==GetCurrentThreadId() &&
        ticket->base==ffWinSpendModule() && ffWinCoalRead(ticket->base,v) &&
        ffWinCoalRead(ticket->base,&again) && !memcmp(v,&again,sizeof again);
}

/* frame es la salida nueva de FFWorldFrame, sin campos aportados por un mod.
   Cualquier fallo deja canSpend desactivado. En pausa se aplican los mismos
   controles y se exige la misma pausa al confirmar. */
static BOOL ffWinSpendPrepare(FFWinSpend *ticket,DWORD uiThreadId,char *frame) {
    if (!ticket) return FALSE;
    memset(ticket,0,sizeof *ticket);
    ticket->before=ticket->after=-1;
    ticket->thread=uiThreadId;
    ticket->pid=GetCurrentProcessId();
    ticket->base=ffWinSpendModule();
    if (!frame || !uiThreadId || !ffWinCoalStable(ticket,&ticket->snapshot)) return FALSE;
    const FFWinScene *s=&ticket->snapshot.scene;
    char city[33],prefix[192],amount[32];
    ffWinHex(city,s->guid);
    int64_t hour=(int64_t)s->duration<<31;
    int64_t minutes=s->raw/hour*60+(s->raw%hour)*60/hour;
    int n=snprintf(prefix,sizeof prefix,
        "{\"city\":\"%s\",\"minutes\":%lld,\"clock\":%lld,\"paused\":%s,\"canSpend\":",
        city,(long long)minutes,(long long)s->raw,s->paused?"true":"false");
    if (n<0 || (size_t)n>=sizeof prefix || strncmp(frame,prefix,(size_t)n)) return FALSE;
    char *flag=frame+n;
    const char *suffix="false,\"entities\":[";
    if (strncmp(flag,suffix,strlen(suffix)) || strstr(flag,"\"canSpend\":")) return FALSE;
    const char *field=strstr(flag,",\"coal\":");
    n=snprintf(amount,sizeof amount,",\"coal\":%d",ticket->snapshot.amount);
    if (!field || n<0 || (size_t)n>=sizeof amount || strncmp(field,amount,(size_t)n) ||
        (field[n]!=',' && field[n]!='}') || strstr(field+n,",\"coal\":")) return FALSE;
    ticket->before=ticket->snapshot.amount;
    memcpy(flag,"true",4);
    memmove(flag+4,flag+5,strlen(flag+5)+1);
    ticket->ready=TRUE;
    return TRUE;
}

/* Solo gasto acumulado positivo del campo spend. Cero significa que el host
   no llama a esta función. Si no se confirma la operación, suspender la VM
   sin reintentar ni guardar el estado propuesto. */
static BOOL ffWinSpendApply(FFWinSpend *ticket,int64_t amount) {
    if (!ticket || !ticket->ready) return FALSE;
    ticket->ready=FALSE;
    FFWinCoalSnapshot before,after;
    if (amount<1 || amount>50 || amount>ticket->before ||
        !ffWinCoalStable(ticket,&before) || memcmp(&before,&ticket->snapshot,sizeof before) ||
        before.amount!=ticket->before) return FALSE;
#ifdef FF_TEST_SPEND
    FFWinCoalMethod debit=ffWinSpendTestCall;
#else
    FFWinCoalMethod debit=(FFWinCoalMethod)(ticket->base+FFWinCoalDelta);
#endif
    ticket->attempted=TRUE;
    debit((void *)before.economy,(const void *)before.entry,-(int)amount,0);
    if (!ffWinCoalStable(ticket,&after)) return FALSE;
    before.amount=after.amount;
    if (memcmp(&before,&after,sizeof before)) return FALSE;
    ticket->after=after.amount;
    return ticket->after==ticket->before-amount;
}
#endif

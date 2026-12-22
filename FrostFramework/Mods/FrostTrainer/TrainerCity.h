#pragma once
#include <mach/mach_vm.h>
#include <math.h>

/* Frostpunk 381A9DB7. Solo se llama al motor desde la cola principal con guard(YES).
 * Los punteros de las listas son válidos únicamente durante la operación actual. */
typedef struct { float addition, multiplier; } FFHopeChange;
typedef void (*FFChangeHopeFn)(void *,FFHopeChange,const void *);
typedef void (*FFSetRateFn)(void *,int64_t,float,bool);
typedef struct { uintptr_t data; int32_t count, capacity; } FFArray;
typedef struct { uintptr_t system; float average; bool motivation; } FFMorale;
enum { FFHope, FFResearch, FFGathering };
enum { FFMaxRates=1024 };
typedef struct {
    uintptr_t system, clock, values[FFMaxRates];
    int64_t time;
    unsigned count, boosted;
} FFRates;

static FFChangeHopeFn FFHopeFunction(void)
{
    if (!host->verifyCode(0x1005ef614,398,"1a0f579e0d62f27e4c35eb42c0ef8b792eca3ef123670b2b8148f371c717e80f") ||
        !host->verifyCode(0x1005ef7a2,716,"515ba50aeaa3589eb5bd8aabd10c88b4b74069011537f9a1da4121821f2fa9f2"))
        return NULL;
    return (FFChangeHopeFn)host->resolve("_ZN26FrostpunkCitizenHopeSystem21ChangeAllCitizensHopeE27SimpleGameValueModificationIfEPK37FrostpunkCitizenHopeChangeReasonEntry",0x1005ef614);
}
static FFSetRateFn FFRateFunction(void)
{
    if (!host->verifyCode(0x100b6f4e4,72,"aa57e06162f10c2576b9a73f08339314c90852fab242353139a761f85898c1d3") ||
        !host->verifyCode(0x100b6e328,170,"803afd2ead6b826d7367466220527226631b76898f952dcbc530ee66542f30df") ||
        !host->verifyCode(0x1003ac120,96,"91fa5d78c9d9926d0dc8c942788ae1babb8a9392fb10b61c7e91486088f8b72e") ||
        !host->verifyCode(0x1001d3940,118,"4847498ef74e3b722cb7267ca331b7522b009d0daf297534e3df688fa6544342") ||
        !host->verifyCode(0x100b6f292,222,"bf5ebabed91a0328d49fca8def9aa04b06fa71619752afe350a682d46c0c51ff"))
        return NULL;
    return (FFSetRateFn)host->resolve("_ZN21AccumulativeGameValueIfE23SetChangeRateMultiplierE17FrostpunkGameTimefb",0x100b6f4e4);
}
static bool FFWritable(uintptr_t p,size_t length)
{
    if (!p || !length || p>UINTPTR_MAX-length) return false;
    uintptr_t end=p+length;
    while (p<end) {
        mach_vm_address_t base=p;
        mach_vm_size_t size=0;
        vm_region_basic_info_data_64_t info;
        mach_msg_type_number_t count=VM_REGION_BASIC_INFO_COUNT_64;
        mach_port_t object=MACH_PORT_NULL;
        kern_return_t result=mach_vm_region(mach_task_self(),&base,&size,VM_REGION_BASIC_INFO_64,
            (vm_region_info_t)&info,&count,&object);
        if (object!=MACH_PORT_NULL) mach_port_deallocate(mach_task_self(),object);
        if (result!=KERN_SUCCESS || base>p || size<=p-base || size>UINTPTR_MAX-base ||
            (info.protection & (VM_PROT_READ|VM_PROT_WRITE))!=(VM_PROT_READ|VM_PROT_WRITE)) return false;
        p=base+size;
    }
    return true;
}
static bool FFSystem(uintptr_t slot,uintptr_t vptr,uintptr_t ti,uintptr_t *out)
{
    return host->read(FFMenuAddress(slot,host->slide),out,8) && *out<=UINTPTR_MAX-0x2400 &&
        FFMenuType(FFTrainerReader,NULL,*out,host->slide,vptr,ti);
}
static bool FFArrayValid(FFArray a,int limit,size_t stride)
{
    return a.count>=0 && a.count<=a.capacity && a.capacity<=limit &&
        (!a.capacity || (a.data && a.data<=UINTPTR_MAX-stride*a.capacity));
}
static bool FFReadMorale(const FFTrainerSnapshot *city,FFMorale *m)
{
    uintptr_t system=0,cheats=0,agents=0;
    uint8_t flags[2],frozen=0,motivation=0;
    struct { float sum; int32_t count; } population;
    FFArray people;
    if (!city->scenario || city->scenario>UINTPTR_MAX-0x261 ||
        (strcmp(city->scenarioName,"ENDLESS") && !host->read(city->scenario+0x260,&motivation,1)) ||
        motivation>1 || !FFSystem(0x102dbf6a0,0x10182d950,0x10182dae0,&system) ||
        !FFSystem(0x102dbf048,0x1018145f8,0x101814718,&cheats) ||
        !FFSystem(0x102dc39f0,0x101885c00,0x101885d88,&agents) ||
        !host->read(cheats+0x68,&frozen,1) || (frozen&0x10) ||
        !host->read(system+0x2160,flags,2) || flags[0]!=1 || flags[1]!=1 ||
        !host->read(system+0x2060,&people,sizeof people) || !FFArrayValid(people,65536,8) ||
        !host->read(system+0x2164,&population,sizeof population) ||
        population.count<1 || population.count>people.count) return false;
    uintptr_t last=0;
    if (!host->read(people.data+8*(people.count-1),&last,8) || !last) return false;
    float average=population.sum/population.count;
    if (!isfinite(average) || average<-.0001f || average>1.0001f) return false;
    *m=(FFMorale){system,fminf(1,fmaxf(0,average)),motivation!=0};
    return true;
}
static bool FFIncreaseMorale(const FFTrainerSnapshot *city,int points,FFMorale *result)
{
    FFChangeHopeFn change=FFHopeFunction();
    FFMorale before;
    if (!change || (points!=5 && points!=10) || !FFReadMorale(city,&before) ||
        before.average>=.99999f || !FFWritable(before.system,0x2180)) return false;
    change((void *)before.system,(FFHopeChange){points/100.f,1.f},NULL);
    return FFReadMorale(city,result) && result->system==before.system &&
        result->motivation==before.motivation && result->average>before.average &&
        result->average<=before.average+points/100.f+.001f;
}

/* GameValueMultiplier suma (factor - 1). Dos fracciones binarias exactas
 * permiten reconocer nuestro ×2 tras una recarga, sin retirar un 2 ajeno. */
static const float FFBonus[2]={1.3125f,1.6875f};
static int FFRateState(uintptr_t value,int64_t now)
{
    struct { float factor; uint32_t padding; FFArray mods; uint64_t allocator; int64_t last; } current;
    float mods[2];
    if (!value || value>UINTPTR_MAX-0x68 || !host->read(value+0x40,&current,sizeof current) ||
        !FFArrayValid(current.mods,64,4) || current.last>now ||
        (current.mods.capacity && !FFWritable(current.mods.data,4*current.mods.capacity))) return -1;
    if (!current.mods.count) return current.factor==1 ? 0 : -1;
    if (current.mods.count!=2 || current.factor!=2 ||
        !host->read(current.mods.data,mods,sizeof mods) || memcmp(mods,FFBonus,sizeof mods)) return -1;
    return 1;
}
static bool FFCollectRates(unsigned kind,FFRates *rates)
{
    rates->count=rates->boosted=0;
    if (!FFSystem(0x102dbf120,0x101816c98,0x101816db8,&rates->clock) ||
        !host->read(rates->clock+0xb0,&rates->time,8)) return false;
    if (kind==FFResearch) {
        if (!FFSystem(0x102dc2c38,0x101875fd0,0x101876160,&rates->system)) return false;
        rates->values[rates->count++]=rates->system+0x2268;
    } else {
        FFArray places;
        if (kind!=FFGathering || !FFSystem(0x102dc0e50,0x1018523c0,0x101852550,&rates->system) ||
            !host->read(rates->system+0x2078,&places,sizeof places) || !FFArrayValid(places,4096,16) ||
            places.count>FFMaxRates) return false;
        for (int i=0;i<places.count;i++) {
            uintptr_t pair[2];
            FFArray active;
            if (!host->read(places.data+i*16,pair,sizeof pair) || !pair[0] || pair[1]>UINTPTR_MAX-0x100 ||
                !FFMenuType(FFTrainerReader,NULL,pair[1],host->slide,0x101847018,0x101847150) ||
                !host->read(pair[1]+0xe8,&active,sizeof active) || !FFArrayValid(active,4096,0x98) ||
                (unsigned)active.count>FFMaxRates-rates->count) return false;
            for (int j=0;j<active.count;j++)
                rates->values[rates->count++]=active.data+j*0x98+0x10;
        }
    }
    for (unsigned i=0;i<rates->count;i++) {
        int state=FFRateState(rates->values[i],rates->time);
        if (state<0) return false;
        rates->boosted+=state;
    }
    return true;
}
static bool FFSetRates(unsigned kind,bool enable)
{
    FFSetRateFn set=FFRateFunction();
    FFRates rates;
    if (!set || !FFCollectRates(kind,&rates)) return false;
    for (unsigned i=0;i<rates.count;i++)
        if (!FFWritable(rates.values[i],0x68)) return false;
    for (unsigned i=0;i<rates.count;i++) {
        uintptr_t value=rates.values[i];
        int state=FFRateState(value,rates.time);
        if (state<0) return false;
        if (state==enable) continue;
        set((void *)value,rates.time,FFBonus[enable?0:1],enable);
        set((void *)value,rates.time,FFBonus[enable?1:0],enable);
        if (FFRateState(value,rates.time)!=enable) return false;
    }
    FFRates after;
    return FFCollectRates(kind,&after) && rates.system==after.system && rates.clock==after.clock &&
        rates.count==after.count && after.boosted==(enable?after.count:0);
}

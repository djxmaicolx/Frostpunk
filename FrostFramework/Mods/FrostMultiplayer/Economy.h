#pragma once
#include "ModAPI.h"
#define FF_CUSTOM_SCENARIO_READER
#include "../FrostTrainer/TrainerGate.h"
#undef FF_CUSTOM_SCENARIO_READER

static const FFModHostV1 *services;
static unsigned actionNumber;
static bool MPRead(void *ctx,uintptr_t p,void *bytes,size_t n) {
    (void)ctx;
    return services->read(p,bytes,n);
}
/* El escenario personalizado guarda el mapa de expedición en +0x50.
 * No hay entrada de campaña en +0x68 del sistema para estas ciudades. */
static const struct { const char *key; unsigned char world[16]; } MPEndurance[]={
    {"ENDURANCE_765",{161,181,205,46,28,216,57,142,29,71,127,232,69,239,216,161}},
    {"ENDURANCE_820",{116,150,78,148,120,232,240,172,228,74,35,55,242,22,131,214}},
    {"ENDURANCE_027",{222,80,188,58,14,0,20,132,237,65,105,237,131,193,216,129}},
    {"ENDURANCE_929",{33,39,239,153,156,34,200,144,157,65,213,26,78,82,130,174}},
    {"ENDURANCE_519",{185,69,187,146,203,106,102,157,84,76,170,211,135,48,159,31}},
    {"ENDURANCE_112",{35,94,105,122,95,16,202,164,69,78,135,4,255,225,144,82}},
    {"ENDURANCE_403",{50,177,213,227,148,231,123,188,194,73,86,251,240,222,46,210}},
    {"ENDURANCE_715",{227,62,129,7,138,38,32,142,216,74,49,13,254,57,70,185}}
};
static bool MPWorldName(FFMenuReader read,void *ctx,uintptr_t custom,char *name) {
    unsigned char guid[16];
    if(!custom || custom>UINTPTR_MAX-0x60 || !read(ctx,custom+0x50,guid,16)) return false;
    for(unsigned i=0;i<8;i++) if(!memcmp(guid,MPEndurance[i].world,16)) {
        strcpy(name,MPEndurance[i].key);
        return true;
    }
    return false;
}
static const char *MPSnapshot(FFTrainerSnapshot *s,BOOL write) {
    if(!services->inCity()) return "CITY_INACTIVE";
    const char *blocked=services->guard(write);
    if(blocked) return blocked;
    const char *error=FFTrainerRead(MPRead,NULL,services->slide,s);
    if(!error || strcmp(error,"SCENARIO_NOT_READY") || s->scenario) return error;
    return FFTrainerReadAt(MPRead,NULL,services->slide,s,0x80,MPWorldName);
}
static bool MPSameCity(const FFTrainerSnapshot *a,const FFTrainerSnapshot *b) {
    return a->state==b->state && a->economy==b->economy && a->layout==b->layout &&
           a->scenario==b->scenario && !memcmp(a->resource,b->resource,6*sizeof(uintptr_t));
}
static MPStock MPExport(const FFTrainerSnapshot *s) {
    MPStock stock={.population=-1,.temperature=-1,.hope=-1,.discontent=-1};
    for(int i=0;i<6;i++) stock.stock[i]=s->resource[i]?s->amount[i]:-1;
    return stock;
}
typedef int32_t (*MPChange)(void *,const void *,int32_t,int32_t);
static MPChange MPResolve(void) {
    MPChange fn=(MPChange)services->resolve(
        "_ZN16FrostpunkEconomy14ChangeResourceEPK22FrostpunkResourceEntryi19eResourceChangeType",0x100103674);
    if(!fn || !services->verifyCode(0x100103674,18,"9afb38cedf56dadc4ea7d67e6a0524645af1df815eb86bb7e1bed99669fb4864") ||
       !services->verifyCode(0x100103686,736,"73ecbe192dc0068030a9fba1f0f93eb814c5fe9e326f9911866995bb17845edd"))
        return NULL;
    return fn;
}
// Una única ruta nativa. El llamante aporta la lectura hecha bajo guard(YES).
static int32_t MPApplyVerified(FFTrainerSnapshot before,int i,int delta,bool mirror,MPStock *observed) {
    FFTrainerSnapshot after;
    if(i<0 || i>=6 || !before.resource[i] || !delta || delta< -50 || delta>50) return 0;
    int64_t target=(int64_t)before.amount[i]+delta;
    int32_t checked;
    if((abs(delta)==FFStep && !FFTrainerTarget(before.amount[i],delta,&checked)) ||
       target<0 || target>FFMaximumAmount ||
       (delta>0 && before.capacity[i]>0 && target>before.capacity[i])) return 0;
    MPChange change=MPResolve();
    if(!change) return 0;
    char label[24];
    snprintf(label,sizeof label,mirror?"MPStock-%u":"MPTrade-%u",++actionNumber);
    if(services->claim(label)) return 0;
    int32_t applied=change((void *)before.economy,(const void *)before.resource[i],delta,0);
    BOOL ok=!MPSnapshot(&after,NO) && MPSameCity(&before,&after) &&
        after.capacity[i]==before.capacity[i] && (int64_t)after.amount[i]-before.amount[i]==applied &&
        (delta>0 ? (applied>=0 && applied<=delta) : (applied<=0 && applied>=delta));
    if(mirror && applied!=delta) ok=NO;
    const char *detail=NULL;
    BOOL receipt=services->publish(@{@"run":@(services->run),@"kind":(mirror?@"MPHostStock":@"MPTrade"),@"resource":@(i),
        @"before":@(before.amount[i]),@"requested":@(delta),@"applied":@(applied),@"verified":@(ok)},label,&detail);
    fprintf(stderr,"[FrostMultiplayer] CHANGE resource=%d delta=%d applied=%d verified=%d receipt=%d\n",
            i,delta,applied,ok,receipt);
    if(mirror && !receipt) return MPUnknown;
    if(ok && observed) *observed=MPExport(&after);
    return ok?applied:MPUnknown;
}

static int32_t MPApplyCity(void *context,int i,int delta) {
    FFTrainerSnapshot *anchor=context,before;
    if(i<0 || i>=6 || !delta || delta< -50 || delta>50 || !anchor->resource[i] ||
       MPSnapshot(&before,YES) || !MPSameCity(anchor,&before)) return 0;
    // Keep the remainder pending in this session. Recheck capacity on every attempt.
    if(delta>0 && before.capacity[i]>0) {
        int32_t available=before.capacity[i]-before.amount[i];
        if(available<=0) return 0;
        if(delta>available) delta=available;
    }
    return MPApplyVerified(before,i,delta,false,NULL);
}

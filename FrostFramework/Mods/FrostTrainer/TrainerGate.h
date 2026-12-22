/* Contrato macOS 381A9DB7. Lectura pura, sin conservar punteros entre acciones. */
#ifndef FF_TRAINER_GATE_H
#define FF_TRAINER_GATE_H
#include "ObjectReader.h"
#include <limits.h>

enum { FFResourceCount = 11, FFStep = 50, FFMaximumAmount = 1000000 };
static const char *FFResourceNames[FFResourceCount] = {
    "Coal", "Wood", "Steel", "Steam Cores", "Raw Food", "Food Rations",
    "Wooden Materials", "Steel Plates", "Steam Tools", "Augmentation parts", "Bodies"
};
typedef struct {
    uintptr_t state, economy, entries;
    int32_t count;
    uintptr_t resource[FFResourceCount];
    int32_t amount[FFResourceCount], capacity[FFResourceCount];
    uintptr_t scenario, layout;
    char scenarioName[64];
} FFTrainerSnapshot;

static inline bool FFTrainerTarget(int32_t current,int32_t delta,int32_t *target)
{
    if (current<0 || (delta!=FFStep && delta!=-FFStep)) return false;
    int64_t result=(int64_t)current+delta;
    if (result<0 || result>FFMaximumAmount) return false;
    *target=(int32_t)result;
    return true;
}

/* El contrato de 50 de FrostMultiplayer se mantiene independiente. */
static inline bool FFSmallSteps(unsigned i) { return i==3 || (i>=6 && i<=8); }
static inline bool FFMaterialTarget(const FFTrainerSnapshot *city,unsigned i,int32_t delta,int32_t *target)
{
    if (i>=FFResourceCount || !city->resource[i] || city->amount[i]<0) return false;
    if (FFSmallSteps(i) ? (delta!=1 && delta!=5) : (delta!=-50 && delta!=50 && delta!=100)) return false;
    int64_t result=(int64_t)city->amount[i]+delta;
    if (result<0 || result>FFMaximumAmount ||
        (delta>0 && city->capacity[i]>0 && result>city->capacity[i])) return false;
    *target=(int32_t)result;
    return true;
}

/* El juego elige la configuración de la barra según el escenario. Cada casilla
 * contiene enlaces de 16 bytes a los GUID de los recursos, incluso a stock 0. */
typedef struct { unsigned char bytes[16]; } FFResourceID;
typedef struct { FFResourceID id[64]; unsigned count; } FFResourceBar;

static bool FFReadBar(FFMenuReader read,void *ctx,intptr_t slide,uintptr_t controller,
                      FFTrainerSnapshot *s,FFResourceBar *bar,uintptr_t *panel)
{
    uintptr_t slots=0; int32_t count=0;
    if (!read(ctx,controller+0x70+54*8,panel,8) ||
        !FFMenuType(read,ctx,*panel,slide,0x1018d80d0,0x1018d8258) ||
        !read(ctx,*panel+0x120,&s->layout,8) || !s->layout || s->layout>UINTPTR_MAX-0x30 ||
        !read(ctx,s->layout+0x20,&slots,8) || !slots || slots>UINTPTR_MAX-256 ||
        !read(ctx,s->layout+0x28,&count,4) || count<1 || count>32) return false;
    for (int32_t i=0;i<count;i++) {
        uintptr_t slot=0,links=0; int32_t n=0;
        if (!read(ctx,slots+8*i,&slot,8) || !slot || slot>UINTPTR_MAX-0x38 ||
            !read(ctx,slot+0x30,&n,4) || n<0 || (unsigned)n>64-bar->count) return false;
        if (!n) continue;
        if (!read(ctx,slot+0x28,&links,8) || !links || links>UINTPTR_MAX-sizeof(bar->id) ||
            !read(ctx,links,bar->id+bar->count,sizeof(FFResourceID)*n)) return false;
        bar->count+=n;
    }
    return bar->count>0;
}

static bool FFTrainerName(FFMenuReader read, void *ctx, uintptr_t entry, char name[64])
{
    uintptr_t p = 0;
    if (!entry || !read(ctx, entry, &p, 8) || !p || p > UINTPTR_MAX-64) return false;
    name[63]=0;
    for (size_t i=0; i<63; ++i) {
        if (!read(ctx,p+i,name+i,1)) return false;
        if (!name[i]) return i>0;
        if ((unsigned char)name[i]<32 || (unsigned char)name[i]>126) return false;
    }
    return false;
}

#ifdef FF_CUSTOM_SCENARIO_READER
typedef bool (*FFScenarioReader)(FFMenuReader,void *,uintptr_t,char *);
static const char *FFTrainerReadAt(FFMenuReader read, void *ctx, intptr_t slide, FFTrainerSnapshot *s,
                                   unsigned offset, FFScenarioReader identity)
#else
static const char *FFTrainerRead(FFMenuReader read, void *ctx, intptr_t slide, FFTrainerSnapshot *s)
#endif
{
#ifndef FF_CUSTOM_SCENARIO_READER
    enum { offset=0x68 };

#endif
    memset(s,0,sizeof(*s));
    uintptr_t game=FFMenuAddress(0x102dbcc60,slide), slot=FFMenuAddress(0x10174fbc8,slide), check=0;
    if (!game || !slot || !read(ctx,slot,&check,8) || check!=game ||
        !FFMenuType(read,ctx,game,slide,0x101808b28,0x101808ae0)) return "GAME_NOT_READY";
    unsigned char states[44], again[44]; int32_t index=-1,phase=-1;
    if (!read(ctx,game+0x410,states,sizeof(states))) return "STATE_UNREADABLE";
    memcpy(&index,states+40,4);
    if (index<0 || index>=5) return "STATE_INVALID";
    memcpy(&s->state,states+8*index,8);
    if (!FFMenuType(read,ctx,s->state,slide,0x1017cf188,0x1017cf228) ||
        !read(ctx,s->state+0x50,&phase,4) || phase!=3) return "CITY_NOT_PLAYABLE";
    uintptr_t controller=0;
    if (!read(ctx,s->state+0x18,&controller,8) ||
        !FFMenuType(read,ctx,controller,slide,0x101815bd0,0x101815d78)) return "CITY_UI_NOT_READY";
    uintptr_t eslot=FFMenuAddress(0x102db86f8,slide);
    if (!eslot || !read(ctx,eslot,&s->economy,8) ||
        !FFMenuType(read,ctx,s->economy,slide,0x101793bc8,0x101793d58)) return "ECONOMY_NOT_READY";
    if (!read(ctx,s->economy+0x2240,&s->entries,8) || !s->entries ||
        !read(ctx,s->economy+0x2248,&s->count,4) || s->count<1 || s->count>128 ||
        s->entries>UINTPTR_MAX-(uintptr_t)s->count*0x70) return "RESOURCE_ARRAY_INVALID";
    uintptr_t system=0,panel=0;
    if (!read(ctx,FFMenuAddress(0x102dbeae0,slide),&system,8) ||
        !FFMenuType(read,ctx,system,slide,0x101809200,0x101809320) ||
        !read(ctx,system+offset,&s->scenario,8) ||
#ifdef FF_CUSTOM_SCENARIO_READER
        !identity(read,ctx,s->scenario,s->scenarioName)) return "SCENARIO_NOT_READY";
#else
        !FFTrainerName(read,ctx,s->scenario,s->scenarioName)) return "SCENARIO_NOT_READY";
#endif
    FFResourceBar bar={0};
    if (!FFReadBar(read,ctx,slide,controller,s,&bar,&panel)) return "RESOURCE_BAR_NOT_READY";
    uintptr_t previous=0;
    unsigned visible=0;
    for (int32_t i=0;i<s->count;++i) {
        unsigned char row[17]; uintptr_t entry=0; char name[64];
        if (!read(ctx,s->entries+(uintptr_t)i*0x70,row,sizeof(row))) return "RESOURCE_UNREADABLE";
        memcpy(&entry,row,8);
        /* La búsqueda original ordena EntryPtr por dirección. */
        if (!entry || entry<=previous || !FFTrainerName(read,ctx,entry,name)) return "RESOURCE_ORDER_OR_NAME_INVALID";
        previous=entry;
        if (row[16]>1) return "RESOURCE_VISIBILITY_INVALID";
        if (!row[16]) continue;
        FFResourceID id;
        if (entry>UINTPTR_MAX-24 || !read(ctx,entry+8,&id,sizeof(id))) return "RESOURCE_ID_UNREADABLE";
        bool listed=false;
        for (unsigned k=0;k<bar.count;k++)
            if (!memcmp(&bar.id[k],&id,sizeof(id))) { listed=true; break; }
        if (!listed) continue;
        for (unsigned j=0;j<FFResourceCount;++j) if (!strcmp(name,FFResourceNames[j])) {
            if (s->resource[j]) return "RESOURCE_DUPLICATED";
            visible++; s->resource[j]=entry; memcpy(&s->amount[j],row+8,4); memcpy(&s->capacity[j],row+12,4);
            if (s->amount[j]<0 || s->capacity[j]<0) return "RESOURCE_VALUE_INVALID";
        }
    }
    int32_t count=0;
    if (!read(ctx,game+0x410,again,sizeof(again)) || memcmp(states,again,sizeof(states)) ||
        !read(ctx,s->state+0x50,&phase,4) || phase!=3 ||
        !read(ctx,s->state+0x18,&check,8) || check!=controller ||
        !read(ctx,controller+0x70+54*8,&check,8) || check!=panel ||
        !read(ctx,panel+0x120,&check,8) || check!=s->layout ||
        !read(ctx,FFMenuAddress(0x102dbeae0,slide),&check,8) || check!=system ||
        !read(ctx,system+offset,&check,8) || check!=s->scenario ||
        !read(ctx,eslot,&check,8) || check!=s->economy ||
        !read(ctx,s->economy+0x2240,&check,8) || check!=s->entries ||
        !read(ctx,s->economy+0x2248,&count,4) || count!=s->count) return "CITY_CHANGED_DURING_READ";
    return visible ? NULL : "NO_VISIBLE_RESOURCES";
}
#ifdef FF_CUSTOM_SCENARIO_READER
static inline const char *FFTrainerRead(FFMenuReader read, void *ctx, intptr_t slide, FFTrainerSnapshot *s)
{
    return FFTrainerReadAt(read,ctx,slide,s,0x68,FFTrainerName);
}
#endif
#endif

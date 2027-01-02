#ifndef FF_BEHAVIOR_CLOCK_H
#define FF_BEHAVIOR_CLOCK_H
/* Steam Windows x64 20303936. El preparador valida primero el SHA-256 completo.
   Sólo se toman muestras del proceso actual. La imagen se comprueba de nuevo
   al leer. Los RVA y campos proceden del PE, no del ejecutable de macOS. */
#include <windows.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

enum { FFWinLimit=1024, FFWinGame=0x2b8cfa0, FFWinTime=0x2b8f800,
       FFWinScenario=0x3fbf720, FFWinBuildings=0x2b992b8, FFWinHour=0x2b95b80,
       FFWinEconomy=0x3fee5b8, FFWinSelectionSystem=0x3fef3a0 };

typedef struct {
    uintptr_t state, timer, scenario, buildings, list;
    int64_t raw;
    int32_t duration, index, length, cut;
    unsigned char guid[16], paused;
} FFWinScene;
typedef struct { unsigned char id[16], model[16]; } FFWinIdentity;

static BOOL ffWinAddress(uintptr_t p) {
    return p>=65536 && p<UINT64_C(0x7fffffff0000) && !(p&7);
}
static BOOL ffWinRead(uintptr_t p,void *out,size_t bytes) {
    SIZE_T got;
    return p>=65536 && p<UINT64_C(0x800000000000)-bytes &&
        ReadProcessMemory(GetCurrentProcess(),(LPCVOID)p,out,bytes,&got) && got==bytes;
}
static BOOL ffWinType(uintptr_t p,uintptr_t vtable) {
    uintptr_t t;
    return ffWinAddress(p) && ffWinRead(p,&t,8) && t==vtable;
}
static BOOL ffWinProfile(uintptr_t base) {
    IMAGE_DOS_HEADER dos;
    IMAGE_NT_HEADERS64 nt;
    return ffWinAddress(base) && ffWinRead(base,&dos,sizeof dos) &&
        dos.e_magic==IMAGE_DOS_SIGNATURE && dos.e_lfanew>=64 && dos.e_lfanew<4096 &&
        ffWinRead(base+(uintptr_t)dos.e_lfanew,&nt,sizeof nt) && nt.Signature==IMAGE_NT_SIGNATURE &&
        nt.FileHeader.Machine==IMAGE_FILE_MACHINE_AMD64 && nt.FileHeader.TimeDateStamp==0x68e665d9 &&
        nt.OptionalHeader.Magic==IMAGE_NT_OPTIONAL_HDR64_MAGIC && nt.OptionalHeader.SizeOfImage==0x4508000;
}
static BOOL ffWinScene(uintptr_t base,FFWinScene *s) {
    unsigned char initialized;
    int32_t phase;
    memset(s,0,sizeof *s);
    return ffWinType(base+FFWinGame,base+0x1e02e28) &&
        ffWinRead(base+FFWinGame+0x438,&s->index,4) && s->index>=0 && s->index<5 &&
        ffWinRead(base+FFWinGame+0x410+s->index*8,&s->state,8) &&
        ffWinType(s->state,base+0x1e2fad8) && ffWinRead(s->state+0x50,&phase,4) && phase==3 &&
        ffWinRead(base+FFWinTime,&s->timer,8) && ffWinType(s->timer,base+0x1e05f60) &&
        ffWinRead(s->timer+0xa0,&initialized,1) && initialized==1 &&
        ffWinRead(s->timer+0xb0,&s->raw,8) && s->raw>=0 &&
        ffWinRead(s->timer+0xe0,&s->paused,1) && s->paused<=1 &&
        ffWinRead(base+FFWinHour,&s->duration,4) && s->duration>=1 && s->duration<=86400 &&
        ffWinRead(base+FFWinScenario,&s->scenario,8) && ffWinType(s->scenario,base+0x1e39998) &&
        ffWinRead(s->scenario+0x110,s->guid,16) && memcmp(s->guid,(char[16]){0},16) &&
        ffWinRead(base+FFWinBuildings,&s->buildings,8) && ffWinType(s->buildings,base+0x1e293d8) &&
        ffWinRead(s->buildings+0x22d8,&s->list,8) && ffWinRead(s->buildings+0x22e0,&s->length,4) &&
        ffWinRead(s->buildings+0x22f4,&s->cut,4) && s->length>=0 && s->length<=FFWinLimit &&
        s->cut>=-1 && s->cut<=s->length && (!s->length || ffWinAddress(s->list));
}
static BOOL ffWinBuilding(uintptr_t base,uintptr_t p,FFWinIdentity *id) {
    uintptr_t type,t;
    unsigned char entity[0x30], model[0x58];
    if(!ffWinAddress(p) || !ffWinRead(p,entity,sizeof entity)) return FALSE;
    memcpy(&type,entity,8);
    memcpy(&t,entity+0x28,8);
    if(type!=base+0x20ab628 || !ffWinAddress(t) || !ffWinRead(t,model,sizeof model)) return FALSE;
    memcpy(&type,model,8);
    if(type!=base+0x1ecc088) return FALSE;
    memcpy(id->id,entity+0x18,16);
    memcpy(id->model,model+0x48,16);
    return memcmp(id->id,(char[16]){0},16) && memcmp(id->model,(char[16]){0},16);
}
static void ffWinHex(char out[33],const unsigned char bytes[16]) {
    const char *digits="0123456789abcdef";
    for(unsigned i=0;i<16;++i) {
        out[i*2]=digits[bytes[i]>>4]; out[i*2+1]=digits[bytes[i]&15];
    }
    out[32]=0;
}
/* El PE registra SelectionSystem en 0x11694a8. Su controlador envía el Set
   +2250 al panel 58 en 0x18096cd–0x1809724. La copia +2268 es la anterior
   (0x160eb84). Un propietario único se comprueba en 0x19fb624. La lectura
   no ejecuta UI ni comparte punteros con Lua o con la siguiente muestra. */
typedef struct {
    uintptr_t owner,list,target,controller,panel,panelList;
    int32_t count;
} FFWinSelection;
static BOOL ffWinSelection(uintptr_t base,const FFWinScene *scene,FFWinSelection *s) {
    memset(s,0,sizeof *s);
    if(!ffWinRead(base+FFWinSelectionSystem,&s->owner,8) ||
       !ffWinType(s->owner,base+0x1fc14c0) ||
       !ffWinRead(s->owner+0x2258,&s->count,4) || s->count<0) return FALSE;
    if(s->count!=1) return TRUE;
    int32_t id,n;
    uintptr_t owner,selected;
    unsigned char opened;
    return ffWinRead(s->owner+0x2250,&s->list,8) && ffWinAddress(s->list) &&
        ffWinRead(s->list,&s->target,8) && ffWinAddress(s->target) &&
        ffWinRead(scene->state+0x18,&s->controller,8) && ffWinType(s->controller,base+0x205dd38) &&
        ffWinRead(s->controller+0x240,&s->panel,8) && ffWinType(s->panel,base+0x21308e8) &&
        ffWinRead(s->panel+0x50,&owner,8) && owner==s->controller &&
        ffWinRead(s->panel+0xc8,&id,4) && id==58 &&
        ffWinRead(s->panel+0x30,&opened,1) && opened==1 &&
        ffWinRead(s->panel+0xf0,&n,4) && n==1 &&
        ffWinRead(s->panel+0xe8,&s->panelList,8) && ffWinAddress(s->panelList) &&
        ffWinRead(s->panelList,&selected,8) && selected==s->target;
}
/* La economía es opcional. Se omite si cambian los importes o la tabla.
   Solo interesan las entradas visibles con nombre y GUID de catálogo. */
static const char *const ffWinResources[][3]={
    {"coal","Coal","0bcf0b94b94337859c44bcdf67f9bee1"},
    {"wood","Wood","6605a1a77594c3b80a43e62770eb2342"},
    {"steel","Steel","d3f79d03a4ed94918c4bfae90690ba67"},
    {"steamCores","Steam Cores","d4d223367a2042b44d465141b7c4472b"},
    {"rawFood","Raw Food","75b678b189c733980146920c17985216"},
    {"foodRations","Food Rations","febc57fb946bf4907b48b98b421b7e06"}
};
typedef struct { uintptr_t owner,list; int count,amount[6]; } FFWinStocks;
static BOOL ffWinStocks(uintptr_t base,FFWinStocks *s) {
    memset(s,0,sizeof *s);
    if(!ffWinRead(base+FFWinEconomy,&s->owner,8) || !ffWinType(s->owner,base+0x1fb3d68) ||
       !ffWinRead(s->owner+0x2240,&s->list,8) || !ffWinAddress(s->list) ||
       !ffWinRead(s->owner+0x2248,&s->count,4) || s->count<1 || s->count>128) return FALSE;
    for(unsigned j=0;j<6;++j) s->amount[j]=-1;
    uintptr_t previous=0;
    for(int i=0;i<s->count;++i) {
        unsigned char row[17],bytes[16];
        char hex[33],name[32];
        uintptr_t entry,p;
        if(!ffWinRead(s->list+i*0x70,row,sizeof row)) return FALSE;
        memcpy(&entry,row,8);
        if(!ffWinAddress(entry) || entry<=previous || row[16]>1) return FALSE;
        previous=entry;
        if(!row[16]) continue;
        if(!ffWinRead(entry+8,bytes,16)) return FALSE;
        ffWinHex(hex,bytes);
        for(unsigned j=0;j<6;++j) if(!strcmp(hex,ffWinResources[j][2])) {
            size_t len=strlen(ffWinResources[j][1])+1;
            if(s->amount[j]!=-1 || !ffWinRead(entry,&p,8) || !ffWinRead(p,name,len) ||
               memcmp(name,ffWinResources[j][1],len)) return FALSE;
            memcpy(&s->amount[j],row+8,4);
            if(s->amount[j]<0) return FALSE;
        }
    }
    return TRUE;
}
static BOOL ffWinSample(uintptr_t base,char *json,size_t capacity) {
    FFWinScene s,check;
    if(!json || !capacity || !ffWinProfile(base) || !ffWinScene(base,&s)) return FALSE;
    size_t count=(size_t)(s.cut<0?s.length:s.cut);
    FFWinStocks stock,confirm;
    FFWinSelection selection,repeat;
    BOOL selected=ffWinSelection(base,&s,&selection);
    BOOL economy=ffWinStocks(base,&stock);
    uintptr_t slots[FFWinLimit],again[FFWinLimit];
    FFWinIdentity rows[FFWinLimit], item;
    if(count && !ffWinRead(s.list,slots,count*8)) return FALSE;
    for(size_t i=0;i<count;++i) {
        if(!ffWinBuilding(base,slots[i],&rows[i])) return FALSE;
        for(size_t j=0;j<i;++j) if(!memcmp(rows[i].id,rows[j].id,16)) return FALSE;
    }
    if(count && (!ffWinRead(s.list,again,count*8) || memcmp(slots,again,count*8))) return FALSE;
    for(size_t i=0;i<count;++i)
        if(!ffWinBuilding(base,slots[i],&item) || memcmp(&rows[i],&item,sizeof item)) return FALSE;
    economy=economy && ffWinStocks(base,&confirm) && !memcmp(&stock,&confirm,sizeof stock);
    selected=selected && ffWinSelection(base,&s,&repeat) && !memcmp(&selection,&repeat,sizeof selection);
    if(!ffWinScene(base,&check) || memcmp(&s,&check,sizeof s)) return FALSE;
    int64_t hour=(int64_t)s.duration<<31;
    int64_t minutes=s.raw/hour*60+(s.raw%hour)*60/hour;
    char city[33],guid[33],model[33];
    ffWinHex(city,s.guid);
    int len=snprintf(json,capacity,"{\"city\":\"%s\",\"minutes\":%lld,\"clock\":%lld,\"paused\":%s,\"canSpend\":false,\"entities\":[",
                     city,(long long)minutes,(long long)s.raw,s.paused?"true":"false");
    if(len<0 || (size_t)len>=capacity) return FALSE;
    size_t used=(size_t)len;
    for(size_t i=0;i<count;++i) {
        ffWinHex(guid,rows[i].id); ffWinHex(model,rows[i].model);
        len=snprintf(json+used,capacity-used,"%s{\"id\":\"%s\",\"template\":\"%s\"}",i?",":"",guid,model);
        if(len<0 || (size_t)len>=capacity-used) return FALSE;
        used+=(size_t)len;
    }
    if(capacity-used<3) return FALSE;
    json[used++]=']';
    if(selected) {
        /* Una selección múltiple o ajena al inventario devuelve una cadena
           vacía. Si falla la doble lectura se omite selectedId por completo. */
        char target[33]="";
        for(size_t i=0;i<count;i++) if(slots[i]==selection.target) {
            ffWinHex(target,rows[i].id);
            break;
        }
        len=snprintf(json+used,capacity-used,",\"selectedId\":\"%s\"",target);
        if(len<0 || (size_t)len>=capacity-used) return FALSE;
        used+=(size_t)len;
    }
    if(economy) for(unsigned j=0;j<6;++j) if(stock.amount[j]>=0) {
        len=snprintf(json+used,capacity-used,",\"%s\":%d",ffWinResources[j][0],stock.amount[j]);
        if(len<0 || (size_t)len>=capacity-used) return FALSE;
        used+=(size_t)len;
    }
    if(capacity-used<2) return FALSE;
    memcpy(json+used,"}",2);
    return TRUE;
}
static BOOL FFWorldFrame(char *json,size_t capacity) {
    if(ffWinSample((uintptr_t)GetModuleHandleW(NULL),json,capacity)) return TRUE;
    if(json && capacity) json[0]=0;
    return FALSE;
}
#endif

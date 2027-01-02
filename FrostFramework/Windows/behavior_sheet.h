#ifndef FF_WINDOWS_BEHAVIOR_SHEET_H
#define FF_WINDOWS_BEHAVIOR_SHEET_H
/* Steam Windows x64 20303936. El host llama en el hilo de la ventana.
   Solo se conservan identificadores, rótulos y el estado de los botones.
   Las referencias del panel 58 se resuelven de nuevo en cada lectura. */
#include "behavior_clock.h"
#include <wchar.h>

enum {
    FFWSRows=6, FFWSUnits=128,
    FFWSElement=0x1d79c40, FFWSLayout=0x1de1f08, FFWSButton=0x1d7b158,
    FFWSText=0x1daea90, FFWSTab=0x1ee1488, FFWSControl=0x1ee1008
};
typedef struct {
    char displayed[33],model[33];
    wchar_t last[FFWSRows][FFWSUnits+1];
    unsigned mask,blocked;
    BOOL active,busy,pending;
    DWORD thread;
} FFWinSheet;
typedef struct {
    void (*visible)(uintptr_t,unsigned char,unsigned char,unsigned char);
    void (*text)(uintptr_t,const wchar_t *);
} FFWinSheetAPI;
typedef struct {
    uintptr_t state,controller,panel,safe,root,control,tab,sheet;
    uintptr_t rows[FFWSRows];
    uint32_t flags[FFWSRows];
    BOOL visible,active;
} FFWinSheetView;

static BOOL ffWinSheetAPI(uintptr_t base,FFWinSheetAPI *api) {
    /* UIButton::SetText localiza TEXT y entrega UTF-16 a UIText. Las otras
       comprobaciones cubren SetVisible, Update de pestañas y el clic biestado. */
    static const struct { unsigned rva; uint64_t value; } code[]={
        {0xfa23d0,UINT64_C(0xc74830ec83485740)}, {0xfb5710,UINT64_C(0x74894808245c8948)},
        {0xef5650,UINT64_C(0x83485708245c8948)}, {0x13b88b0,UINT64_C(0x8b4820ec83485641)},
        {0xef373e,UINT64_C(0xc18b000002708b8b)}, {0x19fb624,UINT64_C(0x7501000000f0bf83)}
    };
    if(!ffWinProfile(base)) return FALSE;
    for(unsigned i=0;i<sizeof code/sizeof *code;i++) {
        uint64_t value;
        if(!ffWinRead(base+code[i].rva,&value,8) || value!=code[i].value) return FALSE;
    }
    api->visible=(void*)(base+0xef5650);
    api->text=(void*)(base+0xfa23d0);
    return TRUE;
}
static uintptr_t ffWSPointer(uintptr_t p) {
    uintptr_t v;
    return ffWinRead(p,&v,8) && ffWinAddress(v)?v:0;
}
static BOOL ffWSNamed(uintptr_t item,const char *name) {
    char buffer[96];
    uintptr_t p;
    size_t n=strlen(name)+1;
    return n<=sizeof buffer && ffWinRead(item+0x1d8,&p,8) && ffWinRead(p,buffer,n) &&
        !memcmp(buffer,name,n);
}
static BOOL ffWSVisible(uintptr_t item) {
    unsigned char flags;
    return ffWinRead(item+0x270,&flags,1) && (flags&1);
}
/* El recorrido sigue los enlaces de UIElement, RVA 0xebdac6–0xebdb45.
   El orden de los hermanos y el último hijo tienen que concordar. */
static uintptr_t ffWSChild(uintptr_t parent,const char *name,uintptr_t type) {
    uintptr_t item,tail,previous=0,match=0;
    if(!ffWinRead(parent+0x220,&item,8) || !ffWinRead(parent+0x228,&tail,8)) return 0;
    for(unsigned i=0;item && i<96;i++) {
        uintptr_t link[3];
        if(!ffWinAddress(item) || !ffWinRead(item+0x230,link,sizeof link) ||
           link[0]!=parent || link[1]!=previous) return 0;
        if(ffWSNamed(item,name)) {
            if(match || !ffWinType(item,type)) return 0;
            match=item;
        }
        previous=item;
        item=link[2];
    }
    return !item && previous==tail?match:0;
}
/* AddTab (0x13b7760) registra pares de referencias débiles. La cabecera
   pertenece al juego y su visibilidad depende de los hijos de la pestaña. */
static BOOL ffWSTabRegistered(const FFWinSheetView *v) {
    uintptr_t entries=ffWSPointer(v->control+0x2d8);
    int32_t count;
    if(!entries || !ffWinRead(v->control+0x2e0,&count,4) || count<=0 || count>96) return FALSE;
    BOOL found=FALSE;
    for(int i=0;i<count;i++) {
        uintptr_t pair=entries+16*i;
        if(ffWSPointer(ffWSPointer(pair))!=v->tab) continue;
        if(found || !ffWSPointer(ffWSPointer(pair+8))) return FALSE;
        found=TRUE;
    }
    return found;
}
static BOOL ffWSRows(uintptr_t base,FFWinSheetView *v,unsigned count) {
    uintptr_t row,tail,prev=0;
    if(!ffWinRead(v->sheet+0x220,&row,8) || !ffWinRead(v->sheet+0x228,&tail,8)) return FALSE;
    for(unsigned i=0;i<count;i++) {
        char name[24];
        uintptr_t links[3];
        snprintf(name,sizeof name,"FF_ROW_%u",i);
        if(!ffWinType(row,base+FFWSButton) || !ffWSNamed(row,name) ||
           !ffWinRead(row+0x230,links,sizeof links) || links[0]!=v->sheet || links[1]!=prev ||
           !ffWinRead(row+0x270,v->flags+i,4) || !(v->flags[i]&512)) return FALSE;
        uintptr_t text=ffWSPointer(row+0x220);
        if(!ffWinType(text,base+FFWSText) || !ffWSNamed(text,"TEXT") ||
           ffWSPointer(text+0x230)!=row || ffWSPointer(row+0x228)!=text) return FALSE;
        v->rows[i]=prev=row;
        row=links[2];
    }
    return !row && prev==tail;
}
static BOOL ffWSStable(uintptr_t base,const FFWinSheetView *v) {
    uintptr_t game=base+FFWinGame;
    int32_t index,phase,id;
    return ffWinType(game,base+0x1e02e28) && ffWinRead(game+0x438,&index,4) &&
        index>=0 && index<5 && ffWSPointer(game+0x410+8*index)==v->state &&
        ffWinType(v->state,base+0x1e2fad8) && ffWinRead(v->state+0x50,&phase,4) && phase==3 &&
        ffWSPointer(v->state+0x18)==v->controller && ffWinType(v->controller,base+0x205dd38) &&
        ffWSPointer(v->controller+0x240)==v->panel && ffWinType(v->panel,base+0x21308e8) &&
        ffWSPointer(v->panel+0x50)==v->controller && ffWinRead(v->panel+0xc8,&id,4) && id==58 &&
        ffWSPointer(v->panel+0xa8)==v->safe && ffWSPointer(v->safe)==v->root &&
        ffWinType(v->root,base+FFWSElement);
}
static int ffWSLocate(uintptr_t base,const char *route,const char *tab,FFWinSheetView *v) {
    int32_t index;
    unsigned char opened;
    uintptr_t game=base+FFWinGame;
    if(!ffWinRead(game+0x438,&index,4) || index<0 || index>=5) return -3;
    v->state=ffWSPointer(game+0x410+index*8);
    v->controller=ffWSPointer(v->state+0x18);
    v->panel=ffWSPointer(v->controller+0x240);
    v->safe=ffWSPointer(v->panel+0xa8);
    v->root=ffWSPointer(v->safe);
    if(!ffWSStable(base,v) || !ffWSNamed(v->root,"EXT_SELECTION_PANEL") ||
       !ffWinRead(v->panel+0x30,&opened,1) || opened>1) return -3;
    const char *names[]={"ANI","PANEL",route,"TAB_CONTROLLER","CONTENT",tab,"FF_BUILDING_SHEET"};
    const unsigned types[]={FFWSElement,FFWSLayout,FFWSLayout,FFWSControl,FFWSLayout,FFWSTab,FFWSElement};
    uintptr_t current=v->root;
    v->visible=opened && ffWSVisible(current);
    for(unsigned i=0;i<sizeof names/sizeof *names;i++) {
        current=ffWSChild(current,names[i],base+types[i]);
        if(!current) return -(int)(4+i);
        if(i<5 && !ffWSVisible(current)) v->visible=FALSE;
        if(i==3) v->control=current;
        if(i==5) {
            v->tab=current;
            v->active=ffWSVisible(current);
        }
    }
    v->sheet=current;
    return ffWSStable(base,v)?0:-3;
}
/* Ningún texto ni evento se dirige a una identidad que solo coincida
   por plantilla. Se verifica también el inventario que alimenta la VM. */
static BOOL ffWSOwner(uintptr_t base,const FFWinSheetView *v,const char *id,const char *model) {
    FFWinScene scene;
    FFWinSelection first,again;
    FFWinIdentity identity,confirm;
    uintptr_t slots[FFWinLimit];
    if(!ffWinScene(base,&scene) || scene.state!=v->state || !ffWinSelection(base,&scene,&first) ||
       first.count!=1 || first.panel!=v->panel || !ffWinBuilding(base,first.target,&identity)) return FALSE;
    int count=scene.cut<0?scene.length:scene.cut;
    if(!count || !ffWinRead(scene.list,slots,(size_t)count*8)) return FALSE;
    int index=-1;
    for(int i=0;i<count;i++) if(slots[i]==first.target) {
        if(index!=-1) return FALSE;
        index=i;
    }
    char target[33],kind[33];
    ffWinHex(target,identity.id);
    ffWinHex(kind,identity.model);
    return index>=0 && !strcmp(target,id) && !strcmp(kind,model) &&
        ffWSPointer(scene.list+index*8)==first.target &&
        ffWinBuilding(base,first.target,&confirm) && !memcmp(&identity,&confirm,sizeof identity) &&
        ffWinSelection(base,&scene,&again) && !memcmp(&first,&again,sizeof first) && ffWSStable(base,v);
}

static BOOL ffWSShow(uintptr_t base,const FFWinSheetView *v,FFWinSheetAPI api,BOOL show) {
    unsigned char busy,flags;
    if(!ffWSStable(base,v) || !ffWinType(v->sheet,base+FFWSElement) ||
       ffWSPointer(v->sheet+0x230)!=v->tab || !ffWinRead(v->sheet+0x270,&flags,1)) return FALSE;
    if((flags&1)==show) return TRUE;
    if(!ffWinRead(v->sheet+0x274,&busy,1) || busy) return FALSE;
    api.visible(v->sheet,(unsigned char)show,0,0);
    return ffWSStable(base,v) && ffWinRead(v->sheet+0x270,&flags,1) && (flags&1)==show;
}
static BOOL ffWSLabel(const char *text,wchar_t *out) {
    if(!text || !*text) return FALSE;
    int n=MultiByteToWideChar(CP_UTF8,MB_ERR_INVALID_CHARS,text,-1,out,FFWSUnits+1);
    if(n<=1) return FALSE;
    for(int i=0;i<n-1;i++)
        if(out[i]<32 || wcschr(L"<>[]",out[i])) return FALSE;
    return TRUE;
}
static void ffWSReset(FFWinSheet *sheet) {
    sheet->active=sheet->pending=FALSE;
    sheet->displayed[0]=sheet->model[0]=0;
    sheet->mask=sheet->blocked=0;
    memset(sheet->last,0,sizeof sheet->last);
}
static int ffWSApply(FFWinSheet *sheet,uintptr_t base,FFWinSheetAPI api,
                     const char *route,const char *tab,const char *target,const char *model,
                     unsigned lines,unsigned buttons,const char *const *values) {
    FFWinSheetView v={0};
    int status=ffWSLocate(base,route,tab,&v);
    if(status) {
        sheet->active=FALSE;
        if(status==-3 && !sheet->pending && (!target || !*target)) return 0;
        return status;
    }
    unsigned count=lines+buttons;
    if(!v.visible || !target || !*target || !model || !values ||
       !ffWSOwner(base,&v,target,model)) goto hide;
    if(!ffWSTabRegistered(&v)) { status=-11; goto hide; }
    if(!lines || lines>4 || buttons>2 || !ffWSRows(base,&v,count)) { status=-12; goto hide; }

    wchar_t labels[FFWSRows][FFWSUnits+1]={0};
    for(unsigned i=0;i<count;i++) if(!ffWSLabel(values[i],labels[i])) {
        status=-13;
        goto hide;
    }
    BOOL opening=(!sheet->active && v.active) || strcmp(sheet->displayed,target) ||
                 strcmp(sheet->model,model) || !ffWSVisible(v.sheet);
    if(opening && sheet->active && !ffWSShow(base,&v,api,FALSE)) {
        status=-14;
        goto hide;
    }
    if(opening) ffWSReset(sheet);
    int hit=0;
    for(unsigned i=0;i<count;i++) {
        unsigned bit=1u<<i,flags=v.flags[i];
        BOOL changed=opening || wcscmp(sheet->last[i],labels[i]);
        if(changed) {
            if(!ffWSStable(base,&v) || !ffWinType(v.rows[i],base+FFWSButton) ||
               ffWSPointer(v.rows[i]+0x230)!=v.sheet) { status=-12; goto hide; }
            api.text(v.rows[i],labels[i]);
            memcpy(sheet->last[i],labels[i],sizeof labels[i]);
        }
        /* Al soltar, el motor cambia el bit 6 del botón biestado (0xef373e).
           Se descartan pulsaciones que cruzan una apertura o un cambio de rótulo. */
        if(flags&32) {
            if(changed) sheet->blocked|=bit;
            continue;
        }
        BOOL edge=!!(flags&64)!=!!(sheet->mask&bit);
        if(flags&64) sheet->mask|=bit; else sheet->mask&=~bit;
        if(v.active && i>=lines && edge && !changed && !(sheet->blocked&bit) &&
           (flags&9)==9 && (flags&0x90)) hit=hit?-1:(int)(i-lines+1);
        sheet->blocked&=~bit;
    }
    /* El controlador de pestañas 0x13b88b0 observa también a los hijos de las
       pestañas inactivas. Solo él elige la página y muestra su cabecera. */
    sheet->pending=TRUE;
    if(!ffWSShow(base,&v,api,TRUE)) { status=-14; goto hide; }
    if(!ffWSOwner(base,&v,target,model)) goto hide;
    memcpy(sheet->displayed,target,33);
    memcpy(sheet->model,model,33);
    sheet->active=v.active && ffWSVisible(v.tab);
    return hit>0 && sheet->active?hit:0;
hide:
    if(!ffWSShow(base,&v,api,FALSE)) {
        sheet->active=FALSE;
        return -14;
    }
    ffWSReset(sheet);
    return status;
}

/* Una FFWinSheet por pestaña. Valores en UTF-8, primero las líneas y
   después los botones. Devuelve un botón desde 1, cero sin pulsación o un
   diagnóstico negativo. Pasar target=NULL para ocultar antes de desactivar. */
static int ffWinSheetSync(FFWinSheet *sheet,const char *route,const char *tab,
                          const char *target,const char *model,unsigned lines,
                          unsigned buttons,const char *const *values) {
    if(!sheet || !route || !*route || !tab || strncmp(tab,"FF_",3) || sheet->busy) return -1;
    DWORD current=GetCurrentThreadId();
    if(sheet->thread && sheet->thread!=current) return -1;
    sheet->thread=current;
    uintptr_t base=(uintptr_t)GetModuleHandleW(NULL);
    FFWinSheetAPI api;
    if(!ffWinSheetAPI(base,&api)) { sheet->active=FALSE; return -2; }
    sheet->busy=TRUE;
    int result=ffWSApply(sheet,base,api,route,tab,target,model,lines,buttons,values);
    sheet->busy=FALSE;
    return result;
}
#endif

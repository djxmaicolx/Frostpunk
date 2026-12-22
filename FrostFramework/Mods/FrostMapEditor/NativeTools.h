#pragma once
#include "NativeBuild.h"

/* La pantalla del editor es la única raíz admisible. No conservar punteros a
 * hijos entre consultas: Liquid puede retirar su SafePtrNode al volver al menú. */
static inline bool METoolKey(MELiquid *a,MENativeBuild *h,NSString *name,char kind,char key[64]) {
    if(!a || !a->host || !h || !h->find || !a->name || !a->releaseName ||
       ![name isKindOfClass:NSString.class] || !name.length || name.length>56 ||
       !MENativeAttached(a,h) || a->host->guard(YES)) return false;
    memcpy(key,"FFME_T_",7);
    key[5]=kind;
    for(NSUInteger i=0;i<name.length;i++) {
        unichar c=[name characterAtIndex:i];
        if(!((c>='A' && c<='Z') || (c>='a' && c<='z') || (c>='0' && c<='9') || c=='_'))
            return false;
        key[7+i]=(char)c;
    }
    key[7+name.length]=0;
    return true;
}

static inline bool METoolRect(MELiquid *a,MENativeBuild *h,NSString *name,
                              unsigned w,unsigned height,NSRect *r) {
    char key[64];
    MENativeNode node={0};
    unsigned flags=0;
    return r && w && height && w<=32768 && height<=32768 &&
        METoolKey(a,h,name,'T',key) && MENativeGet(a,h,h->screen,key,true,&node) &&
        MERead(a,node.item+0x270,&flags,4) && (flags&1) &&
        MENativeBounds(a,h,node.uid,w,height,r);
}

static inline bool METoolVisible(MELiquid *a,MENativeBuild *h,NSString *name) {
    char key[64];
    MENativeNode node={0};
    unsigned flags=0;
    return METoolKey(a,h,name,'T',key) && MENativeGet(a,h,h->screen,key,true,&node) &&
        MERead(a,node.item+0x270,&flags,4) && (flags&0x201)==0x201;
}

static inline bool METoolSelect(MELiquid *a,MENativeBuild *h,NSString *name,bool selected) {
    char key[64];
    MENativeNode node={0};
    unsigned flags=0;
    if(!METoolKey(a,h,name,'T',key) || !h->select ||
       !MENativeGet(a,h,h->screen,key,true,&node) ||
       !MERead(a,node.item+0x270,&flags,4) || !(flags&0x200)) return false;
    if(!!(flags&0x40)==selected) return true;
    if(a->host->guard(YES)) return false;
    h->select((void *)node.item,selected,true,0xffff,0xffff);
    return MENativeIdentity(a,node,h->screen,true) &&
        MERead(a,node.item+0x270,&flags,4) && !!(flags&0x40)==selected;
}

/* F2 0x10101ce90. Config::SetText copia el UTF-16 antes de CommitChanges.
 * La llamada no es válida durante una actualización de Config (+0x40e). */
static inline bool MEChildText(MELiquid *a,MENativeBuild *h,uintptr_t parent,const char *key,NSString *content) {
    if(!parent || !key || ![content isKindOfClass:NSString.class] || !MENativeAttached(a,h) ||
       a->host->guard(YES)) return false;
    uintptr_t token=0;
    a->name(&token,key);
    if(!token) return false;
    uintptr_t node=(uintptr_t)h->find((void *)parent,&token),owner=0;
    a->releaseName(&token);
    if(!node || node>UINTPTR_MAX-0x504 || !MERead(a,node+0x230,&owner,8) ||
       owner!=parent || !(FFMenuType(MERead,a,node,a->host->slide,0x101902be0,0x101903010) ||
                            FFMenuType(MERead,a,node,a->host->slide,0x1019268e0,0x101926d10))) return false;
    void (*set)(void *,const unsigned short *,const void *)=a->host->resolve(
        "_ZN10UITextBase7SetTextEPKtRK12UITextParams",0x10101ce90);
    const void *params=a->host->resolve("_ZN12UITextParams7DEFAULTE",0x1015b3264);
    if(!set || !params) return false;
    /* Los nombres de proyecto son datos. Pasar texto plano sin marcas,
     * controles, terminadores internos ni sustitutos UTF-16 aislados. */
    unichar text[513];
    NSUInteger n=MIN(content.length,512u);
    [content getCharacters:text range:NSMakeRange(0,n)];
    for(NSUInteger i=0;i<n;i++) {
        unichar c=text[i];
        if(c>=0xd800 && c<=0xdbff && i+1<n && text[i+1]>=0xdc00 && text[i+1]<=0xdfff) {
            i++;
            continue;
        }
        if((c<32 && c!='\n') || (c>=127 && c<160) || (c>=0xd800 && c<=0xdfff) ||
           (c>=0x202a && c<=0x202e) || (c>=0x2066 && c<=0x2069)) text[i]=' ';
        if(c=='<') text[i]=0x2039;
        if(c=='>') text[i]=0x203a;
    }
    text[n]=0;
    if(!MEZero(a,node+0x40e,1) || a->host->guard(YES)) return false;
    set((void *)node,text,params);
    return true;
}

static inline bool METoolText(MELiquid *a,MENativeBuild *h,NSString *name,NSString *content) {
    char key[64];
    return METoolKey(a,h,name,'L',key) && MEChildText(a,h,h->screen,key,content);
}


#include "FrostUI.h"

/* Los extremos son botones hermanos de la pista. Solo se mueve el hijo
 * DRAG_ELEMENT de la pista validada en la pantalla actual. */
static inline bool METoolThumb(MELiquid *a,MENativeBuild *h,NSString *name,double fraction) {
    char key[64];
    MENativeNode track={0},thumb={0};
    if(!isfinite(fraction) || fraction<0 || fraction>1 ||
       !([name isEqual:@"RADIUS_TRACK"] || [name isEqual:@"POWER_TRACK"]) ||
       !METoolKey(a,h,name,'T',key) || !MENativeGet(a,h,h->screen,key,true,&track) ||
       !MENativeGet(a,h,track.item,"DRAG_ELEMENT",false,&thumb) || !MEZero(a,thumb.item+0x274,1)) return false;
    FFUIMove move=FFUIPositionAPI(a->host);
    if(!move) return false;
    move((void *)thumb.item,(float)(-6.+124.*fraction),6,0);
    return MENativeIdentity(a,track,h->screen,true) && MENativeIdentity(a,thumb,track.item,false);
}

/* En el reloj y Mis mapas se conmuta la rama completa con SetVisible.
 * Resolver antes todos los hijos para no retirar una ilustración si la
 * siguiente ya no está disponible. */
static inline bool METoolArt(MELiquid *a,MENativeBuild *h,bool clock,NSInteger active) {
    static const char *const backgrounds[]={"Background_DAY","Background_NIGHT"};
    static const char *const maps[]={"MAP_0","MAP_1","MAP_2","MAP_3","MAP_4","MAP_5"};
    NSInteger count=clock?2:6;
    char key[64];
    MENativeNode family={0},children[6]={0};
    if(active<(clock?0:-1) || active>=count || !METoolKey(a,h,clock?@"CLOCK":@"PROJECTS",'B',key) ||
       !h->visible || !MENativeGet(a,h,h->screen,key,false,&family)) return false;
    for(NSInteger i=0;i<count;i++) {
        if(!MENativeGet(a,h,family.item,clock?backgrounds[i]:maps[i],false,&children[i])) return false;
    }
    for(NSInteger i=0;i<count;i++) {
        if(!MENativeIdentity(a,children[i],family.item,false) || a->host->guard(YES) ||
           !MENativeVisible(a,h,children[i].item,i==active)) return false;
    }
    return true;
}

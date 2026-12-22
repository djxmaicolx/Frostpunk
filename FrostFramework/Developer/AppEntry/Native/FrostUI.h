#pragma once
#include "ObjectReader.h"
 

enum { FFUIIdle,FFUIHot,FFUIDim,FFUIStates };
typedef struct { uintptr_t state[FFUIStates][3]; } FFUIArtwork;

static inline bool FFUIReadPicture(FFUIArtwork *art,const char *name,int count,uintptr_t item,
                                   FFMenuReader read,void *ctx,intptr_t slide) {
    const char *names[]={"FF_ART_IDLE_","FF_ART_HOT_","FF_ART_DIM_"};
    if(count<2 || count>3 || !item || item>UINTPTR_MAX-0x275) return false;
    for(int state=0;state<FFUIStates;state++) {
        size_t n=strlen(names[state]);
        if(strncmp(name,names[state],n)) continue;
        int i=name[n]-'0';
        if(i<0 || i>=count || name[n+1] || art->state[state][i] ||
           !FFMenuType(read,ctx,item,slide,0x10191a270,0x10191a688)) return false;
        art->state[state][i]=item;
        return true;
    }
    return false;
}
static inline bool FFUIFocus(const FFUIArtwork *art,int count,int focus,bool (*show)(uintptr_t,bool)) {
    if(!show || count<2 || count>3 || focus<0 || focus>count) return false;
    for(int i=0;i<count;i++)
        for(int s=0;s<FFUIStates;s++) if(!art->state[s][i]) return false;
    for(int i=0;i<count;i++) {
        int wanted=!focus?FFUIIdle:focus==i+1?FFUIHot:FFUIDim;
        for(int s=0;s<FFUIStates;s++)
            if(s!=wanted && !show(art->state[s][i],false)) return false;
        if(!show(art->state[wanted][i],true)) return false;
    }
    return true;
}

#ifdef FF_MOD_API_H
 

typedef void (*FFUIMove)(void *,float,float,float);
static inline FFUIMove FFUIPositionAPI(const FFModHostV1 *services) {
    if(!NSThread.isMainThread || services->guard(YES) ||
       !services->verifyCode(0x100e10790,256,"212e7194c1d2c76e479f22bf973483dda6b28a396671a1c8cfeea311cc7486d8")) return NULL;
    return services->resolve("_ZN9UIElement11SetPositionEfff",0x100e10790);
}
 

typedef struct {
    void (*set)(void *,const uint16_t *);
    void (*show)(void *);
    void (*hide)(void *);
    void (*position)(void *,int);
} FFUIEditor;
static inline bool FFUIEditorAPI(const FFModHostV1 *services,FFUIEditor *out) {
    if(!NSThread.isMainThread || services->guard(YES) ||
       !services->verifyCode(0x100ec6700,176,"998fe4a0106f3373a7d7e015951fdda439bea88eb718cf27c7839d5ee0e45bc7") ||
       !services->verifyCode(0x100ec6b80,400,"c6a66cff179e9b51937815f8c303ba655f86fc377eed811b60bacf248d915bea") ||
       !services->verifyCode(0x100ec6d10,48,"5c4ea86909431d0f13d1387e994abbd7b3ba408037dbdda03f39e4d558833b97") ||
       !services->verifyCode(0x100ec5f60,640,"9a682f7e066db2aa3e919af39c603198113b2494aac2b271737aaccbb8d3cbb6")) return false;
    *out=(FFUIEditor){
        services->resolve("_ZN11UITextInput14SetInputStringEPKt",0x100ec6700),
        services->resolve("_ZN11UITextInput10ShowCursorEv",0x100ec6b80),
        services->resolve("_ZN11UITextInput10HideCursorEv",0x100ec6d10),
        services->resolve("_ZN11UITextInput17SetCursorPositionEi",0x100ec5f60)};
    return out->set && out->show && out->hide && out->position;
}
static inline bool FFUIField(const FFModHostV1 *host,FFMenuReader read,uintptr_t field,uintptr_t parent,int limit) {
    uintptr_t owner=0;
    struct {uintptr_t buffer;int32_t length,capacity;} state;
    return field && field<=UINTPTR_MAX-0x6e0 && parent && limit>0 && limit<=240 &&
        FFMenuType(read,NULL,field,host->slide,0x10190d5c0,0x10190d9f0) &&
        host->read(field+0x230,&owner,8) && owner==parent &&
        host->read(field+0x678,&state,sizeof state) && state.buffer && state.buffer<=UINTPTR_MAX-482 &&
        state.capacity==limit && state.length>=0 && state.length<=limit;
}
static inline bool FFUIEdit(const FFModHostV1 *host,FFMenuReader read,uintptr_t field,uintptr_t parent,
                            int limit,NSString *text,int cursor,bool focus,bool switchFocus) {
    FFUIEditor api;
    if(!FFUIField(host,read,field,parent,limit) || text.length>(NSUInteger)limit ||
       cursor<0 || (NSUInteger)cursor>text.length || !FFUIEditorAPI(host,&api)) return false;
    uint16_t units[241]={0},copy[241]={0};
    [text getCharacters:units range:NSMakeRange(0,text.length)];
    for(NSUInteger i=0;i<text.length;i++)
        if(units[i]<32 || units[i]=='<' || units[i]=='>' || units[i]=='[' || units[i]==']') units[i]=' ';
    api.set((void *)field,units);
    if(!FFUIField(host,read,field,parent,limit)) return false;
    if(switchFocus) (focus?api.show:api.hide)((void *)field);
    if(!FFUIField(host,read,field,parent,limit)) return false;
    if(focus && cursor!=(int)text.length) api.position((void *)field,cursor);
    uintptr_t buffer=0;
    int position=0;
    size_t bytes=2*(text.length+1);
    return host->read(field+0x678,&buffer,8) && buffer && buffer<=UINTPTR_MAX-bytes &&
           host->read(buffer,copy,bytes) && !memcmp(copy,units,bytes) &&
           (!focus || (host->read(field+0x688,&position,4) && position==cursor));
}
#endif

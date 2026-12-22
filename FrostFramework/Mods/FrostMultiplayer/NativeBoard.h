#pragma once
enum { MPBoardRows=15, MPTools=4, MPLobbyUI, MPCityUI, MPToolsUI, MPPlanUI };
typedef struct {
    uintptr_t plot,peer,pin,root,button[MPBoardRows],field[MPBoardRows],caption[MPBoardRows],focus[MPBoardRows];
    uint32_t flags[MPBoardRows];
} MPBoard;

#include "../../../sdk/CityHUD.h"
static bool MPHRoot(int kind,uintptr_t *target) {
    return FFHUDRoot(services,MPRead,MPWidgetName,
                     kind==MPToolsUI?"FFMP_TOOLS":kind==MPPlanUI?"FFMP_PLAN":"FFMP_CITY",target);
}
static bool MPBoardRead(MPBoard *board,int kind) {
    *board=(MPBoard){0};
    uintptr_t prev=0,item=0,last=0;
    if(!(kind==MPLobbyUI?MPPageRoot(NBoard,&board->root):MPHRoot(kind,&board->root)) ||
       !services->read(board->root+0x220,&item,8) || !services->read(board->root+0x228,&last,8)) return false;
    int count=kind==MPToolsUI?MPTools:kind==MPPlanUI?10:MPBoardRows,row=0;
    for(int n=0;item && n<32;n++) {
        uintptr_t links[3],key=0;
        char name[32]={0};
        if(item>UINTPTR_MAX-0x275 || !services->read(item+0x230,links,24) ||
           links[0]!=board->root || links[1]!=prev || !services->read(item+0x1d8,&key,8) ||
           !key || key>UINTPTR_MAX-32 || !services->read(key,name,31)) return false;
        int i=MPIndex(name,"FF_ROW_",count);
        if(!strcmp(name,"FF_PLOT") || !strcmp(name,"FF_PEER") || !strcmp(name,"FF_PIN")) {
            uintptr_t *out=!strcmp(name,"FF_PLOT")?&board->plot:!strcmp(name,"FF_PEER")?&board->peer:&board->pin;
            if(!MPStoreWidget(out,item,0x1019057c0,0x101906018)) return false;
        } else if(i>=0) {
            if(i!=row || !MPStoreWidget(&board->button[i],item,0x10190f728,0x10190fb40) ||
               !services->read(item+0x270,&board->flags[i],4) || !(board->flags[i]&512)) return false;
            row++;
        } else if((i=MPIndex(name,"FF_INPUT_",count))>=0) {
            if(board->field[i] || !FFUIField(services,MPRead,item,board->root,kind==MPCityUI?240:32)) return false;
            board->field[i]=item;
        } else if((i=MPIndex(name,"FF_CAPTION_",count))>=0) {
            if(!MPStoreWidget(&board->caption[i],item,MP_TEXTBOX_VPTR,MP_TEXTBOX_TYPE)) return false;
        } else if((i=MPIndex(name,"FF_FOCUS_",count))>=0) {
            if(!MPStoreWidget(&board->focus[i],item,0x10191a270,0x10191a688)) return false;
        }
        prev=item; item=links[2];
    }
    for(int i=0;i<count;i++) {
        bool expected=kind==MPLobbyUI?(i==2 || i==4 || i==8):kind==MPCityUI && i==8;
        if(!!board->field[i]!=expected || !!board->caption[i]!=expected || !!board->focus[i]!=expected) return false;
    }
    return !item && prev==last && row==count;
}
typedef void (*MPButtonText)(void *,const uint16_t *);
static MPButtonText MPTextAPI(void) {
    if(![NSThread isMainThread] || services->guard(YES) ||
       !services->verifyCode(0x100f10610,208,"8d0700951bfda63af20c260023b742882cd8379f942a1421dce2d751c8ad20fd")) return NULL;
    return services->resolve("_ZN8UIButton7SetTextEPKt",0x100f10610);
}
static bool MPWidgetText(MPButtonText set,uintptr_t item,uintptr_t root,NSString *string) {
    uintptr_t label=0,parent=0;
    if(!set ||
       !services->read(item+0x230,&parent,8) || parent!=root ||
       !FFMenuType(MPRead,NULL,item,services->slide,0x10190f728,0x10190fb40) ||
       !services->read(item+0x220,&label,8) || label>UINTPTR_MAX-0x274 ||
       !FFMenuType(MPRead,NULL,label,services->slide,MP_TEXTBOX_VPTR,MP_TEXTBOX_TYPE) ||
       !MPWidgetName(label,"TEXT") || !services->read(label+0x230,&parent,8) || parent!=item) return false;
    uint16_t units[130]={0};
    NSUInteger len=MIN(string.length,128);
    if(len) [string getCharacters:units range:NSMakeRange(0,len)]; else units[0]=' ';
    for(NSUInteger i=0;i<len;i++)
        if(units[i]<32 || units[i]=='<' || units[i]=='>' || units[i]=='[' || units[i]==']') units[i]=' ';
    if(len && CFStringIsSurrogateHighCharacter(units[len-1])) units[len-1]=0;
    set((void *)item,units);
    return true;
}

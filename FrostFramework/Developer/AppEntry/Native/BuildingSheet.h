#pragma once
#include "CityHUD.h"

 
 
static bool FFBSheetNamed(uintptr_t widget,const char *name) {
    uintptr_t p=0;
    char label[48];
    size_t n=strlen(name)+1;
    return n<=sizeof label && FFRead(widget+0x1d8,&p,8) && p>=65536 && p<=UINTPTR_MAX-n &&
           FFRead(p,label,n) && !memcmp(name,label,n);
}
static uintptr_t FFBSheetChild(uintptr_t parent,const char *name,uintptr_t vp,uintptr_t ti) {
    uintptr_t child=0,prev=0,match=0,last=0;
    if(!FFRead(parent+0x220,&child,8) || !FFRead(parent+0x228,&last,8)) return 0;
    for(unsigned i=0;child && i<96;++i) {
        uintptr_t links[3];
        if(child<65536 || child>UINTPTR_MAX-0x275 || (child&7) ||
           !FFRead(child+0x230,links,24) || links[0]!=parent || links[1]!=prev) return 0;
        if(FFBSheetNamed(child,name)) {
            if(match || !FFBObject(child,vp,ti)) return 0;
            match=child;
        }
        prev=child;
        child=links[2];
    }
    return !child && prev==last ? match : 0;
}
static bool FFBSheetVisible(uintptr_t item) {
    uint32_t bits=0;
    return FFRead(item+0x270,&bits,4) && (bits&1);
}
 
 
static bool FFBSheetOwner(uintptr_t panel,NSString *target,NSSet *templates) {
    uintptr_t list=0,p=0;
    int32_t n=0;
    return target.length && FFRead(panel+0xf0,&n,4) && n==1 &&
        FFRead(panel+0xe8,&list,8) && list>=65536 && list<=UINTPTR_MAX-8 &&
        FFRead(list,&p,8) && [FFBBuilding(p,templates)[@"id"] isEqual:target] &&
        FFBSame(list,p) && FFBSame(panel+0xe8,list) && FFRead(panel+0xf0,&n,4) && n==1;
}
static int FFBSheetRead(FFHUDView *view,unsigned count,NSString *target,NSSet *templates,bool *enabled,bool *active,const char *route,const char *tab) {
    uintptr_t game=FFMenuAddress(0x102dbcc60,FFSlide),state=0,controller=0,panel=0;
    uint8_t states[44],again[44]; int32_t index=-1,phase=-1,idValue=-1;
    if(!pthread_main_np() || !FFBObject(game,0x101808b28,0x101808ae0) ||
       !FFRead(game+0x410,states,44)) return 1;
    memcpy(&index,states+40,4);
    if(index<0 || index>=5) return 1;
    memcpy(&state,states+8*index,8);
    if(!FFBObject(state,0x1017cf188,0x1017cf228) || !FFRead(state+0x50,&phase,4) || phase!=3 ||
       !FFRead(state+0x18,&controller,8) || !FFBObject(controller,0x101815bd0,0x101815d78) ||
       !FFRead(controller+0x70+58*8,&panel,8) || !FFBObject(panel,0x101834a50,0x101834bd8) ||
       !FFRead(panel+0xc8,&idValue,4) || idValue!=58) return 2;
    uintptr_t safe=0,root=0;
    if(!FFRead(panel+0xa8,&safe,8) || safe<65536 || safe>UINTPTR_MAX-8 || !FFRead(safe,&root,8) ||
       !FFBObject(root,0x1019057c0,0x101906018) || !FFBSheetNamed(root,"EXT_SELECTION_PANEL")) return 3;
    bool show=FFPanelOpen(FFSceneReader,NULL,panel,58)==1 && FFBSheetVisible(root);
    static const struct {const char *name; uintptr_t vp,ti;} path[]={
        {"ANI",0x1019057c0,0x101906018},{"PANEL",0x1019277e8,0x101927c00},
        {"GENERIC_WORKPLACE_SUBPANEL",0x1019277e8,0x101927c00},
        {"TAB_CONTROLLER",0x101802920,0x101802d38},{"CONTENT",0x1019277e8,0x101927c00},
        {"FF_TAB_BEHAVIOR",0x1018024f8,0x101802d50},
        {"FF_BUILDING_SHEET",0x1019057c0,0x101906018}
    };
    uintptr_t parent=root;
    for(unsigned i=0;i<sizeof(path)/sizeof(*path);++i) {
        parent=FFBSheetChild(parent,i==2?route:i==5?tab:path[i].name,path[i].vp,path[i].ti);
        if(!parent) return 4+i;
        if(i<5) show=show && FFBSheetVisible(parent);
        if(i==5) *active=FFBSheetVisible(parent);
    }
    view->root=parent;
    if(!FFHUDReadRows(&FFServices,FFSceneReader,FFBSheetNamed,count,view)) return 11;
    *enabled=show && FFBSheetOwner(panel,target,templates);
    return FFBSame(panel+0xa8,safe) && FFBSame(safe,root) &&
           FFBSame(controller+0x70+58*8,panel) && FFRead(game+0x410,again,44) &&
           !memcmp(states,again,44) ? 0 : 12;
}

@interface FFBuildingSheet : NSObject
@property(copy) NSString *owner,*displayed,*route,*tab;
@property(copy) NSSet *templates;
@property(copy) NSArray *last;
@property unsigned lines,buttons,mask,blocked;
@property int status;
@end
@implementation FFBuildingSheet
- (void)reset {
    self.displayed=nil; self.last=nil; self.mask=0; self.blocked=0;
}
- (NSDictionary *)sync:(NSString *)target panels:(NSArray *)panels {
    NSDictionary *entry=nil;
    for(NSDictionary *p in panels) {
        if([p[@"id"] isEqual:target] && [p[@"mod"] isEqual:self.owner]) {
            if(entry) { entry=nil; break; }
            entry=p;
        }
    }
    if(!entry && !self.displayed) return nil;
    FFHUDMethods api;
    FFHUDView view={0};
    bool visible=false,active=false;
    unsigned count=self.lines+self.buttons;
    int status=FFHUDResolve(&FFServices,&api) ?
        FFBSheetRead(&view,count,target,self.templates,&visible,&active,self.route.UTF8String,self.tab.UTF8String) : 13;
    if(status!=self.status) {
        self.status=status;
        fprintf(stderr,"[FFBEHAVIOR] SHEET stage=%d\n",status);
    }
    if(status) { self.last=nil; return nil; }
    NSArray *lines=entry[@"lines"],*buttons=entry[@"buttons"];
    if(!visible || !entry || lines.count!=self.lines || buttons.count!=self.buttons) {
        if(FFHUDShow(&FFServices,api,view.root,false)) [self reset];
        return nil;
    }
     
     
    if(!active) {
        [self reset];
        if(FFHUDShow(&FFServices,api,view.root,true)) self.displayed=target;
        return nil;
    }
    BOOL opening=![self.displayed isEqual:target] || !self.last || !FFBSheetVisible(view.root);
    if(opening && self.last && !FFHUDShow(&FFServices,api,view.root,false)) return nil;
    NSMutableArray *values=[lines mutableCopy];
    for(NSDictionary *b in buttons) [values addObject:b[@"label"]];
    int pressed=-1;
    for(unsigned i=0;i<count;i++) {
        unsigned bit=1u<<i,flags=view.flags[i];
        BOOL changed=opening || ![self.last[i] isEqual:values[i]];
        if(changed && !FFHUDText(api,view.button[i],values[i])) {
            FFHUDShow(&FFServices,api,view.root,false);
            self.last=nil; return nil;
        }
        if(changed && (flags&32)) self.blocked|=bit;
        if(flags&32) continue;
        BOOL edge=!!(flags&64)!=!!(self.mask&bit);
        if(flags&64) self.mask|=bit; else self.mask&=~bit;
        if(i>=self.lines && !changed && edge && !(self.blocked&bit) &&
           (flags&9)==9 && (flags&0x90)) pressed=pressed==-1?(int)i:-2;
        self.blocked&=~bit;
    }
    if(!FFHUDShow(&FFServices,api,view.root,true)) { self.last=nil; return nil; }
    if(opening || ![self.last isEqual:values])
        fprintf(stderr,"[FFBEHAVIOR] SHEET id=%s rows=%u actions=%u\n",target.UTF8String,self.lines,self.buttons);
    self.displayed=target; self.last=values;
    if(pressed<0 || !FFInCity() || FFModGuard(YES)) return nil;
    return @{@"id":target,@"mod":self.owner,@"event":buttons[pressed-self.lines][@"event"]};
}
@end

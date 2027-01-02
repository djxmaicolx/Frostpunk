#import <QuartzCore/QuartzCore.h>
#include <unistd.h>
#import <CommonCrypto/CommonDigest.h>
#include <mach-o/dyld.h>
#include "menu.h"
#include "Liquid.h"
#import "Mailbox.h"
#import "Live.h"
#import "TerrainLive.h"
#import "Illumination.h"
#import "ClockControls.h"
#import "AtmosphereSample.h"
#import "CameraMotion.h"
#import "Pointer.h"
#import "Construction.h"

#ifndef ME_BLANK_ROUTE
#error "Use native.py to generate the scene routes and fingerprints"
#endif

static bool MEFile(NSString *path,NSUInteger max,const char *first,const char *second) {
    NSData *data=[NSData dataWithContentsOfFile:path options:NSDataReadingMappedIfSafe error:nil];
    if(!data.length || data.length>max) return false;
    unsigned char hash[CC_SHA256_DIGEST_LENGTH];
    char hex[65];
    CC_SHA256(data.bytes,(CC_LONG)data.length,hash);
    for(unsigned i=0;i<32;i++) snprintf(hex+2*i,3,"%02x",hash[i]);
    return !strcmp(hex,first) || (second && !strcmp(hex,second));
}
static bool MESessionFiles(void) {
    const char *path=getenv("FF_ORIGINAL_CONSOLE_EXECUTABLE"),*image=_dyld_get_image_name(0);
    if(!path || !image || strcmp(path,image)) return false;
    NSString *executable=[NSString stringWithUTF8String:path];
    if(![executable hasSuffix:@"/Frostpunk.app/Contents/MacOS/Frostpunk"]) return false;
    const char *run=getenv("FF_ORIGINAL_CONSOLE_DIRECTORY");
    if(!run) return false;
    NSString *root=[NSString stringWithUTF8String:run];
    for(NSString *part in @[@(meMenuHost->run),@"Runs",@"AutoDevConsole",@"Developer",@"Runtime"]) {
        if(![root.lastPathComponent isEqual:part]) return false;
        root=root.stringByDeletingLastPathComponent;
    }
    if(![root.lastPathComponent isEqual:@"FrostFramework"]) return false;
    NSString *dir=[root stringByAppendingPathComponent:@"Repository"];
    return MEFile(executable,128*1024*1024,
           "1c239d4a3c61ec97bac3f1e624cf9353d5a119e6e4f491ea5b0a39cb2c92ec7a",
           "e3c9d56e44c9452cc42f6d5a93600eeec230ec9de3dd6dd17ea514ab10a86c95") &&
        MEFile([dir stringByAppendingPathComponent:@"scenes_001.idx"],65536,ME_IDX,NULL) &&
        MEFile([dir stringByAppendingPathComponent:@"scenes_001.dat"],8*1024*1024,ME_DAT,NULL);
}

#import "HotPlay.h"
#import "StoryBank.h"

@interface FFMapEditor : NSView<FFCityMod> {
    MELiquid api;
    MECamera orbit;
    dispatch_source_t tick;
    const char *route;
    char scenePath[76];
    BOOL custom,ready,leave,loggedMotion,resetCamera,suspended;
    CFTimeInterval deadline;
    id monitor;
    FFMapTools *tools;
    FFMapMailbox *mail;
    MELiveObjects *objects;
    NSPoint lastDrag;
    MEGrab pan;
    BOOL pressed,pick,testing,playLoaded,playEntered,playControlled;
    NSDictionary *trial;
    NSMutableIndexSet *mounted;
    MEBuilder *builder;
    MELiveObjects *ghost;
    MECameraMotion motion;
    MEGrab grab;
    NSDictionary *held;
    NSString *dropKey;
    BOOL wantPreview,ghostVisible;
    NSUInteger gesture,previewGesture;
    double lastPage,lastViewLog,lastSample,editorSampleAt,citySampleAt;
    unsigned citySamples;
    NSPoint previewPoint;
    NSString *failure;
    float screenX,screenY;
    NSSize lastSize;
    MEDay day;
    int lastSpeed,customSource,activeSource;
    BOOL snowMounted,switching;
    NSArray *stories;
    NSDictionary *base;
    NSString *title;
    NSMutableArray *stroke;
    NSPoint lastPaint;
    double nextLabels,nextStroke;
    NSData *ground;
    NSUInteger samples,rendered;
    BOOL raised;
}
- (bool)openMap:(int)source;
- (NSArray *)pointerRay;
- (void)step;
- (void)whenMenuReady:(NSUInteger)attempt;
- (void)detach;
@end
static __weak FFMapEditor *editor;
static bool MEOpen(int source) { return [editor openMap:source]; }

@implementation FFMapEditor
- (NSView *)hitTest:(NSPoint)point { (void)point; return nil; }
- (BOOL)expanded { return NO; }
- (BOOL)ownsMenuScreen { return MEOwnsMenu(); }
- (void)dismiss { MEDismissMenu(); }
- (void)cityTick {
    if(!citySamples || !meMenuHost || route || !meMenuHost->inCity) return;
    double now=CACurrentMediaTime();
    if(!citySampleAt) { citySampleAt=now+3; return; }
    if(now<citySampleAt || !meMenuHost->inCity()) return;
    citySamples--;
    citySampleAt=now+8;
    MEAtmosphereReport(meMenuHost,true);
}
- (NSString *)unavailableReason { return nil; }
- (void)viewWillMoveToWindow:(NSWindow *)window {
    if(!window && self.window) {
        [self detach];
        MEStopMenu();
    }
    [super viewWillMoveToWindow:window];
}
- (void)resetInput {
    MEMotionReset(&motion);
    pressed=pick=wantPreview=NO;
    held=nil; stroke=nil;
    dropKey=nil;
    grab=(MEGrab){0};
    gesture++;
}
- (void)releaseEditor {
    [self resetInput];
    [mail abandon];
    objects=ghost=nil; ground=nil; raised=NO;
    ghostVisible=NO;
    [builder close:&api];
    builder=nil;
    tools=nil;
    if(ready && route) MEDayFinish(&day,&api);
    if(orbit.camera && !api.host->guard(NO)) MEReleaseCamera(&api,&orbit);
    route=NULL;
    ready=leave=loggedMotion=resetCamera=suspended=NO;
}
- (void)detach {
    if(tick) dispatch_source_cancel(tick);
    tick=nil;
    if(monitor) [NSEvent removeMonitor:monitor];
    monitor=nil;
    [self releaseEditor];
}
- (void)control:(NSString *)key {
    if(!key) return;
    double now=CACurrentMediaTime();
    NSInteger preset=MEClockPreset(key);
    if(preset>=0) { MEDayHour(&day,preset/60.f,now); nextLabels=0; return; }
    NSInteger index=[@[@"PAUSE",@"ONE",@"TWO",@"THREE"] indexOfObject:key];
    if(index!=NSNotFound) {
        if(index==0 && !day.speed) index=lastSpeed?:1;
        if(index) lastSpeed=(int)index;
        MEDaySpeed(&day,(int)index,now);
        return;
    }
    if([@[@"RAISE",@"LOWER",@"LEVEL",@"SMOOTH",@"PAN",@"PREV",@"NEXT",@"MOVE",@"CENTER",@"GENERATOR"] containsObject:key]) {
        [builder clear];
        if([@[@"PREV",@"NEXT",@"MOVE",@"CENTER",@"GENERATOR"] containsObject:key]) [tools cancelBrush];
    }
    [tools action:key];
}
- (void)displayTools {
    double now=CACurrentMediaTime();
    if(now<nextLabels) return;
    nextLabels=now+(held[@"track"]?.016:.08);
    NSInteger minute=MEClockMinute(day.hour);
    if(!builder.native) return;
    NSMutableDictionary *values=[tools.labels mutableCopy];
    values[@"TITLE"]=MECompactLabel(title,24);
    MEClockLabels(values,minute,MEDayTemperature(route));
    NSMutableSet *active=[NSMutableSet setWithObject:@[@"PAUSE",@"ONE",@"TWO",@"THREE"][day.speed]];
    [active addObject:MEClockPhase(minute)];
    if(tools.brushMode) [active addObject:tools.brushMode.uppercaseString];
    else if(!tools.building) [active addObject:@"PAN"];
    if(tools.editingText) [active addObject:@"PROJECTS"];
    [builder updateLabels:values selected:active engine:&api];

}
- (void)paintAt:(NSPoint)point surface:(NSView *)surface {
    if(!MEMapPoint(point,surface.bounds,surface.isFlipped,&screenX,&screenY)) return;
    if(stroke.count && hypot(point.x-lastPaint.x,point.y-lastPaint.y)<2.) return;
    NSArray *ray=[self pointerRay];
    if(!ray) return;
    if(stroke.count>=256) {
        // Mantener ambos extremos de una pincelada larga, sin partir el deshacer.
        for(NSInteger i=253;i>=1;i-=2) [stroke removeObjectAtIndex:i];
    }
    lastPaint=point;
    [stroke addObject:ray]; samples++;
}
- (NSEvent *)input:(NSEvent *)event {
    NSEventType type=event.type;
    if(ready && type==NSEventTypeKeyDown && event.window==self.window && self.window.isKeyWindow &&
       !tools.editingText && !held && !stroke && !leave && !suspended &&
       (event.modifierFlags&(NSEventModifierFlagCommand|NSEventModifierFlagControl|NSEventModifierFlagOption|NSEventModifierFlagShift))==NSEventModifierFlagCommand &&
       (event.keyCode==6 || event.keyCode==1)) {
        if(!event.isARepeat) [self control:event.keyCode==6?@"UNDO":@"SAVE"];
        return nil;
    }
    if(type==NSEventTypeKeyUp) {
        if(ready && !tools.editingText && (event.keyCode==49 || (event.keyCode>=18 && event.keyCode<=20))) return nil;
        if(ready && MEMotionKey(&motion,event.keyCode,false) && event.window==self.window && self.window.isKeyWindow && !tools.editingText) return nil;
        return event;
    }
    if(event.window!=self.window || !self.window.isKeyWindow ||
       event.modifierFlags&(NSEventModifierFlagCommand|NSEventModifierFlagControl|NSEventModifierFlagOption)) {
        if(ready) [self resetInput];
        return event;
    }
    if(type==NSEventTypeKeyDown && tools.editingText) {
        MEMotionReset(&motion);
        [tools precisionKey:event.keyCode text:event.charactersIgnoringModifiers?:@""];
        nextLabels=0;
        return nil;
    }
    if(type==NSEventTypeKeyDown && event.keyCode==53 && (route || MEOwnsMenu())) {
        if(!event.isARepeat) {
            if(route && (held || stroke)) { [self resetInput]; [tools notice:@"Arrastre cancelado." warning:NO]; }
            else if(route && tools.brushMode) [tools cancelBrush];
            else if(route && tools.building) [builder clear];
            else if(route && builder.expanded) [builder toggle:&api];
            else if(route) { if(!tools.busy) leave=YES; }
            else MEDismissMenu();
        }
        return nil;
    }
    if(!ready || leave || suspended) return event;
    NSView *surface=self.window.contentView;
    if((held || stroke) && type!=NSEventTypeLeftMouseUp && type!=NSEventTypeLeftMouseDragged) return nil;
    if(type==NSEventTypeKeyDown) {
        if(event.keyCode==5 || event.keyCode==99) { // G y F3
            if(!event.isARepeat && !tools.busy && !pick) {
                [self resetInput];
                if(event.keyCode==99) [builder reload:&api];
                else { [tools cancelBrush]; [builder resources:&api]; }
            }
            return nil;
        }
        NSString *clock=@{@49:@"PAUSE",@18:@"ONE",@19:@"TWO",@20:@"THREE",
                          @83:@"ONE",@84:@"TWO",@85:@"THREE"}[@(event.keyCode)];
        if(clock) { if(!event.isARepeat) [self control:clock]; return nil; }
        if(event.keyCode==11 || event.keyCode==15) {
            if(!event.isARepeat && !held) {
                if(event.keyCode==11) [builder toggle:&api];
                else { [self resetInput]; resetCamera=YES; }
            }
            return nil;
        }
        return MEMotionKey(&motion,event.keyCode,true)?nil:event;
    }
    NSPoint point=[surface convertPoint:event.locationInWindow fromView:nil];
    NSDictionary *hit=[builder hit:point];
    if(tools.editingText && type==NSEventTypeLeftMouseDown && ![hit[@"tool"] isEqual:@"PROJECTS"])
        [tools precisionKey:53 text:@""];
    if(stroke) {
        if(hit) {
            stroke=nil;
            [tools notice:@"Trazo cancelado al entrar en el panel." warning:NO];
        } else {
            [self paintAt:point surface:surface];
            if(type==NSEventTypeLeftMouseUp) { [tools paint:stroke]; stroke=nil; }
        }
        return nil;
    }
    if(type==NSEventTypeLeftMouseDown) {
        pressed=NO;
        if(hit) {
            if((tools.busy && !hit[@"tool"]) || pick) return nil;
            [self.window makeFirstResponder:nil];
            MEMotionReset(&motion);
            held=hit;
            if(held[@"track"]) {
                [tools slide:held[@"tool"] fraction:MEBrushPointer([held[@"track"] rectValue],
                    [surface convertPointToBacking:point].x)];
                nextLabels=0;
            }
            grab=(MEGrab){.from=point};
            gesture++;
            return nil;
        }
    }
    if(held && (type==NSEventTypeLeftMouseDragged || type==NSEventTypeLeftMouseUp)) {
        if(held[@"track"]) {
            [tools slide:held[@"tool"] fraction:MEBrushPointer([held[@"track"] rectValue],
                [surface convertPointToBacking:point].x)];
            if(type==NSEventTypeLeftMouseUp) { held=nil; gesture++; nextLabels=0; }
            return nil;
        }
        BOOL dragged=METhreshold(&grab,point);
        NSDictionary *row=held[@"row"];
        BOOL overMap=dragged && row && !hit && !tools.busy &&
            MEMapPoint(point,surface.bounds,surface.isFlipped,&screenX,&screenY);
        if(type==NSEventTypeLeftMouseDragged) {
            if(overMap && !wantPreview) gesture++;
            wantPreview=overMap;
            if(dragged && row && !overMap) [tools notice:@"Arrastra la ficha hasta el terreno." warning:NO];
        } else {
            if(overMap) {
                [builder clear]; [tools cancelBrush];
                dropKey=row[@"key"]; pick=YES;
            } else if(!dragged && [hit isEqual:held]) {
                if(held[@"tool"]) [self control:held[@"tool"]];
                else {
                    if([held[@"control"] isEqual:@"FFME_GOODS"]) [tools cancelBrush];
                    [builder click:held engine:&api];
                }
            }
            else if(row) [tools notice:@"Colocación cancelada." warning:NO];
            held=nil; wantPreview=NO; gesture++;
        }
        return nil;
    }
    if(type==NSEventTypeLeftMouseDragged && pressed) {
        if(!METhreshold(&pan,point)) return nil;
        CGFloat dy=surface.isFlipped?point.y-lastDrag.y:lastDrag.y-point.y;
        MEMotionCursor(&motion,point.x,surface.isFlipped?point.y:NSHeight(surface.bounds)-point.y);
        MEMotionDrag(&motion,point.x-lastDrag.x,dy,false);
        lastDrag=point;
        return nil;
    }
    if(hit) {
        if(type==NSEventTypeLeftMouseUp) pressed=NO;
        if(type==NSEventTypeScrollWheel && event.momentumPhase==NSEventPhaseNone &&
           event.timestamp-lastPage>.14 && event.scrollingDeltaY!=0) {
            lastPage=event.timestamp;
            if(MEClockPreset(hit[@"tool"])>=0) {
                NSInteger minute=MEClockNudge(day.hour,event.scrollingDeltaY>0);
                MEDayHour(&day,minute/60.f,CACurrentMediaTime());
                nextLabels=0;
            } else [builder scroll:event.scrollingDeltaY<0?1:-1 engine:&api];
        }
        return nil;
    }
    switch(type) {
        case NSEventTypeLeftMouseDown:
            if(tools.brushMode) {
                if(!tools.busy && !pick) {
                    MEMotionReset(&motion);
                    stroke=[NSMutableArray array]; gesture++; samples=rendered=0; nextStroke=CACurrentMediaTime()+.10;
                    [self paintAt:point surface:surface];
                    [tools notice:@"Suelta para aplicar el trazo. Esc para cancelar." warning:NO];
                }
                return nil;
            }
            pan=(MEGrab){.from=point}; lastDrag=point; pressed=YES;
            [self.window makeFirstResponder:nil];
            return event;
        case NSEventTypeLeftMouseUp:
            if(pressed && !tools.busy && !pick && !METhreshold(&pan,point) &&
               MEMapPoint(point,surface.bounds,surface.isFlipped,&screenX,&screenY)) pick=YES;
            pressed=NO;
            return event;
        case NSEventTypeRightMouseDragged:
            MEMotionCursor(&motion,point.x,surface.isFlipped?point.y:NSHeight(surface.bounds)-point.y);
            MEMotionDrag(&motion,event.deltaX,event.deltaY,true);
            return nil;
        case NSEventTypeScrollWheel:
            MEMotionScroll(&motion,event.scrollingDeltaY,event.hasPreciseScrollingDeltas);
            return nil;
        default: return event;
    }
}
- (bool)arm:(const FFModHostV1 *)host {
    stories=[NSJSONSerialization JSONObjectWithData:[@ME_STORY dataUsingEncoding:NSUTF8StringEncoding] options:0 error:NULL];
    if(stories.count!=6) return false;
    customSource=atoi(ME_CUSTOM_SOURCE);
    mail=[FFMapMailbox new];
    if(!mail || !MEStartMenu(self,host,MEOpen)) return false;
    __weak FFMapEditor *weak=self;
    monitor=[NSEvent addLocalMonitorForEventsMatchingMask:
        NSEventMaskKeyDown|NSEventMaskKeyUp|NSEventMaskLeftMouseDown|NSEventMaskLeftMouseUp|NSEventMaskLeftMouseDragged|NSEventMaskRightMouseDragged|NSEventMaskScrollWheel
        handler:^NSEvent *(NSEvent *e) {
            FFMapEditor *view=weak;
            return view ? [view input:e] : e;
        }];
    if(!monitor) { MEStopMenu(); return false; }
    mounted=[NSMutableIndexSet indexSet];
    return true;
}
/* Se abandona la escena de autoría conservando el proceso y los documentos.
 * El retorno normal al menú vuelve a abrir el documento desde la memoria. */
- (void)whenMenuReady:(NSUInteger)attempt {
    if(route || !meMenuTimer || (!trial && !switching)) return;
    __weak FFMapEditor *weak=self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,300*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
        FFMapEditor *owner=weak;
        if(!owner || !meMenuHost || owner->route || (!owner->trial && !owner->switching)) return;
        MELiquid *engine=&owner->api;
        if(meMenuHost->guard(NO) || !owner.window.isKeyWindow) {
            [owner whenMenuReady:attempt];
            return;
        }
        if(owner->switching) {
            MEMenuSnapshot menu;
            if(attempt>2 && !MEOwnsMenu() && !meMenuHost->guard(YES) && MESampleMenu(&menu,true) &&
               (menu.parts[MEEntry].flags&9)==9 && MEIsIdle(engine,ME_MAIN) && MERequestsDone(engine)) {
                owner->switching=NO;
                if(![owner openMap:-1]) fprintf(stderr,"[FFME] PROJECT_SWITCH_BLOCKED\n");
            } else if(attempt<200) [owner whenMenuReady:attempt+1];
            else owner->switching=NO;
            return;
        }
        NSDictionary *s=MEPlaySpec(owner->trial);
        if(owner->testing) {
            int state=-1;
            if(MERead(engine,(uintptr_t)engine->frost+0x438,&state,4) && state==1) owner->playEntered=YES;
            if(!owner->playLoaded && MEPlayLoaded(engine,[s[@"scenario"] UTF8String],
               [s[@"city"] UTF8String],[s[@"route"] UTF8String])) {
                owner->playLoaded=YES;
                fprintf(stderr,"[FFME] PLAY_LOADED route=%s pid=%d\n",[s[@"route"] UTF8String],getpid());
            }
            if(!owner->playControlled && owner->playEntered && meMenuHost->inCity && meMenuHost->inCity()) {
                owner->playControlled=YES;
                fprintf(stderr,"[FFME] PLAY_CONTROL pid=%d\n",getpid());
            }
        }
        MEMenuSnapshot view;
        if(attempt>=3 && !MEOwnsMenu() && !meMenuHost->guard(YES) &&
           MESampleMenu(&view,true) && (view.parts[MEEntry].flags&9)==9 && MEPlayMenu(engine)) {
            if(!owner->testing) {
                if(MEInstallPlay(engine,owner->trial,owner->mounted)) {
                    owner->testing=YES;
                    [owner whenMenuReady:0];
                    return;
                }
                owner->failure=@"El motor rechazó la carga privada. El proyecto sigue abierto.";
                fprintf(stderr,"[FFME] PLAY_REJECTED\n");
            } else if(!owner->playEntered && attempt<150) {
                [owner whenMenuReady:attempt+1];
                return;
            }
            owner->trial=nil;
            owner->testing=owner->playLoaded=owner->playEntered=owner->playControlled=NO;
            fprintf(stderr,"[FFME] RESUME pid=%d\n",getpid());
            if(![owner openMap:owner->custom?-1:owner->activeSource]) fprintf(stderr,"[FFME] RESUME_MANUALLY\n");
        } else if(!owner->testing && attempt>=200) {
            fprintf(stderr,"[FFME] PLAY_MENU_TIMEOUT\n");
            owner->trial=nil;
        } else [owner whenMenuReady:attempt+1];
    });
}
- (bool)openMap:(int)source {
    BOOL existing=source==-1;
    int index=existing?customSource:source;
    if(index<0 || index>5) return false;
    if(tick || !self.window.isKeyWindow || !MESessionFiles() || !MELink(&api,meMenuHost)) {
        fprintf(stderr,"[FFME] PROFILE_OR_SESSION_BLOCKED\n");
        return false;
    }
    if(index && !snowMounted) {
        if(!MEInstallSnow(&api)) { fprintf(stderr,"[FFME] STORY_BANK_BLOCKED\n"); return false; }
        snowMounted=YES;
    }
    activeSource=index;
    base=stories[index];
    title=existing?@ME_CUSTOM_TITLE:base[@"title"];
    mail.document=existing?@"custom":index?base[@"scene"]:@"new";
    const char *next=(existing && !index)?ME_CUSTOM_ROUTE:[base[@"route"] UTF8String];
    dispatch_source_t timer=dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER,0,0,dispatch_get_main_queue());
    if(!timer) return false;
    if(!MEBeginVariant(&api,next,[base[@"variant"] UTF8String])) {
        dispatch_source_cancel(timer);
        dispatch_resume(timer);
        fprintf(stderr,"[FFME] ADMISSION_BLOCKED\n");
        return false;
    }
    custom=existing;
    strlcpy(scenePath,next,sizeof scenePath);
    route=scenePath;
    tick=timer;
    __weak FFMapEditor *weak=self;
    dispatch_source_set_event_handler(timer, ^{ @autoreleasepool { [weak step]; } });
    dispatch_source_set_timer(timer,dispatch_time(DISPATCH_TIME_NOW,50*NSEC_PER_MSEC),
                              NSEC_PER_SEC/60,NSEC_PER_MSEC);
    deadline=CACurrentMediaTime()+90;
    dispatch_resume(timer);
    fprintf(stderr,"[FFME] QUEUED route=%s variation=%s\n",route,[base[@"variant"] UTF8String]);
    return true;
}
- (void)showHint {
    NSView *surface=self.window.contentView;
    __weak FFMapEditor *weak=self;
    tools=[[FFMapTools alloc] initWithSurface:surface send:^(NSDictionary *cmd) {
        [weak submit:cmd];
    }];
    builder=[[MEBuilder alloc] initIn:surface engine:&api select:^(NSString *key,NSString *name) {
        FFMapEditor *owner=weak;
        if(owner && owner->tools) [owner->tools selectBuild:key name:name];
    }];
    [tools configure:base];
    nextLabels=0;
    ghost=[[MELiveObjects alloc] initCustom:NO api:&api];
    ghost.preview=YES;
    objects=[[MELiveObjects alloc] initCustom:(custom && !activeSource) api:&api];
    [self submit:@{@"op":@"open"}];
}
- (void)submit:(NSDictionary *)cmd {
    if(snowMounted && [cmd[@"op"] isEqual:@"test"] && mounted.count>=1) {
        // La última plaza de texturas queda reservada para la revisión ya montada.
        // El controlador puede reutilizarla sin volver a publicarla.
        cmd=@{@"op":@"test",@"revision":cmd[@"revision"],@"reuse":@YES};
    }
    if(![mail send:cmd custom:custom])
        [tools receive:@{@"ok":@NO,@"error":@"EDITOR_IO"}];
}
- (BOOL)drawHeight:(NSData *)bytes {
    if(bytes.length!=35651584) return NO;
    // Ambas vistas apuntan al mismo archivo ya verificado y mapeado. Metal
    // copia los datos al búfer antes de que termine esta llamada.
    NSData *high=[NSData dataWithBytesNoCopy:(void *)bytes.bytes length:33554432 freeWhenDone:NO];
    NSData *low=[NSData dataWithBytesNoCopy:(uint8_t *)bytes.bytes+33554432 length:2097152 freeWhenDone:NO];
    return MEApplyHeights(&api,route,[base[@"terrain"] UTF8String],[base[@"stem"] UTF8String],high,low);
}
- (void)updateTools {
    NSDictionary *reply=[mail poll];
    if(!reply) return;
    if([reply[@"ok"] boolValue] && [reply[@"selected"] boolValue] && reply[@"sceneIndex"]) {
        int destination=[reply[@"sceneIndex"] intValue];
        if((!custom || destination!=activeSource) && destination>=0 && destination<6) {
            customSource=destination;
            switching=leave=YES;
            return;
        }
    }
    BOOL synced=![reply[@"viewError"] boolValue];
    if(reply[@"poses"] && ![objects apply:reply[@"poses"] api:&api]) synced=NO;
    if([reply[@"height"] boolValue]) {
        NSData *bytes=[mail height];
        if(![self drawHeight:bytes]) synced=NO;
        else { ground=bytes; raised=NO; }
    }
    [tools receive:reply];
    if(reply[@"objects"]) [builder total:reply[@"objects"] engine:&api];
    if(failure) { [tools notice:failure warning:YES]; failure=nil; }
    if([reply[@"selected"] boolValue]) [builder clear];
    if(reply[@"title"]) title=reply[@"title"];
    if(!synced) [tools notice:@"El proyecto está al día. Falló la vista 3D. Pulsa «Actualizar vista»." warning:YES];
    NSString *op=reply[@"op"];
    fprintf(stderr,"[FFME] ACTION %s ok=%d revision=%ld\n",
            op.UTF8String?:"error",[reply[@"ok"] boolValue],(long)[reply[@"revision"] integerValue]);
    if(![reply[@"ok"] boolValue] && [reply[@"error"] isKindOfClass:NSString.class]) {
        const char *code=[reply[@"error"] UTF8String];
        if(code && *code && strspn(code,"ABCDEFGHIJKLMNOPQRSTUVWXYZ_0123456789")==strlen(code))
            fprintf(stderr,"[FFME] ACTION_ERROR code=%.80s\n",code);
    }
    if([reply[@"launch"] boolValue] && [reply[@"ok"] boolValue] && MEPlaySpec(reply)) {
        trial=reply;
        leave=YES;
    }

}
- (void)step {
    if(!tick || !route) return;
    const char *reason=api.host->guard(NO);
    if(reason) {
        if(!suspended) fprintf(stderr,"[FFME] SUSPENDED %.80s\n",reason);
        if(!suspended) [self resetInput];
        suspended=YES;
        return;
    }
    if(suspended) {
        deadline=CACurrentMediaTime()+90;
        suspended=NO;
    }
    if(!MEIsIdle(&api,ME_NONE) || !MERequestsDone(&api)) {
        if(ready) leave=YES;
        if(CACurrentMediaTime()>deadline) {
            fprintf(stderr,"[FFME] WAIT_ABORTED state or guard unavailable\n");
            [self finish];
        }
        return;
    }
    if(leave || (!ready && CACurrentMediaTime()>deadline)) {
        if(!ready) fprintf(stderr,"[FFME] LOAD_CANCELLED_OR_TIMEOUT route=%s\n",route);
        [self finish];
        api.back(api.frost,true,false);
        if(trial || switching) [self whenMenuReady:0];
        fprintf(stderr,"[FFME] REQUEST_MENU\n");
        return;
    }
    if(!MEIsLoaded(&api,route)) {
        if(ready) leave=YES;
        return;
    }
    [self updateTools];
    if(ready && !self.window.isKeyWindow) [self resetInput];
    else if(ready && tools.editingText) MEMotionReset(&motion);
    NSSize size=self.window.contentView.bounds.size;
    MEMotionViewport(&motion,size.width,size.height,55.f);
    if(ready) {
        motion.settings.moveScale=tools.cameraSpeed;
        motion.settings.turnScale=sqrtf(tools.cameraSpeed);
    }
    if(ready && !held && !pick && !stroke) MEMotionStep(&motion,&orbit,CACurrentMediaTime(),
        (NSEvent.modifierFlags&NSEventModifierFlagShift)!=0);
    bool movement=orbit.changed;
    if(resetCamera) {
        MEReleaseCamera(&api,&orbit);
        resetCamera=NO;
        orbit.changed=true;
    }
    NSSize pixels=[self.window.contentView convertSizeToBacking:self.window.contentView.bounds.size];
    if(!ready || orbit.changed || !NSEqualSizes(pixels,lastSize)) {
        BOOL centering=!orbit.camera;
        if(!MEDraw(&api,&orbit,(unsigned)pixels.width,(unsigned)pixels.height)) {
            fprintf(stderr,"[FFME] CAMERA_UNAVAILABLE\n");
            leave=YES;
            return;
        }
        if(centering && activeSource) {
            // Inversa de MoveLocal para llevar el foco al centro XZ de esta ciudad.
            void (*matrix)(const void *,float *)=api.host->resolve(
                "_ZNK16TargetViewCamera19BuildRotationMatrixER6Matrix",0x10105e350);
            if(matrix && MECameraType(&api,&orbit)) {
                float m[16] __attribute__((aligned(16)))={0};
                matrix(orbit.camera,m);
                float x=[base[@"center"][0] floatValue], z=[base[@"center"][1] floatValue];
                if(isfinite(x+z) && fabsf(x)+fabsf(z)<500 && fabsf(m[15]-1)<.001f) {
                    orbit.dx=x*m[0]+z*m[8];
                    orbit.dy=x*m[1]+z*m[9];
                    orbit.dz=x*m[2]+z*m[10];
                    orbit.changed=YES;
                }
            }
        }
        if(!ready) {
            lastSpeed=1;
            MEDayInit(&day,&api,route,CACurrentMediaTime());
            editorSampleAt=CACurrentMediaTime()+3;
            citySampleAt=0; citySamples=2;
            [self showHint];
            fprintf(stderr,"[FFME] SCENE_READY state=5 time=0 quest=0 citizens=0 route=%s\n",route);
        } else if(movement && !loggedMotion) {
            loggedMotion=YES;
            fprintf(stderr,"[FFME] CAMERA_UPDATED route=%s\n",route);
        }
        float position[3]={0};
        if((!ready || CACurrentMediaTime()-lastViewLog>1) && MERead(&api,(uintptr_t)orbit.camera+0x440,position,sizeof position)) {
            lastViewLog=CACurrentMediaTime();
            fprintf(stderr,"[FFME] VIEW %.1f %.1f %.1f distance=%.1f yaw=%.1f\n",
                    position[0],position[1],position[2],orbit.distance,orbit.yaw);
        }
        lastSize=pixels;
        ready=YES;
    }
    MEDayCamera(&day,&api,&orbit);
    MEDayStep(&day,&api,route,CACurrentMediaTime());
    if(editorSampleAt && CACurrentMediaTime()>=editorSampleAt) {
        editorSampleAt=0;
        MEAtmosphereReport(api.host,false);
    }
    [builder refresh:&api];
    [self displayTools];
    if(!leave) [self projectPointer];
    deadline=CACurrentMediaTime()+90;
}
- (NSArray *)pointerRay {
    void (*ray)(void *,const float *,float *,float *)=api.host->resolve(
        "_ZNK20RenderCameraViewport18ScreenPointToWorldERK6VectorRS0_S3_",0x101056670);
    if(!ray || !MECameraType(&api,&orbit)) return nil;
    float xy[4] __attribute__((aligned(16)))={screenX,screenY,0,1};
    float origin[4] __attribute__((aligned(16)))={0},dir[4] __attribute__((aligned(16)))={0};
    ray((unsigned char *)orbit.camera+0x20,xy,origin,dir);
    if(!isfinite(origin[0]+origin[1]+origin[2]+dir[0]+dir[1]+dir[2])) return nil;
    return @[@(origin[0]),@(origin[1]),@(origin[2]),@(dir[0]),@(dir[1]),@(dir[2])];
}
- (void)projectPointer {
    NSDictionary *response=[mail cursor];
    if([response[@"preview"] boolValue]) {
        NSData *bytes=[mail terrainFile:@"Preview.r16"];
        if(stroke && ground && previewGesture==gesture && [response[@"revision"] isEqual:tools.currentRevision] &&
           [self drawHeight:bytes]) raised=YES;
        response=nil;
    }
    if(!stroke && raised && !tools.busy) {
        if(![self drawHeight:ground]) [tools notice:@"Pulsa Actualizar para recuperar el relieve guardado." warning:YES];
        raised=NO;
    }
    if(stroke && ground && rendered!=samples && CACurrentMediaTime()>=nextStroke) {
        NSDictionary *cmd=[tools stroke:stroke];
        if(cmd && [mail sample:cmd custom:custom]) {
            previewGesture=gesture; rendered=samples; nextStroke=CACurrentMediaTime()+.2;
        }
    }
    NSString *key=held[@"row"][@"key"];
    BOOL show=wantPreview && key && !tools.busy && tools.currentRevision;
    if(response && show && previewGesture==gesture) {
        NSDictionary *row=response[@"pose"];
        if([response[@"ok"] boolValue] && [row[@"asset"] isEqual:key]) {
            ghostVisible=[ghost apply:@[row] api:&api];
            if(ghostVisible) [tools notice:@"Suelta para colocar. Esc cancela el arrastre." warning:NO];
        } else {
            if(ghostVisible) [ghost apply:@[] api:&api];
            ghostVisible=NO;
            BOOL missing=[response[@"error"] isEqual:@"EDITOR_GENERATOR_REQUIRED"];
            [tools notice:missing?@"Fija el centro con Origen para colocar edificios.":@"Parcela no disponible. Prueba en otro punto." warning:YES];
        }
    }
    if(!show && ghostVisible) { [ghost apply:@[] api:&api]; ghostVisible=NO; }
    if(pick && !tools.busy) {
        pick=NO;
        NSArray *ray=[self pointerRay];
        if(!ray) [tools notice:@"No se pudo proyectar el punto." warning:YES];
        else if(dropKey) [tools drop:dropKey ray:ray];
        else [tools pickRay:ray];
        dropKey=nil;
    } else if(show) {
        NSPoint point=NSMakePoint(screenX,screenY);
        if(previewGesture==gesture && NSEqualPoints(point,previewPoint)) return;
        if(CACurrentMediaTime()-lastSample<1./45.) return;
        NSArray *ray=[self pointerRay];
        if(ray && [mail sample:@{@"key":key,@"revision":tools.currentRevision,@"ray":ray} custom:custom]) {
            previewGesture=gesture; previewPoint=point; lastSample=CACurrentMediaTime();
        }
    }
}
- (void)finish {
    if(tick) dispatch_source_cancel(tick);
    tick=nil;
    [self releaseEditor];
}
@end

NSView<FFCityMod> *FrostCreateModV1(const FFModHostV1 *host,NSRect bounds) {
    if(editor || !NSThread.isMainThread) return nil;
    FFMapEditor *view=[[FFMapEditor alloc] initWithFrame:bounds];
    if(![view arm:host]) return nil;
    editor=view;
    return view;
}

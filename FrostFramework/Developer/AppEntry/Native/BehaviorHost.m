 


#include "Behaviors.h"
#define FF_CUSTOM_SCENARIO_READER
#include "TrainerGate.h"
#undef FF_CUSTOM_SCENARIO_READER

static NSString *FFBHex(const unsigned char *bytes,size_t n) {
    char text[65];
    if(n>32) return nil;
    for(size_t i=0;i<n;++i) snprintf(text+i*2,3,"%02x",bytes[i]);
    return @(text);
}
static NSString *FFBDigest(NSData *data) {
    unsigned char hash[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(data.bytes,(CC_LONG)data.length,hash);
    return FFBHex(hash,sizeof hash);
}
static bool FFBObject(uintptr_t p,uintptr_t vptr,uintptr_t ti) {
    return p>=65536 && !(p&7) && p<(UINT64_C(1)<<47)-65536 &&
        FFMenuType(FFSceneReader,NULL,p,FFSlide,vptr,ti);
}
static bool FFBSame(uintptr_t address,uintptr_t expected) {
    uintptr_t actual=0;
    return FFRead(address,&actual,8) && actual==expected;
}
static bool FFBSystem(uintptr_t slot,uintptr_t vptr,uintptr_t ti,uintptr_t *p) {
    return FFRead(FFMenuAddress(slot,FFSlide),p,8) && FFBObject(*p,vptr,ti);
}

typedef struct {
    int64_t raw;
    int64_t minute;
    unsigned char guid[16];
    uint8_t paused;
} FFBClock;
static bool FFBReadClock(FFBClock *sample) {
    uintptr_t timer,scenario,config=FFMenuAddress(0x102dc8100,FFSlide);
    int32_t seconds;
    FFBClock s={0};
    unsigned char check[16];
    int64_t again;
    if(!FFBSystem(0x102dbf120,0x101816c98,0x101816db8,&timer) ||
       !FFBSystem(0x102dbeae0,0x101809200,0x101809320,&scenario) ||
       !FFBSame(FFMenuAddress(0x10174fbd0,FFSlide),config) ||
       !FFRead(config+0x210,&seconds,4) || seconds<1 || seconds>86400 ||
       !FFRead(scenario+0x110,s.guid,16) || !memcmp(s.guid,(uint8_t[16]){0},16) ||
       !FFRead(timer+0xb0,&s.raw,8) || s.raw<0 ||
       !FFRead(timer+0xe0,&s.paused,1) || s.paused>1 ||
       !FFRead(timer+0xb0,&again,8) || again!=s.raw ||
       !FFRead(scenario+0x110,check,16) || memcmp(check,s.guid,16) ||
       !FFBSame(FFMenuAddress(0x102dbf120,FFSlide),timer) ||
       !FFBSame(FFMenuAddress(0x102dbeae0,FFSlide),scenario)) return false;
     
    int64_t hour=(int64_t)seconds<<31;
    s.minute=s.raw/hour*60+(s.raw%hour)*60/hour;
    *sample=s;
    return true;
}

static void FFBClimate(NSMutableDictionary *input) {
    uintptr_t weather,entry,hope;
    int32_t count,index,offset,check;
    if(FFBSystem(0x102dc2318,0x101868788,0x1018688a8,&weather) &&
       FFRead(weather+0x148,&index,4) && FFRead(weather+0x120,&count,4) &&
       index>=0 && index<count && count<=100000 &&
       FFRead(weather+0x150,&entry,8) && entry>=65536 && entry<(UINT64_C(1)<<47)-65536 &&
       FFRead(entry+0x54,&offset,4) && offset>=-30 && offset<=30 &&
       FFRead(entry+0x54,&check,4) && check==offset &&
       FFBSame(weather+0x150,entry) && FFBSame(FFMenuAddress(0x102dc2318,FFSlide),weather)) {
        input[@"weatherIndex"]=@(index);
         
        input[@"temperature"]=@(-20+10*offset);
    }
    struct { float sum; int32_t n; } a,b;
    uint8_t flags[2];
    if(FFBSystem(0x102dbf6a0,0x10182d950,0x10182dae0,&hope) &&
       FFRead(hope+0x2160,flags,2) && flags[0]==1 && flags[1]==1 &&
       FFRead(hope+0x2164,&a,sizeof a) && a.n>0 && a.n<=65536 &&
       isfinite(a.sum) && a.sum>=0 && a.sum<=a.n &&
       FFRead(hope+0x2164,&b,sizeof b) && !memcmp(&a,&b,sizeof a) &&
       FFBSame(FFMenuAddress(0x102dbf6a0,FFSlide),hope))
        input[@"hope"]=@(a.sum/a.n);
}

 
 
static NSData *FFBVector(void) {
    uintptr_t system,list=0;
    int32_t n,cut,again;
    if(!FFBSystem(0x102dbfd28,0x101835070,0x1018351c8,&system) ||
       !FFRead(system+0x22d8,&list,8) || !FFRead(system+0x22e0,&n,4) ||
       !FFRead(system+0x22f4,&cut,4) || n<0 || n>16384 || cut< -1 || cut>n ||
       (n && (!list || (list&7) || list>(UINT64_C(1)<<47)-16384*8))) return nil;
    NSMutableData *data=[NSMutableData dataWithLength:(cut<0?n:cut)*8];
    if((data.length && !FFRead(list,data.mutableBytes,data.length)) ||
       !FFBSame(system+0x22d8,list) || !FFRead(system+0x22e0,&again,4) || n!=again ||
       !FFRead(system+0x22f4,&again,4) || cut!=again ||
       !FFBSame(FFMenuAddress(0x102dbfd28,FFSlide),system)) return nil;
    return data;
}

static NSDictionary *FFBBuilding(uintptr_t p,NSSet *filter) {
    uint8_t bytes[0x30],second[0x30],guid[16],again[16];
    uintptr_t t;
    if(!(FFBObject(p,0x10182cf38,0x10182d178) || FFBObject(p,0x101915bc8,0x101915e08)) ||
       !FFRead(p,bytes,sizeof bytes)) return nil;
    memcpy(&t,bytes+0x28,8);
    if(!FFBObject(t,0x10187cfb8,0x10187d1b8) ||
       !FFRead(t+0x45,guid,16) || !memcmp(guid,(uint8_t[16]){0},16) ||
       !memcmp(bytes+0x14,(uint8_t[16]){0},16)) return nil;
    NSString *name=FFBHex(guid,16);
    if(![filter containsObject:name]) return @{};
    float xyz[3],check[3];
    if(!FFRead(p+0x140,xyz,sizeof xyz) || !FFRead(p+0x140,check,sizeof check) ||
       memcmp(xyz,check,sizeof xyz) || !FFRead(p,second,sizeof bytes) ||
       memcmp(bytes,second,8) || memcmp(bytes+0x14,second+0x14,16) ||
       memcmp(bytes+0x28,second+0x28,8) || !FFRead(t+0x45,again,16) || memcmp(guid,again,16)) return nil;
    for(int i=0;i<3;i++) if(!isfinite(xyz[i])) return nil;
    return @{@"id":FFBHex(bytes+0x14,16),@"template":name,@"x":@(xyz[0]),@"y":@(xyz[1]),@"z":@(xyz[2])};
}

 
 
 
static NSString *FFBSelection(NSArray *entities,NSSet *filter) {
    if(!filter.count) return nil;
    uintptr_t root,list=0,p=0;
    int32_t count=0,again=0;
    if(!FFBSystem(0x102dc0eb8,0x101853a38,0x101853bc0,&root) ||
       !FFRead(root+0x2258,&count,4) || count<0 || count>16384) return nil;
    NSString *selection=@"";
    if(count==1) {
        if(!FFRead(root+0x2250,&list,8) || list<65536 || (list&7) ||
           list>(UINT64_C(1)<<47)-8 || !FFRead(list,&p,8)) return nil;
        NSData *built=FFBVector();
        if(!built) return nil;
        const uintptr_t *slots=built.bytes;
        for(NSUInteger i=0;i<built.length/8;i++) {
            if(slots[i]!=p) continue;
            uint8_t before=0,after=0;
            if(p<65536 || (p&7) || p>(UINT64_C(1)<<47)-65536 || !FFRead(p+0x58,&before,1) || !(before&1)) return nil;
            NSDictionary *row=FFBBuilding(p,filter);
            if(!row || !FFRead(p+0x58,&after,1) || !(after&1) ||
               ![built isEqual:FFBVector()]) return nil;
            if(row.count && [entities containsObject:row]) selection=row[@"id"];
            break;
        }
        if(!FFBSame(list,p) || !FFBSame(root+0x2250,list)) return nil;
    }
    return FFRead(root+0x2258,&again,4) && again==count &&
        FFBSame(FFMenuAddress(0x102dc0eb8,FFSlide),root) ? selection : nil;
}

@interface FFBScan : NSObject
@property(copy) NSSet *templates;
@property(strong) NSData *vector;
@property(strong) NSMutableDictionary *matches;
@property NSUInteger cursor;
@end
@implementation FFBScan
- (NSArray *)poll {
    if(!self.templates.count) return @[];
    NSData *sample=FFBVector();
    if(!sample) { self.vector=nil; return nil; }
    if(![self.vector isEqual:sample]) {
        self.cursor=0;
        self.vector=sample;
        self.matches=[NSMutableDictionary dictionary];
    }
    const uintptr_t *slots=sample.bytes;
    NSUInteger count=sample.length/8,stop=MIN(self.cursor+64,count);
    double until=FFTime()+.0015;
    for(;self.cursor<stop;self.cursor++) {
        NSDictionary *entity=FFBBuilding(slots[self.cursor],self.templates);
        if(!entity) { self.vector=nil; return nil; }
        if(entity.count) self.matches[@(self.cursor)]=entity;
        if((self.cursor&7)==7 && FFTime()>until) { self.cursor++; break; }
    }
    if(self.cursor!=count) return nil;
    self.vector=nil;
    NSMutableArray *out=[NSMutableArray array];
    NSMutableSet *ids=[NSMutableSet set];
    for(NSNumber *key in [self.matches.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
        NSDictionary *entity=self.matches[key];
        if(![entity isEqual:FFBBuilding(slots[key.unsignedIntegerValue],self.templates)] ||
           [ids containsObject:entity[@"id"]]) return nil;
        [ids addObject:entity[@"id"]];
        [out addObject:entity];
    }
    return [sample isEqual:FFBVector()] ? out : nil;
}
@end

 
static bool FFBEndless(FFMenuReader read,void *ctx,uintptr_t custom,char *name) {
    uint64_t world[2];
    if(!custom || custom>UINTPTR_MAX-0x60 || !read(ctx,custom+0x50,world,16) || !(world[0]|world[1])) return false;
    strcpy(name,"ENDLESS");
    return true;
}
static bool FFBStock(FFTrainerSnapshot *s) {
    const char *reason=FFTrainerRead(FFSceneReader,NULL,FFSlide,s);
    if(reason && !strcmp(reason,"SCENARIO_NOT_READY") && !s->scenario)
        reason=FFTrainerReadAt(FFSceneReader,NULL,FFSlide,s,0x80,FFBEndless);
    return !reason;
}
typedef int32_t (*FFBChange)(void *,const void *,int32_t,int32_t);
static FFBChange FFBChangeAPI(void) {
    if(!FFVerifyCode(0x100103674,18,"9afb38cedf56dadc4ea7d67e6a0524645af1df815eb86bb7e1bed99669fb4864") ||
       !FFVerifyCode(0x100103686,736,"73ecbe192dc0068030a9fba1f0f93eb814c5fe9e326f9911866995bb17845edd"))
        return NULL;
    return (FFBChange)FFResolveRaw(
        "_ZN16FrostpunkEconomy14ChangeResourceEPK22FrostpunkResourceEntryi19eResourceChangeType",0x100103674);
}
static NSString *const FFBNames[]={@"coal",@"wood",@"steel",@"steamCores",@"rawFood",@"foodRations"};
static bool FFBSameStock(const FFTrainerSnapshot *a,const FFTrainerSnapshot *b,unsigned i) {
    return a->state==b->state && a->economy==b->economy && a->layout==b->layout &&
        a->entries==b->entries && a->scenario==b->scenario && a->resource[i]==b->resource[i] &&
        a->capacity[i]==b->capacity[i];
}
static bool FFBAdjust(const FFTrainerSnapshot *snapshot,unsigned i,int delta,const FFBClock *clock) {
    FFBClock now;
    FFTrainerSnapshot before,after;
    if(i>=6 || !delta || delta< -50 || delta>50 || !snapshot->resource[i] ||
       (FFSmallSteps(i) && delta!=1 && delta!=5)) return false;
    int64_t target=(int64_t)snapshot->amount[i]+delta;
    if(target<0 || target>FFMaximumAmount ||
       (delta>0 && snapshot->capacity[i]>0 && target>snapshot->capacity[i])) return false;
    FFBChange change=FFBChangeAPI();
    if(!change || !FFInCity() || FFModGuard(YES) || !FFBReadClock(&now) || now.raw!=clock->raw ||
       memcmp(now.guid,clock->guid,16) || !FFBStock(&before) || !FFBSameStock(snapshot,&before,i) ||
       before.amount[i]!=snapshot->amount[i]) return false;
    int32_t applied=change((void *)before.economy,(const void *)before.resource[i],delta,0);
    BOOL verified=applied==delta && FFBStock(&after) && FFBSameStock(&before,&after,i) &&
        after.amount[i]==target && FFBReadClock(&now) && !memcmp(now.guid,clock->guid,16);
    fprintf(stderr,"[FFBEHAVIOR] STOCK minute=%lld %s=%d delta=%d applied=%d verified=%d clock=%lld city=%s\n",
            clock->minute,FFBNames[i].UTF8String,before.amount[i],delta,applied,verified,
            clock->raw,FFBHex(clock->guid,16).UTF8String);
    return verified;
}

 
 
static int FFBStorage(void) {
    if(!FFDirectoryValid()) return -1;
    NSString *dir=@(FFDirectoryPath);
    for(NSString *name in @[@(FFRun),@"Runs",@"AutoDevConsole",@"Developer"]) {
        if(![dir.lastPathComponent isEqual:name]) return -1;
        dir=dir.stringByDeletingLastPathComponent;
    }
    if(![dir.lastPathComponent isEqual:@"Runtime"]) return -1;
    int base=open(dir.fileSystemRepresentation,O_RDONLY|O_DIRECTORY|O_NOFOLLOW|O_CLOEXEC);
    if(base<0) return -1;
    int fd=-1;
    if(!mkdirat(base,"Behaviors",0700) || errno==EEXIST)
        fd=openat(base,"Behaviors",O_RDONLY|O_DIRECTORY|O_NOFOLLOW|O_CLOEXEC);
    close(base);
    struct stat s;
    if(fd>=0 && (fstat(fd,&s) || s.st_uid!=geteuid() || (s.st_mode&0077))) {
        close(fd); return -1;
    }
    return fd;
}
static NSData *FFBReadFile(int root,NSString *name) {
    int fd=openat(root,name.UTF8String,O_RDONLY|O_NONBLOCK|O_NOFOLLOW|O_CLOEXEC);
    if(fd<0) return nil;
    struct stat st,after;
    NSMutableData *data=nil;
    if(!fstat(fd,&st) && S_ISREG(st.st_mode) && st.st_uid==geteuid() && st.st_nlink==1 &&
       !(st.st_mode&0022) && st.st_size>0 && st.st_size<=8*1024*1024) {
        data=[NSMutableData dataWithLength:(NSUInteger)st.st_size];
        if(read(fd,data.mutableBytes,data.length)!=st.st_size || fstat(fd,&after) ||
           !FFSameFile(&st,&after)) data=nil;
    }
    close(fd);
    return data;
}
static bool FFBAtomic(int root,NSString *name,NSData *data) {
    if(!data.length || data.length>8*1024*1024) return false;
    NSString *temporary=[@"." stringByAppendingString:NSUUID.UUID.UUIDString];
    int fd=openat(root,temporary.UTF8String,O_WRONLY|O_CREAT|O_EXCL|O_NOFOLLOW|O_CLOEXEC,0600);
    if(fd<0) return false;
    bool ok=write(fd,data.bytes,data.length)==(ssize_t)data.length && !fsync(fd);
    if(close(fd)) ok=false;
    if(!ok || renameat(root,temporary.UTF8String,root,name.UTF8String)) {
        unlinkat(root,temporary.UTF8String,0); return false;
    }
    return true;
}
static NSData *FFBJSON(id object) {
    return [NSJSONSerialization dataWithJSONObject:object options:0 error:NULL];
}
static id FFBParse(NSData *data) {
    return data.length ? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil;
}
static NSData *FFBPack(NSDictionary *d) {
    NSData *payload=FFBJSON(d);
    if(!payload) return nil;
    return FFBJSON(@{@"sha256":FFBDigest(payload),@"json":[payload base64EncodedStringWithOptions:0]});
}
static NSDictionary *FFBUnpack(NSData *data) {
    id record=FFBParse(data);
    if(![record isKindOfClass:NSDictionary.class] || ![record[@"json"] isKindOfClass:NSString.class]) return nil;
    NSData *bytes=[[NSData alloc] initWithBase64EncodedString:record[@"json"] options:0];
    if(!bytes || ![record[@"sha256"] isEqual:FFBDigest(bytes)]) return nil;
    id result=FFBParse(bytes);
    return [result isKindOfClass:NSDictionary.class] ? result : nil;
}
static NSString *FFBSlot(NSString *city,NSUInteger slot) {
    return [NSString stringWithFormat:@"%@-%02lu.json",city,(unsigned long)slot];
}
static NSDictionary *FFBRestore(int root,NSString *city,int64_t raw,uint64_t *sequence) {
     
     
    uint64_t latest=0;
    int64_t newest=-1;
    NSDictionary *best=nil;
    for(NSUInteger i=0;i<32;i++) {
        NSString *name=FFBSlot(city,i);
        NSData *bytes=FFBReadFile(root,name);
        if(!bytes) continue;
        NSDictionary *entry=FFBUnpack(bytes),*state=entry[@"state"];
        if(![state isKindOfClass:NSDictionary.class] || ![state[@"city"] isEqual:city] ||
           ![state[@"api"] isEqual:@1] || ![entry[@"clock"] isKindOfClass:NSNumber.class]) {
            fprintf(stderr,"[FFBEHAVIOR] INVALID_CHECKPOINT slot=%lu\n",(unsigned long)i); continue;
        }
        int64_t tick=[entry[@"clock"] longLongValue];
        uint64_t serial=[entry[@"sequence"] unsignedLongLongValue];
        if(serial>*sequence) *sequence=serial;
        if(tick>=0 && tick<=raw && (tick>newest || (tick==newest && serial>latest))) {
            best=state; newest=tick; latest=serial;
        }
    }
    fprintf(stderr,"[FFBEHAVIOR] %s now=%lld snapshot=%lld\n",best?"RESTORE":"NEW",raw,newest);
    return best;
}
static bool FFBPersist(int root,NSDictionary *record,NSUInteger slot) {
    NSDictionary *state=record[@"output"][@"state"];
    NSMutableDictionary *globals=[FFBUnpack(FFBReadFile(root,@"globals.json")) mutableCopy] ?: [NSMutableDictionary dictionary];
    NSDictionary *mods=state[@"mods"];
    if(![mods isKindOfClass:NSDictionary.class]) return false;
    for(NSString *key in mods) {
        id mod=mods[key];
        if([mod isKindOfClass:NSDictionary.class] && mod[@"global"]) globals[key]=mod[@"global"];
    }
    return (![record[@"restored"] boolValue] || FFBAtomic(root,@"reload.json",FFBJSON(record))) &&
        FFBAtomic(root,FFBSlot(record[@"city"],slot),FFBPack(@{@"clock":record[@"clock"],@"state":state,@"sequence":record[@"sequence"]})) &&
        FFBAtomic(root,@"globals.json",FFBPack(globals)) && FFBAtomic(root,@"latest.json",FFBJSON(record));
}

#include "BuildingSheet.h"

@interface FFBehaviorPanel : NSView<FFCityMod> {
    void *_vm;
    int _folder;
    double _lastRun,_lastWrite,_noticeUntil;
    int64_t _raw,_minute;
    dispatch_queue_t _io;
    BOOL _active,_inStep,_blocked,_following;
    NSUInteger _pendingWrites;
    uint64_t _sequence;
}
@property(strong) NSString *plan,*city,*notice,*selection;
@property(strong) FFBScan *scan;
@property(strong) NSMutableArray<FFBuildingSheet *> *sheets;
@property(strong) NSArray *panels,*sheetPanels,*lastEntities;
@property(strong) NSDictionary *action,*record;
@property NSUInteger index,page;
@property BOOL expanded;
@end
@implementation FFBehaviorPanel
- (void)dealloc {
    if(_vm) FFBehaviorClose(_vm);
    if(_folder>=0) close(_folder);
}
- (NSString *)unavailableReason { return _blocked ? @"BEHAVIOR_BLOCKED" : nil; }
- (instancetype)initWithFrame:(NSRect)frame {
    if((self=[super initWithFrame:frame])) {
        _folder=-1;
        _minute=-1;
        _io=dispatch_queue_create("FrostFramework.Behaviors",DISPATCH_QUEUE_SERIAL);
        self.scan=[FFBScan new];
        self.hidden=YES;
        self.autoresizingMask=NSViewWidthSizable|NSViewHeightSizable;
    }
    return self;
}
- (NSString *)prepare:(NSString *)digest {
    if(!FFDirectoryValid()) return @"RUN_DIRECTORY_CHANGED";
    NSData *bytes=FFBReadFile(FFDirectoryFD,@"Behaviors.json");
    if(!bytes || ![FFBDigest(bytes) isEqual:digest]) return @"INVALID_PLAN_DIGEST";
    NSDictionary *plan=FFBParse(bytes);
    if(![plan isKindOfClass:NSDictionary.class] || ![plan[@"mods"] isKindOfClass:NSArray.class])
        return @"INVALID_BEHAVIOR_PLAN";
    NSMutableSet *templates=[NSMutableSet set];
    self.sheets=nil;
    for(NSDictionary *mod in plan[@"mods"]) {
        NSDictionary *b=mod[@"behavior"];
        if(b[@"_native"] || [b[@"building"][@"sheet"] isKindOfClass:NSString.class]) {
            FFBuildingSheet *sheet=[FFBuildingSheet new];
            sheet.owner=mod[@"id"];
            sheet.route=b[@"_native"][@"route"] ?: @"GENERIC_WORKPLACE_SUBPANEL";
            sheet.tab=b[@"_native"][@"tab"] ?: @"FF_TAB_BEHAVIOR";
            sheet.templates=[NSSet setWithArray:[@[b[@"template"]] arrayByAddingObjectsFromArray:b[@"templates"] ?: @[]]];
            sheet.lines=[b[@"panel"][@"lines"] count];
            sheet.buttons=[b[@"panel"][@"buttons"] count];
            if(!sheet.lines || sheet.lines>4 || sheet.buttons>2) return @"INVALID_SHEET";
            if(!self.sheets) self.sheets=[NSMutableArray array];
            [self.sheets addObject:sheet];
        }
        if([b[@"template"] isKindOfClass:NSString.class]) [templates addObject:b[@"template"]];
        if([b[@"templates"] isKindOfClass:NSArray.class]) [templates addObjectsFromArray:b[@"templates"]];
    }
    [templates removeObject:@"$city"];
    self.scan.templates=templates;
    self.plan=[[NSString alloc] initWithData:bytes encoding:NSUTF8StringEncoding];
    if(!self.plan || !(_vm=FFBehaviorOpen(self.plan.UTF8String))) return @"BEHAVIOR_INIT_FAILED";
    _folder=FFBStorage();
    if(_folder<0) return @"BEHAVIOR_STORAGE_FAILED";
    return nil;
}
- (void)fail:(NSString *)why {
    if(FFInCity() && !FFModGuard(YES)) for(FFBuildingSheet *sheet in self.sheets) [sheet sync:nil panels:@[]];
    _blocked=YES;
    self.notice=why;
    self.panels=self.sheetPanels=@[];
    self.needsDisplay=YES;
    fprintf(stderr,"[FFBEHAVIOR] BLOCKED %s\n",why.UTF8String);
}
- (void)save:(BOOL)pin {
    if(!self.record || _blocked) return;
    if(_pendingWrites>=8) { [self fail:@"Storage queue full"]; return; }
    NSDictionary *record=self.record;
    NSUInteger slot=16*(int)pin + [record[@"sequence"] unsignedLongLongValue]%16;
    _lastWrite=FFTime();
    _pendingWrites++;
    dispatch_async(_io,^{
        @autoreleasepool {
            BOOL ok=FFBPersist(self->_folder,record,slot);
            dispatch_async(dispatch_get_main_queue(),^{
                self->_pendingWrites--;
                if(!ok) [self fail:@"Checkpoint write failed"];
            });
        }
    });
}
 
 
- (BOOL)allowsCityCamera { return _following; }
- (void)followSelection:(NSString *)target {
    if(!target) {
        if(_following) { self.expanded=NO; _following=NO; }
        return;
    }
    if([self.selection isEqual:target]) return;
    fprintf(stderr,"[FFBEHAVIOR] SELECT id=%s city=%s\n",target.length?target.UTF8String:"none",self.city.UTF8String);
    self.selection=target;
    if(_following) { self.expanded=NO; _following=NO; }
    if(!target.length) return;
    for(NSView *other in self.superview.subviews)
        if(other!=self && !other.hidden && [other respondsToSelector:@selector(expanded)] &&
            [(id<FFCityMod>)other expanded]) return;
    for(NSUInteger i=0;i<self.panels.count;i++) {
        NSDictionary *entry=self.panels[i];
        if(![entry[@"id"] isEqual:target]) continue;
        self.index=i; self.page=0;
        self.expanded=YES; _following=YES;
        fprintf(stderr,"[FFBEHAVIOR] FOCUS index=%lu id=%s\n",(unsigned long)i,target.UTF8String);
        return;
    }
}
- (void)dismiss {
    for(FFBuildingSheet *sheet in self.sheets) sheet.last=nil;
    _following=NO;
    self.expanded=NO;
    self.action=nil;
    self.needsDisplay=YES;
    if(!FFInCity()) {
        if(_active) [self save:YES];
        self.scan.vector=nil;
        if(FFCurrentScene()==FFMainMenu) _active=NO;
    }
}
- (void)setHidden:(BOOL)hidden {
    [super setHidden:hidden];
    if(hidden && _active && FFCurrentScene()==FFMainMenu) {
        _active=NO;
        self.panels=self.sheetPanels=@[];
    }
}
- (void)cityTick {
    if(_blocked || _inStep || !pthread_main_np() || FFTime()-_lastRun<.085) return;
    _inStep=YES;
    _lastRun=FFTime();
    @try { [self advance]; }
    @catch(__unused NSException *exception) { [self fail:@"Adapter exception"]; }
    @finally { _inStep=NO; }
}
- (void)advance {
    if(!_vm || !FFInCity() || FFModGuard(NO)) return;
    FFBClock clock;
    if(!FFBReadClock(&clock)) return;
    NSString *city=FFBHex(clock.guid,16);
    if(![self.city isEqual:city] || clock.raw<_raw) {
        self.city=city;
        self.selection=nil;
        for(FFBuildingSheet *sheet in self.sheets) sheet.last=nil;
        if(_following) { _following=NO; self.expanded=NO; }
        self.action=nil;
        self.panels=self.sheetPanels=@[];
        self.notice=nil; _noticeUntil=0;
        self.record=nil;
        self.scan.vector=nil;
        self.lastEntities=nil;
        self.index=self.page=0;
        _active=NO;
        _raw=clock.raw;
        self.needsDisplay=YES;
    }
    NSArray *entities=[self.scan poll];
    if(!entities) {
        for(FFBuildingSheet *sheet in self.sheets) if(sheet.displayed && ![FFBSelection(self.lastEntities,self.scan.templates) isEqual:sheet.displayed])
            [sheet sync:nil panels:@[]];
        return;
    }
    NSString *selection=FFBSelection(entities,self.scan.templates);
    NSString *prior=self.record[@"input"][@"selectedId"];
    BOOL focusChange=selection!=prior && ![prior isEqual:selection];
    BOOL changed=![entities isEqual:self.lastEntities];
    if(self.sheets) {
         
        for(FFBuildingSheet *sheet in self.sheets)
            if([sheet.owner isEqual:self.action[@"mod"]]) self.action=nil;
        if(_active && !changed && !focusChange && !self.action) {
            NSDictionary *hit=nil;
            for(FFBuildingSheet *sheet in self.sheets) hit=[sheet sync:selection panels:self.sheetPanels] ?: hit;
            if(hit && [FFBSelection(entities,self.scan.templates) isEqual:hit[@"id"]]) self.action=hit;
        }
    }
    if(_active && !changed && !focusChange && !self.action && _minute==clock.minute &&
       [self.record[@"input"][@"paused"] boolValue]==(clock.paused!=0)) return;
    NSMutableDictionary *input=[@{@"minutes":@(clock.minute),@"paused":@(clock.paused!=0),
        @"city":city,@"entities":entities,@"canSpend":@NO} mutableCopy];
    if(!_active) {
        if(_pendingWrites) return;
        FFBehaviorClose(_vm);
        _vm=FFBehaviorOpen(self.plan.UTF8String);
        if(!_vm) { [self fail:@"VM reset failed"]; return; }
        _sequence=0;
        input[@"restore"]=FFBRestore(_folder,city,clock.raw,&_sequence);
        input[@"globals"]=FFBUnpack(FFBReadFile(_folder,@"globals.json"));
    }
    if(selection) input[@"selectedId"]=selection;
    if(self.action) input[@"action"]=self.action;
    FFTrainerSnapshot stock={0};
    if(FFBStock(&stock)) {
        for(unsigned i=0;i<6;i++) if(stock.resource[i]) {
            input[FFBNames[i]]=@(stock.amount[i]);
            input[[FFBNames[i] stringByAppendingString:@"Capacity"]]=@(stock.capacity[i]);
        }
        input[@"scenario"]=@(stock.scenarioName);
        if(stock.resource[0] && !FFModGuard(YES) && FFBChangeAPI()) input[@"canSpend"]=@YES;
    }
    FFBClimate(input);
    NSData *json=FFBJSON(input);
    NSString *request=[[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding];
    double started=FFTime();
    const char *response=request ? FFBehaviorStep(_vm,request.UTF8String) : NULL;
    double cost=FFTime()-started;
    size_t n=response?strnlen(response,4*1024*1024):0;
    NSDictionary *output=n ? FFBParse([NSData dataWithBytes:response length:n]) : nil;
    if(![output isKindOfClass:NSDictionary.class] || ![output[@"state"] isKindOfClass:NSDictionary.class] ||
       ![output[@"state"][@"city"] isEqual:city] || ![output[@"panels"] isKindOfClass:NSArray.class]) {
        [self fail:@"Invalid runtime response"]; return;
    }
    NSNumber *spend=output[@"spend"];
    if(![spend isKindOfClass:NSNumber.class] || spend.doubleValue!=spend.intValue ||
       spend.intValue<0 || spend.intValue>50 ||
       (spend.intValue && (![input[@"canSpend"] boolValue] || !FFBAdjust(&stock,0,-spend.intValue,&clock)))) {
        [self fail:@"Debit not confirmed. Check coal before retry."]; return;
    }
    NSDictionary *edit=output[@"change"];
    if(edit) {
        unsigned i=0;
        while(i<6 && ![FFBNames[i] isEqual:edit[@"name"]]) i++;
        NSNumber *delta=edit[@"delta"];
        if(spend.intValue || ![input[@"canSpend"] boolValue] || ![delta isKindOfClass:NSNumber.class] ||
           delta.intValue!=delta.doubleValue || !FFBAdjust(&stock,i,delta.intValue,&clock)) {
            [self fail:@"Stock change not confirmed. Inspect inventory."]; return;
        }
    }
    if(self.action) {
        fprintf(stderr,"[FFBEHAVIOR] INPUT minute=%lld mod=%s id=%s event=%s city=%s\n",clock.minute,
                [self.action[@"mod"] UTF8String],[self.action[@"id"] UTF8String],
                [self.action[@"event"] UTF8String],city.UTF8String);
    }
    if(changed) {
        fprintf(stderr,"[FFBEHAVIOR] INVENTORY minute=%lld count=%lu city=%s\n",clock.minute,
                (unsigned long)entities.count,city.UTF8String);
    }
    self.lastEntities=entities;
    self.action=nil;
    NSDictionary *selected=self.index<self.panels.count ? self.panels[self.index] : nil;
    self.sheetPanels=output[@"panels"];
    NSMutableArray *floating=[NSMutableArray array];
    for(NSDictionary *p in self.sheetPanels) {
        BOOL native=NO;
        for(FFBuildingSheet *sheet in self.sheets)
            if([sheet.owner isEqual:p[@"mod"]]) { native=YES; break; }
        if(!native) [floating addObject:p];
    }
    self.panels=floating;
    if(selected && self.expanded) {
        self.index=[self.panels indexOfObjectPassingTest:^BOOL(NSDictionary *item,NSUInteger i,BOOL *stop) {
            (void)i; (void)stop;
            return [item[@"id"] isEqual:selected[@"id"]] && [item[@"mod"] isEqual:selected[@"mod"]];
        }];
    }
    if(self.index>=self.panels.count) {
        if(_following) { self.expanded=NO; _following=NO; }
        self.index=self.page=0;
    }
    [self followSelection:selection];
    for(FFBuildingSheet *sheet in self.sheets) [sheet sync:selection panels:self.sheetPanels];
    _active=YES;
    _minute=clock.minute;
    _raw=clock.raw;
    BOOL restored=input[@"restore"]!=nil;
    [input removeObjectForKey:@"restore"];
    [input removeObjectForKey:@"globals"];
    self.record=@{@"run":@(FFRun),@"restored":@(restored),@"sequence":@(++_sequence),@"minutes":@(_minute),@"clock":@(_raw),@"city":city,
        @"input":input,@"output":output,@"elapsedMs":@(cost*1000)};
    NSArray *errors=output[@"errors"],*messages=output[@"messages"];
    if(errors.count || messages.count) {
        self.notice=[(errors.lastObject ?: messages.lastObject) description];
        {
            __weak FFBehaviorPanel *weakSelf=self;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,8*NSEC_PER_SEC),dispatch_get_main_queue(),^{
                weakSelf.needsDisplay=YES;
            });
        }
        _noticeUntil=FFTime()+8;
        if(errors.count) fprintf(stderr,"[FFBEHAVIOR] ERROR %.200s\n",self.notice.UTF8String);
    }
    if(changed || input[@"action"] || spend.intValue || edit || FFTime()-_lastWrite>=2) [self save:NO];
    self.needsDisplay=YES;
}
- (BOOL)isFlipped { return YES; }
- (NSRect)box {
    CGFloat w=MIN(365,MAX(100,NSWidth(self.bounds)-24));
    CGFloat h=MIN(365,MAX(110,NSHeight(self.bounds)-30));
    return NSMakeRect(12,MAX(15,(NSHeight(self.bounds)-h)*.48),w,h);
}
- (NSRect)tab {
    return NSMakeRect(12,MAX(16,NSHeight(self.bounds)*.36),126,30);
}
- (NSView *)hitTest:(NSPoint)point {
    if((self.sheets && !self.panels.count) || self.hidden) return nil;
    NSPoint local=[self convertPoint:point fromView:self.superview];
    return NSPointInRect(local,self.expanded?self.box:self.tab) ? self : nil;
}
- (void)label:(NSString *)text rect:(NSRect)rect active:(BOOL)button {
    if(button) {
        [[NSColor colorWithSRGBRed:.16 green:.33 blue:.43 alpha:1] setFill];
        [[NSBezierPath bezierPathWithRoundedRect:rect xRadius:4 yRadius:4] fill];
    }
    NSMutableParagraphStyle *style=[NSMutableParagraphStyle new];
    style.lineBreakMode=NSLineBreakByTruncatingTail;
    style.alignment=button?NSTextAlignmentCenter:NSTextAlignmentLeft;
    [text drawInRect:NSInsetRect(rect,5,MAX(1,(rect.size.height-17)*.5))
        withAttributes:@{NSFontAttributeName:[NSFont systemFontOfSize:13 weight:button?NSFontWeightSemibold:NSFontWeightRegular],
        NSForegroundColorAttributeName:NSColor.whiteColor,NSParagraphStyleAttributeName:style}];
}
- (void)layoutPanel:(NSPoint)point drawing:(BOOL)draw {
    if(self.sheets && !self.panels.count) return;
    BOOL alert=_blocked || (_noticeUntil>FFTime() && self.notice.length);
    if(!self.expanded) {
        if(!draw) { self.expanded=YES; return; }
        [self label:alert?@"!  BEHAVIORS":@"BEHAVIORS" rect:self.tab active:YES];
        if(alert) {
            NSRect r=self.tab; r.origin.y+=32; r.size.width=MIN(365,NSWidth(self.bounds)-24);
            [[NSColor colorWithWhite:.06 alpha:.92] setFill]; NSRectFill(r);
            [self label:self.notice rect:r active:NO];
        }
        return;
    }
    NSRect b=self.box;
    CGFloat x=b.origin.x+12,y=b.origin.y+12,w=b.size.width-24;
    if(draw) {
        [[NSColor colorWithSRGBRed:.04 green:.09 blue:.13 alpha:.97] setFill];
        [[NSBezierPath bezierPathWithRoundedRect:b xRadius:8 yRadius:8] fill];
    }
    NSRect close=NSMakeRect(x+w-30,y,30,26);
    if(draw) {
        [self label:@"×" rect:close active:YES];
        [self label:alert?self.notice:(_active?@"FROST  /  BEHAVIORS":@"Waiting for a stable city…")
            rect:NSMakeRect(x,y,w-34,26) active:NO];
    } else if(NSPointInRect(point,close)) { [self dismiss]; return; }
    y+=35;
    if(!self.panels.count) {
        if(draw) [self label:_blocked?@"Execution suspended":@"No active panels" rect:NSMakeRect(x,y,w,24) active:NO];
        return;
    }
    NSDictionary *panel=self.panels[self.index];
    NSRect prev=NSMakeRect(x,y,28,26),next=NSMakeRect(x+w-28,y,28,26);
    if(draw) {
        [self label:@"‹" rect:prev active:YES]; [self label:@"›" rect:next active:YES];
        [self label:[NSString stringWithFormat:@"%lu/%lu  %@",(unsigned long)self.index+1,
            (unsigned long)self.panels.count,panel[@"title"]] rect:NSMakeRect(x+32,y,w-64,26) active:NO];
        [self label:[NSString stringWithFormat:@"%@   ·   %@",panel[@"mod"],panel[@"id"]]
               rect:NSMakeRect(x,y+30,w,24) active:NO];
    } else if(NSPointInRect(point,prev) || NSPointInRect(point,next)) {
        _following=NO;
        self.index=(self.index+(NSPointInRect(point,next)?1:self.panels.count-1))%self.panels.count;
        self.page=0;
        return;
    }
    y+=59;
    NSArray *lines=panel[@"lines"],*buttons=panel[@"buttons"];
    NSUInteger rows=MAX(1,(int)((NSMaxY(b)-y-44)/30));
    NSUInteger total=lines.count+buttons.count,pages=MAX(1,(total+rows-1)/rows);
    if(self.page>=pages) self.page=0;
    for(NSUInteger i=self.page*rows;i<MIN(total,(self.page+1)*rows);i++,y+=30) {
        NSRect rect=NSMakeRect(x,y,w,26);
        if(i<lines.count) {
            if(draw) [self label:[lines[i] description] rect:rect active:NO];
        } else {
            NSDictionary *button=buttons[i-lines.count];
            if(draw) [self label:button[@"label"] rect:rect active:YES];
            else if(!self.action && NSPointInRect(point,rect)) {
                self.action=@{@"mod":panel[@"mod"],@"id":panel[@"id"],@"event":button[@"event"]};
                return;
            }
        }
    }
    if(pages>1) {
        NSRect more=NSMakeRect(x,NSMaxY(b)-36,w,26);
        if(draw) [self label:[NSString stringWithFormat:@"More   %lu/%lu   ›",(unsigned long)self.page+1,
                               (unsigned long)pages] rect:more active:YES];
        else if(NSPointInRect(point,more)) self.page=(self.page+1)%pages;
    }
}
- (void)mouseDown:(NSEvent *)event {
    if(!self.hidden && FFInCity() && !FFModGuard(NO)) {
        [self layoutPanel:[self convertPoint:event.locationInWindow fromView:nil] drawing:NO];
        self.needsDisplay=YES;
    }
}
- (void)drawRect:(NSRect)dirty {
    NSRectFillUsingOperation(dirty,NSCompositingOperationClear);
    [self layoutPanel:NSZeroPoint drawing:YES];
}
@end

static void FFBLoad(NSView *parent,NSMutableArray *views) {
    const char *digest=getenv("FF_BEHAVIORS");
    if(!digest) return;
    NSString *reason=@"INIT_EXCEPTION";
    @try {
        FFBehaviorPanel *panel=[[FFBehaviorPanel alloc] initWithFrame:parent.bounds];
        reason=[panel prepare:@(digest)];
        if(!reason) { [parent addSubview:panel]; [views addObject:panel]; }
    } @catch(__unused NSException *exception) { reason=@"INIT_EXCEPTION"; }
    [FFModResults addObject:@{@"id":@"FrostBehaviors",@"version":@"1",@"status":reason?@"BLOCKED":@"LOADED",
        @"reason":reason ?: @"READY"}];
    fprintf(stderr,"[FFBEHAVIOR] %s\n",reason.UTF8String ?: "READY");
}

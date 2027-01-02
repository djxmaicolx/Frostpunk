 

static NSMutableArray *FFModResults;
static FFModHostV1 FFServices;
 

static unsigned FFLastTrainerClaim;
static BOOL FFLogTrainer(const char *label)
{
    const char *enabled=getenv("FF_UNIFIED_LOG");
    return enabled && !strcmp(enabled,"1") && label && !strncmp(label,"TrainerAction-",14);
}
static const char *FFModClaim(const char *label)
{
    if (!FFLogTrainer(label)) return FFClaim(label);
    if (!pthread_main_np() || !FFDirectoryValid()) return "RUN_DIRECTORY_CHANGED";
    const char *digits=label+14;
    if (strlen(digits)!=6 || strspn(digits,"0123456789")!=6) return "INVALID_ACTION_ID";
    unsigned sequence=(unsigned)strtoul(digits,NULL,10);
    if (sequence<=FFLastTrainerClaim) return "OPERATION_ALREADY_CLAIMED";
    FFLastTrainerClaim=sequence;
    return NULL;
}
static BOOL FFModPublish(NSDictionary *record,const char *label,const char **detail)
{
    if (!FFLogTrainer(label)) return FFPublishDocument(record,label,detail);
    if (detail) *detail="LOG_FAILED";
    if (!pthread_main_np() || !FFDirectoryValid() || ![record[@"run"] isEqual:@(FFRun)] ||
        ![record[@"kind"] isEqual:@"FROST_MATERIAL_ACTION"]) return NO;
    NSData *data=[NSJSONSerialization dataWithJSONObject:record options:0 error:NULL];
    if (!data || data.length>4096) return NO;
    if (fprintf(stderr,"[FFRecord] %.*s\n",(int)data.length,(const char*)data.bytes)<0) return NO;
    if (detail) *detail="LOGGED";
    return YES;
}

static NSString *FFLoadOne(NSView *parent,NSMutableArray *views,NSDictionary *spec,NSUInteger index,BOOL reserve)
{
    NSString *path=[@(FFDirectoryPath) stringByAppendingPathComponent:
                    [NSString stringWithFormat:@"%@-%lu.dylib",reserve ? @"Reserve" : @"Mod",(unsigned long)index]];
    struct stat st;
    if (!FFDirectoryValid() || lstat(path.fileSystemRepresentation,&st) || !S_ISREG(st.st_mode) ||
        st.st_uid!=geteuid() || st.st_nlink!=1 || (st.st_mode&0777)!=0600 ||
        st.st_size<=0 || st.st_size>UINT32_MAX || (uint64_t)st.st_size>NSProcessInfo.processInfo.physicalMemory/16) return @"MOD_FILE_INVALID";
    NSData *bytes=[NSData dataWithContentsOfFile:path];
    if (bytes.length!=(NSUInteger)st.st_size) return @"MOD_READ_FAILED";
    unsigned char digest[32]; char hex[65];
    CC_SHA256(bytes.bytes,(CC_LONG)bytes.length,digest);
    for (unsigned j=0;j<32;++j) snprintf(hex+j*2,3,"%02x",digest[j]);
    if (![@(hex) isEqual:spec[reserve ? @"reserve" : @"sha256"]]) return @"MOD_HASH_MISMATCH";
    void *handle=dlopen(path.fileSystemRepresentation,RTLD_NOW|RTLD_LOCAL|RTLD_FIRST);
    if (!handle) {
        const char *message=dlerror();
        fprintf(stderr,"[FrostFramework] MOD %s dlopen: %.512s\n",
                [spec[@"id"] UTF8String],message ?: "no detail");
        if (!reserve && [spec[@"reserve"] isKindOfClass:NSString.class]) {
            fprintf(stderr,"[FrostFramework] MOD %s SELECTOR FALLBACK\n",[spec[@"id"] UTF8String]);
            return FFLoadOne(parent,views,spec,index,YES);
        }
        return @"MOD_LOAD_FAILED";
    }
    FFCreateModV1 create=(FFCreateModV1)dlsym(handle,"FrostCreateModV1");
    Dl_info origin={0};
    if (!create || !dladdr((const void *)create,&origin) ||
        !FFCanonicalPathMatches(origin.dli_fname,path.fileSystemRepresentation)) return @"MOD_ENTRY_INVALID";
    NSView<FFCityMod> *view=create(&FFServices,parent ? parent.bounds : NSZeroRect);
    if (![view isKindOfClass:NSView.class] || view.superview ||
        ![view respondsToSelector:@selector(expanded)] || ![view respondsToSelector:@selector(dismiss)] ||
        ![view respondsToSelector:@selector(cityTick)] || ![view respondsToSelector:@selector(unavailableReason)])
        return @"MOD_VIEW_INVALID";
    NSString *reason=view.unavailableReason;
    view.hidden=YES;
    view.autoresizingMask=NSViewWidthSizable|NSViewHeightSizable;
    if (parent) [parent addSubview:view];
    [views addObject:view];
    return reason;
}

#ifdef FF_BEHAVIORS_ENABLED
#include "BehaviorHost.m"
#endif
 

static NSMutableDictionary *FFScenarioResult;
static void ffSGReport(NSString *status, NSString *reason)
{
    if (!FFScenarioResult) {
        FFScenarioResult = [@{@"id":@"FrostScenarioGroups", @"version":@"1"} mutableCopy];
        [FFModResults addObject:FFScenarioResult];
    }
    if ([FFScenarioResult[@"status"] isEqual:status] && [FFScenarioResult[@"reason"] isEqual:reason]) return;
    FFScenarioResult[@"status"] = status;
    FFScenarioResult[@"reason"] = reason;
    fprintf(stderr, "[FFScenarioGroups] %s %s\n", status.UTF8String, reason.UTF8String);
}
#include "ScenarioGroupSelector.h"

static void FFSetupModServices(void)
{
    if (FFServices.version==1) return;
    FFServices=(FFModHostV1){1,FFRun,FFSlide,FFRead,FFResolveRaw,FFVerifyCode,FFModGuard,
                             FFInCity,FFModClaim,FFModPublish};
}

static NSArray *FFReadModPlan(void)
{
    const char *raw=getenv("FF_CITY_MODS");
    if (!raw) return @[];
    size_t size=strlen(raw);
    NSDictionary *plan=size ? [NSJSONSerialization JSONObjectWithData:
        [NSData dataWithBytes:raw length:size] options:0 error:nil] : nil;
    if (![plan isKindOfClass:NSDictionary.class] || ![@(FFRun) isEqual:plan[@"run"]] ||
        ![plan[@"load"] isKindOfClass:NSArray.class]) {
        return nil;
    }
    return plan[@"load"];
}

 
static NSMutableDictionary<NSNumber *, NSView<FFCityMod> *> *FFEarlyViews;
static NSArray *FFEarlyPlan;
static void FFPrepareEarlyViews(void)
{
    if (!pthread_main_np()) return;
    if (!FFEarlyPlan) FFEarlyPlan=FFReadModPlan();
    if (!FFEarlyPlan) return;
    FFSetupModServices();
    FFScenarioGroupsEarly();
    if (FFEarlyViews) return;
    FFEarlyViews=[NSMutableDictionary dictionary];
    for (NSDictionary *spec in FFEarlyPlan) {
        if (![spec isKindOfClass:NSDictionary.class] || ![spec[@"early"] isEqual:@YES] ||
            ![spec[@"id"] isKindOfClass:NSString.class] || ![spec[@"slot"] isKindOfClass:NSNumber.class] ||
            [spec[@"slot"] unsignedIntegerValue]>=FFEarlyPlan.count || FFEarlyViews[spec[@"slot"]]) continue;
        @try {
            NSMutableArray *views=[NSMutableArray array];
            NSString *failure=FFLoadOne(nil,views,spec,[spec[@"slot"] unsignedIntegerValue],NO);
            if (views.count==1) FFEarlyViews[spec[@"slot"]]=views.firstObject;
            fprintf(stderr,"[FrostFramework] EARLY MOD %s %s +%.3fs\n",
                    [spec[@"id"] UTF8String],failure.UTF8String ?: "READY",FFTime()-FFBootTime);
        } @catch (__unused NSException *exception) {
            fprintf(stderr,"[FrostFramework] EARLY MOD INIT EXCEPTION\n");
        }
    }
}

static void FFLoadMods(NSView *parent,NSMutableArray *views)
{
    FFModResults=[NSMutableArray array];
    if (FFScenarioResult) [FFModResults addObject:FFScenarioResult];
    FFSetupModServices();
#ifdef FF_BEHAVIORS_ENABLED
    FFBLoad(parent,views);
#endif
    FFScenarioGroupsLoad(parent,views);
    NSArray *plan=FFEarlyPlan ?: FFReadModPlan();
    if (!plan) {
        [FFModResults addObject:@{@"id":@"plan",@"status":@"BLOCKED",@"reason":@"MOD_PLAN_INVALID"}];
        return;
    }
    for (NSDictionary *spec in plan) {
        NSUInteger before=views.count;
        if (![spec isKindOfClass:NSDictionary.class] || ![spec[@"id"] isKindOfClass:NSString.class]) continue;
        if (![spec[@"slot"] isKindOfClass:NSNumber.class] || [spec[@"slot"] unsignedIntegerValue]>=plan.count) continue;
        NSUInteger slot=[spec[@"slot"] unsignedIntegerValue];
        NSString *reason=nil;
        @try {
            NSView<FFCityMod> *early=FFEarlyViews[spec[@"slot"]];
            if (early) {
                early.frame=parent.bounds;
                [parent addSubview:early];
                [views addObject:early];
                reason=early.unavailableReason;
                [FFEarlyViews removeObjectForKey:spec[@"slot"]];
            } else reason=FFLoadOne(parent,views,spec,slot,NO);
        }
        @catch (__unused NSException *exception) { reason=@"MOD_INIT_EXCEPTION"; }
        NSString *status=views.count==before?@"BLOCKED":reason?@"LIMITED":@"LOADED";
        [FFModResults addObject:@{@"id":spec[@"id"],@"version":spec[@"version"] ?: @"",
                                   @"status":status,@"reason":reason ?: @"READY"}];
        fprintf(stderr,"[FrostFramework] MOD %s %s %s\n",[spec[@"id"] UTF8String],
                status.UTF8String,reason.UTF8String ?: "READY");
    }
}

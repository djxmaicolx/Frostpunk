 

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

static NSString *FFLoadOne(NSView *parent,NSMutableArray *views,NSDictionary *spec,NSUInteger index)
{
    NSString *path=[@(FFDirectoryPath) stringByAppendingPathComponent:
                    [NSString stringWithFormat:@"Mod-%lu.dylib",(unsigned long)index]];
    struct stat st;
    if (!FFDirectoryValid() || lstat(path.fileSystemRepresentation,&st) || !S_ISREG(st.st_mode) ||
        st.st_uid!=geteuid() || st.st_nlink!=1 || (st.st_mode&0777)!=0600 ||
        st.st_size<=0 || st.st_size>4*1024*1024) return @"MOD_FILE_INVALID";
    NSData *bytes=[NSData dataWithContentsOfFile:path];
    if (bytes.length!=(NSUInteger)st.st_size) return @"MOD_READ_FAILED";
    unsigned char digest[32]; char hex[65];
    CC_SHA256(bytes.bytes,(CC_LONG)bytes.length,digest);
    for (unsigned j=0;j<32;++j) snprintf(hex+j*2,3,"%02x",digest[j]);
    if (![@(hex) isEqual:spec[@"sha256"]]) return @"MOD_HASH_MISMATCH";
    void *handle=dlopen(path.fileSystemRepresentation,RTLD_NOW|RTLD_LOCAL|RTLD_FIRST);
    if (!handle) return @"MOD_LOAD_FAILED";
    FFCreateModV1 create=(FFCreateModV1)dlsym(handle,"FrostCreateModV1");
    Dl_info origin={0};
    if (!create || !dladdr((const void *)create,&origin) ||
        !FFCanonicalPathMatches(origin.dli_fname,path.fileSystemRepresentation)) return @"MOD_ENTRY_INVALID";
    NSView<FFCityMod> *view=create(&FFServices,parent.bounds);
    if (![view isKindOfClass:NSView.class] || view.superview ||
        ![view respondsToSelector:@selector(expanded)] || ![view respondsToSelector:@selector(dismiss)] ||
        ![view respondsToSelector:@selector(cityTick)] || ![view respondsToSelector:@selector(unavailableReason)])
        return @"MOD_VIEW_INVALID";
    NSString *reason=view.unavailableReason;
    view.hidden=YES;
    view.autoresizingMask=NSViewWidthSizable|NSViewHeightSizable;
    [parent addSubview:view];
    [views addObject:view];
    return reason;
}

#ifdef FF_BEHAVIORS_ENABLED
#include "BehaviorHost.m"
#endif

static void FFLoadMods(NSView *parent,NSMutableArray *views)
{
    FFModResults=[NSMutableArray array];
    FFServices=(FFModHostV1){1,FFRun,FFSlide,FFRead,FFResolveRaw,FFVerifyCode,FFModGuard,
                             FFInCity,FFModClaim,FFModPublish};
#ifdef FF_BEHAVIORS_ENABLED
    FFBLoad(parent,views);
#endif
    const char *raw=getenv("FF_CITY_MODS");
    if (!raw) return;
    size_t size=strnlen(raw,8192);
    NSDictionary *plan=size<8192 ? [NSJSONSerialization JSONObjectWithData:
        [NSData dataWithBytes:raw length:size] options:0 error:nil] : nil;
    if (![plan isKindOfClass:NSDictionary.class] || ![@(FFRun) isEqual:plan[@"run"]] ||
        ![plan[@"load"] isKindOfClass:NSArray.class] || [plan[@"load"] count]>16) {
        [FFModResults addObject:@{@"id":@"plan",@"status":@"BLOCKED",@"reason":@"MOD_PLAN_INVALID"}];
        return;
    }
    for (NSDictionary *spec in plan[@"load"]) {
        NSUInteger before=views.count;
        if (![spec isKindOfClass:NSDictionary.class] || ![spec[@"id"] isKindOfClass:NSString.class]) continue;
        if (![spec[@"slot"] isKindOfClass:NSNumber.class] || [spec[@"slot"] unsignedIntegerValue]>=16) continue;
        NSUInteger slot=[spec[@"slot"] unsignedIntegerValue];
        NSString *reason=nil;
        @try { reason=FFLoadOne(parent,views,spec,slot); }
        @catch (__unused NSException *exception) { reason=@"MOD_INIT_EXCEPTION"; }
        NSString *status=views.count==before?@"BLOCKED":reason?@"LIMITED":@"LOADED";
        [FFModResults addObject:@{@"id":spec[@"id"],@"version":spec[@"version"] ?: @"",
                                   @"status":status,@"reason":reason ?: @"READY"}];
        fprintf(stderr,"[FrostFramework] MOD %s %s %s\n",[spec[@"id"] UTF8String],
                status.UTF8String,reason.UTF8String ?: "READY");
    }
}

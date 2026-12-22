#pragma once
#include <pthread.h>
#include <sys/stat.h>

// SteamID64 se conserva como texto al guardar. No pasa por lua_Number.
static BOOL MPAccount(NSString *value) {
    if(![value isKindOfClass:NSString.class] || value.length!=17 ||
       strspn(value.UTF8String,"0123456789")!=17) return NO;
    uint64_t id64=strtoull(value.UTF8String,NULL,10);
    return id64>>32==0x1100001 && (uint32_t)id64!=0;
}
static NSString *MPAlias(NSString *value) {
    if(![value isKindOfClass:NSString.class]) return nil;
    NSString *s=[value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return s.length && [s lengthOfBytesUsingEncoding:NSUTF8StringEncoding]<=32 &&
        [s rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location==NSNotFound ? s:nil;
}
static NSString *MPBookPath(NSString *root, NSString *account) {
    if(!MPAccount(account) || !root.length) return nil;
    return [root stringByAppendingPathComponent:[account stringByAppendingPathExtension:@"json"]];
}
static NSDictionary *MPReadBook(NSString *path,NSString *owner) {
    if(!path) return nil;
    struct stat st;
    if(lstat(path.fileSystemRepresentation,&st)!=0) return errno==ENOENT?@{}:nil;
    if(!S_ISREG(st.st_mode) || st.st_uid!=geteuid() || st.st_size>65536) return nil;
    NSData *raw=[NSData dataWithContentsOfFile:path];
    NSDictionary *items=raw?[NSJSONSerialization JSONObjectWithData:raw options:0 error:NULL]:nil;
    if(![items isKindOfClass:NSDictionary.class] || items.count>128) return nil;
    for(NSString *key in items)
        if(!MPAccount(key) || [key isEqual:owner] || !MPAlias(items[key])) return nil;
    return items;
}
static BOOL MPWriteBook(NSString *path,NSString *owner,NSDictionary *old,NSDictionary *next) {
    if(!path || !old || !next || next.count>128) return NO;
    NSString *dir=path.stringByDeletingLastPathComponent;
    if(![NSFileManager.defaultManager createDirectoryAtPath:dir withIntermediateDirectories:YES
        attributes:@{NSFilePosixPermissions:@0700} error:NULL]) return NO;
    struct stat st;
    if(lstat(dir.fileSystemRepresentation,&st) || !S_ISDIR(st.st_mode) ||
        st.st_uid!=geteuid() || (st.st_mode&0077) || ![MPReadBook(path,owner) isEqual:old]) return NO;
    NSData *bytes=[NSJSONSerialization dataWithJSONObject:next options:NSJSONWritingSortedKeys error:NULL];
    return bytes && [bytes writeToFile:path options:NSDataWritingAtomic error:NULL];
}

// Recepción de P2PSessionRequest_t en la biblioteca de Steam incluida en macOS.
// ABI de CCallbackBase para x86_64. Steam ejecuta el callback, el menú consume
// las peticiones y decide si permite el transporte. No ejecutamos RunCallbacks.
typedef struct MPListener MPListener;
typedef struct {
    void (*run)(MPListener *,const void *);
    void (*result)(MPListener *,const void *,bool,uint64_t);
    int (*size)(MPListener *);
} MPListenerMethods;
struct MPListener { const MPListenerMethods *methods; uint8_t flags; int number; };
_Static_assert(sizeof(MPListener)==16 && offsetof(MPListener,number)==12,"Steam callback ABI");
static pthread_mutex_t mpRequestsLock=PTHREAD_MUTEX_INITIALIZER;
static uint64_t mpRequests[16];
static unsigned mpPending;
static void MPOnRequest(MPListener *cb,const void *payload) {
    (void)cb; if(!payload) return;
    pthread_mutex_lock(&mpRequestsLock);
    if(mpPending<16) memcpy(mpRequests+mpPending++,payload,8);
    pthread_mutex_unlock(&mpRequestsLock);
}
static void MPOnResult(MPListener *cb,const void *payload,bool failed,uint64_t call) {
    (void)call; if(!failed) MPOnRequest(cb,payload);
}
static int MPRequestSize(MPListener *cb) { (void)cb; return 8; }
static unsigned MPDrainRequests(uint64_t *ids) {
    pthread_mutex_lock(&mpRequestsLock);
    unsigned count=mpPending;
    if(ids) memcpy(ids,mpRequests,count*8);
    mpPending=0;
    pthread_mutex_unlock(&mpRequestsLock);
    return count;
}
static const MPListenerMethods mpMethods={MPOnRequest,MPOnResult,MPRequestSize};
static MPListener mpListener={&mpMethods,0,1202};
typedef struct {
    MPSteam net;
    void *friends;
    int (*relationship)(void *,uint64_t);
    const char *(*name)(void *,uint64_t);
    void (*remove)(MPListener *);
} MPReceiver;
static void MPUnlisten(MPReceiver *r) {
    if(r->remove) r->remove(&mpListener);
    *r=(MPReceiver){0};
    MPDrainRequests(NULL);
}
static BOOL MPListenInvites(MPReceiver *r,uint64_t owner) {
    NSString *path=[NSBundle.mainBundle.executablePath.stringByDeletingLastPathComponent
                    stringByAppendingPathComponent:@"libsteam_api.dylib"];
    void *handle=dlopen(path.fileSystemRepresentation,RTLD_NOLOAD|RTLD_LOCAL|RTLD_LAZY);
    if(!handle) return NO;
    void (*add)(MPListener *,int)=dlsym(handle,"SteamAPI_RegisterCallback");
    void (*remove)(MPListener *)=dlsym(handle,"SteamAPI_UnregisterCallback");
    void *(*friends)(void)=dlsym(handle,"SteamAPI_SteamFriends_v017");
    BOOL ok=add && remove && MPSteamLoad(&r->net,handle,true) && owner==r->net.user;
    if(ok) {
        r->friends=friends?friends():NULL;
        r->relationship=dlsym(handle,"SteamAPI_ISteamFriends_GetFriendRelationship");
        r->name=dlsym(handle,"SteamAPI_ISteamFriends_GetFriendPersonaName");
        r->remove=remove;
        MPDrainRequests(NULL);
        add(&mpListener,1202);
    }
    dlclose(handle);
    return ok;
}

// Canal separado de la sesión. El remitente lo proporciona Steam.
enum { MPInviteChannel=0x464d, MPInviteMagic=0x31494d46 };
typedef struct {
    uint32_t magic,mode,map,reserved;
    uint64_t recipient,token,expires;
} MPInvitation;
_Static_assert(sizeof(MPInvitation)==40,"FMI1");
static BOOL MPValidOffer(MPInvitation m,uint64_t owner,uint64_t now) {
    return m.magic==MPInviteMagic && (m.mode==1 || m.mode==2) && m.map>=1 && m.map<=14 &&
        !(m.reserved&1) && MPOptionsValid(m.map,m.reserved>>1) && m.recipient==owner && m.token && m.expires>now && m.expires-now<=60000;
}
enum { InboxTab=100, FriendsTab, DirectTab, AddContact, ConfirmContact, ForgetContact,
       PrevFriends, NextFriends, EditAlias, EditID, PickFriend=120, RemoveFriend=130 };

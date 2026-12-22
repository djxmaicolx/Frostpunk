#pragma once
#import "PlayScene.h"

/* Los índices nuevos se agregan en el menú, sin sustituir el contenedor inicial.
 * Liquid mantiene cuatro segmentos por punto de montaje hasta salir del juego. */
static NSDictionary *MEPlaySpec(NSDictionary *ticket) {
    NSArray *rows=[NSJSONSerialization JSONObjectWithData:[@ME_PLAYS dataUsingEncoding:NSUTF8StringEncoding]
                                                 options:0 error:NULL];
    NSNumber *slot=ticket[@"slot"];
    if(![slot isKindOfClass:NSNumber.class] || slot.unsignedIntegerValue>=rows.count) return nil;
    return rows[slot.unsignedIntegerValue];
}

static bool MEInstallPlay(MELiquid *api,NSDictionary *ticket,NSMutableIndexSet *mounted) {
    NSDictionary *s=MEPlaySpec(ticket);
    if(!s || !MECanRequestPlay(api,[s[@"scenario"] UTF8String],[s[@"city"] UTF8String],[s[@"route"] UTF8String])) {
        fprintf(stderr,"[FFME] PLAY_BLOCKED menu=%d dlc=%d\n",MEPlayMenu(api),MEHasAutumn(api));
        return false;
    }
    const FFModHostV1 *h=api->host;
    void *vfs=h->resolve("_ZN10FileSystem7VirtualE",0x102f92930);
    uintptr_t (*get)(void *,const char *)=h->resolve(
        "_ZNK10FileSystem17FileSystemVirtual13GetMountPointEPKc",0x101288466);
    bool (*add)(void *,const char *,const unsigned short *,unsigned,unsigned,unsigned)=h->resolve(
        "_ZN10FileSystem17FileSystemVirtual18MountContainerFileEPKcPKt10eContainerjj",0x101288054);
    const char *path=getenv("FF_ORIGINAL_CONSOLE_DIRECTORY");
    NSDictionary *hashes=ticket[@"hashes"];
    if(!path || !vfs || !get || !add || ![hashes isKindOfClass:NSDictionary.class] || hashes.count!=6) {
        fprintf(stderr,"[FFME] PLAY_API_UNAVAILABLE\n");
        return false;
    }
    NSUInteger slot=[ticket[@"slot"] unsignedIntegerValue];
    NSString *base=[@(path) stringByAppendingPathComponent:[NSString stringWithFormat:@"Editor/Play%lu",(unsigned long)slot]];
    const char *names[]={"textures","templates","scenes"};
    unsigned short paths[3][1024]={{0}};
    uintptr_t mounts[3]={0};
    unsigned containers[3]={0},counts[3]={0};
    for(int i=0;i<3;i++) {
        NSString *stem=i==0?@"textures-s3":@(names[i]);
        for(NSString *ext in @[@"dat",@"idx"]) {
            NSString *file=[stem stringByAppendingPathExtension:ext];
            NSString *full=[base stringByAppendingPathComponent:file];
            NSString *digest=hashes[file];
            NSDictionary *attrs=[NSFileManager.defaultManager attributesOfItemAtPath:full error:NULL];
            if(full.length>=1024 || ![full.stringByResolvingSymlinksInPath isEqual:full] ||
               ![attrs.fileType isEqual:NSFileTypeRegular] || attrs.fileSize>144*1024*1024 ||
               ![digest isKindOfClass:NSString.class] || digest.length!=64 ||
               !MEFile(full,144*1024*1024,digest.UTF8String,NULL)) {
                fprintf(stderr,"[FFME] PLAY_FILE_REJECTED %s\n",file.UTF8String);
                return false;
            }
            if([ext isEqual:@"dat"]) [full getCharacters:paths[i] range:NSMakeRange(0,full.length)];
        }
        uintptr_t m=mounts[i]=get(vfs,names[i]);
        if(!FFMenuType(MERead,api,m,h->slide,0x101938240,0x1019382a0) ||
           !MERead(api,m+0x268,&counts[i],4) || counts[i]<1 || counts[i]>4 ||
           !MERead(api,m+0x14,&containers[i],4) || (counts[i]==4 && ![mounted containsIndex:slot])) {
            fprintf(stderr,"[FFME] PLAY_MOUNT_PROFILE %s count=%u\n",names[i],counts[i]);
            return false;
        }
        for(unsigned j=0;j<counts[i];j++) {
            unsigned kind=0,seed=0;
            if(!MERead(api,m+0x14+4*j,&kind,4) || kind!=containers[i] ||
               !MERead(api,m+0x98+0x78*j,&seed,4) || seed!=0x5bd1e995) {
                fprintf(stderr,"[FFME] PLAY_MOUNT_KIND %s %u %u %x\n",names[i],containers[i],kind,seed);
                return false;
            }
        }
    }
    if(![mounted containsIndex:slot]) {
        for(int i=0;i<3;i++) {
            unsigned n=0;
            if(!add(vfs,names[i],paths[i],containers[i],0x5bd1e995,0) ||
               mounts[i]!=get(vfs,names[i]) || !MERead(api,mounts[i]+0x268,&n,4) || n!=counts[i]+1) {
                fprintf(stderr,"[FFME] PLAY_MOUNT_FAILED %s %u to %u\n",names[i],counts[i],n);
                return false;
            }
            fprintf(stderr,"[FFME] PLAY_MOUNTED %s count=%u\n",names[i],n);
        }
        [mounted addIndex:slot];
    }
    return MERequestPlay(api,[s[@"scenario"] UTF8String],[s[@"city"] UTF8String],[s[@"route"] UTF8String]);
}

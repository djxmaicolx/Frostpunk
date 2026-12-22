#pragma once
/* Los modelos, plantillas y escenas viajan en la sesión ordinaria. Solo
 * las texturas de nieve requieren un segmento adicional de solo lectura. */
static bool MEInstallSnow(MELiquid *a) {
    if(!MEIsIdle(a,ME_MAIN) || !MERequestsDone(a) || a->host->guard(YES)) return false;
    const FFModHostV1 *h=a->host;
    void *vfs=h->resolve("_ZN10FileSystem7VirtualE",0x102f92930);
    uintptr_t (*get)(void *,const char *)=h->resolve(
        "_ZNK10FileSystem17FileSystemVirtual13GetMountPointEPKc",0x101288466);
    bool (*add)(void *,const char *,const unsigned short *,unsigned,unsigned,unsigned)=h->resolve(
        "_ZN10FileSystem17FileSystemVirtual18MountContainerFileEPKcPKt10eContainerjj",0x101288054);
    if(!get || !add || !vfs) return false;
    NSString *path=@ME_BANK;
    if(!path.isAbsolutePath) {
        const char *run=getenv("FF_ORIGINAL_CONSOLE_DIRECTORY");
        if(!run || ![path isEqual:@"Mods/FrostMapEditor/Local/Story/textures-s3.dat"]) return false;
        NSString *fw=@(run);
        for(unsigned i=0;i<5;i++) fw=fw.stringByDeletingLastPathComponent;
        if(![fw.lastPathComponent isEqual:@"FrostFramework"]) return false;
        path=[fw stringByAppendingPathComponent:path];
    }
    if(path.length>=1024 || ![path hasSuffix:@"/Story/textures-s3.dat"] ||
       ![path.stringByResolvingSymlinksInPath isEqual:path] ||
       !MEFile(path,264276862,ME_BANK_DAT,NULL) ||
       !MEFile([path.stringByDeletingPathExtension stringByAppendingPathExtension:@"idx"],4096,ME_BANK_IDX,NULL))
        return false;
    uintptr_t m=get(vfs,"textures");
    unsigned count=0,kind=0,updated=0;
    if(!FFMenuType(MERead,a,m,h->slide,0x101938240,0x1019382a0) ||
       !MERead(a,m+0x268,&count,4) || count<1 || count>=4 || !MERead(a,m+0x14,&kind,4)) return false;
    for(unsigned i=0;i<count;i++) {
        unsigned segment,seed;
        if(!MERead(a,m+0x14+4*i,&segment,4) || segment!=kind ||
           !MERead(a,m+0x98+0x78*i,&seed,4) || seed!=0x5bd1e995) return false;
    }
    unsigned short file[1024]={0};
    [path getCharacters:file range:NSMakeRange(0,path.length)];
    return add(vfs,"textures",file,kind,0x5bd1e995,0) && m==get(vfs,"textures") &&
        MERead(a,m+0x268,&updated,4) && updated==count+1;
}

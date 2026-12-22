#pragma once
#import <CommonCrypto/CommonDigest.h>
#import <Metal/Metal.h>
#include "Liquid.h"

/* SnowPro, Mac 1.6.1. Solo las texturas privadas de project_publish.
 * No modificar la plantilla, el grafo de entidades ni la textura de campaña.
 * Las referencias del motor se vuelven a resolver en cada revisión. */
typedef struct {
    uintptr_t manager, entity, tpl, context, high, low, device, queue;
    unsigned lowSide;
} MEHeightTarget;

static bool MEHeightError(const char *step) {
    fprintf(stderr,"[FFME] HEIGHT_BLOCKED %s\n",step);
    return false;
}

static bool MEHeightPixels(NSData *data,NSUInteger side) {
    if(data.length!=side*side*2) return false;
    const uint8_t *bytes=data.bytes;
    /* Los half de la altura tienen magnitud <= 1. Esto excluye NaN e infinito. */
    for(NSUInteger i=0;i<side*side;i++) {
        uint16_t bits;
        memcpy(&bits,bytes+2*i,2);
        if((bits&0x7fff)>0x3c00) return false;
    }
    return true;
}

static bool MEHeightName(MELiquid *api,uintptr_t field,const char *expected) {
    char name[96];
    uintptr_t ptr=0;
    size_t n=strlen(expected)+1;
    return n<=sizeof name && MERead(api,field,&ptr,8) && MERead(api,ptr,name,n) &&
        !strncasecmp(name,expected,n);
}

/* TerrainTemplate::SetupTextureRenderingResources (0x100e04080) carga .hm
 * y, si existe, .hm_LOW. TerrainEntityRenderingContext::Recreate (0x100ca6bb0)
 * enlaza ambas desde ResourceTexture +0x30. Comprobar las dos rutas. */
static bool MEHeightTexture(MELiquid *api,MEHeightTarget *target,const char *stem,bool low) {
    uintptr_t resource=0,rd=0,bound=0,texture=0,isa=0;
    uint32_t size[2]={0},format=0,status=0;
    uint8_t flags=0;
    uint32_t side=low?target->lowSide:4096;
    intptr_t slide=api->host->slide;
    char name[96];
    snprintf(name,sizeof name,"%s.hm%s.dds",stem,low?"_LOW":"");
    if(!MEHeightName(api,target->tpl+(low?0x190:0x140),name) ||
       !MERead(api,target->tpl+(low?0x210:0x1c0),&resource,8) ||
       resource>UINTPTR_MAX-0x38 ||
       !FFMenuType(MERead,api,resource,slide,0x101915910,0x101915968) ||
       !MEHeightName(api,resource+8,name) ||
       !MERead(api,resource+0x14,&status,4) || status!=2 ||
       !MERead(api,resource+0x29,&flags,1) || (flags&0x20) ||
       !MERead(api,resource+0x30,&rd,8) || rd>UINTPTR_MAX-0x40 ||
       !MERead(api,target->context+(low?0x718:0x6c8),&bound,8) || rd!=bound ||
       !FFMenuType(MERead,api,rd,slide,0x101937900,0x101937970) ||
       !MERead(api,rd+0xc,size,8) || size[0]!=side || size[1]!=side ||
       !MERead(api,rd+0x28,&format,4) || format!=0x6f ||
       !MERead(api,rd+0x30,&texture,8) || !MERead(api,texture,&isa,8) || !isa) return false;
    if(low) target->low=texture;
    else target->high=texture;
    return true;
}

static bool MEHeightLookup(MELiquid *api,const char *route,const uint8_t *guid,
                           const char *stem,MEHeightTarget *target) {
    if(!MEIsIdle(api,ME_NONE) || !MEIsLoaded(api,route)) return MEHeightError("STATE");
    const FFModHostV1 *h=api->host;
    uintptr_t (*find)(uintptr_t,const void *)=h->resolve(
        "_ZNK17EntityManagerBase16FindEntityByNameERK10NameString",0x101017e70);
    if(!find || !MESlot(api,0x102dcb5f0,&target->manager) ||
       target->manager>UINTPTR_MAX-0x2388 ||
       !FFMenuType(MERead,api,target->manager,h->slide,0x101901e70,0x101901ec0))
        return MEHeightError("MANAGER");
    uintptr_t name=0;
    api->name(&name,"SNOW_TERRAIN");
    if(!name) return MEHeightError("NAME");
    target->entity=find(target->manager,&name);
    api->releaseName(&name);
    if(target->entity>UINTPTR_MAX-0x188 ||
       !FFMenuType(MERead,api,target->entity,h->slide,0x10192c360,0x10192c5a0) ||
       !MERead(api,target->entity+0x28,&target->tpl,8) || target->tpl>UINTPTR_MAX-0x420 ||
       !FFMenuType(MERead,api,target->tpl,h->slide,0x1019052b8,0x1019054b8) ||
       !MERead(api,target->entity+0x180,&target->context,8) || target->context>UINTPTR_MAX-0x758 ||
       !FFMenuType(MERead,api,target->context,h->slide,0x1018f8968,0x1018f89f0))
        return MEHeightError("ENTITY");
    uint8_t actual[16],low=0;
    char path[96];
    snprintf(path,sizeof path,"templates/%s",stem);
    if(!MERead(api,target->tpl+0x45,actual,sizeof actual) || memcmp(actual,guid,sizeof actual) ||
       !MEHeightName(api,target->tpl+0x20,path) ||
       !MERead(api,target->tpl+0x3b8,&low,1) || low>1)
        return MEHeightError("PRIVATE_TEMPLATE");
    target->lowSide=!strncmp(route,"CityMaps/ME_5c086a66_",21)?4096:1024;
    if(!MEHeightTexture(api,target,stem,false)) return MEHeightError("HIGH");
    if(low && !MEHeightTexture(api,target,stem,true)) return MEHeightError("LOW");
    uintptr_t isa=0;
    if(!MESlot(api,0x102f928d8,&target->device) || !MERead(api,target->device,&isa,8) || !isa ||
       !MESlot(api,0x102f928e0,&target->queue) || !MERead(api,target->queue,&isa,8) || !isa)
        return MEHeightError("METAL");
    return true;
}

static bool MEHeightFormat(id<MTLTexture> tex,id<MTLDevice> device,NSUInteger side) {
    return tex.device==device && tex.textureType==MTLTextureType2D &&
        tex.pixelFormat==MTLPixelFormatR16Float && tex.width==side && tex.height==side &&
        tex.mipmapLevelCount==1 && tex.arrayLength==1 && tex.sampleCount==1 && tex.depth==1;
}

/* Como TextureMetal::LoadResourceTextureDataEx (0x101241550), usar la cola
 * del motor. Enviar ambos niveles en un solo comando y no esperar al render
 * desde el hilo principal. true indica que se ha encolado la operación. */
static bool MEApplyHeights(MELiquid *api,const char *route,const char *terrainGuid,
                           const char *stem,NSData *high,NSData *low) {
    static const char prefix[]="graphics/ff_terrain_";
    if(!api || !api->host || !NSThread.isMainThread || !route || !terrainGuid || !stem ||
       strncmp(stem,prefix,sizeof prefix-1) || strlen(stem)!=sizeof prefix-1+20 ||
       strspn(stem+sizeof prefix-1,"0123456789abcdef")!=20 || strlen(terrainGuid)!=32)
        return MEHeightError("PROFILE");
    uint8_t guid[CC_SHA256_DIGEST_LENGTH];
    char hex[33];
    CC_SHA256(stem,(CC_LONG)strlen(stem),guid);
    for(unsigned i=0;i<16;i++) snprintf(hex+2*i,3,"%02x",guid[i]);
    if(strcmp(hex,terrainGuid) || !MEHeightPixels(high,4096) || !MEHeightPixels(low,1024))
        return MEHeightError("DATA");
    MEHeightTarget t={0},again={0};
    if(!MEHeightLookup(api,route,guid,stem,&t)) return false;
    id<MTLDevice> device=(__bridge id<MTLDevice>)(void *)t.device;
    id<MTLCommandQueue> queue=(__bridge id<MTLCommandQueue>)(void *)t.queue;
    id<MTLTexture> hm=(__bridge id<MTLTexture>)(void *)t.high;
    id<MTLTexture> small=(__bridge id<MTLTexture>)(void *)t.low;
    if(queue.device!=device || !MEHeightFormat(hm,device,4096) ||
       (small && !MEHeightFormat(small,device,t.lowSide))) return MEHeightError("FORMAT");
    id<MTLBuffer> buffer=[device newBufferWithLength:high.length+(small?low.length:0)
                                            options:MTLResourceStorageModeShared];
    if(!buffer.contents) return MEHeightError("BUFFER");
    memcpy(buffer.contents,high.bytes,high.length);
    if(small) memcpy((uint8_t *)buffer.contents+high.length,low.bytes,low.length);
    if(!MEHeightLookup(api,route,guid,stem,&again) || memcmp(&t,&again,sizeof t))
        return MEHeightError("CHANGED");
    id<MTLCommandBuffer> command=[queue commandBuffer];
    id<MTLBlitCommandEncoder> blit=[command blitCommandEncoder];
    if(!blit) return MEHeightError("BLIT");
    [blit copyFromBuffer:buffer sourceOffset:0 sourceBytesPerRow:8192 sourceBytesPerImage:high.length
              sourceSize:MTLSizeMake(4096,4096,1) toTexture:hm destinationSlice:0 destinationLevel:0
       destinationOrigin:MTLOriginMake(0,0,0)];
    if(small) [blit copyFromBuffer:buffer sourceOffset:(t.lowSide==4096?0:high.length)
              sourceBytesPerRow:2*t.lowSide sourceBytesPerImage:(t.lowSide==4096?high.length:low.length)
              sourceSize:MTLSizeMake(t.lowSide,t.lowSide,1) toTexture:small
              destinationSlice:0 destinationLevel:0 destinationOrigin:MTLOriginMake(0,0,0)];
    [blit endEncoding];
    [command addCompletedHandler:^(id<MTLCommandBuffer> completed) {
        fprintf(stderr,"[FFME] HEIGHT_%s\n",
                completed.status==MTLCommandBufferStatusCompleted?"UPDATED":"GPU_ERROR");
    }];
    [command commit];
    return true;
}

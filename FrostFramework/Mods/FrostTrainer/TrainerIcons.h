#pragma once
#import <Cocoa/Cocoa.h>
#include <CommonCrypto/CommonDigest.h>
#include <dlfcn.h>
#include <zlib.h>
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>

/* Perfil de Frostpunk 1.6.1 macOS. El índice contiene filas de 29 bytes
 * sin alinear y desplazamientos de 64 bits. Solo se lee la entrada prevista. */
static uint64_t FFIconWord(const uint8_t *p,size_t size)
{
    uint64_t word=0;
    memcpy(&word,p,size);
    return word;
}

static NSData *FFIconRead(NSString *path,uint64_t offset,size_t size)
{
    if (!path.length) return nil;
    int fd=open(path.fileSystemRepresentation,O_RDONLY|O_CLOEXEC|O_NOFOLLOW|O_NONBLOCK);
    if (fd<0) return nil;
    struct stat st;
    NSMutableData *data=nil;
    if (!fstat(fd,&st) && S_ISREG(st.st_mode) && st.st_size>0) {
        uint64_t length=(uint64_t)st.st_size;
        if (!size && length<=2*1024*1024) size=(size_t)length;
        if (size && offset<=length && size<=length-offset) {
            data=[NSMutableData dataWithLength:size];
            if (pread(fd,data.mutableBytes,size,(off_t)offset)!=(ssize_t)size) data=nil;
        }
    }
    close(fd);
    return data;
}

static NSData *FFTrainerInflate(NSData *packed,unsigned expanded,bool legacy)
{
    /* Igual que SelectorAssets.h, el bloque conocido no lleva fin de gzip.
     * Z_BUF_ERROR solo es válido con la huella y ambos tamaños exactos. */
    void *lib=dlopen("/usr/lib/libz.1.dylib",RTLD_LOCAL|RTLD_LAZY);
    if (!lib) return nil;
    int (*start)(z_streamp,int,const char *,int)=dlsym(lib,"inflateInit2_");
    int (*decode)(z_streamp,int)=dlsym(lib,"inflate");
    int (*finish)(z_streamp)=dlsym(lib,"inflateEnd");
    NSMutableData *data=[NSMutableData dataWithLength:expanded];
    z_stream z={0};
    z.next_in=(Bytef *)packed.bytes; z.avail_in=(uInt)packed.length;
    z.next_out=data.mutableBytes; z.avail_out=(uInt)data.length;
    int status=Z_DATA_ERROR;
    if (start && decode && finish && start(&z,31,ZLIB_VERSION,sizeof z)==Z_OK) {
        status=decode(&z,Z_FINISH);
        finish(&z);
    }
    dlclose(lib);
    if ((status!=Z_STREAM_END && !(legacy && status==Z_BUF_ERROR)) || z.total_in!=packed.length ||
        z.total_out!=data.length) return nil;
    return data;
}

static NSData *FFIconArchive(NSString *root,uint32_t key,unsigned compressed,unsigned expanded,NSString *sha)
{
    NSString *base=[root stringByAppendingPathComponent:@"textures-s3"];
    NSData *index=FFIconRead([base stringByAppendingPathExtension:@"idx"],0,0);
    const uint8_t *bytes=index.bytes,*row=NULL;
    if (index.length<11 || memcmp(bytes,"\0\2\1",3) || (index.length-11)%29 ||
        FFIconWord(bytes+3,8)!=(index.length-11)/29) return nil;
    for (size_t pos=11;pos<index.length;pos+=29) {
        if (FFIconWord(bytes+pos,4)!=key) continue;
        if (row) return nil;
        row=bytes+pos;
    }
    if (!row || row[28]!=1 || FFIconWord(row+4,8)!=compressed || FFIconWord(row+12,8)!=expanded) return nil;
    NSData *packed=FFIconRead([base stringByAppendingPathExtension:@"dat"],FFIconWord(row+20,8),compressed);
    if (!packed) return nil;
    uint8_t hash[CC_SHA256_DIGEST_LENGTH];
    char digest[65];
    CC_SHA256(packed.bytes,(CC_LONG)packed.length,hash);
    for (unsigned i=0;i<32;i++) snprintf(digest+2*i,3,"%02x",hash[i]);
    if (![sha isEqualToString:@(digest)]) return nil;
    return FFTrainerInflate(packed,expanded,true);
}

/* Resources_Icos es blanco puro. Se conserva el alfa BC3 de cada celda
 * invertido para CGImageMask y se aplica el dorado en AppKit. Filas de arriba hacia abajo. */
static void FFIconBlock(const uint8_t *block,uint8_t *out,unsigned stride)
{
    unsigned a[8]={block[0],block[1],0,0,0,0,0,255};
    unsigned n=a[0]>a[1]?7:5;
    for (unsigned i=1;i<n;i++) a[1+i]=((n-i)*a[0]+i*a[1])/n;
    uint64_t bits=FFIconWord(block+2,6);
    for (unsigned y=0;y<4;y++) for (unsigned x=0;x<4;x++) {
        out[y*stride+x]=(uint8_t)(255-a[bits&7]);
        bits>>=3;
    }
}

static id FFMask(NSData *data,unsigned x,unsigned y,unsigned w,unsigned h)
{
    const uint8_t *header=data.bytes;
    if (data.length<144 || memcmp(header+8,"DXT5",4)) return nil;
    unsigned width=(unsigned)FFIconWord(header,4),height=(unsigned)FFIconWord(header+4,4);
    unsigned levels=(unsigned)FFIconWord(header+12,4);
    if (!levels || levels>12 || width>2048 || height>2048 || x+w>width || y+h>height ||
        ((x|y|w|h|width|height)&3) || data.length<144+width*height) return nil;
    const uint8_t *level=header+16+(levels-1)*8;
    if (FFIconWord(level,2)!=width || FFIconWord(level+2,2)!=height || FFIconWord(level+4,4)!=width*height) return nil;
    const uint8_t *raw=header+data.length-width*height;
    NSMutableData *alpha=[NSMutableData dataWithLength:w*h];
    uint8_t *pixels=alpha.mutableBytes;
    for (unsigned j=0;j<h;j+=4) for (unsigned i=0;i<w;i+=4)
        FFIconBlock(raw+(y+j)*width+(x+i)*4,pixels+j*w+i,w);
    CGDataProviderRef source=CGDataProviderCreateWithCFData((__bridge CFDataRef)alpha);
    if (!source) return nil;
    CGImageRef mask=CGImageMaskCreate(w,h,8,8,w,source,NULL,true);
    CGDataProviderRelease(source);
    return CFBridgingRelease(mask);
}
static NSArray *FFResourceMasks(NSString *root)
{
    NSData *data=FFIconArchive(root,0xa26ce979,35552,349696,@"42fcd4b48c8bbf8bb628c1fc18bfd5a77e78d3b0d97c2e1d001bf5b03e798b90");
    static const uint8_t cells[]={6,5,0,1,8,2,7,10,11,14,15};
    _Static_assert(sizeof cells==FFResourceCount,"resource icon count");
    NSMutableArray *masks=[NSMutableArray arrayWithCapacity:FFResourceCount];
    for (unsigned i=0;i<FFResourceCount;i++) {
        id icon=FFMask(data,(cells[i]%4)*128,(cells[i]/4)*128,128,128);
        if (!icon) return nil;
        [masks addObject:icon];
    }
    return [masks copy];
}
enum { FFHammerMask, FFRingMask, FFRiseMask, FFLightMask, FFPickMask };
static NSArray *FFHudMasks(NSString *root)
{
    NSData *buttons=FFIconArchive(root,0x263e9742,146618,2796384,@"902246c22a37d34f2fd360320db1f1d4730184e531cf233544fa2d63caac8b7c");
    NSData *icons=FFIconArchive(root,0x8f231c35,538362,5592576,@"c16edffdecaa4385933f4d284b8e892e5748077b5a2afe49edfa98eee1ac5297");
    if (!buttons || !icons) return nil;
    id images[]={FFMask(buttons,768,768,256,256),FFMask(buttons,768,512,256,256),
        FFMask(icons,256,1664,128,128),
        FFMask(icons,0,1920,128,128),FFMask(icons,128,1536,128,128)};
    for (unsigned i=0;i<5;i++) if (!images[i]) return nil;
    return [NSArray arrayWithObjects:images count:5];
}
static void FFTintMask(id mask,NSRect rect,NSColor *color)
{
    CGContextRef ctx=NSGraphicsContext.currentContext.CGContext;
    CGContextSaveGState(ctx);
    CGContextSetInterpolationQuality(ctx,kCGInterpolationHigh);
    CGContextClipToMask(ctx,rect,(__bridge CGImageRef)mask);
    [color setFill]; NSRectFillUsingOperation(rect,NSCompositingOperationSourceOver);
    CGContextRestoreGState(ctx);
}

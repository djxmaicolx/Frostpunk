#pragma once
#include <zlib.h>
#include <CommonCrypto/CommonDigest.h>
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>

/* Perfil de textures-s3 de macOS. Solo lectura, un nivel BC3 o BGRA sin mipmaps.
 * El hilo auxiliar produce RGBA premultiplicado sin crear vistas ni tocar el motor. */
typedef struct { uint32_t id,w,h; unsigned x,y,cols,rows,step; uint8_t digest[32]; } MPTexture;
static const MPTexture menuTextures[]={
    {0x27518d82,4096,2048,0,0,1,1,2,{234,16,225,204,106,235,90,218,166,63,80,208,233,252,45,236,33,54,148,172,142,96,167,218,82,115,45,27,224,230,111,17}},
    {0xf05d7876,4096,2048,0,0,1,1,2,{119,58,45,221,106,144,141,187,218,17,215,80,194,254,169,192,170,107,27,94,210,209,216,237,110,130,202,90,73,111,149,160}},
    {0x2b410d20,4096,2048,0,0,1,1,2,{183,150,103,36,44,97,32,66,29,218,229,168,148,193,32,164,61,0,40,157,59,31,6,30,21,4,33,45,57,140,236,169}},
    {0x91aa471c,1024,52,0,0,1,1,1,{115,144,5,76,131,240,167,14,101,121,212,141,239,78,229,213,244,7,66,204,181,254,8,241,183,195,17,229,68,112,147,229}},
    {0xaf4f4e62,2048,4096,1,18,2,32,1,{40,119,162,34,153,51,89,71,197,180,160,238,199,42,154,97,127,204,112,202,220,124,103,195,54,168,83,105,128,237,175,79}},
    {0xab8400db,2048,1024,5,6,16,8,1,{84,38,63,125,160,180,73,111,50,10,7,90,61,245,156,63,191,193,233,204,114,215,137,109,64,205,200,248,37,59,196,183}},
    {0xab8400db,2048,1024,10,22,16,32,1,{84,38,63,125,160,180,73,111,50,10,7,90,61,245,156,63,191,193,233,204,114,215,137,109,64,205,200,248,37,59,196,183}},
    {0xb82d5f1d,720,52,0,0,1,1,1,{11,23,97,188,199,115,189,203,44,12,89,120,84,245,44,127,118,69,191,55,27,20,205,165,240,238,175,165,1,162,222,236}}
};
static const MPTexture storyTextures[]={
    {0x34853e3d,1920,1080,0,0,1,1,2,{246,46,18,178,76,184,185,145,73,169,129,94,104,197,162,182,40,130,209,231,96,243,147,223,0,166,180,227,151,3,62,172}},
    {0xaf54bae3,3642,2048,0,0,1,1,4,{32,89,175,252,72,209,204,92,15,82,139,170,111,196,252,17,8,127,228,23,18,181,19,9,8,5,51,151,127,86,215,195}},
    {0x110a58ea,3642,2048,0,0,1,1,4,{7,236,154,8,251,202,139,190,118,169,206,84,1,39,237,221,42,169,131,155,198,82,8,168,138,187,231,98,231,212,69,219}},
    {0x272c9697,3642,2049,0,0,1,1,4,{175,242,238,216,50,10,204,143,28,188,253,214,106,207,169,248,238,182,161,157,234,191,107,74,189,17,190,54,228,75,1,184}},
    {0x251f9d26,1920,1080,0,0,1,1,2,{22,78,131,152,138,200,60,71,134,65,142,117,35,192,169,172,59,84,125,166,81,129,47,80,226,247,87,77,77,249,122,32}},
    {0xf55b20b6,1920,1080,0,0,1,1,2,{110,146,133,166,243,13,35,115,109,23,126,53,139,238,151,184,41,143,101,172,223,125,52,97,13,13,163,219,233,33,30,113}},
    {0xf6a3804f,3642,2048,0,0,1,1,4,{225,112,151,90,159,114,164,210,82,74,117,246,225,24,183,134,192,132,211,184,228,192,141,169,25,128,16,172,200,49,141,231}},
    {0xd958ce74,3642,2048,0,0,1,1,4,{144,64,20,85,111,236,92,8,254,122,250,181,47,33,217,182,231,133,119,42,98,111,195,14,189,93,5,25,121,48,163,253}},
    {0x74250831,3642,2048,0,0,1,1,4,{244,252,51,55,66,55,130,53,169,186,61,63,184,47,95,199,53,92,38,102,94,113,158,88,202,190,16,58,80,58,187,8}},
    {0x527a5ffd,3642,2048,0,0,1,1,4,{224,85,190,76,16,143,88,78,79,84,35,65,178,114,80,2,122,55,87,200,238,97,163,191,83,163,216,108,207,56,217,129}}
};
static uint64_t MPWord(const uint8_t *p,size_t n) {
    uint64_t v=0; memcpy(&v,p,n); return v;
}
static void MPDecodeBlock(const uint8_t *p,uint8_t *dst,unsigned pitch,unsigned step) {
    unsigned a[8]={p[0],p[1]},c[4][3];
    uint64_t alphas=MPWord(p+2,6);
    uint32_t colors=(uint32_t)MPWord(p+12,4);
    unsigned n=a[0]>a[1]?7:5;
    a[6]=0; a[7]=255;
    for(unsigned i=1;i<n;i++) a[1+i]=((n-i)*a[0]+i*a[1])/n;
    for(unsigned i=0;i<2;i++) {
        unsigned v=(unsigned)MPWord(p+8+2*i,2);
        c[i][0]=(v>>11)*255/31; c[i][1]=((v>>5)&63)*255/63; c[i][2]=(v&31)*255/31;
    }
    for(unsigned j=0;j<3;j++) {
        c[2][j]=(2*c[0][j]+c[1][j])/3; c[3][j]=(c[0][j]+2*c[1][j])/3;
    }
    for(unsigned y=0;y<4;y+=step) for(unsigned x=0;x<4;x+=step) {
        unsigned sums[4]={0};
        for(unsigned v=0;v<step;v++) for(unsigned u=0;u<step;u++) {
            unsigned k=(y+v)*4+x+u,alpha=a[(alphas>>(3*k))&7],ci=(colors>>(2*k))&3;
            sums[3]+=alpha;
            for(unsigned j=0;j<3;j++) sums[j]+=alpha*c[ci][j];
        }
        uint8_t *pixel=dst+pitch*(y/step)+4*(x/step);
        pixel[3]=sums[3]/(step*step);
        for(unsigned j=0;j<3;j++) pixel[j]=sums[j]/(255*step*step);
    }
}
static NSData *MPDecodeTile(const uint8_t *raw,MPTexture t) {
    unsigned w=t.w/t.cols,h=t.h/t.rows,pitch=w/t.step*4;
    if(w%4 || h%4 || t.x>=t.cols || t.y>=t.rows) return nil;
    NSMutableData *out=[NSMutableData dataWithLength:pitch*(h/t.step)];
    uint8_t *dst=out.mutableBytes;
    for(unsigned y=0;y<h;y+=4) for(unsigned x=0;x<w;x+=4) {
        const uint8_t *block=raw+(y+t.y*h)*t.w+(x+t.x*w)*4;
        MPDecodeBlock(block,dst+(y/t.step)*pitch+4*(x/t.step),pitch,t.step);
    }
    return out;
}
static NSData *MPReadTile(int fd,off_t length,NSData *idx,MPTexture t,void *lib) {
    const uint8_t *index=idx.bytes,*row=NULL;
    for(size_t pos=11;pos<idx.length;pos+=29) if(MPWord(index+pos,4)==t.id) {
        if(row) return nil;
        row=index+pos;
    }
    if(!row || row[28]!=1) return nil;
    uint64_t size=MPWord(row+4,8),expanded=MPWord(row+12,8),offset=MPWord(row+20,8);
    BOOL bgra=t.step==4;
    unsigned bytes=t.w*t.h*(bgra?4:1);
    if(!size || size>20*1024*1024 || expanded!=144+bytes ||
       offset>(uint64_t)length || size>(uint64_t)length-offset) return nil;
    NSMutableData *in=[NSMutableData dataWithLength:size],*out=[NSMutableData dataWithLength:expanded];
    if(pread(fd,in.mutableBytes,size,offset)!=(ssize_t)size) return nil;
    /* El contenedor usa bloques sin fin de stream gzip. Verificar los bytes
     * completos conocidos antes de admitir Z_BUF_ERROR con tamaños exactos. */
    unsigned char hash[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(in.bytes,(CC_LONG)size,hash);
    if(memcmp(hash,t.digest,sizeof hash)) return nil;
    int (*init)(z_streamp,int,const char *,int)=dlsym(lib,"inflateInit2_");
    int (*decode)(z_streamp,int)=dlsym(lib,"inflate");
    int (*finish)(z_streamp)=dlsym(lib,"inflateEnd");
    z_stream z={0}; z.next_in=in.mutableBytes; z.avail_in=(uInt)size;
    z.next_out=out.mutableBytes; z.avail_out=(uInt)expanded;
    if(!init || !decode || !finish || init(&z,31,ZLIB_VERSION,sizeof z)!=Z_OK) return nil;
    int result=decode(&z,Z_FINISH); finish(&z);
    const uint8_t *raw=out.bytes;
    if((result!=Z_STREAM_END && result!=Z_BUF_ERROR) || z.total_out!=expanded || z.total_in!=size ||
       MPWord(raw,4)!=t.w || MPWord(raw+4,4)!=t.h || (bgra?MPWord(raw+8,4)!=21:memcmp(raw+8,"DXT5",4)) ||
       MPWord(raw+12,4)!=1 || MPWord(raw+16,2)!=t.w || MPWord(raw+18,2)!=t.h ||
       MPWord(raw+20,4)!=bytes) return nil;
    if(bgra) {
        /* Reducir las láminas de 3642 píxeles en el hilo de carga. */
        unsigned w=t.w/4,h=t.h/4;
        NSMutableData *rgba=[NSMutableData dataWithLength:w*h*4];
        uint8_t *dest=rgba.mutableBytes;
        for(unsigned y=0;y<h;y++) for(unsigned x=0;x<w;x++) {
            unsigned r=0,g=0,b=0,a=0;
            for(unsigned j=0;j<4;j++) for(unsigned i=0;i<4;i++) {
                const uint8_t *p=raw+144+4*((4*y+j)*t.w+4*x+i);
                r+=p[2]*p[3]; g+=p[1]*p[3]; b+=p[0]*p[3]; a+=p[3];
            }
            *dest++=r/4080; *dest++=g/4080; *dest++=b/4080; *dest++=a/16;
        }
        return rgba;
    }
    return MPDecodeTile(raw+144,t);
}
static NSArray<NSData *> *MPLoadArt(NSString *root,const MPTexture *profile,size_t count) {
    NSString *base=[root stringByAppendingPathComponent:@"textures-s3"];
    NSString *path=[base stringByAppendingPathExtension:@"idx"];
    if(!root || [NSFileManager.defaultManager attributesOfItemAtPath:path error:nil].fileSize>2*1024*1024) return nil;
    NSData *index=[NSData dataWithContentsOfFile:path];
    if(index.length<11 || memcmp(index.bytes,"\0\2\1",3) || (index.length-11)%29 ||
       MPWord((const uint8_t *)index.bytes+3,8)!=(index.length-11)/29) return nil;
    int fd=open([base stringByAppendingPathExtension:@"dat"].fileSystemRepresentation,O_RDONLY|O_CLOEXEC);
    if(fd<0) return nil;
    struct stat st;
    void *lib=dlopen("/usr/lib/libz.1.dylib",RTLD_LOCAL|RTLD_LAZY);
    NSMutableArray *images=[NSMutableArray array];
    if(lib && !fstat(fd,&st) && S_ISREG(st.st_mode)) {
        for(size_t i=0;i<count;i++) @autoreleasepool {
            NSData *pixels=MPReadTile(fd,st.st_size,index,profile[i],lib);
            if(!pixels) { [images removeAllObjects]; break; }
            [images addObject:pixels];
        }
    }
    if(lib) dlclose(lib);
    close(fd);
    return images.count?images:nil;
}
static NSArray<NSImage *> *MPImages(NSArray<NSData *> *pixels,const MPTexture *profile) {
    NSMutableArray *result=[NSMutableArray array];
    for(NSUInteger i=0;i<pixels.count;i++) {
        MPTexture t=profile[i];
        unsigned w=t.w/t.cols/t.step,h=t.h/t.rows/t.step;
        if(pixels[i].length!=w*h*4) return nil;
        CGDataProviderRef data=CGDataProviderCreateWithCFData((__bridge CFDataRef)pixels[i]);
        CGColorSpaceRef space=CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
        CGImageRef image=CGImageCreate(w,h,8,32,w*4,space,kCGImageAlphaPremultipliedLast|kCGBitmapByteOrder32Big,
                                       data,NULL,true,kCGRenderingIntentDefault);
        CGColorSpaceRelease(space); CGDataProviderRelease(data);
        if(!image) return nil;
        [result addObject:[[NSImage alloc] initWithCGImage:image size:NSMakeSize(w,h)]];
        CGImageRelease(image);
    }
    return result.count?result:nil;
}

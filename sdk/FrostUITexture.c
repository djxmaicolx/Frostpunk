/* Compilador local de imágenes del mod para el perfil BGRA de Frostpunk macOS.
 * Recibe un PNG y entrega un plano BGRA recto, sin cabecera, por stdout. */
#include <CoreGraphics/CoreGraphics.h>
#include <ImageIO/ImageIO.h>
#include <math.h>
#include <stdio.h>
#include <string.h>
enum { Side=512 };
static unsigned char pixels[Side][Side][4];
int main(int argc,char **argv) {
    if(argc!=3) return 1;
    int sign=!strcmp(argv[2],"top-left")?-1:!strcmp(argv[2],"bottom-right")?1:0;
    if(!sign && strcmp(argv[2],"none")) return 1;
    CFURLRef path=CFURLCreateFromFileSystemRepresentation(NULL,(const UInt8 *)argv[1],strlen(argv[1]),false);
    if(!path) return 2;
    CGImageSourceRef src=CGImageSourceCreateWithURL(path,NULL);
    CFRelease(path);
    if(!src || CGImageSourceGetCount(src)!=1 || !CGImageSourceGetType(src) || !CFEqual(CGImageSourceGetType(src),CFSTR("public.png"))) return 3;
    CGImageRef image=CGImageSourceCreateImageAtIndex(src,0,NULL);
    CFRelease(src);
    if(!image || CGImageGetWidth(image)!=CGImageGetHeight(image) || CGImageGetWidth(image)>4096) return 4;
    CGColorSpaceRef space=CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef ctx=CGBitmapContextCreate(pixels,Side,Side,8,Side*4,space,
                                           kCGBitmapByteOrder32Little|kCGImageAlphaPremultipliedFirst);
    CGColorSpaceRelease(space);
    if(!ctx) return 5;
    CGContextSetInterpolationQuality(ctx,kCGInterpolationHigh);
    CGContextDrawImage(ctx,CGRectMake(0,0,Side,Side),image);
    CGContextRelease(ctx);
    CGImageRelease(image);
    for(int y=0;y<Side;y++) for(int x=0;x<Side;x++) {
        unsigned char *p=pixels[y][x];
        unsigned a=p[3];
        if(!a) continue;
        for(int i=0;i<3;i++) p[i]=(unsigned char)fmin(255,(p[i]*255u+a/2)/a);
        if(sign) {
            double distance=sign*(x+y+1-Side)*.5/Side;
            double fade=(distance-32./274.)/(74./274.);
            p[3]=(unsigned char)round(a*(1-fmax(0,fmin(1,fade))));
        }
    }
    return fwrite(pixels,1,sizeof pixels,stdout)==sizeof pixels?0:6;
}

/* Renderizador ortográfico de fichas de edición. Uso exclusivo del compilador.
 * Flujo local validado por native_icons.py. Sin llamadas a Liquid ni al juego. */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>

/* El atlas es parte de la caché verificada. Especificar las operaciones
 * fusionadas reproduce los mismos bytes en Intel y en Apple Silicon. */
#pragma clang fp contract(off)

enum { TILE=128, AA=2, SIZE=AA*TILE };
typedef struct { uint8_t b,g,r,a; } Pixel;
typedef struct { float x,y,z,u,v,light; } Vertex;
typedef struct { float depth; Pixel px; } Sample;
static Sample pixels[SIZE][SIZE];
static Pixel result[TILE][TILE];
static Vertex points[65536];
static void check(int ok) { if(!ok) exit(1); }
static void get(void *dest,size_t bytes) { check(fread(dest,1,bytes,stdin)==bytes); }
static uint32_t number(void) { uint32_t n; get(&n,4); return n; }
static uint8_t byte(float x) { return fminf(255,fmaxf(0,x)); }

/* BC3. Solo las hojas con recorte usan el canal de cobertura del albedo. */
static Pixel color(uint16_t rgb) {
    return (Pixel){(rgb&31)*255/31,((rgb>>5)&63)*255/63,(rgb>>11)*255/31,255};
}
static Pixel bc3(const uint8_t *texture,int w,int h,float u,float v,int alpha) {
    int x=(int)((u-floorf(u))*w)%w,y=(int)((v-floorf(v))*h)%h;
    const uint8_t *p=texture+16*((y>>2)*(w/4)+(x>>2));
    unsigned i=4*(y%4)+x%4;
    Pixel a=color(p[8]+256*p[9]),b=color(p[10]+256*p[11]);
    unsigned t=(int[]){0,3,1,2}[(p[12+i/4]>>(2*(i%4)))&3];
    Pixel col={(a.b*(3-t)+b.b*t)/3,(a.g*(3-t)+b.g*t)/3,(a.r*(3-t)+b.r*t)/3,255};
    if(alpha) {
        uint64_t bits=0; memcpy(&bits,p+2,6);
        unsigned j=(bits>>(3*i))&7,d=p[0]>p[1]?7:5;
        col.a=j<2?p[j]:j>d?(j==7?255:0):((d+1-j)*p[0]+(j-1)*p[1])/d;
    }
    return col;
}
static void triangle(Vertex a,Vertex b,Vertex c,const uint8_t *tex,int w,int h,int alpha) {
    float bx=b.x-a.x,by=b.y-a.y,cx=c.x-a.x,cy=c.y-a.y;
    float det=fmaf(bx,cy,-cx*by);
    if(fabsf(det)<.001f) return;
    int x0=fmaxf(0,fminf(a.x,fminf(b.x,c.x))),x1=fminf(SIZE-1,fmaxf(a.x,fmaxf(b.x,c.x)));
    int y0=fmaxf(0,fminf(a.y,fminf(b.y,c.y))),y1=fminf(SIZE-1,fmaxf(a.y,fmaxf(b.y,c.y)));
    for(int y=y0;y<=y1;y++) for(int x=x0;x<=x1;x++) {
        float s=x+.5f-a.x,t=y+.5f-a.y;
        float j=fmaf(s,cy,-t*cx)/det,k=fmaf(bx,t,-by*s)/det,i=1-j-k;
        if(i<0||j<0||k<0) continue;
        float z=fmaf(k,c.z,fmaf(i,a.z,j*b.z));
        Sample *dst=&pixels[y][x];
        if(z<=dst->depth) continue;
        Pixel p=tex?bc3(tex,w,h,fmaf(k,c.u,fmaf(i,a.u,j*b.u)),fmaf(k,c.v,fmaf(i,a.v,j*b.v)),alpha):(Pixel){199,190,180,255};
        if(p.a<72) continue;
        float l=fmaf(k,c.light,fmaf(i,a.light,j*b.light));
        p.b=byte(fmaf(p.b,l,7)); p.g=byte(fmaf(p.g,l,5)); p.r=byte(fmaf(p.r,l,4));
        *dst=(Sample){z,p};
    }
}
static void finish(void) {
    for(int y=0;y<SIZE;y+=AA) for(int x=0;x<SIZE;x+=AA) {
        float b=0,g=0,r=0,a=0;
        for(int v=y;v<y+AA;v++) for(int u=x;u<x+AA;u++) {
            Sample cur=pixels[v][u];
            if(!cur.px.a) continue;
            float light=1;
            /* Contraste en bordes y oclusión de contacto a partir de la propia profundidad. */
            for(int j=-1;j<=1;j++) for(int i=-1;i<=1;i++) {
                int xx=u+2*i, yy=v+2*j;
                if(xx<0||xx>=SIZE||yy<0||yy>=SIZE) continue;
                Sample q=pixels[yy][xx];
                if(!q.px.a) light-=.092f;
                else if(q.depth-cur.depth>3) light-=.056f;
            }
            b=fmaf(cur.px.b*light,cur.px.a,b); g=fmaf(cur.px.g*light,cur.px.a,g);
            r=fmaf(cur.px.r*light,cur.px.a,r); a+=cur.px.a;
        }
        result[y/AA][x/AA]=a?(Pixel){byte(b/a),byte(g/a),byte(r/a),byte(a/(AA*AA))}:(Pixel){0};
    }
    /* Compensar la exposición sobre el panel oscuro. Conservar las ramas y
     * los cables subpíxel tras el filtrado de la ficha por Liquid. */
    float area=0,light=0;
    for(int y=0;y<TILE;y++) for(int x=0;x<TILE;x++) {
        Pixel p=result[y][x];
        area+=p.a/255.f;
        light+=p.a/255.f*fmaf(.07f,p.b,fmaf(.21f,p.r,.72f*p.g));
    }
    float gain=fmaxf(1.f,fminf(2.8f,105.f*area/fmaxf(1,light)));
    float coverage=fmaxf(1.f,fminf(3.2f,1100.f/fmaxf(1,area)));
    for(int y=0;y<TILE;y++) for(int x=0;x<TILE;x++) {
        Pixel *p=&result[y][x];
        p->b=byte(p->b*gain); p->g=byte(p->g*gain); p->r=byte(p->r*gain);
        p->a=byte(p->a*coverage);
    }
    check(fwrite(result,1,sizeof result,stdout)==sizeof result);
}
static void render(unsigned count) {
    for(int y=0;y<SIZE;y++) for(int x=0;x<SIZE;x++) pixels[y][x]=(Sample){-INFINITY,{0}};
    float view[4]; get(view,sizeof view);
    for(unsigned m=0;m<count;m++) {
        float t[16];get(t,sizeof t);
        unsigned n=number(),stride=number(),ng=number();
        check(n<=65535 && (stride==36||stride==44||stride==52) && ng<=512);
        for(unsigned j=0;j<n;j++) {
            uint8_t raw[52];get(raw,stride);
            float xyz[3],pos[3],normal[3];int16_t nor[3];__fp16 uv[2];
            memcpy(xyz,raw,12); memcpy(nor,raw+12,6);memcpy(uv,raw+32,4);
            for(unsigned k=0;k<3;k++) {
                pos[k]=fmaf(t[k+8],xyz[2],fmaf(t[k],xyz[0],t[k+4]*xyz[1]))+t[k+12];
                normal[k]=(fmaf(t[k+8],nor[2],fmaf(t[k],nor[0],t[k+4]*nor[1])))/32768.f;
            }
            float l=fmaf(.63f,fmaf(-.52f,normal[2],fmaf(.71f,normal[1],.28f*normal[0])),.84f);
            float x=fmaf(pos[0],view[0],-pos[2]*view[1]);
            float d=fmaf(pos[0],view[1],pos[2]*view[0]);
            float y=fmaf(d,view[2],-pos[1]*view[3]),z=fmaf(d,view[3],pos[1]*view[2]);
            points[j]=(Vertex){x,y,z,uv[0],uv[1],fmaxf(.42f,fminf(1.58f,l))};
            check(isfinite(x+y+z+uv[0]+uv[1]));
        }
        float fit[3];get(fit,sizeof fit);
        for(unsigned j=0;j<n;j++) {
            points[j].x=fmaf(points[j].x-fit[0],fit[2],SIZE/2);
            points[j].y=fmaf(points[j].y-fit[1],fit[2],SIZE/2);
            points[j].z*=fit[2];
        }
        for(unsigned g=0;g<ng;g++) {
            unsigned w=number(),h=number(),alpha=number(),faces=number();
            check(w<=2048 && h<=2048 && !(w%4||h%4) && faces<=1000000);
            uint8_t *tex=NULL;
            if(w&&h) { tex=malloc(w*h); check(tex!=NULL);get(tex,w*h); }
            for(unsigned q=0;q<faces;q++) {
                uint16_t ids[3];get(ids,sizeof ids);
                check(ids[0]<n&&ids[1]<n&&ids[2]<n);
                triangle(points[ids[0]],points[ids[1]],points[ids[2]],tex,w,h,alpha);
            }
            free(tex);
        }
    }
    finish();
}
int main(void) {
    for(unsigned tile=0;tile<=256;tile++) {
        unsigned n=number();
        if(!n) return 0;
        check(n<=128);
        render(n);
    }
    return 1;
}

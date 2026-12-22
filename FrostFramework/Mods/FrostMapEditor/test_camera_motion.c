/* Prueba en C11 sin Cocoa, juego ni host. Ejecutar con test_camera_motion.py. */
#include <assert.h>
#include <stdbool.h>
#include <math.h>
#include <stdio.h>

typedef struct {
    void *camera;
    float yaw,pitch,distance,applied;
    float dx,dy,dz;
    int elevationSign;
    bool changed;
} MECamera;

#include "CameraMotion.h"

typedef struct {
    MECamera camera;
    MECameraMotion motion;
    double now, x, y, z;
} Fixture;

static void closeEnough(double a,double b) {
    assert(isfinite(a) && fabs(a-b)<.0001);
}

static Fixture start(void) {
    Fixture f={.camera={.camera=(void *)1,.pitch=52,.distance=117,.elevationSign=1}};
    MEMotionViewport(&f.motion,1280,720,55);
    assert(!MEMotionStep(&f.motion,&f.camera,0,false));
    return f;
}

/* La conversión de MoveLocal (0x10105eb00) se verifica en coordenadas mundiales. */
static void advance(Fixture *f,int frames,double dt) {
    MECamera *c=&f->camera;
    for(int i=0;i<frames;i++) {
        f->now+=dt;
        bool moved=MEMotionStep(&f->motion,c,f->now,false);
        assert(moved==c->changed);
        double p=c->pitch*c->elevationSign*.017453292519943295;
        double a=c->yaw*.017453292519943295;
        double z=sin(p)*c->dy+cos(p)*c->dz;
        f->x+=cos(a)*c->dx+sin(a)*z;
        f->y+=cos(p)*c->dy-sin(p)*c->dz;
        f->z+=cos(a)*z-sin(a)*c->dx;
        c->dx=c->dy=c->dz=0;
        c->changed=false;
    }
}

static void movement(void) {
    for(int sign=-1;sign<=1;sign+=2) for(int pitch=5;pitch<=85;pitch+=5) {
        Fixture f=start();
        f.camera.elevationSign=sign;
        f.camera.pitch=pitch;
        f.camera.yaw=90;
        assert(MEMotionKey(&f.motion,13,true));
        advance(&f,1,1./60);
        closeEnough(f.y,0);
        closeEnough(f.z,0);
        closeEnough(f.x,20*(1-exp2(-.029146317*200/60)));
        assert(MEMotionKey(&f.motion,13,false));
        advance(&f,240,1./60);
        closeEnough(f.x,20);
        closeEnough(f.y,0);
        assert(!f.motion.forward);
        MEMotionKey(&f.motion,9,true);
        MEMotionKey(&f.motion,9,false);
        advance(&f,240,1./60);
        closeEnough(f.y,20);
        closeEnough(f.x,20);
    }
    Fixture a=start(),b=start();
    MEMotionKey(&a.motion,2,true);
    MEMotionKey(&b.motion,2,true);
    MEMotionKey(&b.motion,126,true);
    advance(&a,30,1./60);
    advance(&b,30,1./60);
    closeEnough(a.x,hypot(b.x,b.z));
    closeEnough(b.x,b.z);
    closeEnough(b.y,0);
    MEMotionReset(&a.motion);
    a.x=0;
    MEMotionKey(&a.motion,0,true);
    MEMotionKey(&a.motion,124,true);
    advance(&a,12,1./60);
    closeEnough(a.x,0);
}

static void rotation(void) {
    Fixture q=start(),e=start();
    MEMotionKey(&q.motion,12,true);
    MEMotionKey(&e.motion,14,true);
    advance(&q,1,1./60);
    advance(&e,1,1./60);
    closeEnough(q.camera.yaw,7.5*(1-exp2(-.029146317*300/60)));
    closeEnough(q.camera.yaw,-e.camera.yaw);
    MEMotionKey(&q.motion,12,false);
    MEMotionKey(&e.motion,14,false);
    advance(&q,100,1./30);
    advance(&e,400,1./120);
    closeEnough(q.camera.yaw,7.5);
    closeEnough(e.camera.yaw,-7.5);
    MEMotionDrag(&q.motion,12.8f,0,true);
    advance(&q,200,1./60);
    closeEnough(q.camera.yaw,17.5);
    MEMotionReset(&q.motion);
    assert(!MEMotionKey(&q.motion,53,true));
    assert(!MEMotionKey(&q.motion,999,true));
    assert(!MEMotionStep(&q.motion,&q.camera,NAN,false));
    q.camera.camera=NULL;
    assert(!MEMotionStep(&q.motion,&q.camera,1,false));
}

static void zoom(void) {
    Fixture f=start();
    MEMotionScroll(&f.motion,1,false);
    advance(&f,10,.02125);
    assert(f.camera.distance>54 && f.camera.distance<117);
    closeEnough(f.y,3.5);
    advance(&f,11,.02125);
    closeEnough(f.camera.distance,54);
    closeEnough(f.camera.pitch,34);
    closeEnough(f.y,7);
    MEMotionScroll(&f.motion,-1,false);
    advance(&f,8,1./60);
    MEMotionScroll(&f.motion,1,false);
    advance(&f,30,1./60);
    closeEnough(f.camera.distance,54);
    closeEnough(f.y,7);
    MEMotionScroll(&f.motion,-65,true);
    advance(&f,30,1./60);
    closeEnough(f.camera.distance,117);
    closeEnough(f.y,0);
    MEMotionKey(&f.motion,27,true);
    advance(&f,600,1./60);
    closeEnough(f.camera.distance,700);
    MEMotionKey(&f.motion,27,false);
    MEMotionKey(&f.motion,24,true);
    advance(&f,600,1./60);
    closeEnough(f.camera.distance,5);
    closeEnough(f.y,7);
    closeEnough(f.z,0);
}

static void drag(void) {
    Fixture f=start();
    MEMotionCursor(&f.motion,690,360);
    MEMotionDrag(&f.motion,50,0,false);
    advance(&f,1,1./60);
    double scale=2*tan(55*.008726646259971648)/720;
    closeEnough(f.x,-50*117*scale);
    closeEnough(f.y,0);
    closeEnough(f.z,0);
    MEMotionCursor(&f.motion,690,395);
    MEMotionDrag(&f.motion,0,35,false);
    advance(&f,1,1./60);
    double pitch=52*.017453292519943295;
    double projection=sin(pitch)+35*scale*cos(pitch);
    closeEnough(f.x,-117*50*scale*sin(pitch)/projection);
    closeEnough(f.z,117*35*scale/projection);
    closeEnough(f.y,0);
}

static void trackpad(void) {
    /* Deslizar un nivel en un segundo. El zoom debe seguir al dedo durante
     * el gesto, incluso si hay un incremento por fotograma. */
    for(int hz=30;hz<=120;hz*=2) {
        Fixture f=start();
        for(int i=0;i<hz;i++) {
            double previous=f.camera.distance;
            MEMotionScroll(&f.motion,65.f/hz,true);
            advance(&f,1,1./hz);
            assert(f.camera.distance<previous);
            if(i==hz/2) assert(f.camera.distance<100);
        }
        assert(f.camera.distance<66);
        advance(&f,hz,1./hz);
        closeEnough(f.camera.distance,54);
        closeEnough(f.camera.pitch,34);
        closeEnough(f.y,7);
        closeEnough(f.z,0);
    }
}

int main(void) {
    movement();
    rotation();
    zoom();
    drag();
    trackpad();
    puts("CameraMotion OK");
}

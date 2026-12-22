#pragma once
/* Incluir después de Liquid.h. El controlador opera solo sobre la órbita del
 * editor. No necesita reloj de campaña, tutorial, sonido ni sistemas de ciudad.
 * F2, 1.6.1 macOS. OnSmoothTick 0x100347ceb y 0x100347d25 alimenta
 * SetMovementVector y ProcessHorizontalOrbit en cada actualización.
 * F4. common/5d7e6608 BUILDERS (+215), common/c2826038 Camera zoom levels. */
#include <stdbool.h>
#include <math.h>

typedef struct {
    float moveScale, turnScale, zoomSeconds; /* Cero selecciona el perfil original. */
} MEMotionSettings;
typedef struct {
    MEMotionSettings settings;
    bool keys[128], taps[128], clock, cursor;
    double previous, targetLevel;
    float width, height, fov, cursorX, cursorY, pitch;
    float right, forward, up, turn;
    float dragX, dragZ, dragYaw, dragPitch;
    float wheel, repeat, elapsed, duration, startWeight;
    float fromDistance, fromPitch, toDistance, toPitch, fromLift, lift, pitchOffset;
} MECameraMotion;

static inline void MEMotionReset(MECameraMotion *m) {
    *m=(MECameraMotion){.settings=m->settings};
}

static inline float MEMotionClamp(float x,float lo,float hi) {
    return fminf(hi,fmaxf(lo,x));
}

static inline bool MEMotionKey(MECameraMotion *m,unsigned code,bool down) {
    switch(code) {
        case 0: case 2: case 13: case 1:              /* A D W S */
        case 123: case 124: case 126: case 125:       /* flechas */
        case 9: case 8: case 12: case 14:            /* V C Q E */
        case 24: case 27: case 69: case 78:           /* +/- y teclado numérico */
            break;
        default: return false;
    }
    if(down && !m->keys[code]) m->taps[code]=true;
    m->keys[code]=down;
    return true;
}

static inline void MEMotionViewport(MECameraMotion *m,float width,float height,float fov) {
    if(width>0 && width<=32768 && height>0 && height<=32768 && fov>1 && fov<179) {
        m->width=width;
        m->height=height;
        m->fov=fov;
    }
}

/* Coordenadas Cocoa en puntos, con origen arriba a la izquierda. */
static inline void MEMotionCursor(MECameraMotion *m,float x,float y) {
    m->cursor=isfinite(x) && isfinite(y);
    m->cursorX=x;
    m->cursorY=y;
}

/* ProcessXZCameraDrag 0x100ef5d50 proyecta ambos extremos sobre un plano
 * horizontal. Se usa el plano del foco para que el arrastre siga al cursor
 * también después de elevar la cámara. Coordenadas relativas a la distancia. */
static inline bool MEMotionProject(float x,float y,float s,float c,float *right,float *forward) {
    float d=s-y*c;
    if(d<.05f) return false;
    *right=x*s/d;
    *forward=y/d;
    return true;
}

static inline void MEMotionDrag(MECameraMotion *m,float dx,float dy,bool rightButton) {
    if(!isfinite(dx) || !isfinite(dy) || fabsf(dx)>32768 || fabsf(dy)>32768) return;
    float w=m->width>0 ? m->width : 1280;
    float h=m->height>0 ? m->height : 720;
    if(rightButton) {
        /* ProcessCameraOrbitWithCache 0x1002e97f8. El eje vertical libre
         * es propio del editor y respeta el margen de la órbita. */
        m->dragYaw=MEMotionClamp(m->dragYaw+1000*dx/w,-179.9f,179.9f);
        m->dragPitch=MEMotionClamp(m->dragPitch+250*dy/h,-85,85);
    } else {
        float rad=(m->pitch>0 ? m->pitch : 52)*.01745329252f;
        float s=sinf(rad), c=cosf(rad);
        float scale=2*tanf((m->fov>0 ? m->fov : 60)*.00872664626f)/h;
        float x=m->cursor ? (m->cursorX-w*.5f)*scale : 0;
        float y=m->cursor ? (h*.5f-m->cursorY)*scale : 0;
        float ax,az,bx,bz;
        if(MEMotionProject(x-dx*scale,y+dy*scale,s,c,&ax,&az) &&
           MEMotionProject(x,y,s,c,&bx,&bz)) {
            m->dragX+=ax-bx;
            m->dragZ+=az-bz;
        }
    }
    m->cursor=false;
}

static inline void MEMotionScroll(MECameraMotion *m,float deltaY,bool precise) {
    if(isfinite(deltaY) && deltaY!=0)
        m->wheel=MEMotionClamp(m->wheel-(precise ? deltaY/65 : copysignf(1,deltaY)),-9,9);
}

/* Los cuatro escalones de ciudad son 54,117,170,233. Los extremos permiten
 * seguir acercando o alejando en el editor sin entrar en el mapa del mundo. */
typedef struct { float distance, pitch, speed, orbit, lift; } MEMotionLevel;
static const MEMotionLevel meMotionLevels[]={
    {5,34,1,300,7},{20,34,4,300,7},{36,34,7,300,7},
    {54,34,10,300,7},{117,52,20,300,0},{170,56,30,350,0},{233,60,40,200,0},
    {355,60,60,200,0},{500,60,85,200,0},{700,60,120,200,0}
};

static inline float MEMotionLevelIndex(float distance) {
    for(int i=1;i<10;i++) if(distance<=meMotionLevels[i].distance) {
        float a=meMotionLevels[i-1].distance, b=meMotionLevels[i].distance;
        return (i-1)+MEMotionClamp((distance-a)/(b-a),0,1);
    }
    return 9;
}

static inline MEMotionLevel MEMotionProfile(float level) {
    int i=(int)MEMotionClamp(level,0,8);
    float t=MEMotionClamp(level-i,0,1);
    MEMotionLevel a=meMotionLevels[i], b=meMotionLevels[i+1];
    return (MEMotionLevel){a.distance+(b.distance-a.distance)*t,a.pitch+(b.pitch-a.pitch)*t,
        a.speed+(b.speed-a.speed)*t,a.orbit+(b.orbit-a.orbit)*t,a.lift+(b.lift-a.lift)*t};
}

/* Interpolator<Vector>::Update 0x100ef5f80, modo 3 (Sine). */
static inline float MEMotionWeight(float t) {
    return .5f-.5f*cosf(3.141592654f*fminf(1,t));
}

/* Zoom de ciudad. Interpolar posición y foco en el espacio del mundo.
 * Si llega otra orden se parte de la pose que ya se ve en pantalla,
 * conservando el ajuste manual de inclinación. */
static inline float MEMotionZoom(MECameraMotion *m,MECamera *c,float dt,int key,bool pressed) {
    if(pressed || (key && (m->repeat-=dt)<=0)) {
        m->wheel+=key;
        m->repeat=.425f;
    }
    if(m->wheel) {
        double index=m->duration ? m->targetLevel : MEMotionLevelIndex(c->distance);
        double target=fmin(9,fmax(0,index+m->wheel));
        m->wheel=0;
        if(index!=target) {
            MEMotionLevel a=MEMotionProfile((float)index), b=MEMotionProfile((float)target);
            /* Un trackpad entrega muchos incrementos por gesto. Reutilizar
             * la fase de aceleración hasta el punto medio mientras el gesto
             * continúe en la misma dirección. Reiniciarla al invertirlo. */
            float phase=(m->duration && (m->toDistance-c->distance)*(b.distance-m->toDistance)>0) ?
                fminf(.5f,m->elapsed/m->duration) : 0;
            if(!m->duration) {
                m->lift=a.lift;
                m->pitchOffset=c->pitch-a.pitch;
            }
            m->targetLevel=target;
            m->fromLift=m->lift;
            m->fromDistance=c->distance;
            m->fromPitch=c->pitch;
            m->toDistance=b.distance;
            m->toPitch=MEMotionClamp(m->pitchOffset+b.pitch,5,85);
            m->duration=m->settings.zoomSeconds>0 ?
                MEMotionClamp(m->settings.zoomSeconds,.05f,2) : .425f;
            m->elapsed=m->duration*phase;
            m->startWeight=MEMotionWeight(phase);
        }
    }
    if(!m->duration) return 0;
    m->elapsed+=dt;
    float t=fminf(1,m->elapsed/m->duration);
    float k=(MEMotionWeight(t)-m->startWeight)/(1-m->startWeight);
    float a=m->fromPitch*.01745329252f, b=m->toPitch*.01745329252f;
    float y=(1-k)*m->fromDistance*sinf(a)+k*m->toDistance*sinf(b);
    float z=(1-k)*m->fromDistance*cosf(a)+k*m->toDistance*cosf(b);
    c->distance=t==1 ? m->toDistance : hypotf(y,z);
    c->pitch=t==1 ? m->toPitch : atan2f(y,z)*57.29577951f;
    float lift=MEMotionProfile((float)m->targetLevel).lift;
    float previous=m->lift;
    m->lift=m->fromLift+(lift-m->fromLift)*k;
    if(t==1) m->duration=0;
    return m->lift-previous;
}

/* LCRTSTargetCameraSubcontroller::Tick 0x101093d40, estados 4 y 6.
 * El destino se renueva mientras haya entrada. Al soltar, el residuo
 * converge al destino pendiente con el mismo factor por segundo. */
static inline float MEMotionAdvance(float *pending,float factor) {
    float move=*pending*factor;
    if(fabsf(*pending-move)<.0001f) move=*pending;
    *pending-=move;
    return move;
}

static inline bool MEMotionStep(MECameraMotion *m,MECamera *c,double now,bool shift) {
    if(!c->camera || !isfinite(now) || !isfinite(c->distance+c->pitch+c->yaw) ||
       c->distance<=0 || !c->elevationSign) return false;
    double elapsed=m->clock ? now-m->previous : 1./60;
    if(elapsed<=0) return false;
    m->clock=true;
    m->previous=now;
    float dt=(float)fmin(.066666667,elapsed);
    float wasDistance=c->distance, wasPitch=c->pitch, wasYaw=c->yaw;
#define ME_HELD(n) (m->keys[n] || m->taps[n])
    int x=(ME_HELD(2)||ME_HELD(124))-(ME_HELD(0)||ME_HELD(123));
    int z=(ME_HELD(13)||ME_HELD(126))-(ME_HELD(1)||ME_HELD(125));
    int y=ME_HELD(9)-ME_HELD(8);
    int yaw=ME_HELD(12)-ME_HELD(14);
    int zoom=(ME_HELD(27)||ME_HELD(78))-(ME_HELD(24)||ME_HELD(69));
#undef ME_HELD
    float lift=MEMotionZoom(m,c,dt,zoom,m->taps[24]||m->taps[27]||m->taps[69]||m->taps[78]);
    for(int i=0;i<128;i++) m->taps[i]=false;
    MEMotionLevel level=MEMotionProfile(MEMotionLevelIndex(c->distance));
    float step=level.speed*(shift ? 2.6666667f : 1);
    if(m->settings.moveScale>0) step*=MEMotionClamp(m->settings.moveScale,.1f,10);
    if(x || z || y) {
        step/=sqrtf((float)(x*x+z*z+y*y));
        m->right=x*step;
        m->forward=z*step;
        m->up=y*step;
    }
    if(yaw) m->turn=7.5f*yaw*(m->settings.turnScale>0 ?
        MEMotionClamp(m->settings.turnScale,.1f,10) : 1);
    m->turn+=m->dragYaw;
    m->dragYaw=0;
    if(m->dragPitch) {
        c->pitch=MEMotionClamp(c->pitch+m->dragPitch,5,85);
        if(m->duration) {
            m->fromPitch=MEMotionClamp(m->fromPitch+m->dragPitch,5,85);
            m->toPitch=MEMotionClamp(m->toPitch+m->dragPitch,5,85);
            m->pitchOffset=m->toPitch-MEMotionProfile((float)m->targetLevel).pitch;
        }
        m->dragPitch=0;
    }
    m->pitch=c->pitch*c->elevationSign;
    float turn=MEMotionAdvance(&m->turn,1-exp2f(-.029146317f*dt*level.orbit));
    if(turn) c->yaw=remainderf(c->yaw+turn,360);
    float factor=1-exp2f(-.029146317f*dt*200);
    float right=MEMotionAdvance(&m->right,factor);
    float forward=MEMotionAdvance(&m->forward,factor);
    float up=MEMotionAdvance(&m->up,factor)+lift;
    if(m->dragX || m->dragZ) {
        float scale=fminf(c->distance,150/hypotf(m->dragX,m->dragZ));
        right+=m->dragX*scale;
        forward+=m->dragZ*scale;
        m->dragX=m->dragZ=0;
    }
    if(!right && !forward && !up && c->pitch==wasPitch &&
       c->distance==wasDistance && c->yaw==wasYaw) return false;
    /* SetMovementVector 0x1010946a0 aplana Z y normaliza la diagonal.
     * MoveLocal 0x10105eb00 ya aplica yaw y pitch. Compensar solo pitch
     * antes de pasar el vector a Liquid deja WASD en XZ y V/C en Y. */
    float p=m->pitch*.01745329252f;
    c->dx+=right;
    c->dy+=forward*sinf(p)+up*cosf(p);
    c->dz+=forward*cosf(p)-up*sinf(p);
    c->changed=true;
    return true;
}

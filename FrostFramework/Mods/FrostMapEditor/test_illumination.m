/* Reutilizar el host simulado de Liquid. Sin cargar bibliotecas del juego. */
#define main liquid_fixture_main
#include "test_liquid.m"
#undef main
#include "Illumination.h"

static int probes, blends;
static size_t baseCells;
static unsigned firstIndex, secondIndex;
static float expected;
static bool omitSecond, wrongFactor, noBake;
static uintptr_t sceneAt(unsigned i) { return 0x120000+0x1000*i; }
static uintptr_t wrapperAt(unsigned i) { return 0x140000+0x2000*i; }

static void expectPair(unsigned a,unsigned b,float factor) {
    firstIndex=a;
    secondIndex=b;
    expected=factor;
}

static const void *getTemplate(const void *p,const void *key,bool preload) {
    CHECK(p==(void *)address(0x102f904d8) && preload);
    if(!memcmp(key,meAutumn.fse[firstIndex],16)) return (void *)sceneAt(firstIndex);
    CHECK(!memcmp(key,meAutumn.fse[secondIndex],16));
    return omitSecond?NULL:(void *)sceneAt(secondIndex);
}
static bool isBaked(const void *p,const void *key) {
    CHECK(p==(void *)0x160000 && (!memcmp(key,meAutumn.day[firstIndex],16)||
                                  !memcmp(key,meAutumn.day[secondIndex],16)));
    return !noBake;
}
static void lightProbe(void *p,const void *key,float alpha) {
    CHECK(p==(void *)0x160000 && !memcmp(key,meAutumn.day[firstIndex],16) &&
          !memcmp((const uint8_t *)key+16,meAutumn.day[secondIndex],16) &&
          fabsf(alpha-expected)<1.e-6f);
    ++probes;
}
static void blendSets(void *m,const void *a,const void *b,float first,float second,
                      unsigned flags,const void *timer,float time) {
    CHECK(m==(void *)address(0x102dcabd0) && a==(void *)sceneAt(firstIndex) &&
          b==(void *)sceneAt(secondIndex));
    CHECK(flags==0x82 && !timer && !time && fabsf(first-expected)<1.e-6f && second==first);
    sim.count=baseCells;
    word((uintptr_t)m+0x40,2);
    word((uintptr_t)m+0x38,0x170000);
    put(0x170000,meAutumn.fse[firstIndex],16);
    put(0x170010,meAutumn.fse[secondIndex],16);
    word((uintptr_t)m+0xe8,1);
    word((uintptr_t)m+0xe0,0x171000);
    if(wrongFactor) first=0;
    put(0x171000,&first,4);
    ++blends;
}
static void testDay(void) {
    MEDay day;
    CHECK(!MEDayInit(&day,&api,"MainMenu",1));
    CHECK(MEDayInit(&day,&api,route,0));
    CHECK(day.hour==7 && day.speed==0);
    int initial=blends;
    CHECK(MEDayStep(&day,&api,route,2) && blends==initial);
    CHECK(!MEDayHour(&day,NAN,2) && !MEDayHour(&day,24,2));
    CHECK(!MEDaySpeed(&day,-1,2) && !MEDaySpeed(&day,4,2));
    CHECK(!MEDayStep(&day,&api,"MainMenu",2) && blends==initial);
    CHECK(!MEDayStep(&day,&api,route,NAN));
    CHECK(MEDaySpeed(&day,1,2));
    CHECK(MEDayStep(&day,&api,route,2));
    CHECK(MEDayStep(&day,&api,route,2.01) && blends==initial+1);
    expectPair(0,1,1);
    CHECK(MEDayStep(&day,&api,route,27) && day.hour==8);
    CHECK(MEDaySpeed(&day,2,27));
    expectPair(1,2,.75f);
    CHECK(MEDayStep(&day,&api,route,52) && day.hour==11);
    CHECK(MEDaySpeed(&day,3,52));
    expectPair(3,4,300.f/359);
    CHECK(MEDayStep(&day,&api,route,77) && day.hour==23);
    CHECK(MEDaySpeed(&day,0,77));
    CHECK(MEDayStep(&day,&api,route,177) && day.hour==23);
    CHECK(MEDaySpeed(&day,1,177));
    expectPair(4,0,1.f/211);
    CHECK(MEDayStep(&day,&api,route,202) && day.hour==0);
    CHECK(MEDayHour(&day,12,203) && !day.speed);
    expectPair(1,2,1);
    CHECK(MEDayStep(&day,&api,route,203));
    CHECK(MEDayHour(&day,17,204));
    expectPair(2,3,5.f/6);
    CHECK(MEDayStep(&day,&api,route,204));
    CHECK(MEDayHour(&day,23,205));
    expectPair(3,4,300.f/359);
    CHECK(MEDayStep(&day,&api,route,205));
    sim.guarded=true;
    CHECK(MEDayHour(&day,7,206));
    initial=blends;
    CHECK(!MEDayStep(&day,&api,route,206) && blends==initial);
    sim.guarded=false;
    CHECK(MEDaySource("CityMaps/ME_5c086a66_32e123af1")==&meReconquest);
    CHECK(MEDaySource("CityMaps/ME_814a3248_1234567")==&meSnow);
    CHECK(!MEDaySource("CityMaps/ME_814a3248_123456z"));
    CHECK(!MEDaySource("CityMaps/ME_814a3248_12345678"));
    CHECK(!MEDaySource("CityMaps/ME_314a3248_1234567"));
    CHECK(!MEDaySource("CityMaps/BUILDERS/Builders_14"));
}
static int maskCalls,changes;
static float maskAmount,fadeSeconds;
static bool sunriseHidden;
static MEGradientColor sunriseColor;
static BOOL atmosphereVerify(uintptr_t at,size_t size,const char *sha) {
    if(sim.signature==at) return NO;
    if(at==0x100e807b0) return size==160 && strlen(sha)==64;
    if(at==0x100f8c670) return size==288 && strlen(sha)==64;
    return verify(at,size,sha);
}
static void applyMask(void *p,float value,float duration) {
    CHECK((uintptr_t)p==0x1c0000 && !sim.guarded);
    maskCalls++; maskAmount=value; fadeSeconds=duration;
}
static void *findGradient(const void *p,const void *key) {
    CHECK((uintptr_t)p==0x60000);
    return memcmp(meGradientItems[1].guid,key,16)==0 ? (void *)0x1d0000 : NULL;
}
static const MEGradientColor *gradientColor(const void *p) {
    CHECK((uintptr_t)p==0x1d0000);
    put(0x1f0000,&sunriseColor,sizeof sunriseColor);
    word(0x1d000b,sunriseHidden?0x10:0);
    return (void *)0x1f0000;
}
static void tint(void *p,const MEGradientColor *color) {
    CHECK((uintptr_t)p==0x1d0000 && !sim.guarded && !memcmp(color->rgba,sunriseColor.rgba,3));
    CHECK(color->energy==sunriseColor.energy);
    sunriseColor=*color;
    ++changes;
}
static void reveal(void *p) { CHECK((uintptr_t)p==0x1d0000); sunriseHidden=false; }
static void conceal(void *p) { CHECK((uintptr_t)p==0x1d0000); sunriseHidden=true; }
static void testWeather(void) {
    static const char *names[]={
        route,"CityMaps/ME_13c36b98_001122334","CityMaps/ME_06a7bdeb_001122334455667",
        "CityMaps/ME_814a3248_0011223","CityMaps/ME_f3b88360_0011223344556677",
        "CityMaps/ME_5c086a66_001122334"};
    static const int temps[]={10,-20,-20,-20,-30,-20};
    static const float times[]={7,8,8,8,4.5f,8};
    for(unsigned i=0;i<6;i++) {
        CHECK(MEDayTemperature(names[i])==temps[i]);
        CHECK(MEDayInitialHour(names[i])==times[i]);
    }
    CHECK(MEDayTemperature("MainMenu")==0 && !MEGradientCity(NULL));
    CHECK(MEDaySource(names[4])==&meNoFog && MEDayFar(&meNoFog)==&meNoFogFar);
    CHECK(MEDayFar(&meReconquest)==&meReconquest && MEDayFar(&meSnow)==&meSnowFar);
    CHECK(MEGradientWeight(2,420,100)==.5f && MEGradientWeight(0,420,100)==0);
    CHECK(MEGradientWeight(1,420,100)==0 && MEGradientWeight(1,1095,300)==.5f);
    CHECK(MEGradientWeight(4,0,100)==.5f && MEGradientWeight(4,70,100)==1);
    CHECK(MEGradientWeight(4,225,400)==0 && MEGradientWeight(4,270,100)==0);
    MEDay cameraDay={0};
    strcpy(cameraDay.route,names[1]);
    MECamera orbit={.camera=camera};
    float y=117*sinf(52*.01745329252f);
    put((uintptr_t)camera+0x444,&y,4);
    MEDayCamera(&cameraDay,&api,&orbit);
    CHECK(cameraDay.height==y && cameraDay.pending && cameraDay.zoom==1);
    y=60;
    put((uintptr_t)camera+0x444,&y,4);
    MEDayCamera(&cameraDay,&api,&orbit);
    CHECK(cameraDay.height==y && cameraDay.zoom>0 && cameraDay.zoom<1);
    host.verifyCode=atmosphereVerify;
    sim.count=baseCells;
    word(address(0x102f8fea8),0x1b0000);
    typed(0x1b0000,0x10191d748,0x10191d800);
    typed(0x1c0000,0x101909438,0x101909538);
    word(0x1b05d8,0x1c0000);
    sim.signature=0x100e807b0;
    CHECK(!MEWeatherMask(&api,route,false) && maskCalls==0);
    sim.signature=0;
    sim.denied=0x1b05d8;
    CHECK(!MEWeatherMask(&api,route,false) && maskCalls==0);
    sim.denied=0;
    CHECK(!MEWeatherMask(&api,"MainMenu",false) && maskCalls==0);
    typed(0x60000,0x101901e70,0x101901ec0);
    typed(0x1d0000,0x1018ff640,0x1018ff888);
    word(0x1d000b,0);
    word(0x1d0028,0x1e0000);
    put(0x1d0014,meGradientItems[1].guid,16);
    put(0x1e0045,meGradientCurves[2].guid,16);
    sunriseColor=(MEGradientColor){{1,2,3,89},1.0f};
    baseCells=sim.count;
    MEDay day;
    expectPair(0,1,7.f/9);
    CHECK(MEDayInit(&day,&api,route,0) && day.mask);
    CHECK(maskCalls==1 && maskAmount==0 && fadeSeconds==2);
    CHECK(changes==1 && sunriseColor.rgba[3]==44 && !sunriseHidden);
    CHECK(MEDayStep(&day,&api,route,3) && maskCalls==1 && changes==1);
    expectPair(1,2,1);
    CHECK(MEDayHour(&day,12,4) && MEDayStep(&day,&api,route,4));
    CHECK(changes==2 && !sunriseColor.rgba[3] && sunriseHidden);
    word(0x1d000b,0x10);
    MEDayFinish(&day,&api);
    CHECK(maskCalls==2 && maskAmount==1 && fadeSeconds==0 && !day.route[0]);
    CHECK(changes==3 && sunriseColor.rgba[3]==89 && !sunriseHidden);
    MEDayFinish(&day,&api);
    CHECK(maskCalls==2);
}

static void *lightResolve(const char *sym,uintptr_t at) {
    if(at==sim.missing) return NULL;
    switch(at) {
        case 0x102f904d8:case 0x102dcabd0:return (void *)address(at);
        case 0x1010ac2d0:return getTemplate;
        case 0x100fb04d0:return isBaked;
        case 0x100fafac0:return lightProbe;
        case 0x100d0e630:return blendSets;
        case 0x100e807b0:return applyMask;
        case 0x101018560:return findGradient;
        case 0x100f8c5d0:return gradientColor;
        case 0x100f8c670:return tint;
        case 0x100ff4540:return conceal;
        case 0x100ff4560:return reveal;
        default:return resolve(sym,at);
    }
}
int main(void) {
    @autoreleasepool {
        load();
        host.resolve=lightResolve;
        word(address(0x102dcabd0)+0x118,1);
        expectPair(0,1,7.f/9);
        for(unsigned i=0;i<5;++i) {
            typed(sceneAt(i),0x10191b278,0x10191b478);
            typed(wrapperAt(i),0x10191efa8,0x10191f0a8);
            put(sceneAt(i)+0x45,meAutumn.fse[i],16);
            put(sceneAt(i)+0x1b0,meAutumn.day[i],16);
            word(sceneAt(i)+0x600,wrapperAt(i));
            put(wrapperAt(i)+0x160,meAutumn.day[i],16);
        }
        typed(0x160000,0x101916e68,0x101917000);
        word(address(0x102e8cd58),0x160000);
        word(0x1620b9,1);
        word(0x1621e0,0x180000);
        word(0x1621e8,1);
        baseCells=sim.count;
        CHECK(!MEIlluminate(&api,"MainMenu"));
        sim.guarded=true; CHECK(!MEIlluminate(&api,route)); sim.guarded=false;
        sim.missing=0x100d0e630; CHECK(!MEIlluminate(&api,route)); sim.missing=0;
        omitSecond=true; CHECK(!MEIlluminate(&api,route)); omitSecond=false;
        sim.denied=sceneAt(0)+0x45; CHECK(!MEIlluminate(&api,route));
        sim.denied=wrapperAt(1)+0x160; CHECK(!MEIlluminate(&api,route)); sim.denied=0;
        CHECK(!blends && !probes);
        wrongFactor=true; CHECK(!MEIlluminate(&api,route)); wrongFactor=false;
        CHECK(blends==1 && !probes);
        noBake=true; CHECK(MEIlluminate(&api,route)); noBake=false;
        CHECK(blends==2 && !probes);
        CHECK(MEIlluminate(&api,route));
        CHECK(blends==3 && probes==1 && MEIsIdle(&api,ME_NONE));
        testDay();
        testWeather();
    }
    return 0;
}

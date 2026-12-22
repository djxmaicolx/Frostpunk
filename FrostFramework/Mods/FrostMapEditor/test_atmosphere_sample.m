#define main liquid_fixture_main
#include "test_liquid.m"
#undef main
#include "AtmosphereSample.h"
static void *sampleResolve(const char *sym,uintptr_t at) {
    if(at==0x102dcabd0 && !strcmp(sym,"gSceneParametersManager")) return (void *)address(at);
    return NULL;
}
int main(void) {
    @autoreleasepool {
        load();
        host.resolve=sampleResolve;
        uintptr_t m=address(0x102dcabd0);
        MEAtmosphereSample s;
        CHECK(!MEAtmosphereRead(&host,&s));
        word(m+0x118,1); word(m+0x40,2); word(m+0x38,0x700000);
        word(m+0xe8,1); word(m+0xe0,0x701000);
        uint8_t ids[32]={0x3b,0x2b,0x81,0xc9,[16]=0x52,0xc5,0x19,0x3f};
        put(0x700000,ids,32);
        float x=7.f/9;
        put(0x701000,&x,4);
        CHECK(MEAtmosphereRead(&host,&s) && s.count==2 && s.weights==1);
        CHECK(!memcmp(ids,s.ids,32) && s.factors[0]==x);
        MEAtmosphereReport(&host,true);
        MEAtmosphereReport(&host,false);
        sim.guarded=true; CHECK(!MEAtmosphereRead(&host,&s)); sim.guarded=false;
        sim.denied=m+0x38; CHECK(!MEAtmosphereRead(&host,&s)); sim.denied=0;
        word(m+0x40,9); CHECK(!MEAtmosphereRead(&host,&s)); word(m+0x40,2);
        word(m+0xe8,8); CHECK(!MEAtmosphereRead(&host,&s)); word(m+0xe8,1);
        x=NAN; put(0x701000,&x,4); CHECK(!MEAtmosphereRead(&host,&s));
        word(m+0xe8,0); word(m+0x40,1);
        CHECK(MEAtmosphereRead(&host,&s) && !s.weights && s.count==1);
        word(m+0x38,UINTPTR_MAX-2); CHECK(!MEAtmosphereRead(&host,&s));
    }
    return 0;
}

#pragma once
/* Equivale únicamente a la rama de pausa del panel de tiempo. No se fuerza
 * la pausa en Superviviente. La reanudación sigue en manos del anfitrión. */
typedef void (*MPPauseFunction)(void *,bool,bool);
typedef bool (*MPPausingPanel)(const void *);

static int MPUserPaused(uintptr_t *system) {
    uint8_t paused=0;
    if(!MPProbeSystem(0x102dbf120,0x101816c98,0x101816db8,system) ||
       !services->read(*system+0xe0,&paused,1) || paused>1) return -1;
    return paused;
}
/* El valor 0 en red significa que no conocemos la marcha local. */
static unsigned MPReadSpeed(void) {
    uintptr_t game=FFMenuAddress(0x102dbcc60,services->slide),timer=0,config=0;
    float rate=0,rates[3];
    if(!game || !services->read(game+0x3f0,&timer,8) || !timer || timer>UINTPTR_MAX-0xd4 ||
       !services->read(timer+0xd0,&rate,4) || !isfinite(rate) || rate<=0 ||
       !services->read(FFMenuAddress(0x10174fbd0,services->slide),&config,8) ||
       config!=FFMenuAddress(0x102dc8100,services->slide) ||
       !services->read(config+0x204,rates,sizeof rates)) return 0;
    for(unsigned i=0;i<3;i++) if(rate==rates[i]) return i+1;
    return 0;
}
static bool MPClockProfile(void) {
    return services->verifyCode(0x10053a70e,160,"f336fade1be488f8ce6f0217c352a17188f349667318bbf2aa67a5b739dcaae2");
}
typedef void (*MPSpeedFunction)(void *,int);
static bool MPChangeClock(const FFTrainerSnapshot *city,bool paused,unsigned speed) {
    FFTrainerSnapshot current;
    uintptr_t clock=0,difficulty=0,controller=0,check=0;
    uint8_t restricted=1;
    int32_t sequence=-1;
    if(!NSThread.isMainThread || MPSnapshot(&current,YES) || !MPSameCity(city,&current) ||
       MPUserPaused(&clock)!=(speed?0:(int)!paused) || speed>3 || (speed && (!MPReadSpeed() || !MPClockProfile())) ||
       !MPProbeSystem(0x102db9f60,0x1017a9578,0x1017a9698,&difficulty) ||
       !services->read(difficulty+0x48,&restricted,1) || restricted ||
       !services->read(FFMenuAddress(0x102ddbf18+0xb8,services->slide),&sequence,4) || sequence ||
       !services->read(current.state+0x18,&controller,8) ||
       !FFMenuType(MPRead,NULL,controller,services->slide,0x101815bd0,0x101815d78) ||
       !services->verifyCode(0x100b04722,112,"27ea233fadbc0465ef7fa53578a4ea55823c0743669dc89410e9249fa0267ecb") ||
       !services->verifyCode(0x1000f61b0,79,"a6df960d586ab233a5f36929e5457ef2c4117d7de41c05d490ba2ac7438f2bcb") ||
       !services->verifyCode(0x10053a56e,230,"f17b6d140c868d11f7ed1d47272b803d0ded45447f00595560732e3e763f2008"))
        return false;
    MPPausingPanel blocked=(MPPausingPanel)services->resolve(
        "_ZNK21FrostpunkUIController23IsAnyPausingPanelOpenedEv",0x1000f61b0);
    MPPauseFunction pause=(MPPauseFunction)services->resolve(
        "_ZN19FrostpunkTimeSystem12SetUserPauseEbb",0x10053a56e);
    if(!blocked || !pause || blocked((void *)controller)) return false;
    MPSpeedFunction setSpeed=(MPSpeedFunction)services->resolve(
        "_ZN19FrostpunkTimeSystem12SetGameSpeedE10eGameSpeed",0x10053a74e);
    if(speed && !setSpeed) return false;
    char label[32];
    snprintf(label,sizeof label,"MPPause-%u",++actionNumber);
    if(services->claim(label)) return false;
    if(speed) setSpeed((void *)clock,(int)speed-1);
    else pause((void *)clock,paused,false);
    BOOL ok=!MPSnapshot(&current,NO) && MPSameCity(city,&current) && MPUserPaused(&check)==(int)paused && check==clock && (!speed || MPReadSpeed()==speed);
    const char *detail=NULL;
    BOOL receipt=services->publish(@{@"run":@(services->run),@"kind":speed?@"MPSpeed":@"MPPause",@"speed":@(speed),@"paused":@(paused),@"verified":@(ok)},label,&detail);
    fprintf(stderr,"[FrostMultiplayer] WORLD_CLOCK speed=%u pause=%d verified=%d receipt=%d\n",speed,paused,ok,receipt);
    return ok;
}

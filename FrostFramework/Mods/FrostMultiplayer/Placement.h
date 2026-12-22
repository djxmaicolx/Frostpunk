#pragma once
/* Perfil de Una ciudad. Se comprueba antes de aceptar la modalidad. */
static bool MPWorldProfile(void) {
    return MPProbeProfile() && MPClockProfile() && services->verifyCode(0x100285e6a,320,"9d0b37629f36a09281b794483d3c7baead57ec584317efd0c403e47d0e4e0530") &&
        services->verifyCode(0x100286696,200,"c73a135e66044147faab5c2073505528b0691b9d6049e1013794b3c5ff04fde3") &&
        services->verifyCode(0x100286060,1072,"a0eb8e856059fbc33ce7e5fe7a379bc16ff8c3d4c19e27aa599c1084fe936057") &&
        services->verifyCode(0x1002865e6,130,"716cc1e3f9081d3b891312030be161590c32005406dc890a872d924c3e5271a0") &&
        services->verifyCode(0x1004f1d00,30,"693ea912b001ef0b3c3330d657b11f503dd282e749677bc26b752db76b54aeab") &&
        services->verifyCode(0x10029cdf2,26,"e424c85e28531c28814e3a91d8c3bf0b5feb60af6758e7a7a971977ebe96b221") &&
        services->verifyCode(0x10063371a,486,"5f3cbe5ab47133f944193e9ca7a93b9e0e4cc18022f7c0b794a7c81ddce8af5c") &&
        services->verifyCode(0x100285af4,886,"ce77c112e32fc5123ff5c16eee7ee14a167c9240c0975998201b3f415179ff8c") &&
        services->verifyCode(0x1006342ce,98,"1e41875a5e0727210064a49fe9c81cf903f08fd3eb8b29b058f31002e32a09a9") &&
        services->verifyCode(0x100ff46f0,28,"354fbaf22963ec9e117d261643d4626ab7732b29125ba91660dfebb88add8ac8") &&
        services->verifyCode(0x1005ebd80,32,"d70f03a956580a93ab8bb5538cc8e0ebf7e3594dcaabd68055e58ddbb325f6f5") &&
        services->verifyCode(0x100b36220,32,"1ed2823dae96f133f2beb06749e01f4e8374dc559033ac106005b247c8e43266") &&
        services->verifyCode(0x1002d9d7a,88,"6ed8cb76d34ee60f94c55f0fcdd63fe162bf50cfe2fce0b2f3821c856be6b750");
}

/* La barra de recursos puede desaparecer al abrir un panel. Comprobar
 * por separado la identidad de la partida antes de consultar el libro. */
static uintptr_t MPActiveController(const FFTrainerSnapshot *city,bool *ended) {
    uintptr_t game=FFMenuAddress(0x102dbcc60,services->slide),state=0,controller=0,final=0;
    int index=-1,phase=-1;
    if(!game || !city->state || services->guard(NO) ||
       !FFMenuType(MPRead,NULL,game,services->slide,0x101808b28,0x101808ae0) ||
       !services->read(game+0x438,&index,4) || index<0 || index>=5 ||
       !services->read(game+0x410+8*index,&state,8) || state!=city->state ||
       !FFMenuType(MPRead,NULL,state,services->slide,0x1017cf188,0x1017cf228) ||
       !services->read(state+0x50,&phase,4) || phase!=3) return 0;
    if(services->read(state+0x58,&final,8) && final) { *ended=true; return 0; }
    if(!services->read(state+0x18,&controller,8) ||
       !FFMenuType(MPRead,NULL,controller,services->slide,0x101815bd0,0x101815d78)) return 0;
    return controller;
}
static bool MPCloseLawBook(uintptr_t controller) {
    uintptr_t panel=0;
    uint8_t open=0;
    int number=0;
    if(!controller || !services->read(controller+0x70+67*8,&panel,8) ||
       !FFMenuType(MPRead,NULL,panel,services->slide,0x1018d8870,0x1018d8a08) ||
       !services->read(panel+0xc8,&number,4) || number!=67 ||
       !services->read(panel+0x30,&open,1) || open!=1 || services->guard(YES)) return false;
    MPClick closeBook=(MPClick)services->resolve(
        "_ZN25FrostpunkUISociotechPanel19OnClosePanelClickedEP21UIAdditionalEventInfo",0x100b36220);
    if(!closeBook) return false;
    closeBook((void *)panel,NULL);
    return true;
}
static uintptr_t MPEntry(const uint8_t guid[16]) {
    uintptr_t cfg=FFMenuAddress(0x102dbadd8,services->slide),slot=0,list=0;
    int n=0;
    if(!cfg || !services->read(FFMenuAddress(0x10174fb78,services->slide),&slot,8) || slot!=cfg ||
       !services->read(cfg+0xa8,&list,8) || !list || (list&7) ||
       !services->read(cfg+0xb0,&n,4) || n<=0 || n>2048 || list>UINTPTR_MAX-n*0x30) return 0;
    for(int i=0;i<n;i++) {
        uint8_t id[16];
        uintptr_t entry=list+0x30*i;
        if(!services->read(entry+0x18,id,16)) return 0;
        if(!memcmp(id,guid,16)) return entry;
    }
    return 0;
}
static bool MPOnlyGhost(uintptr_t system,void *ghost) {
    uintptr_t array=0,item=0;
    int n=0;
    return ghost && services->read(system+0x2068,&n,4) && n==1 &&
        services->read(system+0x2060,&array,8) && array &&
        services->read(array,&item,8) && item==(uintptr_t)ghost;
}
typedef void *(*MPTemplateFn)(const void *);
typedef bool (*MPAllowedFn)(void *,const void *,void *);
typedef bool (*MPLocationFn)(const void *,const void *,const float *,float,const void *,void *,void *);
typedef void *(*MPStartFn)(void *,void *);
typedef void (*MPGhostFn)(void *,void *,const float *,float,void *);
typedef bool (*MPFinishFn)(void *,void *,void *);
typedef void (*MPCancelFn)(void *,void *);
typedef void (*MPDestroyFn)(void *);

/* Reproducir la operación del pintor local. No tocar el saldo directamente
 * ni cancelar un fantasma que ya pertenecía al jugador. */
static bool MPTryPlacement(const FFTrainerSnapshot *anchor,MPBlueprint b,bool *busy,char label[32],
                           const char **stage,MPStock *before) {
    *stage="CATALOG";
    FFTrainerSnapshot snap;
    uintptr_t system=0,placement=0,controller=0;
    int count=-1,sequence=-1;
    uintptr_t entry=MPEntry(b.guid);
    if(!entry) return false;
    *stage="CONTEXT";
    if(!MPValidItem(b) || !NSThread.isMainThread || MPSnapshot(&snap,YES) ||
       !MPSameCity(anchor,&snap) || !MPProbeSystem(0x102dbfd28,0x101835070,0x1018351c8,&system) ||
       !MPProbeSystem(0x102dbacc0,0x1017c3cf8,0x1017c3e80,&placement) ||
       !services->read(placement+0x2068,&count,4) || count<0 ||
       !services->read(FFMenuAddress(0x102ddbf18+0xb8,services->slide),&sequence,4) ||
       !services->read(snap.state+0x18,&controller,8)) return false;
    *before=MPExport(&snap);
    *stage="PANEL_CHECK";
    MPPausingPanel blocked=(MPPausingPanel)services->resolve(
        "_ZNK21FrostpunkUIController23IsAnyPausingPanelOpenedEv",0x1000f61b0);
    if(!blocked) return false;
    if(count || sequence || blocked((void *)controller)) { *busy=true; return false; }
    *stage="PROFILE";
    MPTemplateFn lookup=(MPTemplateFn)services->resolve(
        "_ZNK35FrostpunkConstructibleBuildingEntry19GetBuildingTemplateEv",0x10029cdf2);
    MPAllowedFn allowed=(MPAllowedFn)services->resolve(
        "_ZN23FrostpunkBuildingSystem27IsBuildingTypeConstructibleEPK14EntityTemplateP22FrostpunkGameErrorList",0x10063371a);
    MPLocationFn valid=(MPLocationFn)services->resolve(
        "_ZNK32FrostpunkBuildingPlacementSystem23IsValidBuildingLocationEPK14EntityTemplateRK6VectorfPK6EntityP22FrostpunkGameErrorListP8DynarrayI13LocalizedTextE",0x100285af4);
    MPStartFn start=(MPStartFn)services->resolve(
        "_ZN32FrostpunkBuildingPlacementSystem22StartBuildingPlacementEP14EntityTemplate",0x100285e6a);
    MPGhostFn move=(MPGhostFn)services->resolve(
        "_ZN32FrostpunkBuildingPlacementSystem17SetGhostPlacementEP6EntityRK6VectorfS1_",0x100286696);
    MPFinishFn finish=(MPFinishFn)services->resolve(
        "_ZN32FrostpunkBuildingPlacementSystem23FinishBuildingPlacementEP6EntityP22FrostpunkGameErrorList",0x100286060);
    MPCancelFn cancel=(MPCancelFn)services->resolve(
        "_ZN32FrostpunkBuildingPlacementSystem23CancelBuildingPlacementEP6Entity",0x1002865e6);
    /* Destructor privado, comprobado por firma de código y ASLR. */
    MPDestroyFn destroy=(MPDestroyFn)FFMenuAddress(0x1004f1d00,services->slide);
    if(!lookup || !allowed || !valid || !start || !move || !finish || !cancel || !destroy ||
       !MPWorldProfile()) return false;
    *stage="CLAIM";
    snprintf(label,32,"MPBuild-%u",++actionNumber);
    if(services->claim(label)) { label[0]=0; return false; }
    *stage="TEMPLATE";
    void *tpl=lookup((void *)entry),*p=(void *)placement;
    uint8_t guid[16];
    if(!MPTemplateID((uintptr_t)tpl,guid) || memcmp(guid,b.guid,16)) return false;
    _Alignas(16) float pos[4]={b.x,b.y,b.z,1};
    _Alignas(16) int32_t errors[6]={0};
    bool placed=false;
    if(!allowed((void *)system,tpl,errors)) *stage="TYPE_CHECK";
    else if(!valid(p,tpl,pos,b.yaw,NULL,errors,NULL)) *stage="LOCATION_CHECK";
    else {
        *stage="START_GHOST";
        void *ghost=start(p,tpl);
        if(MPOnlyGhost(placement,ghost)) {
            move(p,ghost,pos,b.yaw,NULL);
            *stage="MOVE_GHOST";
            if(MPOnlyGhost(placement,ghost)) {
                placed=finish(p,ghost,errors);
                *stage=placed?"PLACED":"FINISH";
            }
            if(!placed && MPOnlyGhost(placement,ghost)) cancel(p,ghost);
        }
    }
    if(errors[3]>0) destroy(errors);
    return placed;
}

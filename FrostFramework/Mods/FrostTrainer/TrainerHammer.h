#pragma once
// HUD 4172fc94. El acceso del mod y Ajustes comparten padre en el HUD.
static uintptr_t FFMenuChild(uintptr_t parent,const char *name,uintptr_t vtable,uintptr_t type)
{
    uintptr_t node=0,previous=0;
    if (!parent || !host->read(parent+0x220,&node,8)) return 0;
    for (unsigned i=0;node && i<32;i++) {
        uintptr_t links[3];
        if (node>UINTPTR_MAX-0x275 || !host->read(node+0x230,links,24) ||
            links[0]!=parent || links[1]!=previous) return 0;
        if (FFNamed(node,name))
            return FFMenuType(FFTrainerReader,NULL,node,host->slide,vtable,type)?node:0;
        previous=node; node=links[2];
    }
    return 0;
}

// Resolver en cada lectura. No trasladar coordenadas del HUD a la tarjeta.
static uintptr_t FFSettingsHammer(void)
{
    uintptr_t corner=0;
    if (!FFHUDRoot(host,FFTrainerReader,FFNamed,"TOP_LEFT_static",&corner)) return 0;
    uintptr_t strip=FFMenuChild(corner,"TOP_LEFT_BUTTONS",0x1019057c0,0x101906018);
    if (!FFMenuChild(strip,"INGAME_MENU_BUTTON",0x10190f728,0x10190fb40)) return 0;
    return FFMenuChild(strip,"FFTR_SETTINGS",0x10190f728,0x10190fb40);
}

// Sólo componentes visibles en el estado normal de la plantilla. Hay otros
// big_* ocultos por diseño al nivel del botón. Nunca tocar esos ni Ajustes.
static unsigned FFRestoreHammerParts(FFHUDMethods api,uintptr_t tool)
{
    static const struct { unsigned parent; const char *name; bool container; } parts[]={
        {0,"left_clip",true},{0,"right_clip",true},{2,"move_element",true},
        {1,"big_stroke",false},{3,"big_stroke",false},{0,"blur",false},
        {0,"bg",false},{0,"stroke",false},{0,"icon",false}
    };
    uintptr_t nodes[1+sizeof parts/sizeof parts[0]]={tool};
    unsigned restored=0;
    for (unsigned i=0;i<sizeof parts/sizeof parts[0];i++) {
        uintptr_t parent=nodes[parts[i].parent];
        if (!parent) continue;
        bool group=parts[i].container;
        uintptr_t node=FFMenuChild(parent,parts[i].name,group?0x1019057c0:0x10191a270,
                                    group?0x101906018:0x10191a688);
        uint32_t flags=0;
        if (!node || !host->read(node+0x270,&flags,4)) continue;
        if (!(flags&1)) {
            if (!FFHUDShow(host,api,node,true)) continue;
            restored++;
        }
        nodes[i+1]=node;
    }
    return restored;
}

// Para versiones de cityHUD 3 sin la plantilla nativa.
static BOOL FFStyleHammer(uintptr_t tool,CGFloat factor,FFPaintNode paint)
{
    // DISC y RING de cityHUD usan los mismos recortes 13,7 y 13,6
    // de VariousHUDPanelsAtlas que bg y stroke de INGAME_MENU_BUTTON.
    uintptr_t disc=FFMenuChild(tool,"DISC",0x10191a270,0x10191a688),ring=FFMenuChild(tool,"RING",0x10191a270,0x10191a688);
    uintptr_t icon=FFMenuChild(tool,"ICON",0x10191a270,0x10191a688);
    if (!disc || !ring || !icon || !host->verifyCode(0x100e11490,256,
        "e8f02cedc3da687a64c509171e30f57675f6d4cda180e10e19b83cfba635cd8e")) return NO;
    void (*scale)(void *,float,float,float)=host->resolve("_ZN9UIElement8SetScaleEfff",0x100e11490);
    if (!scale) return NO;
    // El control cuadrado mide 26. Igualar los 36 de Ajustes antes
    // de aplicar su escala. Los tres recortes tienen el mismo centro.
    float size=36.f/26;
    scale((void *)tool,size*factor,size*factor,1);
    scale((void *)disc,1/size,1/size,1);
    scale((void *)ring,1/size,1/size,1);
    scale((void *)icon,1.08f/size,1.08f/size,1);
    paint((void *)disc,0,0,0,204.f/255);
    paint((void *)ring,1,1,1,63.f/255);
    paint((void *)icon,1,1,1, .62f);
    return YES;
}

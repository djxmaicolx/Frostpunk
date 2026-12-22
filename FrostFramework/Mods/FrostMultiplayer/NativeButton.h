#pragma once
/* Perfil macOS 381A9DB7. El panel 88 contiene la raíz de la plantilla en un
 * SafePtr. Leer solo sus hijos inmediatos sin retener widgets entre muestras. */
static bool MPWidgetName(uintptr_t widget,const char *name) {
    uintptr_t str=0;
    char buffer[32];
    size_t n=strlen(name)+1;
    return n<=sizeof buffer && services->read(widget+0x1d8,&str,8) && str && str<=UINTPTR_MAX-n &&
           services->read(str,buffer,n) && !memcmp(buffer,name,n);
}

static bool MPNativeButton(uint32_t *flags) {
    FFMenuSnapshot menu;
    uintptr_t safe=0,root=0,first=0,last=0,verify=0;
    uint32_t panelFlags=0;
    if(!MPMain(&menu) || menu.panel>UINTPTR_MAX-0xb0 ||
       !services->read(menu.panel+0xa8,&safe,8) || !safe || safe>UINTPTR_MAX-8 ||
       !services->read(safe,&root,8) || root>UINTPTR_MAX-0x274 ||
       !FFMenuType(MPRead,NULL,root,services->slide,0x1019057c0,0x101906018) ||
       !MPWidgetName(root,"EXT_MAIN_MENU_PANEL") ||
       !services->read(root+0x270,&panelFlags,4) || (panelFlags&9)!=9 ||
       !services->read(root+0x220,&first,8) || !services->read(root+0x228,&last,8)) return false;
    uintptr_t prev=0,child=first,button=0;
    for(int n=0;child && n<48;n++) {
        uintptr_t links[3];
        if(child>UINTPTR_MAX-0x274 || !services->read(child+0x230,links,sizeof links) ||
           links[0]!=root || links[1]!=prev) return false;
        if(FFMenuType(MPRead,NULL,child,services->slide,0x10190f728,0x10190fb40) &&
           MPWidgetName(child,"FFMP_LOBBY_BUTTON")) {
            if(button) return false;
            button=child;
        }
        prev=child;
        child=links[2];
    }
    return button && !child && prev==last && services->read(button+0x270,flags,4) &&
           (*flags&0x209)==0x209 && services->read(button+0x230,&verify,8) && verify==root &&
           services->read(safe,&verify,8) && verify==root &&
           services->read(menu.panel+0xa8,&verify,8) && verify==safe;
}

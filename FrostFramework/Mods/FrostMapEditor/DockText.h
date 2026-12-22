#pragma once
#import "NativeTools.h"

/* El lector de cadenas estáticas omite algunos caracteres en el perfil Mac.
 * Reenviar en UTF-16 solamente al montar una página, nunca en cada fotograma. */
static inline void MEDockText(MELiquid *a, MENativeBuild *h, NSString *summary) {
    if(!MENativeAttached(a,h) || !MENativeIdentity(a,h->dock,h->screen,false)) return;
    MEChildText(a,h,h->dock.item,"FFME_TOTAL",summary);
    MEChildText(a,h,h->dock.item,"TITLE_HAMMER",@"Construcción  [B]");
}

static inline void MEPageText(MELiquid *a, MENativeBuild *h, NSArray *rows,NSArray *tabs,NSArray *pages) {
    if(!MENativeAttached(a,h) || h->page>=h->count || h->page>=pages.count ||
       !MENativeIdentity(a,h->bar,h->screen,false)) return;
    for(unsigned i=0;i<h->groups && i<tabs.count;i++) {
        unsigned page=[tabs[i] unsignedIntValue];
        if(page>=pages.count || ![pages[page] count]) continue;
        unsigned index=[pages[page][0] unsignedIntValue];
        if(index<rows.count && MENativeIdentity(a,h->tabs[i],h->bar.item,true))
            MEChildText(a,h,h->tabs[i].item,"TEXT",rows[index][@"category"]);
    }
    for(unsigned i=0;i<h->items[h->page] && i<[pages[h->page] count];i++) {
        unsigned index=[pages[h->page][i] unsignedIntValue];
        MENativeNode node=h->picks[h->page][i];
        if(index<rows.count && MENativeIdentity(a,node,h->bar.item,true))
            MEChildText(a,h,node.item,"TEXT",rows[index][@"name"]);
    }
}

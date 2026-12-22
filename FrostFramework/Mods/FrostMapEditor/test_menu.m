/* Simulación de MainMenu. Solo estos dobles ven las direcciones de la prueba. */
#include "menu.h"
#include <assert.h>

static MEVisibility simulatedVisibility;
static bool allow;
static const char *checkGuard(BOOL lua) { return allow && lua ? NULL : "BLOCKED"; }
static BOOL verify(uintptr_t at,size_t length,const char *digest) {
    return at==0x100c36530 && length==465 &&
           !strcmp(digest,"68a5fce2963848f9c24d905c362aa58797ab50ae353df2d2c1b82629fe7b0c23");
}
static void *resolve(const char *symbol,uintptr_t at) {
    return at==0x100c36530 && !strcmp(symbol,"_ZN9UIElement10SetVisibleEbbb") ? simulatedVisibility : NULL;
}
static FFModHostV1 testHost={.version=1,.verifyCode=verify,.resolve=resolve,.guard=checkGuard};

void beginTest(intptr_t slide,BOOL (*read)(uintptr_t,void *,size_t),MEVisibility set,MEOpenMap openMap) {
    assert(!MEStartMenu(nil,&testHost,openMap));
    testHost.slide=slide;
    testHost.read=read;
    simulatedVisibility=set;
    meMenuHost=&testHost;
    meOpenMap=openMap;
    MEResetMenu();
}
bool pollTest(int focus,bool ready) {
    allow=ready;
    MEPollMenu(focus);
    return MEOwnsMenu();
}
void endTest(void) { MEStopMenu(); }

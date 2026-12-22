#pragma once
#import <objc/runtime.h>
/* r4.3 ya arbitra teclado y ratón en sendEvent:. Ampliar exclusivamente
 * hitTest: del contenedor propio en el menú, sin sustituir el hook de SDL. */
@protocol MPFrameworkView
- (int)scene;
@end
static __weak NSView *menuView;
static Method menuMethod;
static IMP menuOriginal;
static NSView *MPMenuHit(NSView *parent,SEL cmd,NSPoint point) {
    NSView *view=menuView;
    if(view && view.superview==parent && !view.hidden && !parent.hidden &&
       [(id<MPFrameworkView>)parent scene]==1) {
        NSView *hit=[view hitTest:[parent convertPoint:point fromView:parent.superview]];
        if(hit) return hit;
    }
    return ((NSView *(*)(id,SEL,NSPoint))menuOriginal)(parent,cmd,point);
}
static BOOL MPAttach(NSView *view) {
    Class cls=NSClassFromString(@"FFOverlayView");
    if(!cls || view.superview.class!=cls || ![view.superview respondsToSelector:@selector(scene)] ||
       menuMethod || !NSThread.isMainThread) return NO;
    Method method=class_getInstanceMethod(cls,@selector(hitTest:));
    Method base=class_getInstanceMethod(NSView.class,@selector(hitTest:));
    if(!method || method==base || strcmp(method_getTypeEncoding(method),method_getTypeEncoding(base))) return NO;
    IMP original=method_getImplementation(method);
    Dl_info origin={0},host={0};
    if(!dladdr((void *)original,&origin) || !dladdr((void *)services->guard,&host) ||
       origin.dli_fbase!=host.dli_fbase) return NO;
    menuOriginal=original; menuView=view; menuMethod=method;
    method_setImplementation(method,(IMP)MPMenuHit);
    return YES;
}
static void MPDetach(void) {
    if(menuMethod && method_getImplementation(menuMethod)==(IMP)MPMenuHit)
        method_setImplementation(menuMethod,menuOriginal);
    menuMethod=NULL; menuView=nil;
}

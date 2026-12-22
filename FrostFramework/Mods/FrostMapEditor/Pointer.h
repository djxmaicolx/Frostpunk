#pragma once
/* Un gesto tiene un dueño desde que se pulsa hasta que se suelta.
 * Un arrastre de ficha no comparte los deltas del desplazamiento de cámara. */
typedef struct {
    NSPoint from;
    BOOL dragging;
} MEGrab;

static bool METhreshold(MEGrab *grab,NSPoint location) {
    if(!grab->dragging) grab->dragging=hypot(location.x-grab->from.x,location.y-grab->from.y)>=4.;
    return grab->dragging;
}
static bool MEMapPoint(NSPoint p,NSRect bounds,BOOL flipped,float *x,float *y) {
    if(!NSPointInRect(p,bounds) || NSIsEmptyRect(bounds)) return false;
    *x=(p.x-NSMinX(bounds))/NSWidth(bounds);
    *y=(p.y-NSMinY(bounds))/NSHeight(bounds);
    if(!flipped) *y=1-*y;
    return true;
}

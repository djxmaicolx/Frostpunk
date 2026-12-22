#pragma once
#include <math.h>

/* El cursor de 24 unidades se desplaza dentro de una pista de 148. El
 * porcentaje se calcula sobre el rectángulo que Liquid realmente dibujó. */
static inline double MEBrushPointer(NSRect track, CGFloat x) {
    if(NSIsEmptyRect(track) || !isfinite(x) || !isfinite(NSMinX(track)+NSWidth(track))) return NAN;
    double fraction=((x-NSMinX(track))/NSWidth(track)*148.-12.)/124.;
    return fmax(0.,fmin(1.,fraction));
}

static inline double MEBrushFromTrack(bool radius,double fraction) {
    double f=fmax(0.,fmin(1.,fraction));
    /* Reservar más recorrido a cambios de altura pequeños. */
    return radius ? (.5+round(f*127.)*.5) : (1.+round(f*f*1279.))/20.;
}

static inline double MEBrushToTrack(bool radius,double meters) {
    double f=radius?(meters-.5)/63.5:(meters-.05)/63.95;
    f=fmax(0.,fmin(1.,f));
    return radius?f:sqrt(f);
}

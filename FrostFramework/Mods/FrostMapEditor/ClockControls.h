#pragma once
#import <Foundation/Foundation.h>
#include <math.h>

/* Tiempo de la vista privada, en minutos. Los saltos no cambian de día
 * en la campaña. Se conserva la última velocidad para reanudar con Espacio. */
static inline NSInteger MEClockPreset(NSString *key) {
    if([key isEqual:@"DAWN"]) return 270;
    if([key isEqual:@"AM"]) return 420;
    if([key isEqual:@"NOON"]) return 720;
    if([key isEqual:@"PM"]) return 1080;
    if([key isEqual:@"NIGHT"]) return 1380;
    return -1;
}
static inline NSInteger MEClockMinute(float hour) {
    return isfinite(hour) && hour>=0 && hour<24 ? MIN(1439,(int)floor((double)hour*60+.0001)) : 0;
}
static inline NSInteger MEClockNudge(float hour,bool forward) {
    return (MEClockMinute(hour)+(forward?15:1425))%1440;
}
static inline NSString *MEClockPhase(NSInteger minute) {
    if(minute<225 || minute>=1230) return @"NIGHT";
    if(minute<345) return @"DAWN";
    if(minute<570) return @"AM";
    if(minute<900) return @"NOON";
    return @"PM";
}
static inline void MEClockLabels(NSMutableDictionary *values,NSInteger minute,int degrees) {
    values[@"PHASE"]=@"Modo edición";
    values[@"CLOCK"]=[NSString stringWithFormat:@"%02ld:%02ld",(long)minute/60,(long)minute%60];
    values[@"NIGHT_ART"]=@(minute<300 || minute>=1260);
    int magnitude=abs(MAX(-99,MIN(99,degrees)));
    values[@"TEMPERATURE_SIGN"]=degrees<0?@"-":degrees>0?@"+":@"";
    values[@"TEMPERATURE_TENS"]=magnitude>=10?@(magnitude/10).stringValue:@"";
    values[@"TEMPERATURE"]=@(magnitude%10).stringValue;
}

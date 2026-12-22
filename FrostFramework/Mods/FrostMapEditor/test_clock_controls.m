#import "ClockControls.h"
#include <assert.h>

int main(void) {
    @autoreleasepool {
        NSDictionary *hours=@{@"DAWN":@270,@"AM":@420,@"NOON":@720,@"PM":@1080,@"NIGHT":@1380};
        for(NSString *key in hours) {
            NSInteger minute=MEClockPreset(key);
            assert(minute==[hours[key] integerValue]);
            assert([MEClockPhase(minute) isEqual:key]);
        }
        assert(MEClockPreset(nil)<0 && MEClockPreset(@"RAISE")<0);
        for(int i=0;i<1440;i++) {
            float hour=i/60.f;
            assert(MEClockMinute(hour)==i);
            assert(MEClockNudge(hour,true)==(i+15)%1440);
            assert(MEClockNudge(hour,false)==(i+1425)%1440);
        }
        assert(MEClockMinute(nextafterf(24,0))==1439);
        NSMutableDictionary *values=[NSMutableDictionary dictionary];
        MEClockLabels(values,420,10);
        assert([values[@"PHASE"] isEqual:@"Modo edición"] && [values[@"CLOCK"] isEqual:@"07:00"]);
        assert([values[@"TEMPERATURE_SIGN"] isEqual:@"+"] && [values[@"TEMPERATURE_TENS"] isEqual:@"1"]);
        assert([values[@"TEMPERATURE"] isEqual:@"0"] && ![values[@"NIGHT_ART"] boolValue]);
        MEClockLabels(values,270,-30);
        assert([values[@"TEMPERATURE_SIGN"] isEqual:@"-"] && [values[@"TEMPERATURE_TENS"] isEqual:@"3"]);
        assert([values[@"CLOCK"] isEqual:@"04:30"] && [values[@"NIGHT_ART"] boolValue]);
        MEClockLabels(values,1439,-20);
        assert([values[@"TEMPERATURE_TENS"] isEqual:@"2"] && [values[@"CLOCK"] isEqual:@"23:59"]);
    }
    return 0;
}

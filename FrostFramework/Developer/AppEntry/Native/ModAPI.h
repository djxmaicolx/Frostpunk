#ifndef FF_MOD_API_H
#define FF_MOD_API_H
#import <Cocoa/Cocoa.h>

 

typedef struct {
    uint32_t version;
    const char *run;
    intptr_t slide;
    BOOL (*read)(uintptr_t,void *,size_t);
    void *(*resolve)(const char *,uintptr_t);
    BOOL (*verifyCode)(uintptr_t,size_t,const char *);
    const char *(*guard)(BOOL);
    BOOL (*inCity)(void);
    const char *(*claim)(const char *);
    BOOL (*publish)(NSDictionary *,const char *,const char **);
} FFModHostV1;

@protocol FFCityMod <NSObject>
@property(readonly) BOOL expanded;
- (void)dismiss;
- (void)cityTick;
- (NSString *)unavailableReason;
@optional
- (BOOL)ownsMenuScreen;
@end

typedef NSView<FFCityMod> *(*FFCreateModV1)(const FFModHostV1 *,NSRect);
NSView<FFCityMod> *FrostCreateModV1(const FFModHostV1 *host, NSRect bounds);
#endif

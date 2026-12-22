#pragma once
#import "Tools.h"

/* Solo se intercambian documentos JSON con el controlador local. Cada
 * revisión puede tener una orden pendiente y nunca se reenvía sola. */
@interface FFMapMailbox : NSObject {
    NSString *directory;
    NSUInteger serial, cursorSequence;
    CFTimeInterval cursorExpiry;
    BOOL cursorPending;
    NSString *pending;
    CFTimeInterval expires;
}
@property(copy) NSString *document;
- (BOOL)send:(NSDictionary *)command custom:(BOOL)custom;
- (NSDictionary *)poll;
- (void)abandon;
- (BOOL)sample:(NSDictionary *)command custom:(BOOL)custom;
- (NSDictionary *)cursor;
- (NSData *)height;
- (NSData *)terrainFile:(NSString *)name;
@end
@implementation FFMapMailbox
- (instancetype)init {
    if((self=[super init])) {
        const char *path=getenv("FF_ORIGINAL_CONSOLE_DIRECTORY");
        if(!path) return nil;
        directory=[@(path) stringByAppendingPathComponent:@"Editor"];
        if(![directory.stringByResolvingSymlinksInPath isEqual:directory]) return nil;
    }
    return self;
}
- (BOOL)send:(NSDictionary *)command custom:(BOOL)custom {
    if(pending) return NO;
    NSDictionary *data=@{@"document":self.document?:(custom?@"custom":@"new"),@"command":command};
    NSData *encoded=[NSJSONSerialization dataWithJSONObject:data options:0 error:NULL];
    if(!encoded.length || encoded.length>131072) return NO;
    NSString *file=[directory stringByAppendingPathComponent:
        [NSString stringWithFormat:@"command-%lu.json",(unsigned long)serial+1]];
    if([NSFileManager.defaultManager fileExistsAtPath:file] ||
       ![encoded writeToFile:file options:NSDataWritingAtomic error:NULL]) return NO;
    serial++;
    pending=[directory stringByAppendingPathComponent:
        [NSString stringWithFormat:@"reply-%lu.json",(unsigned long)serial]];
    expires=CACurrentMediaTime()+45;
    return YES;
}
- (NSData *)height { return [self terrainFile:@"Height.r16"]; }
- (NSData *)terrainFile:(NSString *)name {
    NSString *path=[directory stringByAppendingPathComponent:name];
    NSFileManager *fm=NSFileManager.defaultManager;
    NSDictionary *attrs=[fm attributesOfItemAtPath:path error:NULL];
    if(![attrs.fileType isEqual:NSFileTypeRegular] || attrs.fileSize!=35651584) return nil;
    NSData *data=[NSData dataWithContentsOfFile:path options:NSDataReadingMappedIfSafe error:NULL];
    [fm removeItemAtPath:path error:NULL];
    return data.length==35651584?data:nil;
}
- (void)abandon { pending=nil; cursorPending=NO; }
- (BOOL)sample:(NSDictionary *)command custom:(BOOL)custom {
    if(pending || (cursorPending && CACurrentMediaTime()<cursorExpiry)) return NO;
    NSString *path=[directory stringByAppendingPathComponent:@"cursor.json"];
    if([NSFileManager.defaultManager fileExistsAtPath:path]) return NO;
    NSDictionary *msg=@{@"sequence":@(++cursorSequence),@"document":self.document?:(custom?@"custom":@"new"),@"command":command};
    NSData *data=[NSJSONSerialization dataWithJSONObject:msg options:0 error:NULL];
    cursorPending=data.length && data.length<=131072 && [data writeToFile:path options:NSDataWritingAtomic error:NULL];
    cursorExpiry=CACurrentMediaTime()+([command[@"op"] isEqual:@"stroke"]?6:1);
    return cursorPending;
}
- (NSDictionary *)cursor {
    if(!cursorPending) return nil;
    NSString *path=[directory stringByAppendingPathComponent:@"cursor-result.json"];
    NSDictionary *attrs=[NSFileManager.defaultManager attributesOfItemAtPath:path error:NULL];
    if(![attrs.fileType isEqual:NSFileTypeRegular] || attrs.fileSize>4096) return nil;
    NSData *raw=[NSData dataWithContentsOfFile:path];
    id reply=raw?[NSJSONSerialization JSONObjectWithData:raw options:0 error:NULL]:nil;
    if(![reply isKindOfClass:NSDictionary.class] || ![reply[@"sequence"] isEqual:@(cursorSequence)]) return nil;
    cursorPending=NO;
    [NSFileManager.defaultManager removeItemAtPath:path error:NULL];
    return reply;
}
- (NSDictionary *)poll {
    if(!pending) return nil;
    NSDictionary *attrs=[NSFileManager.defaultManager attributesOfItemAtPath:pending error:NULL];
    if(!attrs && CACurrentMediaTime()<expires) return nil;
    NSString *path=pending;
    pending=nil;
    if([attrs.fileType isEqual:NSFileTypeRegular] && attrs.fileSize<=2*1024*1024) {
        NSData *bytes=[NSData dataWithContentsOfFile:path];
        id reply=bytes ? [NSJSONSerialization JSONObjectWithData:bytes options:0 error:NULL] : nil;
        if([reply isKindOfClass:NSDictionary.class] && [reply[@"ok"] isKindOfClass:NSNumber.class])
            return reply;
    }
    return @{@"ok":@NO,@"error":@"EDITOR_IO"};
}
@end

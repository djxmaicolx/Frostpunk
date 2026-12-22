/* Contrastar las matrices preparadas para Liquid sin cargar el proceso del juego. */
#define main liquidHarness
#include "test_liquid.m"
#undef main
#define ME_OBJECTS "{}"
#define ME_CATALOG "[]"
#define ME_INITIAL "{}"
#include "Live.h"

int main(void) {
    @autoreleasepool {
        NSData *bytes=[[NSFileHandle fileHandleWithStandardInput] readDataToEndOfFile];
        NSDictionary *input=[NSJSONSerialization JSONObjectWithData:bytes options:0 error:NULL];
        NSArray *rows=input[@"rows"];
        NSDictionary *models=input[@"models"],*expected=input[@"expected"];
        NSDictionary *groups=MEVisualGroups(models,input[@"catalog"]);
        NSDictionary *result=MEVisualTargets(groups,rows);
        CHECK(groups.count==150 && result.count==220 && result.count==expected.count);
        for(NSString *slot in expected) {
            NSArray *spec=expected[slot];
            MEVisualPart part;
            CHECK(result[slot]!=nil);
            [result[slot] getBytes:&part length:sizeof part];
            CHECK(!memcmp(part.guid,MELiveID(spec[0]).bytes,16));
            for(unsigned i=0;i<16;i++)
                CHECK(fabsf(part.matrix[i]-[spec[1][i] floatValue])<.002f);
        }
        CHECK(!MEVisualTargets(groups,@[rows[0],rows[0]]));
        NSMutableDictionary *bad=[rows[0] mutableCopy];
        bad[@"asset"]=@"unknown";
        CHECK(!MEVisualTargets(groups,@[bad]));
        bad[@"asset"]=rows[0][@"asset"];
        bad[@"matrix"]=@[@0,@1];
        CHECK(!MEVisualTargets(groups,@[bad]));
        NSMutableDictionary *catalogRow=[input[@"catalog"][0] mutableCopy];
        catalogRow[@"parts"]=@[];
        CHECK(!MEVisualGroups(models,@[catalogRow]));
        CHECK(MEVisualTargets(groups,input[@"stress"]).count==24000);
        CHECK(!MEVisualTargets(groups,[input[@"stress"] arrayByAddingObjectsFromArray:rows]));
    }
    return 0;
}

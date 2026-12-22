#import "Tools.h"
#include <assert.h>

int main(void) {
    @autoreleasepool {
        __block NSDictionary *command;
        FFMapTools *tools=[[FFMapTools alloc] initWithSurface:nil send:^(NSDictionary *cmd) { command=cmd; }];
        [tools configure:@{@"scene":@"0d8ed6c5",@"center":@[@0,@0]}];
        NSDictionary *first=@{@"op":@"list",@"ok":@YES,@"revision":@0,@"saved":@YES,@"dirty":@NO,
            @"canChoose":@YES,@"designs":@[@{@"key":@"a",@"name":@"Mapa 1"},@{@"key":@"b",@"name":@"Mapa 2"}],
            @"items":@[@{@"id":@"tree",@"name":@"Árbol",@"pos":@[@3,@5]}]};
        [tools receive:first];
        assert(!tools.busy && !tools.editingText && !tools.dirty);
        [tools action:@"PROJECT_NEXT"]; [tools action:@"PROJECT_OPEN"];
        assert([command[@"op"] isEqual:@"choose"] && [command[@"key"] isEqual:@"b"]);
        [tools receive:first]; [tools action:@"NEXT"]; [tools action:@"PROJECTS"];
        assert(tools.editingText);
        for(NSString *c in @[@"-",@"4",@",",@"5"]) [tools precisionKey:0 text:c];
        [tools precisionKey:48 text:@""];
        [tools precisionKey:0 text:@"7"]; [tools precisionKey:36 text:@""];
        [tools action:@"MOVE"];
        assert([command[@"id"] isEqual:@"tree"] && [command[@"op"] isEqual:@"move"]);
        assert([command[@"x"] doubleValue]==-4.5 && [command[@"z"] integerValue]==7);
        [tools receive:@{@"op":@"move",@"ok":@YES,@"revision":@1,@"dirty":@YES}];
        [tools action:@"PROJECTS"];
        for(int i=0;i<4;i++) [tools precisionKey:48 text:@""];
        [tools precisionKey:0 text:@"6"]; [tools precisionKey:48 text:@""];
        [tools precisionKey:124 text:@""]; [tools precisionKey:36 text:@""];
        assert([command[@"op"] isEqual:@"resource"] && [command[@"kind"] isEqual:@"Coal"] &&
               [command[@"amount"] integerValue]==6 && !tools.editingText);
        [tools receive:@{@"op":@"resource",@"ok":@YES,@"revision":@2,@"dirty":@YES}];
        [tools action:@"SMALLER"]; [tools action:@"WEAKER"]; [tools action:@"RAISE"];
        NSDictionary *stroke=[tools stroke:@[@1]];
        assert([stroke[@"radius"] doubleValue]==4.5 && [stroke[@"strength"] doubleValue]==.45);
        [tools action:@"PROJECTS"]; [tools precisionKey:53 text:@""];
        assert(!tools.editingText);
        [tools action:@"PROJECTS"]; [tools precisionKey:0 text:@"-"]; [tools precisionKey:48 text:@""];
        assert(!tools.editingText && tools.prompt.length);
        [tools selectBuild:@"tree" name:@"Árbol"]; [tools pickRay:@[@1]];
        assert(!tools.brushMode && [command[@"op"] isEqual:@"pick"]);
        [tools receive:@{@"op":@"pick",@"ok":@YES,@"revision":@2,@"pos":@[@12,@14]}];
        assert([command[@"op"] isEqual:@"structure"] && [command[@"key"] isEqual:@"tree"]);
        [tools receive:@{@"op":@"structure",@"ok":@NO,@"revision":@2,@"error":@"EDITOR_PICK_OUTSIDE"}];
        assert(!tools.busy && tools.building);
        [tools drop:@"tree" ray:@[@2]];
        assert([command[@"op"] isEqual:@"drop"] && [command[@"key"] isEqual:@"tree"]);
    }
    return 0;
}

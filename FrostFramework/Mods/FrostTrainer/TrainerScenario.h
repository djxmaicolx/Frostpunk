#pragma once
/* El título depende de la entrada de escenario de la ciudad activa. Un mapa
 * de Builders se puede compartir entre muchas campañas. */
static NSString *FFScenarioCaption(NSData *data,NSString *name)
{
    const uint8_t *p=data.bytes;
    if (data.length<8 || FFIconWord(p,4)!=data.length-4) return nil;
    NSUInteger count=FFIconWord(p+4,4), pos=8;
    if (count>100000) return nil;
    NSData *key=[[NSString stringWithFormat:@"Generated/ScenariosConfig/Scenarios/%@/DisplayName",name]
        dataUsingEncoding:NSUTF8StringEncoding];
    for (NSUInteger i=0;i<count;i++) {
        if (pos+2>data.length) return nil;
        NSUInteger n=FFIconWord(p+pos,2); pos+=2;
        if (pos+n+2>data.length) return nil;
        BOOL match=key.length==n && !memcmp(key.bytes,p+pos,n);
        pos+=n;
        NSUInteger size=2*FFIconWord(p+pos,2); pos+=2;
        if (pos+size>data.length) return nil;
        if (match && size && size<=480)
            return [[NSString alloc] initWithBytes:p+pos length:size encoding:NSUTF16LittleEndianStringEncoding];
        pos+=size;
    }
    return nil;
}

static NSString *FFScenarioLocalized(NSString *repository,NSString *name)
{
    // FrostCampaign genera DisplayName dentro del suplemento de esta sesión.
    NSString *base=[repository stringByAppendingPathComponent:@"localizations_001"];
    NSData *idx=FFIconRead([base stringByAppendingPathExtension:@"idx"],0,0);
    const uint8_t *p=idx.bytes;
    if (idx.length<11 || memcmp(p,"\0\2\1",3) || (idx.length-11)%29 ||
        FFIconWord(p+3,8)!=(idx.length-11)/29) return nil;
    unsigned lang=FFTrainerStrings.count?0x93d6426a:0x781880b4;
    for (NSUInteger at=11;at<idx.length;at+=29) {
        const uint8_t *row=p+at;
        if (FFIconWord(row,4)!=lang || row[28]!=1) continue;
        uint64_t size=FFIconWord(row+4,8), plain=FFIconWord(row+12,8);
        if (!size || size>8*1024*1024 || !plain || plain>16*1024*1024) return nil;
        NSData *data=FFIconRead([base stringByAppendingPathExtension:@"dat"],FFIconWord(row+20,8),size);
        if (data.length!=size) return nil;
        return FFScenarioCaption(FFTrainerInflate(data,(unsigned)plain,false),name);
    }
    return nil;
}

static BOOL FFWhatIfGroup(NSString *guid)
{
    const char *path=getenv("FF_ORIGINAL_CONSOLE_DIRECTORY"), *digest=getenv("FF_SCENARIO_GROUPS");
    if (!path || !digest || strlen(digest)!=64 || !host->run ||
        ![[@(path) lastPathComponent] isEqual:@(host->run)]) return NO;
    NSData *data=FFIconRead([@(path) stringByAppendingPathComponent:@"ScenarioGroups.json"],0,0);
    if (!data.length || data.length>65536) return NO;
    unsigned char hash[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(data.bytes,(CC_LONG)data.length,hash);
    char hex[65];
    for (unsigned i=0;i<32;i++) snprintf(hex+2*i,3,"%02x",hash[i]);
    if (strcmp(hex,digest)) return NO;
    NSDictionary *doc=[NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
    if (![doc isKindOfClass:NSDictionary.class] || ![doc[@"schema"] isEqual:@"FrostScenarioGroups/1"] ||
        ![doc[@"groups"] isKindOfClass:NSArray.class]) return NO;
    for (NSDictionary *group in doc[@"groups"])
        if ([group isKindOfClass:NSDictionary.class] && [group[@"id"] isEqual:@"what_if"] &&
            [group[@"scenarios"] isKindOfClass:NSArray.class] && [group[@"scenarios"] containsObject:guid]) return YES;
    return NO;
}

static NSString *FFScenarioTitle(const FFTrainerSnapshot *city)
{
    NSString *name=@(city->scenarioName),*key=name.uppercaseString;
    if (!key.length) return @"Frost Trainer";
    uint8_t idBytes[16]; char hex[33]={0};
    if (city->scenario && city->scenario<=UINTPTR_MAX-24 && host->read(city->scenario+8,idBytes,16))
        for (int i=0;i<16;i++) snprintf(hex+2*i,3,"%02x",idBytes[i]);
    NSString *guid=@(hex);
    if ([guid isEqual:@"697c2a05d8915fbbace754ae525c5d6b"] || (!guid.length && [key isEqual:@"SITE113_WHATIF"]))
        return [FFText(@"The Last Autumn") stringByAppendingString:@" - What If"];
    NSDictionary *originals=@{@"eab266e3fb82e2b1334c7cc1e953e30f":@"A New Home",
        @"0ceac2f7219f89964a45446bc21662c6":@"The Last Autumn",
        @"3203eecf9b55fbbce646ddee5daffb8f":@"The Arks",@"5360c71c99fb6cbd0143cd5638b14537":@"The Refugees",
        @"8a8172f35cb473bb3640418c4aef8151":@"The Fall of Winterhome",
        @"e8ee77b75aabe198eb41f64e582f5a90":@"On the Edge"};
    if (originals[guid]) return FFText(originals[guid]);
    if ([key isEqual:@"ENDLESS"] || [key hasPrefix:@"ENDLESS "]) return FFText(@"Endless Mode");
    if (!guid.length && [key isEqual:@"BUILDERS"]) return FFText(@"The Last Autumn");
    NSString *repo=[NSBundle.mainBundle.bundlePath.stringByDeletingLastPathComponent
        stringByAppendingPathComponent:@"FrostFramework/Repository"];
    NSString *title=FFScenarioLocalized(repo,name);
    if (!title.length && ![key hasPrefix:@"FE_"]) title=[name stringByReplacingOccurrencesOfString:@"_" withString:@" "];
    NSString *kind=FFWhatIfGroup(guid)?@"What If":FFText(@"Custom campaign");
    NSMutableCharacterSet *invalid=[NSCharacterSet.controlCharacterSet mutableCopy];
    [invalid addCharactersInString:@"<>[]|"];
    title=[[[title componentsSeparatedByCharactersInSet:invalid] componentsJoinedByString:@" "]
           stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!title.length) return kind;
    if (title.length>31) title=[[title substringToIndex:NSMaxRange([title rangeOfComposedCharacterSequenceAtIndex:28])]
                                  stringByAppendingString:@"…"];
    return [NSString stringWithFormat:@"%@ · %@",title,kind];
}

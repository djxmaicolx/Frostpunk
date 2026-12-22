#pragma once
#import "Liquid.h"

/* Identidades de las mallas del documento y de las instancias creadas en
 * esta visita. Nunca almacenar direcciones de entidades entre pulsaciones. */
static NSData *MELiveID(NSString *hex) {
    if(![hex isKindOfClass:NSString.class] || hex.length!=32) return nil;
    unsigned char bytes[16]={0};
    for(unsigned i=0;i<32;i++) {
        unichar c=[hex characterAtIndex:i];
        if(!(c>='0' && c<='9') && !(c>='a' && c<='f')) return nil;
        bytes[i/2]=(bytes[i/2]<<4)+(c>='a'?c-'a'+10:c-'0');
    }
    return [NSData dataWithBytes:bytes length:16];
}

/* El buzón publica una transformación de colocación por objeto. Las piezas
 * y sus matrices locales se resuelven desde el catálogo del propio mod. Los
 * proyectos y las respuestas nunca pueden aportar GUID a CreateEntity. */
typedef struct {
    unsigned char guid[16];
    float matrix[16];
} MEVisualPart;

static bool MEVisualMatrix(NSArray *items,float *out) {
    if(![items isKindOfClass:NSArray.class] || items.count!=16) return false;
    for(unsigned i=0;i<16;i++) {
        NSNumber *n=items[i];
        if(![n isKindOfClass:NSNumber.class] || !isfinite(n.floatValue) ||
           fabsf(n.floatValue)>10000.f) return false;
        out[i]=n.floatValue;
    }
    return out[3]==0 && out[7]==0 && out[11]==0 && out[15]==1;
}

static NSDictionary *MEVisualGroups(NSDictionary *models,NSArray *catalog) {
    if(![models isKindOfClass:NSDictionary.class] || ![catalog isKindOfClass:NSArray.class]) return nil;
    NSMutableDictionary *groups=[NSMutableDictionary dictionary];
    for(NSString *key in models) {
        NSData *guid=MELiveID(models[key]);
        if(!guid) return nil;
        MEVisualPart part={.matrix={1,0,0,0,0,1,0,0,0,0,1,0,0,0,0,1}};
        memcpy(part.guid,guid.bytes,16);
        groups[key]=@[[NSData dataWithBytes:&part length:sizeof part]];
    }
    for(NSDictionary *row in catalog) {
        if(![row isKindOfClass:NSDictionary.class]) return nil;
        NSArray *parts=row[@"parts"];
        if(!parts) continue; // Modelo externo de una sola pieza.
        NSString *asset=row[@"asset"];
        if(![asset isKindOfClass:NSString.class] || !groups[asset] ||
           ![parts isKindOfClass:NSArray.class] || !parts.count || parts.count>16) return nil;
        NSMutableArray *pieces=[NSMutableArray arrayWithCapacity:parts.count];
        for(NSArray *pair in parts) {
            if(![pair isKindOfClass:NSArray.class] || pair.count!=2 ||
               (!pieces.count && ![pair[0] isEqual:models[asset]])) return nil;
            NSData *guid=MELiveID(pair[0]);
            MEVisualPart part;
            if(!guid || !MEVisualMatrix(pair[1],part.matrix)) return nil;
            memcpy(part.guid,guid.bytes,16);
            [pieces addObject:[NSData dataWithBytes:&part length:sizeof part]];
        }
        groups[asset]=pieces;
    }
    return groups;
}

static NSDictionary *MEVisualTargets(NSDictionary *groups,NSArray *rows) {
    if(![rows isKindOfClass:NSArray.class] || rows.count>1501) return nil;
    NSMutableDictionary *targets=[NSMutableDictionary dictionary];
    for(NSDictionary *row in rows) {
        if(![row isKindOfClass:NSDictionary.class]) return nil;
        NSString *key=row[@"id"],*asset=row[@"asset"];
        float anchor[16];
        if(![key isKindOfClass:NSString.class] || !key.length || key.length>64 ||
           ![asset isKindOfClass:NSString.class] || !MEVisualMatrix(row[@"matrix"],anchor)) return nil;
        NSArray *parts=groups[asset];
        if(!parts.count) return nil;
        NSString *base=[NSString stringWithFormat:@"%@/%@",asset,key];
        NSUInteger i=0;
        for(NSData *bytes in parts) {
            NSString *slot=i?[base stringByAppendingFormat:@"/%lu",(unsigned long)i]:base;
            if(targets[slot]) return nil;
            MEVisualPart local,world;
            [bytes getBytes:&local length:sizeof local];
            memcpy(world.guid,local.guid,16);
            // Liquid utiliza vectores fila. Rotar y escalar también el
            // desplazamiento local, trasladando el conjunto solo una vez.
            for(unsigned r=0;r<4;r++) for(unsigned c=0;c<4;c++) {
                float value=0;
                for(unsigned j=0;j<4;j++) value+=local.matrix[4*r+j]*anchor[4*j+c];
                if(!isfinite(value) || fabsf(value)>10000.f) return nil;
                world.matrix[r*4+c]=value;
            }
            targets[slot]=[NSData dataWithBytes:&world length:sizeof world];
            i++;
        }
    }
    return targets;
}

@interface MELiveObjects : NSObject {
    NSDictionary *templates;
    NSMutableDictionary<NSString *,NSData *> *entities;
    NSMutableSet<NSString *> *visible;
    void *(*find)(void *,const void *);
    void *(*create)(void *,const void *,void *,const float *,unsigned);
    void *(*root)(void *);
    void (*pose)(void *,const float *);
    void (*show)(void *),(*hide)(void *);
}
@property BOOL preview;
- (instancetype)initCustom:(BOOL)custom api:(MELiquid *)api;
- (BOOL)apply:(NSArray *)rows api:(MELiquid *)api;
@end

@implementation MELiveObjects
- (instancetype)initCustom:(BOOL)custom api:(MELiquid *)api {
    if(!(self=[super init])) return nil;
    NSDictionary *models=[NSJSONSerialization JSONObjectWithData:[@ME_OBJECTS dataUsingEncoding:NSUTF8StringEncoding] options:0 error:NULL];
    NSArray *rows=[NSJSONSerialization JSONObjectWithData:[@ME_CATALOG dataUsingEncoding:NSUTF8StringEncoding] options:0 error:NULL];
    templates=MEVisualGroups(models,rows);
    entities=[NSMutableDictionary dictionary];
    if(custom) {
        NSDictionary *items=[NSJSONSerialization JSONObjectWithData:[@ME_INITIAL dataUsingEncoding:NSUTF8StringEncoding] options:0 error:NULL];
        for(NSString *key in items) entities[key]=MELiveID(items[key]);
        if(entities.count!=items.count) return nil;
    }
    visible=[NSMutableSet setWithArray:entities.allKeys];
    find=api->host->resolve("_ZNK17EntityManagerBase16FindEntityByGUIDERK10SimpleGUID",0x101018560);
    create=api->host->resolve("_ZN17EntityManagerBase12CreateEntityERK10SimpleGUIDP6EntityRK6Matrix9EnumFlagsI19eEntityCreationFlagE",0x101016aa0);
    root=api->host->resolve("_ZNK17EntityManagerBase20GetActiveSceneEntityEv",0x101016dc0);
    pose=api->host->resolve("_ZN6Entity22SetLocalLocationMatrixERK6Matrix",0x100f0b450);
    show=api->host->resolve("_ZN6Entity4ShowEv",0x100ff4560);
    hide=api->host->resolve("_ZN6Entity4HideEv",0x100ff4540);
    return (find && create && root && pose && show && hide && templates.count>=5)?self:nil;
}
- (BOOL)apply:(NSArray *)rows api:(MELiquid *)api {
    uintptr_t manager=0,scene=0;
    int count=0;
    if(![rows isKindOfClass:NSArray.class] || rows.count>1501 || !MEIsIdle(api,ME_NONE) ||
       !MESlot(api,0x102dcb5f0,&manager) ||
       !FFMenuType(MERead,api,manager,api->host->slide,0x101901e70,0x101901ec0) ||
       !MERead(api,manager+0x108,&scene,8) || !scene ||
       !MERead(api,manager+0x118,&count,4) || count<=0 || count>60000) {
        fprintf(stderr,"[FFME] OBJECT_MANAGER_UNAVAILABLE count=%d\n",count);
        return NO;
    }
    void *mgr=(void *)manager;
    void *parent=root(mgr);
    if(!parent) return NO;
    NSDictionary *targets=MEVisualTargets(templates,rows);
    if(!targets) return NO;
    NSMutableSet *keys=[visible mutableCopy];
    [keys addObjectsFromArray:targets.allKeys];
    for(NSString *key in keys) {
        NSData *row=targets[key];
        MEVisualPart part __attribute__((aligned(16)))={0};
        if(row) [row getBytes:&part length:sizeof part];
        const float *matrix=part.matrix;
        NSData *guid=entities[key];
        void *entity=NULL;
        if(guid) entity=find(mgr,guid.bytes);
        if(!entity && row) {
            if(count>=60000 || entities.count>=24001) return NO;
            entity=create(mgr,part.guid,parent,matrix,0);
            count++;
            unsigned char generated[16]={0};
            if(!entity || !MERead(api,(uintptr_t)entity+0x14,generated,16) ||
               find(mgr,generated)!=entity) {
                fprintf(stderr,"[FFME] OBJECT_CREATE_FAILED\n");
                return NO;
            }
            entities[key]=[NSData dataWithBytes:generated length:16];
            [visible removeObject:key];
        }
        if(!entity && !row) {
            [visible removeObject:key];
            [entities removeObjectForKey:key];
            continue;
        }
        if(!entity || !FFMenuType(MERead,api,(uintptr_t)entity,api->host->slide,0x1018ff640,0x1018ff888)) {
            uintptr_t type=0;
            if(entity) MERead(api,(uintptr_t)entity,&type,8);
            fprintf(stderr,"[FFME] OBJECT_TYPE_UNAVAILABLE found=%d type=%lx\n",!!entity,
                    type?(unsigned long)(type-api->host->slide):0ul);
            return NO;
        }
        if(!row) {
            hide(entity);
            [visible removeObject:key];
            continue;
        }
        pose(entity,matrix);
        if(![visible containsObject:key]) show(entity);
        [visible addObject:key];
        float check[16]={0};
        if(!MERead(api,(uintptr_t)entity+0xd0,check,sizeof check)) return NO;
        for(int i=0;i<16;i++) if(fabsf(check[i]-matrix[i])>.002f) return NO;
    }
    if(!self.preview) fprintf(stderr,"[FFME] OBJECTS_SYNC visible=%lu total=%lu objects=%lu\n",
            (unsigned long)visible.count,(unsigned long)entities.count,(unsigned long)rows.count);
    return YES;
}
@end

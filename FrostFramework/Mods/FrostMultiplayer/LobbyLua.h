#pragma once
/* Estado Lua 5.1 independiente. Sin acceso a los globals de la ciudad ni a
 * módulos, ficheros, paquetes de red o texto introducido por el usuario. */
typedef struct lua_State lua_State;
static NSArray<NSString *> *MPMenuLua(NSString *screen,NSString *action,unsigned choice) {
    if(choice<1 || choice>14) return nil;
    lua_State *(*create)(void)=services->resolve("luaL_newstate",0x1012d1376);
    void (*closeState)(lua_State *)=services->resolve("lua_close",0x1012c9c04);
    int (*load)(lua_State *,const char *,size_t,const char *)=services->resolve("luaL_loadbuffer",0x1012d12ee);
    int (*call)(lua_State *,int,int,int)=services->resolve("lua_pcall",0x1012ccbb7);
    void (*string)(lua_State *,const char *)=services->resolve("lua_pushstring",0x1012cc46d);
    /* En esta compilación lua_Number es float. El índice es un entero
     * de 64 bits que lua_pushinteger convierte internamente. */
    void (*integer)(lua_State *,ptrdiff_t)=services->resolve("lua_pushinteger",0x1012cc3f7);
    const char *(*get)(lua_State *,int,size_t *)=services->resolve("lua_tolstring",0x1012cc1ee);
    if(!create || !closeState || !load || !call || !string || !integer || !get) {
        fprintf(stderr,"[FFMP] LUA_SYMBOL_UNAVAILABLE\n"); return nil;
    }
    if(!services->verifyCode(0x1012cc3f7,31,"49b5494af973a17cf6b2cfbe8fd08bc761aeda29c50c452d4a95e9cce6898297")) {
        fprintf(stderr,"[FFMP] LUA_INTEGER_MISMATCH\n"); return nil;
    }
    lua_State *vm=create();
    if(!vm) return nil;
    static const char code[]=MP_LUA_SOURCE;
    NSMutableArray *out=[NSMutableArray array];
    int result=load(vm,code,sizeof code-1,"FrostMultiplayer/Lobby.lua");
    if(!result) {
        string(vm,screen.UTF8String); string(vm,action.UTF8String); integer(vm,(ptrdiff_t)choice);
        result=call(vm,3,5,0);
        if(!result) for(int i=1;i<=5;i++) {
            size_t n=0;
            const char *p=get(vm,i,&n);
            if(!p || !n || n>160) break;
            NSString *text=[[NSString alloc] initWithBytes:p length:n encoding:NSUTF8StringEncoding];
            if(!text) break;
            [out addObject:text];
        }
    }
    if(result) fprintf(stderr,"[FFMP] LUA_ROUTE_FAILED code=%d\n",result);
    closeState(vm);
    return out.count==5?out:nil;
}

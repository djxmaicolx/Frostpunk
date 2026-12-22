#include "Behaviors.h"
#include "lua.h"
#include "lauxlib.h"
#include "lualib.h"
#include "runtime.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

typedef struct {
    lua_State *L;
    size_t bytes;
    const char *input;
} Context;
static void *bounded(void *ud, void *p, size_t old, size_t n) {
    Context *vm=ud;
    if (!p) old=0;
    if (!n) { vm->bytes-=old; free(p); return NULL; }
    if (n>32*1024*1024-(vm->bytes-old)) return NULL;
    void *result=realloc(p,n);
    if (result) vm->bytes=vm->bytes-old+n;
    return result;
}
static int millis(lua_State *L) {
    lua_pushnumber(L,1000.0*clock()/CLOCKS_PER_SEC);
    return 1;
}
static int initialize(lua_State *L) {
    const luaL_Reg libs[]={{"_G",luaopen_base},{"string",luaopen_string},{"math",luaopen_math},
        {"utf8",luaopen_utf8},{"table",luaopen_table},{"debug",luaopen_debug},{NULL,NULL}};
    for (const luaL_Reg *r=libs;r->name;++r) {
        luaL_requiref(L,r->name,r->func,1); lua_pop(L,1);
    }
#ifdef FF_WINDOWS_UI
    extern int FFPresentPanel(lua_State *);
    lua_pushcfunction(L,FFPresentPanel); lua_setglobal(L,"presentPanel");
#endif
    lua_pushcfunction(L,millis); lua_setglobal(L,"millis");
    if (luaL_loadbufferx(L,(const char*)code,sizeof(code),"@Behaviors","t")) return lua_error(L);
    lua_call(L,0,1);
    lua_setglobal(L,"run");
    return 0;
}
static int invoke(lua_State *L) {
    void *ud=NULL; lua_getallocf(L,&ud);
    lua_getglobal(L,"run");
    lua_pushstring(L,((Context*)ud)->input);
    lua_pushboolean(L,lua_toboolean(L,1));
    lua_call(L,2,1);
    return 1;
}
static const char *execute(Context *vm, const char *input, int init) {
    if (!vm || !input || strlen(input)>4*1024*1024) return NULL;
    lua_State *L=vm->L;
    lua_settop(L,0);
    vm->input=input;
    lua_pushcfunction(L,invoke);
    lua_pushboolean(L,init);
    if (lua_pcall(L,1,1,0)!=LUA_OK) {
        lua_sethook(L,NULL,0,0);
        if (lua_type(L,-1)==LUA_TSTRING) fprintf(stderr,"[Behaviors] %.256s\n",lua_tostring(L,-1));
        return "{\"errors\":[\"VM_ERROR\"],\"spend\":0}";
    }
    return lua_tostring(L,-1);
}
void FFBehaviorClose(void *ctx) {
    Context *vm=ctx;
    if (vm) { if (vm->L) lua_close(vm->L); free(vm); }
}
void *FFBehaviorOpen(const char *plan) {
    Context *vm=calloc(1,sizeof(Context));
    if (!vm) return NULL;
    vm->L=lua_newstate(bounded,vm);
    if (vm->L) {
        lua_pushcfunction(vm->L,initialize);
        if (!lua_pcall(vm->L,0,0,0)) {
            const char *response=execute(vm,plan,1);
            if (response && !strcmp(response,"OK")) return vm;
#ifdef FF_LAB
            if (response) { puts(response); FFBehaviorClose(vm); return NULL; }
#endif
            if (response) fprintf(stderr,"[Behaviors] %.512s\n",response);
        }
    }
    FFBehaviorClose(vm);
    return NULL;
}
const char *FFBehaviorStep(void *vm,const char *input) {return execute(vm,input,0);}
#ifdef FF_LAB
#ifdef _WIN32
#include <io.h>
#include <fcntl.h>
#endif
int main(void) {
#ifdef _WIN32
    _setmode(_fileno(stdin),_O_BINARY);
    _setmode(_fileno(stdout),_O_BINARY);
#endif
    size_t max=4*1024*1024;
    char *raw=malloc(max+1);
    if (!raw) return 2;
    size_t n=fread(raw,1,max+1,stdin);
    if (n>max || ferror(stdin) || memchr(raw,0,n)) return 2;
    raw[n]=0;
    void *vm=FFBehaviorOpen(raw);
    if (vm) { FFBehaviorClose(vm); return 2; }
    free(raw);
    return 0;
}
#endif

"""Simula ExecuteFile y los dos pases. No usa el juego ni su intérprete."""
import ctypes as c
from pathlib import Path
import os,sys
home=Path(sys.argv[1]).resolve()
lib=c.CDLL(sys.argv[2])
lib.luaL_newstate.restype=c.c_void_p
lib.lua_tolstring.restype=c.c_char_p
state=c.c_void_p(lib.luaL_newstate())
assert state
os.chdir(home.parent)
try:
    lib.luaL_openlibs(state)
    script=b"""
gLua={ExecuteFile=function(self,path,group)
    assert(group=="project")
    local fn=assert(loadfile(path..".lua"))
    return fn()
end}
gConfigHelper={CheckIfFileExists=function() return false end}
SimpleGUID={Instance=function()
    return {Generate=function() end,ToStringUnsafe=function() return "AA0123456789ABCD1234567890123456" end}
end}
LuaGameDelegate={OnTick=assert(loadstring('return function(n) return n+1 end','#LiquidEngine/DefaultHandlers'))()}
for i=1,3 do gLua:ExecuteFile('FrostFramework/Bootstrap/entry','project') end
assert(FFBootstrap.loaderCalls==1 and FFBootstrap.passes==2,FFBootstrap.error)
assert(FFCore.ready and FFCore.contentReady)
for _,module in ipairs({'Logger','HookManager','FrostUI','FrostAssets','FrostLaws','FrostTech',
                       'FrostScenarios','FrostBuildings','FrostEconomy'}) do assert(FFCore.get(module),module) end
for i=1,10 do assert(LuaGameDelegate.OnTick(i)==i+1) end
assert(FFLifecycle.phase=='ATTACHED',FFLifecycle.phase)
assert(FFBridgeV01.active and FFBridgeV01.hook==LuaGameDelegate.OnTick)
print('Lua OK')
"""
    if lib.luaL_loadstring(state,script) or lib.lua_pcall(state,0,0,0):
        raise RuntimeError(lib.lua_tolstring(state,-1,None))
finally:lib.lua_close(state)

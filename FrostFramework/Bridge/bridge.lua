
local type, pcall, pairs, getmetatable = type, pcall, pairs, getmetatable
local VERSION = "0.1.4-l3b.1"
local core = FFCore
local fallback = print
local function safePrint(text)
    if type(fallback)=="function" then pcall(fallback,text) end
end
local logger = type(core)=="table" and type(core.get)=="function" and core.get("Logger")
local function diagnostic(event,message,session,rid,phase)
    if type(logger)=="table" and type(logger.diagnostic)=="function" then
        pcall(logger.diagnostic,event,session,rid,phase or "BOOT",message,
            "[FFBRIDGE] "..event..": "..(type(message)=="string" and message or "[text unavailable]"))
    else safePrint("[FFBRIDGE] "..event) end
end
if type(core)~="table" or core.ready~=true or type(logger)~="table" then
    diagnostic("INIT_ERROR","Core or Logger unavailable")
    return
end
local hooks = core.get("HookManager")
if type(hooks)~="table" then
    diagnostic("INIT_ERROR","HookManager unavailable")
    return
end

if FFBridgeV01 and FFBridgeV01.active then
    diagnostic("ALREADY_ACTIVE","Already active")
    return
end
local delegate = LuaGameDelegate
local original = delegate and delegate.OnTick
if type(original)~="function" then
    diagnostic("ONTICK_UNAVAILABLE","OnTick unavailable")
    return
end
local compile = loadstring
if type(compile)~="function" then
    diagnostic("LOADSTRING_UNAVAILABLE","loadstring unavailable")
    return
end

FFBridgeV01Session = nil
local sessionLoaded,sessionError = pcall(function()
    gLua:ExecuteFile("FrostFramework/Bridge/session","project")
end)
local session = FFBridgeV01Session
if not sessionLoaded then
    diagnostic("INIT_ERROR",sessionError)
    return
end
if not logger.isGuid(session) then
    diagnostic("INVALID_SESSION","Invalid session")
    return
end
if FFBridgeV01 and FFBridgeV01.session==session then
    diagnostic("SESSION_REUSED","Session already used",session)
    return
end

local state={version=VERSION,active=true,session=session,seen={},executed=0,processing=false,delegate=delegate}
FFBridgeV01 = state
local ticks,hook = 0,nil
local initialStatus=logger.nativeStatus()
local native = initialStatus.requested
if native and initialStatus.stage=="FAILED" then
    state.active=false
    diagnostic("TRANSPORT_FAILED","Native instance cannot be rebound",session,nil,"TRANSPORT")
    return
end

local function owns()
    return FFCore==core and core.ready==true and core.get("Logger")==logger
        and core.get("HookManager")==hooks and FFBridgeV01==state
        and LuaGameDelegate==delegate and delegate.OnTick==hook and hooks.owns("FrostBridge",hook)
end

local function release()
    state.active=false
    local owned=LuaGameDelegate==delegate and delegate.OnTick==hook
    local ok,result,reason=pcall(hooks.release,"FrostBridge",hook)
    local verified,restored=pcall(function() return LuaGameDelegate==delegate and delegate.OnTick==original end)
    if ok and result==true and verified and restored then return true end
    return false,not owned and "OWNERSHIP_LOST" or "RESTORE_FAILED",
        ok and reason or result
end

local function releaseDiagnostic(event,message,id,phase)
    diagnostic(event,message or "Callback release could not be verified",session,id,phase)
end

local function shutdown(event,message,phase,cause)
    diagnostic(event,message,session,nil,phase)
    local restored,reason,detail=release()
    if restored and cause then
        logger.control("STOPPED",session,nil,phase,{{"cause",cause},{"restored","1"}},
            "[FFBRIDGE] STOPPED "..session)
    elseif not restored then releaseDiagnostic(reason,detail,nil,phase) end
end

local function healthy()
    if not native then return true end
    local status=logger.nativeStatus()
    return status.registered and status.healthy
end

local function terminal(id,phase,ok,result,unavailable)
    logger.finishRequest()
    if ok then
        logger.control("ACK",session,id,phase,{},"[FFBRIDGE] ACK "..session.." "..id)
    else logger.protocolError(session,id,phase,result,unavailable) end
end

local function validateEnvelope(request)
    if type(request)~="table" or getmetatable(request)~=nil
        or request.session~=session or not logger.isGuid(request.id) then
        return false
    end
    local action=request.action
    if action==nil then action="code"
    elseif action~="stop" and action~="hello" then return false end
    for key in pairs(request) do
        if key~="session" and key~="id" and not (key=="action" and action~="code")
            and not (action=="code" and key=="code")
            and not (action=="hello" and (key=="run" or key=="nonce")) then return false end
    end
    return true,action
end

local function process(request)
    local valid,action=validateEnvelope(request)
    if not valid then
        shutdown("INVALID_ENVELOPE","Request envelope rejected; pending retained","VALIDATION")
        return
    end
    if not owns() then
        shutdown("OWNERSHIP_LOST","Callback changed while loading request","POLL")
        return
    end
    local id=request.id
    if state.seen[id] then return end
    local admitted,reason=logger.startRequest(session,id,action)
    if not admitted then
        shutdown("TRANSPORT_FAILED",reason,"TRANSPORT")
        return
    end

    state.seen[id],state.executed=true,state.executed+1
    state.request=id
    local phase=action=="hello" and "ATTACH" or (action=="stop" and "STOP" or "VALIDATION")
    local began=logger.control("BEGIN",session,id,phase,{{"action",action}},
        "[FFBRIDGE] BEGIN "..session.." "..id)
    if not began or not healthy() then
        logger.finishRequest()
        shutdown("TRANSPORT_FAILED","BEGIN could not be delivered","TRANSPORT")
        state.request=nil
        return
    end

    if action=="stop" then
        local restored,event,detail=release()
        logger.finishRequest()
        if restored then
            local acknowledged=logger.control("ACK",session,id,"STOP",{{"restored","1"}},
                "[FFBRIDGE] ACK "..session.." "..id)
            if acknowledged then
                logger.control("STOPPED",session,id,"STOP",{{"cause","request"},{"restored","1"}},
                    "[FFBRIDGE] STOPPED "..session)
            end
        else
            releaseDiagnostic(event,detail,id,"STOP")
            logger.protocolError(session,id,"STOP","Callback restoration could not be verified")
        end
    elseif action=="hello" then
        local status=logger.nativeStatus()
        local validNonce=type(request.nonce)=="string" and #request.nonce==32
            and string.match(request.nonce,"^[0-9A-F]+$")~=nil
        local fields,live=logger.connectionFields(request.nonce)
        if not native or not validNonce or request.run~=status.run or not live or not owns() then
            terminal(id,"ATTACH",false,"Hello identity or ownership mismatch")
        else
            local sent=logger.control("HELLO_RESULT",session,id,"ATTACH",fields)
            logger.finishRequest()
            if sent and healthy() then
                logger.control("ACK",session,id,"ATTACH",{},"[FFBRIDGE] ACK "..session.." "..id)
            end
        end
    elseif type(request.code)~="string" then
        terminal(id,"VALIDATION",false,"Invalid command")
    else
        local compiled,fn,err=pcall(compile,request.code,"=FrostBridge:"..id)
        if not owns() then
            terminal(id,"VALIDATION",false,"Callback ownership changed before command execution")
            shutdown("OWNERSHIP_LOST","Callback changed after request admission","POLL")
        elseif not compiled then terminal(id,"COMPILE",false,fn)
        elseif type(fn)~="function" then terminal(id,"COMPILE",false,err or "Compilation failed")
        else
            local ok,result,clean,unavailable,executed=logger.runCommand(fn,session,id)
            if not clean then
                diagnostic("CLEANUP_FAILED","Command environment restoration failed",session,id,"EXECUTE")
                local restored,event,detail=release()
                if not restored then releaseDiagnostic(event,detail,id,"EXECUTE") end
            end
            terminal(id,executed and "EXECUTE" or "VALIDATION",ok,result,unavailable)
        end
    end
    state.request=nil
    if native and not healthy() and state.active then
        shutdown("TRANSPORT_FAILED","Native stream unavailable","TRANSPORT")
    end
end

local function tickWork()
    if not state.active or state.processing then return end
    if not owns() then
        shutdown("OWNERSHIP_LOST","Bridge identity or callback ownership changed","POLL")
        return
    end
    if native then
        local status=logger.nativeStatus()

        if status.stage=="WAITING" then return end
        local ready,reason=logger.canProcess()
        if not ready then shutdown("TRANSPORT_FAILED",reason,"TRANSPORT"); return end
    end
    ticks=ticks+1
    if ticks<120 then return end
    ticks=0
    state.processing=true
    local checked,pending=pcall(function()
        return gConfigHelper:CheckIfFileExists("FrostFramework/Bridge/pending","flag","project")
    end)
    if not checked then
        shutdown("POLL_ERROR",pending,"POLL","poll")
    elseif pending then
        FFBridgeV01Request=nil
        local loaded,why=pcall(function()
            gLua:ExecuteFile("FrostFramework/Bridge/request","project")
        end)
        if loaded then process(FFBridgeV01Request)
        else shutdown("REQUEST_LOAD_ERROR",why,"POLL","poll") end
    end
    state.processing=false
end

hook=function(...)
    local ok,why=pcall(tickWork)
    if not ok then
        state.processing=false

        pcall(function()
            logger.finishRequest()
            shutdown("POLL_ERROR",why,"POLL","poll")
        end)
        state.active=false
    end
    return original(...)
end
state.hook=hook

local checked,installed,reason=pcall(hooks.install,"FrostBridge",delegate,"OnTick",original,hook)
if not checked or not installed then
    state.active=false
    diagnostic("HOOK_INSTALL_FAILED",checked and reason or installed,session)
    return
end
logger.control("VERSION",session,nil,"BOOT",logger.versionFields(),"[FFBRIDGE] VERSION "..VERSION)
logger.control("READY",session,nil,"BOOT",{{"bridge_version",VERSION},{"hook_owned","1"}},
    "[FFBRIDGE] READY "..session)


local function ffcheck(value, message)
    if not value then
        error(message or "FrostFramework check failed")
    end

    return value
end



local core = ffcheck(FFCore)
local logger = ffcheck(core.get("Logger"))
local hooks = ffcheck(core.get("HookManager"))

local function log(message)
    logger.emit("FFLIFE", message)
end

FFLifecycle = FFLifecycle or {
    version = "0.0.2",
    bootstraps = 0,
    phase = "INITIALIZING"
}

local state = FFLifecycle

core.register("LifecycleManager", state)

state.bootstraps = state.bootstraps + 1

log("Bootstrap pass: " .. state.bootstraps)

if state.bootstraps < 2 then
    log("Waiting for next bootstrap")
    return
end

if state.phase ~= "INITIALIZING" then
    return
end

local dbg = debug

if not dbg
    or type(dbg.gethook) ~= "function"
    or type(dbg.sethook) ~= "function"
    or type(dbg.getinfo) ~= "function" then

    state.phase = "FAILED"
    log("Debug API unavailable")
    return
end

if dbg.gethook() ~= nil then
    state.phase = "FAILED"
    log("Existing debug hook; refusing replacement")
    return
end

state.phase = "OBSERVING"
state.calls = 0
state.ticks = 0
state.limit = 250000

local candidate
local observer

observer = function(event)
    if event ~= "call" then
        return
    end

    state.calls = state.calls + 1

    if state.calls >= state.limit then
        dbg.sethook()
        state.phase = "FAILED"
        log("Observer limit reached")
        return
    end

    local current = LuaGameDelegate and LuaGameDelegate.OnTick

    if type(current) ~= "function" then
        return
    end

    local info = dbg.getinfo(2, "f")

    if not info or info.func ~= current then
        return
    end

    local source = dbg.getinfo(current, "S")

    if not source
        or source.source ~= "#LiquidEngine/DefaultHandlers" then
        return
    end

    if candidate ~= current then
        candidate = current
        state.ticks = 0
    end

    state.ticks = state.ticks + 1

    if state.ticks < 3 then
        return
    end

    dbg.sethook()

    state.phase = "ATTACHING"

    log("Default OnTick confirmed")
    log("Observed calls: " .. state.calls)

    local original = current
    local attach

    attach = function(...)
        if LuaGameDelegate.OnTick ~= attach then
            return original(...)
        end

        local released, reason = hooks.release(
            "LifecycleAttach",
            attach
        )

        if not released then
            state.phase = "FAILED"
            log("Temporary hook release failed: " .. tostring(reason))
            return original(...)
        end

        local ok, err = pcall(function()
            gLua:ExecuteFile(
                "FrostFramework/Bridge/bridge",
                "project"
            )
        end)

        if ok
            and FFBridgeV01
            and FFBridgeV01.active
            and FFBridgeV01.hook == LuaGameDelegate.OnTick then

            state.phase = "ATTACHED"
            log("Bridge attached")

        else
            state.phase = "FAILED"
            log("Attach failed: " .. tostring(err))
        end

        return original(...)
    end

    local installed, reason = hooks.install(
        "LifecycleAttach",
        LuaGameDelegate,
        "OnTick",
        original,
        attach
    )

    if not installed then
        state.phase = "FAILED"
        log("Temporary hook failed: " .. tostring(reason))
    end
end

state.observer = observer

dbg.sethook(observer, "c")

log("Observer armed")

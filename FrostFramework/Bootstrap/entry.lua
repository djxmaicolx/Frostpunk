



local state = FFBootstrap

if state == nil then
    state = {
        version = "0.1.0",
        phase = "INITIALIZING",
        passes = 0,
        loaderCalls = 0
    }

    FFBootstrap = state
end

if state.phase == "FAILED" or state.passes >= 2 then
    return
end

local function coreReady()
    return type(FFCore) == "table"
        and FFCore.ready == true
        and FFCore.version == "0.1.0"
        and type(FFCore.get) == "function"
        and type(FFCore.get("Logger")) == "table"
        and type(FFCore.get("HookManager")) == "table"
end

local ok, err = pcall(function()

    if state.passes == 0 then

        if FFCore ~= nil or FFLifecycle ~= nil
            or FFBridgeV01 ~= nil then
            error("Unexpected pre-existing framework")
        end

        gLua:ExecuteFile(
            "FrostFramework/Bootstrap/options",
            "project"
        )

        if type(FFBootstrapOptions) ~= "table"
            or type(FFBootstrapOptions.bridge) ~= "boolean" then
            error("Invalid bootstrap options")
        end

        state.bridge = FFBootstrapOptions.bridge

        state.loaderCalls = state.loaderCalls + 1

        gLua:ExecuteFile(
            "FrostFramework/loader",
            "project"
        )

        if not coreReady() then
            error("Core initialization failed")
        end

        if FFLifecycle ~= nil or FFBridgeV01 ~= nil then
            error("Unexpected Bridge initialization")
        end

        state.core = FFCore

    elseif state.core ~= FFCore or not coreReady() then
        error("Core identity changed")
    end

    state.passes = state.passes + 1

    if state.bridge then

        gLua:ExecuteFile(
            "FrostFramework/Core/LifecycleManager",
            "project"
        )

        if type(FFLifecycle) ~= "table"
            or FFLifecycle.bootstraps ~= state.passes then
            error("Lifecycle bootstrap mismatch")
        end

        if FFLifecycle.phase == "FAILED" then
            error("Lifecycle initialization failed")
        end

    elseif FFLifecycle ~= nil or FFBridgeV01 ~= nil then
        error("Bridge unexpectedly enabled")
    end
end)

if not ok then
    state.phase = "FAILED"
    state.error = tostring(err)
    return
end

if state.bridge then

    if state.passes == 1 then
        state.phase = "WAITING_SECOND_PASS"
    else
        state.phase = "LIFECYCLE_STARTED"
    end

else
    state.phase = "READY"
end

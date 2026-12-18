
local function ffcheck(value, message)
    if not value then
        error(message or "FrostFramework check failed")
    end

    return value
end



if FFCore ~= nil then
    ffcheck(type(FFCore) == "table")
    ffcheck(FFCore.version == "0.1.0")
    ffcheck(FFCore.ready == true)
    return
end

local core = {
    version = "0.1.0",
    ready = false,
    components = {}
}

FFCore = core

local assertResult = assert(core)

print("[FFCOMPAT] GLOBAL CORE: " .. type(FFCore))
print("[FFCOMPAT] ASSERT RETURN: " .. type(assertResult))
print("[FFCOMPAT] LOCAL CHECK: " .. type(ffcheck(core)))

function core.register(name, component)
    ffcheck(type(name) == "string")
    ffcheck(type(component) == "table")

    local previous = core.components[name]

    if previous ~= nil then
        ffcheck(
            previous == component,
            "Component already registered: " .. name
        )

        return previous
    end

    core.components[name] = component

    return component
end

function core.get(name)
    return core.components[name]
end

gLua:ExecuteFile(
    "FrostFramework/Core/Logger",
    "project"
)

ffcheck(core.get("Logger"), "Logger unavailable")

gLua:ExecuteFile(
    "FrostFramework/Core/HookManager",
    "project"
)

ffcheck(core.get("HookManager"), "HookManager unavailable")

core.ready = true

core.get("Logger").emit(
    "FFCORE",
    "VERSION " .. core.version .. " READY"
)

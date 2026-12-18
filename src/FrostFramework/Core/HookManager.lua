
local function ffcheck(value, message)
    if not value then
        error(message or "FrostFramework check failed")
    end

    return value
end



local core = ffcheck(FFCore)

local manager = {
    version = "0.0.1"
}

local records = {}

function manager.install(
    name, target, field, expected, replacement
)
    ffcheck(type(name) == "string")
    ffcheck(type(field) == "string")
    ffcheck(type(expected) == "function")
    ffcheck(type(replacement) == "function")

    if records[name] ~= nil then
        return false, "Hook name already registered"
    end

    if target[field] ~= expected then
        return false, "Callback changed before installation"
    end

    target[field] = replacement

    if target[field] ~= replacement then
        return false, "Callback installation failed"
    end

    records[name] = {
        target = target,
        field = field,
        original = expected,
        replacement = replacement
    }

    return true
end

function manager.owns(name, replacement)
    local record = records[name]

    return record ~= nil
        and record.replacement == replacement
        and record.target[record.field] == replacement
end

function manager.release(name, replacement)
    local record = records[name]

    if not record then
        return false, "Hook not registered"
    end

    if record.replacement ~= replacement then
        return false, "Hook identity mismatch"
    end

    if record.target[record.field] ~= replacement then
        records[name] = nil

        return false, "Callback ownership lost"
    end

    record.target[record.field] = record.original

    if record.target[record.field] ~= record.original then
        return false, "Callback restoration failed"
    end

    records[name] = nil

    return true
end

core.register("HookManager", manager)

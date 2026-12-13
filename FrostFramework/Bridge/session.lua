
FFBridgeV01Session = nil

local ok, result = pcall(function()

    if SimpleGUID == nil
        or type(SimpleGUID.Instance) ~= "function" then
        error("SimpleGUID unavailable")
    end

    local guid = SimpleGUID:Instance()

    if guid == nil then
        error("GUID construction failed")
    end

    guid:Generate()

    local raw = guid:ToStringUnsafe()

    if type(raw) ~= "string" then
        error("Invalid GUID")
    end

    local value = string.gsub(
        string.upper(raw), "-", ""
    )

    if string.len(value) ~= 32
        or not string.match(value, "^[0-9A-F]+$") then
        error("Invalid GUID format")
    end

    local session =
        string.sub(value, 1, 8) .. "-"
        .. string.sub(value, 9, 12) .. "-"
        .. string.sub(value, 13, 16) .. "-"
        .. string.sub(value, 17, 20) .. "-"
        .. string.sub(value, 21, 32)

    return session
end)

if not ok then
    FFBridgeSessionError = tostring(result)
    return
end

FFBridgeV01Session = result

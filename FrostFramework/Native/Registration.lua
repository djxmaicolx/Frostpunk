

local write = ...
local function need(ok, reason)
    if not ok then error(reason, 0) end
end

need(type(write) == "function", "Native writer unavailable")
need(type(FFCore) == "table" and FFCore.ready == true
    and FFCore.version == "0.1.0" and type(FFCore.get) == "function",
    "Core not ready")
local logger = FFCore.get("Logger")
need(type(logger) == "table" and type(logger.registerNative) == "function",
    "L3b Logger unavailable")

local config = __FF_CONFIG__
need(type(config) == "table", "Invalid native registration config")
local ok, session_or_reason = logger.registerNative(write, config)
need(ok == true, type(session_or_reason) == "string"
    and session_or_reason or "Native registration failed")
need(type(session_or_reason) == "string", "Invalid registration result")
return "FROSTLOGGER_L3B_OK", session_or_reason

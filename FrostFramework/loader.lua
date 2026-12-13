

gLua:ExecuteFile(
    "FrostFramework/Core/Core",
    "project"
)

if type(FFCore) ~= "table"
    or FFCore.ready ~= true then

    print("[FFBOOT] Core initialization failed")
    return
end

print("[FFBOOT] FrostFramework r4.2")

local function optionalMod(name)
    local path="FrostFramework/Mods/"..name
    local ok, err=pcall(function()
        if gConfigHelper:CheckIfFileExists(path,"lua","project") then
            gLua:ExecuteFile(path,"project")
            print("[FFBOOT] Loaded "..name)
        end
    end)
    if not ok then
        print("[FFBOOT] Error "..name.." · "..tostring(err))
    end
end
optionalMod("Mod_A")
optionalMod("Mod_B")


local autoOK, autoError = pcall(function()
    if gConfigHelper:CheckIfFileExists(
        "FrostFramework/Bridge/autostart",
        "flag",
        "project"
    ) then
        if gConfigHelper:CheckIfFileExists(
            "FrostFramework/Bridge/pending",
            "flag",
            "project"
        ) then
            print("[FFBOOT] Autostart refused: pending request")
        else
            gLua:ExecuteFile(
                "FrostFramework/Core/LifecycleManager",
                "project"
            )
        end
    end
end)

if not autoOK then
    print("[FFBOOT] Autostart error: " .. tostring(autoError))
end

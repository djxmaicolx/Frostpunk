

gLua:ExecuteFile(
    "FrostFramework/Core/Core",
    "project"
)

if type(FFCore) ~= "table"
    or FFCore.ready ~= true then

    print("[FFBOOT] Core initialization failed")
    return
end

print("[FFBOOT] FrostFramework r4.21")

local sdkOK, sdkError = pcall(function()
    if not FFCore.contentReady then
        gLua:ExecuteFile("FrostFramework/Core/Content", "project")
    end
    for _, name in ipairs({"FrostUI","FrostAssets","FrostLaws","FrostTech","FrostScenarios","FrostBuildings","FrostEconomy"}) do
        if not FFCore.get(name) then error("Missing " .. name) end
    end
    if not FFCore.contentReady then error("Content API unavailable") end
end)
if sdkOK then
    print("[FFBOOT] CONTENT_READY FrostUI FrostAssets FrostLaws FrostTech FrostScenarios FrostBuildings FrostEconomy")
else
    print("[FFBOOT] CONTENT_UNAVAILABLE " .. tostring(sdkError))
end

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

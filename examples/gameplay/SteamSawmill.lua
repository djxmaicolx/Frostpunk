-- Raise Steam Sawmill wood output from 12 to 15.
local E = FFCore.get("FrostEconomy")
E.apply("demo_steam_sawmill", {
    E.modify("Sawmill_steam", {gathering={wood=15}})
})

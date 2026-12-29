-- Reduce the steel cost of a Steam Hub from 20 to 15.
local B = FFCore.get("FrostBuildings")
B.apply("demo_steam_hub", {
    B.modify("SteamHub", {construction={steel=15}})
})

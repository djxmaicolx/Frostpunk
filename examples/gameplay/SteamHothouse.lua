-- Set Steam Hothouse output to three raw food.
local E = FFCore.get("FrostEconomy")
E.apply("demo_steam_hothouse", {
    E.modify("recipe/SteamPlantation_Food", {production={raw_food=3}})
})

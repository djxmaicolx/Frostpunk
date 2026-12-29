-- Increase the Warm Soup ration cost from 1 to 2.
local E = FFCore.get("FrostEconomy")
E.apply("demo_warm_soup", {
    E.modify("WarmSoup", {upkeep={food_rations=2}})
})

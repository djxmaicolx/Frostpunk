-- Set separate limits for raw food and prepared rations.
local E = FFCore.get("FrostEconomy")
E.apply("demo_depot_food", {
    E.modify("ResourceDepot", {capacity={raw_food=400, food_rations=450}})
})
